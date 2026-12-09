"""Incremental, pausable research-cycle execution.

Each advance() performs at most one bounded engine operation. The host owns
scheduling and persistence; this module performs no I/O or background work.
"""
from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime, timedelta
from enum import Enum
from hashlib import sha256
from typing import Iterable

from .contracts import (
    Evidence, Hypothesis, ResearchQuestion, ResearchQuestionStatus,
    ResearchRequest,
)
from .evidence_evaluator import EvidenceAssessment, EvidenceEvaluator
from .hypothesis_generator import HypothesisGenerator
from .question_generator import AutonomousQuestionGenerator, KnowledgeObservation


class ResearchSessionStatus(str, Enum):
    RUNNING = "running"
    PAUSED = "paused"
    COMPLETED = "completed"
    INSUFFICIENT_BUDGET = "insufficient_budget"
    CANCELLED = "cancelled"


class ResearchSessionPhase(str, Enum):
    QUESTION_GENERATION = "question_generation"
    HYPOTHESIS_GENERATION = "hypothesis_generation"
    EVIDENCE_ASSESSMENT = "evidence_assessment"
    FINISHED = "finished"


@dataclass(frozen=True, slots=True)
class ResearchSessionSnapshot:
    request_id: str
    status: ResearchSessionStatus
    phase: ResearchSessionPhase
    steps_used: int
    question_count: int
    hypothesis_count: int
    assessment_count: int
    next_question_index: int
    next_hypothesis_index: int


