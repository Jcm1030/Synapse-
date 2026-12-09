"""Conservative, reproducible experiment-plan generation.

Plans are proposals only. This module never executes experiments, accesses
external systems, or claims that a proposed design is scientifically valid.
"""

from __future__ import annotations

from dataclasses import dataclass
from hashlib import sha256

from .contracts import Hypothesis


def _require_text(name: str, value: str, *, maximum: int = 8_000) -> None:
    if not isinstance(value, str) or not value.strip():
        raise ValueError(f"{name} must be a non-empty string")
    if len(value) > maximum:
        raise ValueError(f"{name} exceeds {maximum} characters")


def _require_text_tuple(name: str, values: tuple[str, ...]) -> None:
    if not isinstance(values, tuple) or not values:
        raise ValueError(f"{name} must be a non-empty tuple")
    for value in values:
        _require_text(name, value)


@dataclass(frozen=True, slots=True)
class ExperimentDesign:
    """A reviewable proposal for testing one hypothesis."""

    design_id: str
    hypothesis_id: str
    hypothesis_statement: str
    prediction: str
    proposed_method: str
    independent_variable: str
    dependent_variable: str
    control_conditions: tuple[str, ...]
    procedure: tuple[str, ...]
    support_criteria: str
    refutation_criteria: str
    confounders: tuple[str, ...]
    safety_constraints: tuple[str, ...]
    reproducibility_requirements: tuple[str, ...]
    requires_human_approval: bool = True

    def __post_init__(self) -> None:
        _require_text("design_id", self.design_id, maximum=128)
        _require_text("hypothesis_id", self.hypothesis_id, maximum=256)
        _require_text("hypothesis_statement", self.hypothesis_statement)
        _require_text("prediction", self.prediction)
        _require_text("proposed_method", self.proposed_method)
        _require_text("independent_variable", self.independent_variable)
        _require_text("dependent_variable", self.dependent_variable)
        _require_text_tuple("control_conditions", self.control_conditions)
        _require_text_tuple("procedure", self.procedure)
        _require_text("support_criteria", self.support_criteria)
        _require_text("refutation_criteria", self.refutation_criteria)
        _require_text_tuple("confounders", self.confounders)
        _require_text_tuple("safety_constraints", self.safety_constraints)
        _require_text_tuple(
            "reproducibility_requirements", self.reproducibility_requirements
        )
        if not isinstance(self.requires_human_approval, bool):
            raise ValueError("requires_human_approval must be a bool")


class ExperimentDesigner:
    """Turn a hypothesis into a bounded plan skeleton using explicit heuristics."""

    def design(self, hypothesis: Hypothesis) -> ExperimentDesign:
        if not isinstance(hypothesis, Hypothesis):
            raise TypeError("hypothesis must be a Hypothesis")

        prediction = hypothesis.testable_prediction.strip()
        if not prediction:
            prediction = (
                "No measurable prediction was supplied; refine the hypothesis "
                "before treating this plan as testable."
            )

        discriminating_test = hypothesis.discriminating_test.strip()
        if not discriminating_test:
            discriminating_test = (
                "Specify an observation or intervention that would produce "
                "different predicted outcomes for competing hypotheses."
            )

        digest = sha256(
            (hypothesis.hypothesis_id + "|" + prediction + "|" + discriminating_test)
            .encode("utf-8")
        ).hexdigest()[:24]

        return ExperimentDesign(
            design_id="exp_" + digest,
            hypothesis_id=hypothesis.hypothesis_id,
            hypothesis_statement=hypothesis.statement,
            prediction=prediction,
            proposed_method=(
                "Begin with a desk-based, observational, or computational study. "
                "Choose a controlled intervention only after feasibility, ethics, "
                "and safety review."
            ),
            independent_variable=(
                "Candidate explanatory factor named by the hypothesis; identify "
                "and operationalize it before collecting data."
            ),
            dependent_variable=(
                "A measurable outcome directly tied to the prediction; define its "
                "unit, instrument, and measurement window before the study."
            ),
            control_conditions=(
                "Define a baseline or comparison condition.",
                "Keep relevant conditions consistent across comparisons.",
                "Record a no-intervention or null-model baseline where applicable.",
            ),
            procedure=(
                "1. Rewrite the hypothesis as a measurable, falsifiable statement.",
                "2. Define the population, system, scope, variables, and measurement units.",
                f"3. Translate the proposed discriminating test into a protocol: {discriminating_test}",
                "4. Record the protocol and analysis criteria before examining outcomes.",
                "5. Collect or simulate data only within the approved scope and preserve raw observations.",
                "6. Compare results with the predeclared support and refutation criteria.",
                "7. Report null, mixed, anomalous, and missing results; do not discard inconvenient data.",
                "8. Repeat or seek independent replication before making strong claims.",
            ),
            support_criteria=(
                "Results support the hypothesis only if the predeclared prediction "
                "is observed, measurement quality is adequate, and plausible "
                "alternative explanations are addressed."
            ),
            refutation_criteria=(
                "Results count against the hypothesis when adequately measured "
                "outcomes conflict with its prediction under the stated scope; "
                "a failed or underpowered study alone is not decisive refutation."
            ),
            confounders=(
                "Selection or sampling bias.",
                "Measurement error, instrument drift, or inconsistent definitions.",
                "Uncontrolled environmental or system changes.",
                "Small samples, missing data, or non-independent observations.",
                "Researcher degrees of freedom and post-hoc changes to criteria.",
            ),
            safety_constraints=(
                "This plan is not authorization to run an experiment.",
                "Do not involve people, animals, hazardous materials, financial "
                "transactions, external accounts, or production systems without "
                "appropriate review and explicit human authorization.",
                "Prefer offline simulations or passive analysis when they can "
                "answer the question.",
                "Stop if the protocol exceeds approved permissions or introduces "
                "unexpected risk.",
            ),
            reproducibility_requirements=(
                "Preserve the exact protocol, software/version, parameters, and timestamps.",
                "Record data provenance, exclusions, transformations, and analysis steps.",
                "Separate raw observations from interpretations.",
                "Report uncertainty, limitations, and deviations from the protocol.",
            ),
            requires_human_approval=True,
        )
