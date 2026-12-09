"""Reliability-weighted assessment of evidence for a single hypothesis.

Scores are transparent evidence-balance indicators, not probabilities of truth.
Evidence from the same source reference is not counted as independent support.
"""

from __future__ import annotations

from dataclasses import dataclass
from math import isfinite
from typing import Iterable
import re

from .contracts import (
    Evidence,
    EvidenceRelation,
    Hypothesis,
    HypothesisStatus,
)


@dataclass(frozen=True, slots=True)
class EvidenceAssessment:
    hypothesis_id: str
    recommended_status: HypothesisStatus
    evidence_balance: float
    weighted_support: float
    weighted_refutation: float
    independent_source_count: int
    supporting_evidence_ids: tuple[str, ...]
    refuting_evidence_ids: tuple[str, ...]
    neutral_evidence_ids: tuple[str, ...]
    limitations: tuple[str, ...]

    def __post_init__(self) -> None:
        if not self.hypothesis_id.strip():
            raise ValueError("hypothesis_id must not be empty")
        if not isinstance(self.recommended_status, HypothesisStatus):
            raise ValueError("recommended_status must be a HypothesisStatus")
        if not isfinite(self.evidence_balance) or not -1.0 <= self.evidence_balance <= 1.0:
            raise ValueError("evidence_balance must be finite and between -1 and 1")
        if (
            not isfinite(self.weighted_support)
            or not isfinite(self.weighted_refutation)
            or self.weighted_support < 0
            or self.weighted_refutation < 0
        ):
            raise ValueError("weighted evidence totals must be finite and non-negative")
        if (
            isinstance(self.independent_source_count, bool)
            or not isinstance(self.independent_source_count, int)
            or self.independent_source_count < 0
        ):
            raise ValueError("independent_source_count must be a non-negative integer")
        for collection in (
            self.supporting_evidence_ids,
            self.refuting_evidence_ids,
            self.neutral_evidence_ids,
            self.limitations,
        ):
            if not isinstance(collection, tuple):
                raise ValueError("assessment collections must be tuples")


class EvidenceEvaluator:
    """Evaluate evidence without mutating the supplied hypothesis or evidence."""

    def __init__(
        self,
        *,
        decision_threshold: float = 0.50,
        minimum_independent_sources: int = 2,
    ) -> None:
        if not isfinite(decision_threshold) or not 0.0 < decision_threshold <= 1.0:
            raise ValueError("decision_threshold must be finite and in (0, 1]")
        if (
            isinstance(minimum_independent_sources, bool)
            or not isinstance(minimum_independent_sources, int)
            or minimum_independent_sources < 1
        ):
            raise ValueError("minimum_independent_sources must be a positive integer")
        self._decision_threshold = decision_threshold
        self._minimum_independent_sources = minimum_independent_sources

    def evaluate(
        self,
        hypothesis: Hypothesis,
        evidence_items: Iterable[Evidence],
    ) -> EvidenceAssessment:
        relevant = [
            item for item in evidence_items
            if item.hypothesis_id == hypothesis.hypothesis_id
        ]

        # Keep the strongest entry per source and relation. Repeated citations
        # from one source therefore cannot inflate independent-source count.
        by_source: dict[str, dict[EvidenceRelation, Evidence]] = {}
        limitations: list[str] = []
        for item in relevant:
            source_key = self._normalize_source(item.source_reference)
            relations = by_source.setdefault(source_key, {})
            previous = relations.get(item.relation)
            if previous is None or item.reliability > previous.reliability:
                if previous is not None:
                    limitations.append(
                        f"Repeated {item.relation.value} evidence from one source "
                        f"was deduplicated: {item.source_reference}"
                    )
                relations[item.relation] = item
            else:
                limitations.append(
                    f"Repeated {item.relation.value} evidence from one source "
                    f"was deduplicated: {item.source_reference}"
                )

        support_ids: list[str] = []
        refute_ids: list[str] = []
        neutral_ids: list[str] = []
        weighted_support = 0.0
        weighted_refutation = 0.0
        independent_sources = 0

        for relations in by_source.values():
            support = relations.get(EvidenceRelation.SUPPORTS)
            refutation = relations.get(EvidenceRelation.REFUTES)
            neutral = relations.get(EvidenceRelation.NEUTRAL)

            if support is not None:
                support_ids.append(support.evidence_id)
                weighted_support += float(support.reliability)
            if refutation is not None:
                refute_ids.append(refutation.evidence_id)
                weighted_refutation += float(refutation.reliability)
            if neutral is not None:
                neutral_ids.append(neutral.evidence_id)
            if support is not None or refutation is not None:
                independent_sources += 1

        total = weighted_support + weighted_refutation
        balance = (
            (weighted_support - weighted_refutation) / total
            if total > 0
            else 0.0
        )

        if total == 0:
            recommendation = (
                HypothesisStatus.INCONCLUSIVE
                if neutral_ids
                else HypothesisStatus.UNDER_TEST
            )
            limitations.append("No non-neutral evidence is available.")
        elif independent_sources < self._minimum_independent_sources:
            recommendation = HypothesisStatus.UNDER_TEST
            limitations.append(
                "Insufficient independent sources for a supported/contradicted recommendation."
            )
        elif balance >= self._decision_threshold:
            recommendation = HypothesisStatus.SUPPORTED
        elif balance <= -self._decision_threshold:
            recommendation = HypothesisStatus.CONTRADICTED
        else:
            recommendation = HypothesisStatus.INCONCLUSIVE

        limitations.append(
            "Evidence balance is a heuristic comparison of recorded reliability "
            "weights, not a calibrated probability or proof of truth."
        )
        limitations.append(
            "Source independence is approximated by normalized source-reference "
            "strings; distinct references may still share authors, data, or methods."
        )

        return EvidenceAssessment(
            hypothesis_id=hypothesis.hypothesis_id,
            recommended_status=recommendation,
            evidence_balance=max(-1.0, min(1.0, balance)),
            weighted_support=weighted_support,
            weighted_refutation=weighted_refutation,
            independent_source_count=independent_sources,
            supporting_evidence_ids=tuple(sorted(support_ids)),
            refuting_evidence_ids=tuple(sorted(refute_ids)),
            neutral_evidence_ids=tuple(sorted(neutral_ids)),
            limitations=tuple(dict.fromkeys(limitations)),
        )

    @staticmethod
    def _normalize_source(reference: str) -> str:
        return re.sub(r"/+$", "", reference.strip()).casefold()
