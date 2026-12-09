"""Generate small, competing hypothesis sets from research questions.

The initial strategy library is intentionally conservative and domain-limited.
Generated hypotheses are possibilities to test, never findings or facts.
"""

from __future__ import annotations

from datetime import datetime
from hashlib import sha256
import re

from .contracts import (
    Hypothesis,
    HypothesisStatus,
    ResearchQuestion,
)


class HypothesisGenerator:
    """Create bounded alternative explanations using transparent templates."""

    def generate(
        self,
        question: ResearchQuestion,
        *,
        generated_at: datetime,
        limit: int = 4,
    ) -> tuple[Hypothesis, ...]:
        if generated_at.tzinfo is None or generated_at.utcoffset() is None:
            raise ValueError("generated_at must be timezone-aware")
        if isinstance(limit, bool) or not 2 <= limit <= 8:
            raise ValueError("limit must be between 2 and 8")

        prompt = question.prompt.strip()
        candidates = self._candidates(prompt)
        unique: dict[str, tuple[str, str, str, str]] = {}
        for statement, rationale, prediction, test in candidates:
            key = self._normalize(statement)
            unique.setdefault(key, (statement, rationale, prediction, test))

        hypotheses: list[Hypothesis] = []
        for statement, rationale, prediction, test in list(unique.values())[:limit]:
            digest = sha256(
                (question.question_id + "|" + statement).encode("utf-8")
            ).hexdigest()[:24]
            hypotheses.append(Hypothesis(
                hypothesis_id="h_" + digest,
                question_id=question.question_id,
                statement=statement,
                rationale=rationale,
                status=HypothesisStatus.PROPOSED,
                confidence=0.25,
                created_at=generated_at,
                testable_prediction=prediction,
                discriminating_test=test,
            ))
        return tuple(hypotheses)

    @staticmethod
    def _candidates(prompt: str) -> tuple[tuple[str, str, str, str], ...]:
        prefix, separator, subject = prompt.partition(":")
        if not separator:
            subject = prompt
            prefix = ""

        subject = subject.strip().rstrip("? .")
        if not subject:
            subject = "the question as currently framed"

        normalized_prefix = prefix.casefold()
        if "resolve or reduce this known limitation" in normalized_prefix:
            return (
                (
                    f"The limitation is primarily caused by a missing implementation component: {subject}",
                    "A required capability or integration may not exist in the current system.",
                    "A focused implementation inventory will reveal a missing component on the critical path.",
                    "Compare the required capability chain with implemented modules and verify each dependency.",
                ),
                (
                    f"The limitation is primarily caused by an execution-environment constraint: {subject}",
                    "The capability may exist conceptually but be blocked by platform, resource, or packaging constraints.",
                    "The relevant code or design exists, but runtime, permission, resource, or packaging checks prevent it from operating.",
                    "Run a controlled environment and compatibility audit without changing the protected system.",
                ),
                (
                    f"The limitation is partly an observability or verification gap: {subject}",
                    "The system's actual capability may be unclear because success criteria or measurements are incomplete.",
                    "Improved instrumentation or acceptance criteria will distinguish an absent capability from an unverified one.",
                    "Define observable acceptance criteria and collect reproducible runtime evidence.",
                ),
            )
        if "completion of this objective" in normalized_prefix:
            return (
                (
                    f"The objective can be completed through a sequence of missing implementation milestones: {subject}",
                    "The objective may be achievable by decomposing it into verifiable deliverables.",
                    "A dependency-ordered milestone plan will identify concrete deliverables and completion evidence.",
                    "Build a dependency map and verify the smallest end-to-end milestone.",
                ),
                (
                    f"The objective is currently constrained by platform or resource limits: {subject}",
                    "The desired outcome may depend on capabilities unavailable in the target environment.",
                    "A feasibility assessment will expose at least one blocking platform, resource, or integration constraint.",
                    "Prototype the highest-risk dependency in isolation and measure its actual platform requirements.",
                ),
                (
                    f"The objective is underspecified and needs measurable acceptance criteria: {subject}",
                    "Progress may be difficult to evaluate because the desired outcome is not operationally defined.",
                    "Different reviewers will interpret completion differently until measurable criteria are defined.",
                    "Write observable pass/fail criteria and check whether independent reviewers interpret them consistently.",
                ),
            )
        if (
            "verify this claim" in normalized_prefix
            or "raise or lower confidence" in normalized_prefix
        ):
            return (
                (
                    f"The claim is accurate within its stated scope: {subject}",
                    "The claim may be supported when its scope, definitions, and conditions are applied precisely.",
                    "Independent sources using compatible definitions will report results consistent with the claim.",
                    "Seek independent, methodologically sound evidence that directly measures the stated claim.",
                ),
                (
                    f"The claim is inaccurate, incomplete, or overgeneralized: {subject}",
                    "The claim may omit conditions, counterexamples, or important qualifications.",
                    "Reliable counterexamples or incompatible measurements will appear under the claim's stated scope.",
                    "Search for disconfirming evidence and test boundary cases using independent sources.",
                ),
                (
                    f"The claim is context-dependent rather than universally true or false: {subject}",
                    "The result may vary across populations, environments, time periods, or definitions.",
                    "Evidence will differ systematically when relevant context variables change.",
                    "Stratify evidence by context and compare results while controlling for major confounders.",
                ),
            )
        return (
            (
                f"A direct explanation of the question is correct: {subject}",
                "This is the straightforward candidate interpretation and must be checked against evidence.",
                "Evidence directly measuring the proposed mechanism will match its predicted outcome.",
                "Identify a measurable prediction and test it against independent observations.",
            ),
            (
                f"An alternative or confounding factor explains the observation: {subject}",
                "The apparent relationship may be caused or altered by an unmeasured factor.",
                "Controlling for a plausible confounder will materially change the observed relationship.",
                "List plausible confounders and compare controlled with uncontrolled evidence.",
            ),
            (
                f"The available information is insufficient to distinguish explanations: {subject}",
                "The question may be underdetermined by current observations.",
                "Multiple incompatible explanations will remain consistent with the available evidence.",
                "Identify the minimum new observation that would produce different predictions across candidates.",
            ),
        )

    @staticmethod
    def _normalize(value: str) -> str:
        return re.sub(r"\s+", " ", value).strip().casefold()
