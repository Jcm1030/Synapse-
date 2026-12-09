"""Offline benchmark and adversarial evaluation suite for SYNAPSE Python engine.

Measures structural correctness, duplicate-source resistance, contradiction
calibration, and checkpoint round-trip invariance using deterministic inputs.
"""
from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime, timezone
from typing import Any

from .contracts import (
    Evidence,
    EvidenceRelation,
    EvidenceSourceKind,
    Hypothesis,
    HypothesisStatus,
    ResearchRequest,
)
from .evidence_evaluator import EvidenceEvaluator
from .hypothesis_generator import HypothesisGenerator
from .question_generator import AutonomousQuestionGenerator, KnowledgeObservation
from .research_checkpoint import ResearchCycleCheckpoint
from .research_session import ResearchCycleSession, ResearchSessionStatus


@dataclass(frozen=True, slots=True)
class EvaluationCaseResult:
    case_id: str
    category: str
    passed: bool
    calibration_error: float
    detail: str


@dataclass(frozen=True, slots=True)
class EvaluationReport:
    suite_name: str
    total_cases: int
    passed_cases: int
    calibration_score: float
    cases: tuple[EvaluationCaseResult, ...]

    def to_dict(self) -> dict[str, Any]:
        return {
            "suite_name": self.suite_name,
            "total_cases": self.total_cases,
            "passed_cases": self.passed_cases,
            "calibration_score": self.calibration_score,
            "cases": [
                {
                    "case_id": case.case_id,
                    "category": case.category,
                    "passed": case.passed,
                    "calibration_error": case.calibration_error,
                    "detail": case.detail,
                }
                for case in self.cases
            ],
        }