class ResearchCycleSession:
    """Single-use in-memory session advanced explicitly by its host."""

    MAX_OBSERVATIONS = 1_000
    MAX_EVIDENCE_ITEMS = 5_000
    MAX_QUESTIONS = 20

    def __init__(
        self,
        request: ResearchRequest,
        observations: Iterable[KnowledgeObservation],
        *,
        evidence: Iterable[Evidence] = (),
        generated_at: datetime,
        question_generator: AutonomousQuestionGenerator | None = None,
        hypothesis_generator: HypothesisGenerator | None = None,
        evidence_evaluator: EvidenceEvaluator | None = None,
    ) -> None:
        if not isinstance(request, ResearchRequest):
            raise ValueError("request must be a ResearchRequest")
        if not isinstance(generated_at, datetime) or generated_at.tzinfo is None or generated_at.utcoffset() is None:
            raise ValueError("generated_at must be a timezone-aware datetime")
        self.request = request
        self.generated_at = generated_at
        self.observations = tuple(observations)
        self.evidence = tuple(evidence)
        if len(self.observations) > self.MAX_OBSERVATIONS:
            raise ValueError("observation limit exceeded")
        if len(self.evidence) > self.MAX_EVIDENCE_ITEMS:
            raise ValueError("evidence limit exceeded")
        if any(not isinstance(item, KnowledgeObservation) for item in self.observations):
            raise ValueError("observations must contain KnowledgeObservation values")
        if any(not isinstance(item, Evidence) for item in self.evidence):
            raise ValueError("evidence must contain Evidence values")

        self._question_generator = question_generator or AutonomousQuestionGenerator()
        self._hypothesis_generator = hypothesis_generator or HypothesisGenerator()
        self._evidence_evaluator = evidence_evaluator or EvidenceEvaluator()
        self._status = ResearchSessionStatus.RUNNING
        self._phase = ResearchSessionPhase.QUESTION_GENERATION
        self._questions: tuple[ResearchQuestion, ...] = ()
        self._hypotheses: list[Hypothesis] = []
        self._assessments: list[EvidenceAssessment] = []
        self._question_index = 0
        self._hypothesis_candidates: tuple[Hypothesis, ...] = ()
        self._hypothesis_index = 0
        self._steps_used = 0
        self._limitations: list[str] = [
            "This cycle is offline; it does not retrieve external sources or run experiments.",
            "The request time budget is metadata for the host; wall-clock deadlines are not enforced.",
            "Hypothesis templates and evidence assessments are heuristic, not proof or calibrated probabilities.",
            "The host must persist checkpoints and schedule calls; this session is in-memory only.",
        ]
        self._max_questions = min(
            self.MAX_QUESTIONS, max(0, (request.max_steps - 1) // 3)
        )
        if self._max_questions == 0:
            self._status = ResearchSessionStatus.INSUFFICIENT_BUDGET
            self._phase = ResearchSessionPhase.FINISHED
            self._limitations.append(
                "At least four max_steps are required for one complete question and two assessments."
            )

    @property
    def snapshot(self) -> ResearchSessionSnapshot:
        return ResearchSessionSnapshot(
            request_id=self.request.request_id,
            status=self._status,
            phase=self._phase,
            steps_used=self._steps_used,
            question_count=len(self._questions),
            hypothesis_count=len(self._hypotheses),
            assessment_count=len(self._assessments),
            next_question_index=self._question_index,
            next_hypothesis_index=self._hypothesis_index,
        )

    @property
    def report(self):
        """Return a report only after a terminal outcome has been reached."""
        if self._status not in {
            ResearchSessionStatus.COMPLETED,
            ResearchSessionStatus.INSUFFICIENT_BUDGET,
            ResearchSessionStatus.CANCELLED,
        }:
            return None
        from .research_cycle import ResearchCycleReport, ResearchCycleStatus
        report_status = {
            ResearchSessionStatus.INSUFFICIENT_BUDGET: ResearchCycleStatus.INSUFFICIENT_BUDGET,
            ResearchSessionStatus.CANCELLED: ResearchCycleStatus.CANCELLED,
        }.get(self._status, ResearchCycleStatus.COMPLETED)
        limitations = list(self._limitations)
        if not self.evidence:
            limitations.append("No evidence was supplied; the engine does not fabricate evidence.")
        if len(self.observations) == self.MAX_OBSERVATIONS:
            limitations.append("The observation input reached its configured limit.")
        if len(self.evidence) == self.MAX_EVIDENCE_ITEMS:
            limitations.append("The evidence input reached its configured limit.")
        if self._status is ResearchSessionStatus.CANCELLED:
            limitations.append("The host cancelled the cycle before completion.")
        return ResearchCycleReport(
            request_id=self.request.request_id,
            status=report_status,
            questions=self._questions,
            hypotheses=tuple(self._hypotheses),
            assessments=tuple(self._assessments),
            steps_used=self._steps_used,
            limitations=tuple(dict.fromkeys(limitations)),
        )

    def pause(self) -> ResearchSessionSnapshot:
        if self._status is ResearchSessionStatus.RUNNING:
            self._status = ResearchSessionStatus.PAUSED
        return self.snapshot

    def resume(self) -> ResearchSessionSnapshot:
        if self._status is ResearchSessionStatus.PAUSED:
            self._status = ResearchSessionStatus.RUNNING
        return self.snapshot

    def cancel(self) -> ResearchSessionSnapshot:
        if self._status in {ResearchSessionStatus.RUNNING, ResearchSessionStatus.PAUSED}:
            self._status = ResearchSessionStatus.CANCELLED
            self._phase = ResearchSessionPhase.FINISHED
        return self.snapshot

    def advance(self) -> ResearchSessionSnapshot:
        """Perform no more than one operation; call again to continue."""
        if self._status is not ResearchSessionStatus.RUNNING:
            return self.snapshot

        if self._phase is ResearchSessionPhase.QUESTION_GENERATION:
            generated = self._question_generator.generate(
                self.observations,
                generated_at=self.generated_at,
                limit=self._max_questions,
            )
            if not generated:
                digest = sha256(
                    (self.request.request_id + "|" + self.request.objective).encode("utf-8")
                ).hexdigest()[:24]
                generated = (ResearchQuestion(
                    question_id="q_" + digest,
                    prompt=(
                        "What evidence and measurable tests would determine "
                        f"whether this research objective is achievable: {self.request.objective}"
                    ),
                    rationale=(
                        "No knowledge-gap questions were generated from supplied observations; "
                        "the explicit objective is used as a starting question."
                    ),
                    priority=0.70,
                    status=ResearchQuestionStatus.PROPOSED,
                    created_at=self.generated_at,
                    context_refs=(),
                ),)
            self._questions = tuple(generated)
            self._steps_used += 1
            self._phase = ResearchSessionPhase.HYPOTHESIS_GENERATION
            return self.snapshot

        if self._phase is ResearchSessionPhase.HYPOTHESIS_GENERATION:
            if self._question_index >= len(self._questions):
                self._finish()
                return self.snapshot
            question = self._questions[self._question_index]
            self._hypothesis_candidates = self._hypothesis_generator.generate(
                question, generated_at=self.generated_at, limit=2
            )
            self._hypothesis_index = 0
            self._steps_used += 1
            self._phase = ResearchSessionPhase.EVIDENCE_ASSESSMENT
            return self.snapshot

        if self._phase is ResearchSessionPhase.EVIDENCE_ASSESSMENT:
            if self._hypothesis_index < len(self._hypothesis_candidates):
                if self._steps_used >= self.request.max_steps:
                    self._limitations.append(
                        "The max_steps limit was reached; remaining candidates were not assessed."
                    )
                    self._finish()
                    return self.snapshot
                hypothesis = self._hypothesis_candidates[self._hypothesis_index]
                self._hypotheses.append(hypothesis)
                self._assessments.append(
                    self._evidence_evaluator.evaluate(hypothesis, self.evidence)
                )
                self._hypothesis_index += 1
                self._steps_used += 1
                return self.snapshot
            self._question_index += 1
            self._hypothesis_candidates = ()
            self._hypothesis_index = 0
            self._phase = ResearchSessionPhase.HYPOTHESIS_GENERATION
            return self.snapshot

        self._finish()
        return self.snapshot

    def to_checkpoint(
        self,
        *,
        updated_at: datetime,
        checkpoint_id: str | None = None,
    ):
        """Serialize the complete session state for host-managed durable storage."""
        from .research_checkpoint import (
            ResearchCheckpointPhase, ResearchCycleCheckpoint,
        )
        if not isinstance(updated_at, datetime) or updated_at.tzinfo is None or updated_at.utcoffset() is None:
            raise ValueError("updated_at must be a timezone-aware datetime")
        if updated_at < self.generated_at:
            raise ValueError("updated_at cannot be earlier than the session start")
        phase_map = {
            ResearchSessionPhase.QUESTION_GENERATION: ResearchCheckpointPhase.QUESTION_GENERATION,
            ResearchSessionPhase.HYPOTHESIS_GENERATION: ResearchCheckpointPhase.HYPOTHESIS_GENERATION,
            ResearchSessionPhase.EVIDENCE_ASSESSMENT: ResearchCheckpointPhase.EVIDENCE_ASSESSMENT,
            ResearchSessionPhase.FINISHED: ResearchCheckpointPhase.COMPLETED,
        }
        state = {
            "format": "synapse-research-session",
            "format_version": 1,
            "complete": self._phase is ResearchSessionPhase.FINISHED,
            "status": self._status.value,
            "session_phase": self._phase.value,
            "generated_at": self.generated_at.isoformat(),
            "request": _request_to_data(self.request),
            "observations": [_observation_to_data(item) for item in self.observations],
            "evidence": [_evidence_to_data(item) for item in self.evidence],
            "questions": [_question_to_data(item) for item in self._questions],
            "hypotheses": [_hypothesis_to_data(item) for item in self._hypotheses],
            "assessments": [_assessment_to_data(item) for item in self._assessments],
            "question_index": self._question_index,
            "hypothesis_candidates": [_hypothesis_to_data(item) for item in self._hypothesis_candidates],
            "hypothesis_index": self._hypothesis_index,
            "steps_used": self._steps_used,
            "limitations": list(self._limitations),
        }
        return ResearchCycleCheckpoint.create(
            request_id=self.request.request_id,
            phase=phase_map[self._phase],
            next_question_index=self._question_index,
            steps_used=self._steps_used,
            created_at=self.generated_at,
            updated_at=updated_at,
            state=state,
            checkpoint_id=checkpoint_id,
        )

    @classmethod
    def from_checkpoint(
        cls,
        checkpoint,
        *,
        expected_request_id: str | None = None,
        now: datetime | None = None,
        max_age: timedelta | None = None,
        question_generator: AutonomousQuestionGenerator | None = None,
        hypothesis_generator: HypothesisGenerator | None = None,
        evidence_evaluator: EvidenceEvaluator | None = None,
    ) -> "ResearchCycleSession":
        """Restore a validated checkpoint; active sessions always return paused."""
        from .research_checkpoint import ResearchCycleCheckpoint
        if not isinstance(checkpoint, ResearchCycleCheckpoint):
            raise ValueError("checkpoint must be a ResearchCycleCheckpoint")
        if expected_request_id is not None and checkpoint.request_id != expected_request_id:
            raise ValueError("checkpoint request_id does not match the expected request")
        if max_age is not None:
            if not isinstance(max_age, timedelta) or max_age < timedelta(0):
                raise ValueError("max_age must be a non-negative timedelta")
            if not isinstance(now, datetime) or now.tzinfo is None or now.utcoffset() is None:
                raise ValueError("a timezone-aware now value is required when max_age is set")
            age = now - checkpoint.updated_at
            if age < timedelta(0):
                raise ValueError("checkpoint update time is in the future")
            if age > max_age:
                raise ValueError("checkpoint is stale and exceeds the allowed age")
        elif now is not None:
            raise ValueError("now can only be supplied together with max_age")
        state = checkpoint.state
        required = {
            "format", "format_version", "complete", "status", "session_phase", "generated_at",
            "request", "observations", "evidence", "questions", "hypotheses",
            "assessments", "question_index", "hypothesis_candidates",
            "hypothesis_index", "steps_used", "limitations",
        }
        if set(state) != required or state.get("format") != "synapse-research-session" or state.get("format_version") != 1:
            raise ValueError("unsupported or malformed research session state")
        try:
            request = _request_from_data(state["request"])
            if request.request_id != checkpoint.request_id:
                raise ValueError("checkpoint and embedded request IDs do not match")
            generated_at = datetime.fromisoformat(state["generated_at"])
            observations = tuple(_observation_from_data(item) for item in state["observations"])
            evidence = tuple(_evidence_from_data(item) for item in state["evidence"])
            questions = tuple(_question_from_data(item) for item in state["questions"])
            hypotheses = [_hypothesis_from_data(item) for item in state["hypotheses"]]
            assessments = [_assessment_from_data(item) for item in state["assessments"]]
            candidates = tuple(_hypothesis_from_data(item) for item in state["hypothesis_candidates"])
            status = ResearchSessionStatus(state["status"])
            phase = ResearchSessionPhase(state["session_phase"])
            question_index = _strict_nonnegative_int(state["question_index"], "question_index")
            hypothesis_index = _strict_nonnegative_int(state["hypothesis_index"], "hypothesis_index")
            steps_used = _strict_nonnegative_int(state["steps_used"], "steps_used")
            limitations = state["limitations"]
        except (KeyError, TypeError, ValueError) as error:
            raise ValueError(f"invalid research session checkpoint: {error}") from error

        if not isinstance(generated_at, datetime) or generated_at.tzinfo is None or generated_at.utcoffset() is None:
            raise ValueError("checkpoint generated_at must be timezone-aware")
        if state["complete"] is not (phase is ResearchSessionPhase.FINISHED):
            raise ValueError("checkpoint completion flag does not match session phase")
        if checkpoint.created_at != generated_at:
            raise ValueError("checkpoint creation time does not match session start")
        if not isinstance(limitations, list) or any(not isinstance(item, str) for item in limitations):
            raise ValueError("checkpoint limitations must be a list of strings")
        if len(observations) > cls.MAX_OBSERVATIONS or len(evidence) > cls.MAX_EVIDENCE_ITEMS:
            raise ValueError("checkpoint input limits exceeded")
        if len(questions) > cls.MAX_QUESTIONS or len(hypotheses) > cls.MAX_QUESTIONS * 2:
            raise ValueError("checkpoint output limits exceeded")
        if len(candidates) > 2 or len(assessments) != len(hypotheses):
            raise ValueError("checkpoint hypothesis/assessment counts are inconsistent")
        if question_index > len(questions) or hypothesis_index > len(candidates):
            raise ValueError("checkpoint progress index is out of range")
        if steps_used > request.max_steps:
            raise ValueError("checkpoint exceeds the request step budget")
        if any(item.question_id not in {q.question_id for q in questions} for item in hypotheses + list(candidates)):
            raise ValueError("checkpoint contains a hypothesis for an unknown question")
        if any(item.hypothesis_id != hypothesis.hypothesis_id for item, hypothesis in zip(assessments, hypotheses)):
            raise ValueError("checkpoint assessment does not match its hypothesis")
        if checkpoint.next_question_index != question_index or checkpoint.steps_used != steps_used:
            raise ValueError("checkpoint envelope progress does not match session state")
        expected_phase = {
            ResearchSessionPhase.QUESTION_GENERATION: "question_generation",
            ResearchSessionPhase.HYPOTHESIS_GENERATION: "hypothesis_generation",
            ResearchSessionPhase.EVIDENCE_ASSESSMENT: "evidence_assessment",
            ResearchSessionPhase.FINISHED: "completed",
        }[phase]
        if checkpoint.phase.value != expected_phase:
            raise ValueError("checkpoint envelope phase does not match session state")
        if status in {ResearchSessionStatus.COMPLETED, ResearchSessionStatus.CANCELLED, ResearchSessionStatus.INSUFFICIENT_BUDGET} and phase is not ResearchSessionPhase.FINISHED:
            raise ValueError("terminal checkpoint must be in the finished phase")
        if status in {ResearchSessionStatus.RUNNING, ResearchSessionStatus.PAUSED} and phase is ResearchSessionPhase.FINISHED:
            raise ValueError("active checkpoint cannot have a finished phase")

        question_ids = [item.question_id for item in questions]
        hypothesis_ids = [item.hypothesis_id for item in hypotheses]
        candidate_ids = [item.hypothesis_id for item in candidates]
        if len(set(question_ids)) != len(question_ids):
            raise ValueError("checkpoint contains duplicate question IDs")
        if len(set(hypothesis_ids)) != len(hypothesis_ids) or len(set(candidate_ids)) != len(candidate_ids):
            raise ValueError("checkpoint contains duplicate hypothesis IDs")
        if phase is ResearchSessionPhase.QUESTION_GENERATION:
            if questions or hypotheses or assessments or candidates or question_index != 0 or hypothesis_index != 0:
                raise ValueError("question-generation checkpoint contains later-phase progress")
        elif phase is ResearchSessionPhase.HYPOTHESIS_GENERATION:
            if candidates or hypothesis_index != 0:
                raise ValueError("hypothesis-generation checkpoint contains candidate progress")
            if question_index < len(questions) and question_index > 0:
                # The previous question must already have at least one completed candidate.
                previous_question_id = questions[question_index - 1].question_id
                if not any(item.question_id == previous_question_id for item in hypotheses):
                    raise ValueError("checkpoint advanced past a question without assessing a hypothesis")
        elif phase is ResearchSessionPhase.EVIDENCE_ASSESSMENT:
            if question_index >= len(questions) or not candidates:
                raise ValueError("evidence-assessment checkpoint has no current question or candidates")
            current_question_id = questions[question_index].question_id
            if any(item.question_id != current_question_id for item in candidates):
                raise ValueError("candidate hypotheses do not belong to the current question")
            if hypothesis_index > len(candidates):
                raise ValueError("hypothesis assessment cursor exceeds candidate count")
            assessed_for_current = [
                item for item in hypotheses if item.question_id == current_question_id
            ]
            if assessed_for_current != list(candidates[:hypothesis_index]):
                raise ValueError("assessed hypotheses do not match the candidate cursor")
        elif phase is ResearchSessionPhase.FINISHED and candidates:
            if question_index >= len(questions):
                raise ValueError("finished checkpoint retains candidates without a current question")
            current_question_id = questions[question_index].question_id
            if any(item.question_id != current_question_id for item in candidates):
                raise ValueError("finished checkpoint candidates do not match the current question")
            assessed_for_current = [
                item for item in hypotheses if item.question_id == current_question_id
            ]
            if assessed_for_current != list(candidates[:hypothesis_index]):
                raise ValueError("finished checkpoint candidate cursor is inconsistent")

        session = cls(
            request,
            observations,
            evidence=evidence,
            generated_at=generated_at,
            question_generator=question_generator,
            hypothesis_generator=hypothesis_generator,
            evidence_evaluator=evidence_evaluator,
        )
        session._questions = questions
        session._hypotheses = hypotheses
        session._assessments = assessments
        session._question_index = question_index
        session._hypothesis_candidates = candidates
        session._hypothesis_index = hypothesis_index
        session._steps_used = steps_used
        session._limitations = list(limitations)
        session._phase = phase
        session._status = (
            ResearchSessionStatus.PAUSED
            if status in {ResearchSessionStatus.RUNNING, ResearchSessionStatus.PAUSED}
            else status
        )
        return session

    def _finish(self) -> None:
        self._phase = ResearchSessionPhase.FINISHED
        self._status = ResearchSessionStatus.COMPLETED


def _strict_nonnegative_int(value, name: str) -> int:
    if isinstance(value, bool) or not isinstance(value, int) or value < 0:
        raise ValueError(f"{name} must be a non-negative integer")
    return value


def _request_to_data(item: ResearchRequest) -> dict:
    return {
        "request_id": item.request_id, "objective": item.objective,
        "created_at": item.created_at.isoformat(), "max_steps": item.max_steps,
        "budget_seconds": item.budget_seconds,
    }


def _request_from_data(data: dict) -> ResearchRequest:
    if not isinstance(data, dict) or set(data) != {"request_id", "objective", "created_at", "max_steps", "budget_seconds"}:
        raise ValueError("invalid request data")
    return ResearchRequest(
        request_id=data["request_id"], objective=data["objective"],
        created_at=datetime.fromisoformat(data["created_at"]),
        max_steps=data["max_steps"], budget_seconds=data["budget_seconds"],
    )


def _observation_to_data(item: KnowledgeObservation) -> dict:
    return {
        "observation_id": item.observation_id, "category": item.category,
        "content": item.content, "confidence": item.confidence,
        "verification_status": item.verification_status,
    }


def _observation_from_data(data: dict) -> KnowledgeObservation:
    if not isinstance(data, dict) or set(data) != {"observation_id", "category", "content", "confidence", "verification_status"}:
        raise ValueError("invalid observation data")
    return KnowledgeObservation(**data)


def _evidence_to_data(item: Evidence) -> dict:
    return {
        "evidence_id": item.evidence_id, "hypothesis_id": item.hypothesis_id,
        "source_kind": item.source_kind.value, "source_reference": item.source_reference,
        "title": item.title, "excerpt": item.excerpt, "relation": item.relation.value,
        "reliability": item.reliability, "collected_at": item.collected_at.isoformat(),
        "methodology_notes": item.methodology_notes,
    }


def _evidence_from_data(data: dict) -> Evidence:
    from .contracts import EvidenceRelation, EvidenceSourceKind
    if not isinstance(data, dict) or set(data) != {
        "evidence_id", "hypothesis_id", "source_kind", "source_reference", "title",
        "excerpt", "relation", "reliability", "collected_at", "methodology_notes",
    }:
        raise ValueError("invalid evidence data")
    values = dict(data)
    values["source_kind"] = EvidenceSourceKind(values["source_kind"])
    values["relation"] = EvidenceRelation(values["relation"])
    values["collected_at"] = datetime.fromisoformat(values["collected_at"])
    return Evidence(**values)


def _question_to_data(item: ResearchQuestion) -> dict:
    return {
        "question_id": item.question_id, "prompt": item.prompt, "rationale": item.rationale,
        "priority": item.priority, "status": item.status.value,
        "created_at": item.created_at.isoformat(), "context_refs": list(item.context_refs),
    }


def _question_from_data(data: dict) -> ResearchQuestion:
    if not isinstance(data, dict) or set(data) != {
        "question_id", "prompt", "rationale", "priority", "status", "created_at", "context_refs",
    }:
        raise ValueError("invalid question data")
    from .contracts import ResearchQuestionStatus
    values = dict(data)
    values["status"] = ResearchQuestionStatus(values["status"])
    values["created_at"] = datetime.fromisoformat(values["created_at"])
    values["context_refs"] = tuple(values["context_refs"])
    return ResearchQuestion(**values)


def _hypothesis_to_data(item: Hypothesis) -> dict:
    return {
        "hypothesis_id": item.hypothesis_id, "question_id": item.question_id,
        "statement": item.statement, "rationale": item.rationale,
        "status": item.status.value, "confidence": item.confidence,
        "created_at": item.created_at.isoformat(),
        "testable_prediction": item.testable_prediction,
        "discriminating_test": item.discriminating_test,
    }


def _hypothesis_from_data(data: dict) -> Hypothesis:
    if not isinstance(data, dict) or set(data) != {
        "hypothesis_id", "question_id", "statement", "rationale", "status",
        "confidence", "created_at", "testable_prediction", "discriminating_test",
    }:
        raise ValueError("invalid hypothesis data")
    from .contracts import HypothesisStatus
    values = dict(data)
    values["status"] = HypothesisStatus(values["status"])
    values["created_at"] = datetime.fromisoformat(values["created_at"])
    return Hypothesis(**values)


def _assessment_to_data(item: EvidenceAssessment) -> dict:
    return {
        "hypothesis_id": item.hypothesis_id, "recommended_status": item.recommended_status.value,
        "evidence_balance": item.evidence_balance, "weighted_support": item.weighted_support,
        "weighted_refutation": item.weighted_refutation,
        "independent_source_count": item.independent_source_count,
        "supporting_evidence_ids": list(item.supporting_evidence_ids),
        "refuting_evidence_ids": list(item.refuting_evidence_ids),
        "neutral_evidence_ids": list(item.neutral_evidence_ids),
        "limitations": list(item.limitations),
    }


def _assessment_from_data(data: dict) -> EvidenceAssessment:
    if not isinstance(data, dict) or set(data) != {
        "hypothesis_id", "recommended_status", "evidence_balance", "weighted_support",
        "weighted_refutation", "independent_source_count", "supporting_evidence_ids",
        "refuting_evidence_ids", "neutral_evidence_ids", "limitations",
    }:
        raise ValueError("invalid assessment data")
    from .contracts import HypothesisStatus
    values = dict(data)
    values["recommended_status"] = HypothesisStatus(values["recommended_status"])
    for key in ("supporting_evidence_ids", "refuting_evidence_ids", "neutral_evidence_ids", "limitations"):
        values[key] = tuple(values[key])
    return EvidenceAssessment(**values)
