"""Validated, immutable data contracts for bounded research workflows.

These models contain data only. They do not fetch sources, run experiments,
persist records, or make claims about the truth of a hypothesis.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime
from enum import Enum


def _require_text(name: str, value: str, *, maximum: int = 16_000) -> None:
    if not isinstance(value, str) or not value.strip():
        raise ValueError(f"{name} must be a non-empty string")
    if len(value) > maximum:
        raise ValueError(f"{name} exceeds {maximum} characters")


def _require_unit_interval(name: str, value: float) -> None:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        raise ValueError(f"{name} must be a number between 0 and 1")
    if not 0.0 <= float(value) <= 1.0:
        raise ValueError(f"{name} must be between 0 and 1")


def _require_aware_datetime(name: str, value: datetime) -> None:
    if not isinstance(value, datetime) or value.tzinfo is None:
        raise ValueError(f"{name} must be a timezone-aware datetime")
    if value.utcoffset() is None:
        raise ValueError(f"{name} must have a valid UTC offset")


class ResearchQuestionStatus(str, Enum):
    PROPOSED = "proposed"
    QUEUED = "queued"
    INVESTIGATING = "investigating"
    ANSWERED = "answered"
    DEFERRED = "deferred"


class HypothesisStatus(str, Enum):
    PROPOSED = "proposed"
    UNDER_TEST = "under_test"
    SUPPORTED = "supported"
    CONTRADICTED = "contradicted"
    INCONCLUSIVE = "inconclusive"
    RETIRED = "retired"


class EvidenceRelation(str, Enum):
    SUPPORTS = "supports"
    REFUTES = "refutes"
    NEUTRAL = "neutral"


class EvidenceSourceKind(str, Enum):
    PAPER = "paper"
    DATASET = "dataset"
    DOCUMENTATION = "documentation"
    REPOSITORY = "repository"
    WEB_PAGE = "web_page"
    EXPERIMENT = "experiment"
    INTERNAL_ANALYSIS = "internal_analysis"
    OTHER = "other"


@dataclass(frozen=True, slots=True)
class ResearchRequest:
    """A bounded instruction from the host to investigate an objective."""

    request_id: str
    objective: str
    created_at: datetime
    max_steps: int = 20
    budget_seconds: int = 300

    def __post_init__(self) -> None:
        _require_text("request_id", self.request_id, maximum=256)
        _require_text("objective", self.objective)
        _require_aware_datetime("created_at", self.created_at)
        if isinstance(self.max_steps, bool) or not 1 <= self.max_steps <= 10_000:
            raise ValueError("max_steps must be between 1 and 10000")
        if isinstance(self.budget_seconds, bool) or not 1 <= self.budget_seconds <= 86_400:
            raise ValueError("budget_seconds must be between 1 and 86400")


@dataclass(frozen=True, slots=True)
class ResearchQuestion:
    question_id: str
    prompt: str
    rationale: str
    priority: float
    status: ResearchQuestionStatus
    created_at: datetime
    context_refs: tuple[str, ...] = ()

    def __post_init__(self) -> None:
        _require_text("question_id", self.question_id, maximum=256)
        _require_text("prompt", self.prompt)
        _require_text("rationale", self.rationale)
        _require_unit_interval("priority", self.priority)
        if not isinstance(self.status, ResearchQuestionStatus):
            raise ValueError("status must be a ResearchQuestionStatus")
        _require_aware_datetime("created_at", self.created_at)
        if not isinstance(self.context_refs, tuple):
            raise ValueError("context_refs must be a tuple")
        for reference in self.context_refs:
            _require_text("context_ref", reference, maximum=256)


@dataclass(frozen=True, slots=True)
class Hypothesis:
    hypothesis_id: str
    question_id: str
    statement: str
    rationale: str
    status: HypothesisStatus
    confidence: float
    created_at: datetime
    testable_prediction: str = ""
    discriminating_test: str = ""

    def __post_init__(self) -> None:
        _require_text("hypothesis_id", self.hypothesis_id, maximum=256)
        _require_text("question_id", self.question_id, maximum=256)
        _require_text("statement", self.statement)
        _require_text("rationale", self.rationale)
        if not isinstance(self.status, HypothesisStatus):
            raise ValueError("status must be a HypothesisStatus")
        _require_unit_interval("confidence", self.confidence)
        _require_aware_datetime("created_at", self.created_at)
        if not isinstance(self.testable_prediction, str):
            raise ValueError("testable_prediction must be a string")
        if not isinstance(self.discriminating_test, str):
            raise ValueError("discriminating_test must be a string")


@dataclass(frozen=True, slots=True)
class Evidence:
    evidence_id: str
    hypothesis_id: str
    source_kind: EvidenceSourceKind
    source_reference: str
    title: str
    excerpt: str
    relation: EvidenceRelation
    reliability: float
    collected_at: datetime
    methodology_notes: str = ""

    def __post_init__(self) -> None:
        _require_text("evidence_id", self.evidence_id, maximum=256)
        _require_text("hypothesis_id", self.hypothesis_id, maximum=256)
        if not isinstance(self.source_kind, EvidenceSourceKind):
            raise ValueError("source_kind must be an EvidenceSourceKind")
        _require_text("source_reference", self.source_reference, maximum=4_096)
        _require_text("title", self.title, maximum=2_000)
        _require_text("excerpt", self.excerpt, maximum=16_000)
        if not isinstance(self.relation, EvidenceRelation):
            raise ValueError("relation must be an EvidenceRelation")
        _require_unit_interval("reliability", self.reliability)
        _require_aware_datetime("collected_at", self.collected_at)
        if not isinstance(self.methodology_notes, str):
            raise ValueError("methodology_notes must be a string")


@dataclass(frozen=True, slots=True)
class ResearchResult:
    request_id: str
    summary: str
    conclusion: str
    limitations: tuple[str, ...]
    evidence_ids: tuple[str, ...]
    confidence: float
    completed_at: datetime

    def __post_init__(self) -> None:
        _require_text("request_id", self.request_id, maximum=256)
        _require_text("summary", self.summary)
        _require_text("conclusion", self.conclusion)
        if not isinstance(self.limitations, tuple):
            raise ValueError("limitations must be a tuple")
        if not isinstance(self.evidence_ids, tuple):
            raise ValueError("evidence_ids must be a tuple")
        for limitation in self.limitations:
            _require_text("limitation", limitation, maximum=4_000)
        for evidence_id in self.evidence_ids:
            _require_text("evidence_id", evidence_id, maximum=256)
        _require_unit_interval("confidence", self.confidence)
        _require_aware_datetime("completed_at", self.completed_at)