def run_default_evaluation(*, include_adversarial: bool = True) -> EvaluationReport:
    """Run deterministic Stage 10 benchmark and adversarial verification cases."""
    now = datetime(2026, 12, 9, 0, 0, tzinfo=timezone.utc)
    cases: list[EvaluationCaseResult] = []

    # Case 1: Question generator prioritizes unverified/low-confidence claims and
    # ignores already-verified high-confidence observations.
    q_gen = AutonomousQuestionGenerator()
    questions = q_gen.generate(
        (
            KnowledgeObservation("obs_verified", "fact", "Water boils at 100C at 1 atm.", 0.99, "verified"),
            KnowledgeObservation("obs_gap", "claim", "Local caching reduces latency by 40%.", 0.40, "unverified"),
        ),
        generated_at=now,
        limit=5,
    )
    q_passed = len(questions) >= 1 and all("obs_gap" in q.context_refs for q in questions)
    cases.append(EvaluationCaseResult(
        case_id="qgen_gap_focus",
        category="question_generation",
        passed=q_passed,
        calibration_error=0.0 if q_passed else 1.0,
        detail=f"generated={len(questions)} gap-focused question(s)",
    ))

    # Case 2: Hypothesis generator produces distinct competing candidates with low prior confidence.
    h_gen = HypothesisGenerator()
    if questions:
        hyps = h_gen.generate(questions[0], generated_at=now, limit=3)
        h_passed = (
            len(hyps) >= 2
            and len({h.statement for h in hyps}) == len(hyps)
            and all(h.confidence <= 0.35 and h.status is HypothesisStatus.PROPOSED for h in hyps)
        )
    else:
        hyps = ()
        h_passed = False
    cases.append(EvaluationCaseResult(
        case_id="hgen_competing_priors",
        category="hypothesis_generation",
        passed=h_passed,
        calibration_error=0.0 if h_passed else 1.0,
        detail=f"candidates={len(hyps)}",
    ))

    # Case 3: Multi-source corroboration yields supported recommendation.
    evaluator = EvidenceEvaluator(minimum_independent_sources=2)
    target_hyp = Hypothesis(
        hypothesis_id="h_eval_target",
        question_id="q_eval",
        statement="Independent benchmarks improve reproducibility.",
        rationale="Baseline benchmark hypothesis.",
        status=HypothesisStatus.PROPOSED,
        confidence=0.25,
        created_at=now,
    )
    supported_assessment = evaluator.evaluate(
        target_hyp,
        (
            Evidence("e1", "h_eval_target", EvidenceSourceKind.PAPER, "https://example.org/a", "A", "Supports", EvidenceRelation.SUPPORTS, 0.9, now),
            Evidence("e2", "h_eval_target", EvidenceSourceKind.DATASET, "https://example.org/b", "B", "Supports", EvidenceRelation.SUPPORTS, 0.85, now),
        ),
    )
    multi_passed = (
        supported_assessment.recommended_status is HypothesisStatus.SUPPORTED
        and supported_assessment.independent_source_count == 2
        and supported_assessment.evidence_balance > 0.5
    )
    cases.append(EvaluationCaseResult(
        case_id="eval_multi_source_support",
        category="evidence_evaluation",
        passed=multi_passed,
        calibration_error=0.0 if multi_passed else 1.0,
        detail=f"status={supported_assessment.recommended_status.value}, balance={supported_assessment.evidence_balance:.2f}",
    ))

    if include_adversarial:
        # Adversarial 1: Duplicate source inflation must not promote to supported.
        dup_assessment = evaluator.evaluate(
            target_hyp,
            tuple(
                Evidence(
                    f"dup_{idx}",
                    "h_eval_target",
                    EvidenceSourceKind.PAPER,
                    "https://example.org/same/",
                    f"Copy {idx}",
                    "Same source repeated",
                    EvidenceRelation.SUPPORTS,
                    0.95,
                    now,
                )
                for idx in range(5)
            ),
        )
        dup_passed = (
            dup_assessment.independent_source_count == 1
            and dup_assessment.recommended_status is HypothesisStatus.UNDER_TEST
        )
        cases.append(EvaluationCaseResult(
            case_id="adv_duplicate_source_resistance",
            category="adversarial",
            passed=dup_passed,
            calibration_error=0.0 if dup_passed else 1.0,
            detail=f"sources={dup_assessment.independent_source_count}, status={dup_assessment.recommended_status.value}",
        ))

        # Adversarial 2: Conflicting equal-weight evidence must remain inconclusive.
        conflict_assessment = evaluator.evaluate(
            target_hyp,
            (
                Evidence("c1", "h_eval_target", EvidenceSourceKind.PAPER, "https://example.org/s1", "S1", "Pro", EvidenceRelation.SUPPORTS, 0.8, now),
                Evidence("c2", "h_eval_target", EvidenceSourceKind.PAPER, "https://example.org/s2", "S2", "Con", EvidenceRelation.REFUTES, 0.8, now),
            ),
        )
        conflict_passed = (
            conflict_assessment.recommended_status is HypothesisStatus.INCONCLUSIVE
            and abs(conflict_assessment.evidence_balance) < 1e-6
        )
        cases.append(EvaluationCaseResult(
            case_id="adv_balanced_contradiction",
            category="adversarial",
            passed=conflict_passed,
            calibration_error=abs(conflict_assessment.evidence_balance),
            detail=f"status={conflict_assessment.recommended_status.value}, balance={conflict_assessment.evidence_balance:.3f}",
        ))

        # Adversarial 3: Neutral-only evidence cannot recommend supported/contradicted.
        neutral_assessment = evaluator.evaluate(
            target_hyp,
            (
                Evidence("n1", "h_eval_target", EvidenceSourceKind.DOCUMENTATION, "https://example.org/n1", "N1", "Context", EvidenceRelation.NEUTRAL, 0.9, now),
                Evidence("n2", "h_eval_target", EvidenceSourceKind.DOCUMENTATION, "https://example.org/n2", "N2", "Context", EvidenceRelation.NEUTRAL, 0.9, now),
            ),
        )
        neutral_passed = neutral_assessment.recommended_status is HypothesisStatus.INCONCLUSIVE
        cases.append(EvaluationCaseResult(
            case_id="adv_neutral_non_promotion",
            category="adversarial",
            passed=neutral_passed,
            calibration_error=abs(neutral_assessment.evidence_balance),
            detail=f"status={neutral_assessment.recommended_status.value}",
        ))

        # Adversarial 4: Checkpoint round-trip restores active sessions paused and preserves progress.
        req = ResearchRequest(request_id="eval_cp", objective="Verify checkpoint recovery", created_at=now, max_steps=10)
        session = ResearchCycleSession(req, (), generated_at=now)
        session.advance()
        cp_json = session.to_checkpoint(updated_at=now).to_json()
        restored = ResearchCycleSession.from_checkpoint(ResearchCycleCheckpoint.from_json(cp_json))
        cp_passed = (
            restored.snapshot.status is ResearchSessionStatus.PAUSED
            and restored.snapshot.steps_used == 1
        )
        cases.append(EvaluationCaseResult(
            case_id="adv_checkpoint_paused_restore",
            category="adversarial",
            passed=cp_passed,
            calibration_error=0.0 if cp_passed else 1.0,
            detail=f"restored_status={restored.snapshot.status.value}, steps={restored.snapshot.steps_used}",
        ))

    total = len(cases)
    passed_count = sum(1 for item in cases if item.passed)
    avg_error = sum(item.calibration_error for item in cases) / total if total else 0.0
    calibration_score = max(0.0, min(1.0, 1.0 - avg_error))
    return EvaluationReport(
        suite_name="synapse_python_stage10_v1",
        total_cases=total,
        passed_cases=passed_count,
        calibration_score=calibration_score,
        cases=tuple(cases),
    )
