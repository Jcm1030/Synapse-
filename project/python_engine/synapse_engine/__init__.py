"""Portable core contracts for the SYNAPSE research engine."""

from .question_generator import (
    AutonomousQuestionGenerator,
    KnowledgeObservation,
)
from .hypothesis_generator import HypothesisGenerator
from .experiment_designer import ExperimentDesign, ExperimentDesigner
from .evidence_evaluator import EvidenceAssessment, EvidenceEvaluator
from .research_cycle import (
    ResearchCycleController,
    ResearchCycleReport,
    ResearchCycleStatus,
)
from .research_checkpoint import (
    ResearchCheckpointPhase,
    ResearchCycleCheckpoint,
)
from .research_session import (
    ResearchCycleSession,
    ResearchSessionPhase,
    ResearchSessionSnapshot,
    ResearchSessionStatus,
)
from .runtime_adapter import ResearchSessionRuntimeAdapter
from .evaluation import EvaluationCaseResult, EvaluationReport, run_default_evaluation
from .contracts import (
    Evidence,
    EvidenceRelation,
    EvidenceSourceKind,
    Hypothesis,
    HypothesisStatus,
    ResearchQuestion,
    ResearchQuestionStatus,
    ResearchRequest,
    ResearchResult,
)

__all__ = [
    "EvidenceAssessment",
    "EvidenceEvaluator",
    "ResearchCycleController",
    "ResearchCycleReport",
    "ResearchCycleStatus",
    "ResearchCheckpointPhase",
    "ResearchCycleCheckpoint",
    "ResearchCycleSession",
    "ResearchSessionPhase",
    "ResearchSessionSnapshot",
    "ResearchSessionStatus",
    "ResearchSessionRuntimeAdapter",
    "EvaluationCaseResult",
    "EvaluationReport",
    "run_default_evaluation",
    "ExperimentDesign",
    "ExperimentDesigner",
    "HypothesisGenerator",
    "AutonomousQuestionGenerator",
    "KnowledgeObservation",
    "Evidence",
    "EvidenceRelation",
    "EvidenceSourceKind",
    "Hypothesis",
    "HypothesisStatus",
    "ResearchQuestion",
    "ResearchQuestionStatus",
    "ResearchRequest",
    "ResearchResult",
]
