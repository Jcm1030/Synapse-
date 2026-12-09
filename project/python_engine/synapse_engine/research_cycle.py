"""Bounded, offline orchestration for one SYNAPSE research cycle.

The controller proposes questions and hypotheses, then assesses only evidence
explicitly supplied by the host. It does not search, invent evidence, persist
state, or claim that a recommendation proves truth.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime
from enum import Enum
from hashlib import sha256
from typing import Iterable

from .contracts import (
    Evidence,
    Hypothesis,
    ResearchQuestion,
    ResearchQuestionStatus,
    ResearchRequest,
)
from .evidence_evaluator import EvidenceAssessment, EvidenceEvaluator
from .hypothesis_generator import HypothesisGenerator
from .question_generator import (
    AutonomousQuestionGenerator,
    KnowledgeObservation,
)


class ResearchCycleStatus(str, Enum):
    COMPLETED = "completed"
    INSUFFICIENT_BUDGET = "insufficient_budget"
    CANCELLED = "cancelled"


@dataclass(frozen=True, slots=True)
class ResearchCycleReport:
    """Immutable outcome of a single bounded orchestration pass."""

    request_id: str
    status: ResearchCycleStatus
    questions: tuple[ResearchQuestion, ...]
    hypotheses: tuple[Hypothesis, ...]
    assessments: tuple[EvidenceAssessment, ...]
    steps_used: int
    limitations: tuple[str, ...]

    def __post_init__(self) -> None:
        if not self.request_id.strip():
            raise ValueError("request_id must not be empty")
        if not isinstance(self.status, ResearchCycleStatus):
            raise ValueError("status must be a ResearchCycleStatus")
        for collection in (
            self.questions,
            self.hypotheses,
            self.assessments,
            self.limitations,
        ):
            if not isinstance(collection, tuple):
                raise ValueError("report collections must be tuples")
        if isinstance(self.steps_used, bool) or self.steps_used < 0:
            raise ValueError("steps_used must be a non-negative integer")
        hypothesis_ids = {item.hypothesis_id for item in self.hypotheses}
        if any(item.hypothesis_id not in hypothesis_ids for item in self.assessments):
            raise ValueError("every assessment must refer to a reported hypothesis")


class ResearchCycleController:
    """Coordinate question -> hypothesis -> evidence assessment, without I/O."""

    MAX_OBSERVATIONS = 1_000
    MAX_EVIDENCE_ITEMS = 5_000
    MAX_QUESTIONS = 20

    def __init__(
        self,
        *,
        question_generator: AutonomousQuestionGenerator | None = None,
        hypothesis_generator: HypothesisGenerator | None = None,
        evidence_evaluator: EvidenceEvaluator | None = None,
    ) -> None:
        self._questions = question_generator or AutonomousQuestionGenerator()
        self._hypotheses = hypothesis_generator or HypothesisGenerator()
        self._evaluator = evidence_evaluator or EvidenceEvaluator()

    def run(
        self,
        request: ResearchRequest,
        observations: Iterable[KnowledgeObservation],
        *,
        evidence: Iterable[Evidence] = (),
        generated_at: datetime,
    ) -> ResearchCycleReport:
        """Run one deterministic cycle using only caller-supplied inputs."""
        if not isinstance(request, ResearchRequest):
            raise ValueError("request must be a ResearchRequest")
        if not isinstance(generated_at, datetime) or generated_at.tzinfo is None:
            raise ValueError("generated_at must be a timezone-aware datetime")
        if generated_at.utcoffset() is None:
            raise ValueError("generated_at must have a valid UTC offset")

        observation_items = tuple(observations)
        evidence_items = tuple(evidence)
        if len(observation_items) > self.MAX_OBSERVATIONS:
            raise ValueError("observation limit exceeded")
        if len(evidence_items) > self.MAX_EVIDENCE_ITEMS:
            raise ValueError("evidence limit exceeded")
        if any(not isinstance(item, KnowledgeObservation) for item in observation_items):
            raise ValueError("observations must contain KnowledgeObservation values")
        if any(not isinstance(item, Evidence) for item in evidence_items):
            raise ValueError("evidence must contain Evidence values")

        # One step generates questions; each question then consumes one
        # hypothesis-generation step and two bounded assessment steps.
        max_questions = min(
            self.MAX_QUESTIONS,
            max(0, (request.max_steps - 1) // 3),
        )
        if max_questions == 0:
            return ResearchCycleReport(
                request_id=request.request_id,
                status=ResearchCycleStatus.INSUFFICIENT_BUDGET,
                questions=(),
                hypotheses=(),
                assessments=(),
                steps_used=0,
                limitations=(
                    "At least four max_steps are required for one complete "
                    "question with two hypothesis assessments.",
                ),
            )

        questions = self._questions.generate(
            observation_items,
            generated_at=generated_at,
            limit=max_questions,
        )

        limitations: list[str] = [
            "This cycle is an offline orchestration pass; it does not retrieve "
            "external sources or run experiments.",
            "The request time budget is metadata for the host. The synchronous "
            "controller does not enforce wall-clock deadlines.",
            "Hypothesis templates and evidence assessments are heuristic, not "
            "proof of truth or calibrated probabilities.",
        ]

        if not questions:
            digest = sha256(
                (request.request_id + "|" + request.objective).encode("utf-8")
            ).hexdigest()[:24]
            questions = (
                ResearchQuestion(
                    question_id="q_" + digest,
                    prompt=(
                        "What evidence and measurable tests would determine "
                        f"whether this research objective is achievable: {request.objective}"
                    ),
                    rationale=(
                        "No knowledge-gap questions were generated from the "
                        "supplied observations, so the explicit request objective "
                        "is used as a starting question."
                    ),
                    priority=0.70,
                    status=ResearchQuestionStatus.PROPOSED,
                    created_at=generated_at,
                    context_refs=(),
                ),
            )

        all_hypotheses: list[Hypothesis] = []
        all_assessments: list[EvidenceAssessment] = []
        steps_used = 1

        for question in questions:
            steps_used += 1
            candidates = self._hypotheses.generate(
                question,
                generated_at=generated_at,
                limit=2,
            )
            for hypothesis in candidates:
                if steps_used >= request.max_steps:
                    limitations.append(
                        "The max_steps limit was reached; remaining candidates "
                        "were not assessed."
                    )
                    break
                steps_used += 1
                all_hypotheses.append(hypothesis)
                all_assessments.append(
                    self._evaluator.evaluate(hypothesis, evidence_items)
                )
            if steps_used >= request.max_steps:
                break

        if not evidence_items:
            limitations.append(
                "No evidence was supplied. Hypotheses remain under test; "
                "the controller does not fabricate evidence."
            )
        if len(observation_items) == self.MAX_OBSERVATIONS:
            limitations.append("The observation input reached its configured limit.")
        if len(evidence_items) == self.MAX_EVIDENCE_ITEMS:
            limitations.append("The evidence input reached its configured limit.")

        return ResearchCycleReport(
            request_id=request.request_id,
            status=ResearchCycleStatus.COMPLETED,
            questions=tuple(questions),
            hypotheses=tuple(all_hypotheses),
            assessments=tuple(all_assessments),
            steps_used=steps_used,
            limitations=tuple(dict.fromkeys(limitations)),
        )
