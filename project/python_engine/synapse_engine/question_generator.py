"""Offline, deterministic question generation from known knowledge gaps.

This is a transparent baseline curiosity mechanism, not a language model.
It proposes investigations; it does not assert that a claim is false.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime
from hashlib import sha256
from typing import Iterable
import re

from .contracts import ResearchQuestion, ResearchQuestionStatus


@dataclass(frozen=True, slots=True)
class KnowledgeObservation:
    """Minimal read-only knowledge supplied by the host to the engine."""

    observation_id: str
    category: str
    content: str
    confidence: float
    verification_status: str

    def __post_init__(self) -> None:
        if not self.observation_id.strip():
            raise ValueError("observation_id must not be empty")
        if not self.category.strip():
            raise ValueError("category must not be empty")
        if not self.content.strip():
            raise ValueError("content must not be empty")
        if isinstance(self.confidence, bool) or not isinstance(
            self.confidence, (int, float)
        ):
            raise ValueError("confidence must be numeric")
        if not 0.0 <= float(self.confidence) <= 1.0:
            raise ValueError("confidence must be between 0 and 1")
        if not self.verification_status.strip():
            raise ValueError("verification_status must not be empty")


class AutonomousQuestionGenerator:
    """Generate bounded research questions from explicit knowledge gaps."""

    def __init__(self, *, low_confidence_threshold: float = 0.65) -> None:
        if not 0.0 <= low_confidence_threshold <= 1.0:
            raise ValueError("low_confidence_threshold must be between 0 and 1")
        self._low_confidence_threshold = low_confidence_threshold

    def generate(
        self,
        observations: Iterable[KnowledgeObservation],
        *,
        generated_at: datetime,
        existing_prompts: Iterable[str] = (),
        limit: int = 20,
    ) -> tuple[ResearchQuestion, ...]:
        if generated_at.tzinfo is None or generated_at.utcoffset() is None:
            raise ValueError("generated_at must be timezone-aware")
        if isinstance(limit, bool) or not 1 <= limit <= 100:
            raise ValueError("limit must be between 1 and 100")

        known_prompts = {
            self._normalize(prompt) for prompt in existing_prompts if prompt.strip()
        }
        proposals: dict[str, ResearchQuestion] = {}

        for item in observations:
            status = item.verification_status.strip().lower()
            category = item.category.strip().lower()
            candidates: list[tuple[str, str, float]] = []

            if status in {"unverified", "needs_review", "proposed"}:
                candidates.append((
                    f"What evidence can independently verify this claim: {item.content}",
                    "The knowledge record is marked for verification.",
                    0.92,
                ))

            if item.confidence < self._low_confidence_threshold:
                gap = 1.0 - item.confidence
                candidates.append((
                    f"What evidence would raise or lower confidence in this claim: {item.content}",
                    "The stored confidence is below the configured threshold.",
                    min(0.90, 0.55 + gap * 0.35),
                ))

            if category == "limitation":
                candidates.append((
                    f"What is required to resolve or reduce this known limitation: {item.content}",
                    "A recorded system limitation identifies an open research direction.",
                    0.78,
                ))
            elif category == "objective":
                candidates.append((
                    f"What measurable steps and evidence would demonstrate completion of this objective: {item.content}",
                    "An objective is recorded, but its completion criteria need investigation.",
                    0.72,
                ))

            for prompt, rationale, priority in candidates:
                normalized = self._normalize(prompt)
                if normalized in known_prompts:
                    continue
                digest_input = "|".join((prompt, item.observation_id))
                question_id = "q_" + sha256(digest_input.encode("utf-8")).hexdigest()[:24]
                question = ResearchQuestion(
                    question_id=question_id,
                    prompt=prompt,
                    rationale=rationale,
                    priority=priority,
                    status=ResearchQuestionStatus.PROPOSED,
                    created_at=generated_at,
                    context_refs=(item.observation_id,),
                )
                previous = proposals.get(normalized)
                if previous is None or question.priority > previous.priority:
                    proposals[normalized] = question

        ordered = sorted(
            proposals.values(),
            key=lambda question: (-question.priority, question.question_id),
        )
        return tuple(ordered[:limit])

    @staticmethod
    def _normalize(value: str) -> str:
        return re.sub(r"\s+", " ", value).strip().casefold()
