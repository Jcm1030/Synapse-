"""Version-1 JSON runtime adapter for incremental research sessions.

This adapter is transport-neutral. It performs no network, filesystem, or
SQLite I/O; the host remains responsible for persistence and scheduling.
"""
from __future__ import annotations

from datetime import datetime, timezone
import json
from typing import Callable, Mapping, Any

from .contracts import (
    Evidence, EvidenceRelation, EvidenceSourceKind, ResearchRequest,
)
from .evaluation import run_default_evaluation
from .question_generator import KnowledgeObservation
from .research_checkpoint import ResearchCycleCheckpoint
from .research_session import ResearchCycleSession


PROTOCOL_VERSION = 1
MAX_MESSAGE_BYTES = 2_097_152
MAX_SESSION_ID_LENGTH = 256

SUPPORTED_OPERATIONS = frozenset({
    "research.session.start",
    "research.session.advance",
    "research.session.pause",
    "research.session.resume",
    "research.session.cancel",
    "research.session.restore",
    "evaluation.run",
})


class ResearchSessionRuntimeAdapter:
    """Handle one protocol request at a time against in-memory sessions."""

    MAX_SESSIONS = 32

    def __init__(
        self,
        *,
        clock: Callable[[], datetime] | None = None,
    ) -> None:
        self._clock = clock or (lambda: datetime.now(timezone.utc))
        self._sessions: dict[str, ResearchCycleSession] = {}
        self._checkpoint_ids: dict[str, str] = {}

    @property
    def active_session_ids(self) -> tuple[str, ...]:
        return tuple(sorted(self._sessions))

    def handle_json(self, serialized: str) -> str:
        """Decode a bounded request and return a protocol response JSON string."""
        try:
            if not isinstance(serialized, str):
                raise ValueError("request must be a JSON string")
            if len(serialized.encode("utf-8")) > MAX_MESSAGE_BYTES:
                raise ValueError("request exceeds the 2 MiB message limit")
            request = json.loads(
                serialized,
                object_pairs_hook=self._reject_duplicate_keys,
                parse_constant=self._reject_non_finite_constant,
            )
            response = self.handle(request)
        except (UnicodeError, json.JSONDecodeError, TypeError, ValueError) as error:
            response = self._error(
                "invalid_request",
                "INVALID_REQUEST",
                str(error)[:2_000],
                retryable=False,
            )

        serialized_response = json.dumps(
            response, ensure_ascii=False, separators=(",", ":"), allow_nan=False
        )
        if len(serialized_response.encode("utf-8")) > MAX_MESSAGE_BYTES:
            serialized_response = json.dumps(
                self._error(
                    response.get("request_id", "response_limit"),
                    "RESPONSE_TOO_LARGE",
                    "Runtime response exceeds the 2 MiB message limit.",
                    retryable=False,
                ),
                ensure_ascii=False,
                separators=(",", ":"),
                allow_nan=False,
            )
        return serialized_response

    @staticmethod
    def _reject_duplicate_keys(pairs: list[tuple[str, Any]]) -> dict[str, Any]:
        result: dict[str, Any] = {}
        for key, value in pairs:
            if key in result:
                raise ValueError(f"duplicate JSON object key: {key}")
            result[key] = value
        return result

    @staticmethod
    def _reject_non_finite_constant(value: str) -> None:
        raise ValueError(f"non-finite JSON number is not allowed: {value}")

    def handle(self, request: Mapping[str, Any]) -> dict[str, Any]:
        """Dispatch one versioned request mapping and return a response mapping."""
        request_id = ""
        try:
            if not isinstance(request, Mapping):
                raise ValueError("request must be an object")
            if set(request) != {"protocol_version", "request_id", "operation", "payload"}:
                raise ValueError("request has missing or unknown fields")
            version = request["protocol_version"]
            request_id = self._required_text(request["request_id"], "request_id", 256)
            operation = self._required_text(request["operation"], "operation", 128)
            payload = request["payload"]
            if isinstance(version, bool) or version != PROTOCOL_VERSION:
                return self._error(request_id, "UNSUPPORTED_PROTOCOL", "Unsupported protocol version.")
            if not isinstance(payload, dict):
                raise ValueError("payload must be an object")
            if len(json.dumps(payload, ensure_ascii=False, allow_nan=False).encode("utf-8")) > MAX_MESSAGE_BYTES:
                raise ValueError("payload exceeds the 2 MiB message limit")
            if operation not in SUPPORTED_OPERATIONS:
                return self._error(request_id, "UNKNOWN_OPERATION", f"Unsupported operation: {operation}")

            result = self._dispatch(operation, payload, request_id)
            return {
                "protocol_version": PROTOCOL_VERSION,
                "request_id": request_id,
                "success": True,
                "result": result,
                "error": None,
            }
        except (KeyError, TypeError, ValueError, OverflowError) as error:
            return self._error(request_id or "invalid_request", "INVALID_ARGUMENT", str(error))
        except Exception as error:  # Defensive protocol boundary; details remain local.
            return self._error(
                request_id or "runtime_error",
                "SESSION_OPERATION_FAILED",
                f"{type(error).__name__}: {error}",
                retryable=True,
            )

    def _dispatch(
        self, operation: str, payload: dict[str, Any], transport_request_id: str
    ) -> dict[str, Any]:
        if operation == "evaluation.run":
            if set(payload) - {"include_adversarial"}:
                raise ValueError("evaluation.run accepts only include_adversarial")
            include_adversarial = payload.get("include_adversarial", True)
            if not isinstance(include_adversarial, bool):
                raise ValueError("include_adversarial must be a boolean")
            report = run_default_evaluation(include_adversarial=include_adversarial)
            return {"report": report.to_dict()}

        if operation == "research.session.start":
            return self._start(payload, transport_request_id)

        if operation != "research.session.restore" and set(payload) != {"session_id"}:
            raise ValueError(f"{operation} payload must contain only session_id")
        session_id = self._required_text(
            payload.get("session_id"), "session_id", MAX_SESSION_ID_LENGTH
        )
        if operation == "research.session.restore":
            return self._restore(payload, session_id)

        session = self._sessions.get(session_id)
        if session is None:
            raise ValueError(f"research session is not loaded: {session_id}")

        if operation == "research.session.advance":
            session.advance()
        elif operation == "research.session.pause":
            session.pause()
        elif operation == "research.session.resume":
            session.resume()
        elif operation == "research.session.cancel":
            session.cancel()

        return self._checkpoint_result(session_id, session)

    def _start(
        self, payload: dict[str, Any], transport_request_id: str
    ) -> dict[str, Any]:
        required = {"session_id", "request", "observations", "evidence"}
        if set(payload) != required:
            raise ValueError("start payload must contain session_id, request, observations, and evidence")
        session_id = self._required_text(
            payload["session_id"], "session_id", MAX_SESSION_ID_LENGTH
        )
        prefix, separator, sequence = transport_request_id.rpartition(":runtime:")
        if not separator or not sequence.isdigit() or prefix != session_id:
            raise ValueError("start session_id must match the transport request's session prefix")
        if session_id in self._sessions:
            raise ValueError(f"research session already exists: {session_id}")
        if len(self._sessions) >= self.MAX_SESSIONS:
            terminal_id = next((
                key for key, value in self._sessions.items()
                if value.snapshot.status.value in {
                    "completed", "cancelled", "insufficient_budget"
                }
            ), None)
            if terminal_id is None:
                raise ValueError("in-memory session limit reached; all retained sessions are active")
            self._sessions.pop(terminal_id, None)
            self._checkpoint_ids.pop(terminal_id, None)

        request_data = payload["request"]
        if not isinstance(request_data, dict):
            raise ValueError("request must be an object")
        allowed_request_fields = {
            "objective", "created_at", "max_steps", "budget_seconds",
            "research_plan", "project_context",
        }
        if set(request_data) - allowed_request_fields:
            raise ValueError("request contains unknown fields")
        research_plan = request_data.get("research_plan")
        plan_observations = self._plan_observations(research_plan)
        objective = request_data.get("objective")
        if objective is None and isinstance(research_plan, dict):
            objective = research_plan.get("research_question")
        created_at = self._parse_datetime(
            request_data.get("created_at", self._clock().isoformat()), "request.created_at"
        )
        request = ResearchRequest(
            request_id=session_id,
            objective=self._required_text(objective, "request.objective", 16_000),
            created_at=created_at,
            max_steps=request_data.get("max_steps", 20),
            budget_seconds=request_data.get("budget_seconds", 300),
        )
        observations_data = payload["observations"]
        evidence_data = payload["evidence"]
        if not isinstance(observations_data, list) or not isinstance(evidence_data, list):
            raise ValueError("observations and evidence must be arrays")
        observations = tuple(
            self._observation(item)
            for item in observations_data
        ) + plan_observations
        project_context = request_data.get("project_context")
        if project_context is not None:
            observations += (self._project_observation(project_context),)
        evidence = tuple(self._evidence(item) for item in evidence_data)
        session = ResearchCycleSession(
            request,
            observations,
            evidence=evidence,
            generated_at=self._clock(),
        )
        self._sessions[session_id] = session
        return self._checkpoint_result(session_id, session)

    def _restore(self, payload: dict[str, Any], session_id: str) -> dict[str, Any]:
        required = {"session_id", "expected_request_id", "checkpoint_json"}
        if set(payload) != required:
            raise ValueError("restore payload must contain session_id, expected_request_id, and checkpoint_json")
        expected = self._required_text(
            payload["expected_request_id"], "expected_request_id", MAX_SESSION_ID_LENGTH
        )
        if expected != session_id:
            raise ValueError("expected_request_id does not match session_id")
        serialized = payload["checkpoint_json"]
        if not isinstance(serialized, str):
            raise ValueError("checkpoint_json must be a string")
        checkpoint = ResearchCycleCheckpoint.from_json(serialized)
        session = ResearchCycleSession.from_checkpoint(
            checkpoint, expected_request_id=expected
        )
        self._sessions[session_id] = session
        self._checkpoint_ids[session_id] = checkpoint.checkpoint_id
        return self._checkpoint_result(session_id, session)

    def _checkpoint_result(
        self, session_id: str, session: ResearchCycleSession
    ) -> dict[str, Any]:
        now = self._clock()
        checkpoint = session.to_checkpoint(
            updated_at=now,
            checkpoint_id=self._checkpoint_ids.get(session_id),
        )
        self._checkpoint_ids[session_id] = checkpoint.checkpoint_id
        result: dict[str, Any] = {
            "session_id": session_id,
            "checkpoint_json": checkpoint.to_json(),
            "snapshot": self._snapshot_data(session.snapshot),
        }
        report = session.report
        if report is not None:
            result["research_synthesis"] = self._synthesis_data(report)
            result["report"] = {
                "request_id": report.request_id,
                "status": report.status.value,
                "steps_used": report.steps_used,
                "questions": [self._question_data(item) for item in report.questions],
                "hypotheses": [
                    {
                        "hypothesis_id": item.hypothesis_id,
                        "question_id": item.question_id,
                        "statement": item.statement,
                        "rationale": item.rationale,
                        "status": item.status.value,
                        "confidence": item.confidence,
                        "testable_prediction": item.testable_prediction,
                        "discriminating_test": item.discriminating_test,
                        "created_at": item.created_at.isoformat(),
                    }
                    for item in report.hypotheses
                ],
                "assessments": [
                    {
                        "hypothesis_id": item.hypothesis_id,
                        "recommended_status": item.recommended_status.value,
                        "evidence_balance": item.evidence_balance,
                        "weighted_support": item.weighted_support,
                        "weighted_refutation": item.weighted_refutation,
                        "independent_source_count": item.independent_source_count,
                        "supporting_evidence_ids": list(item.supporting_evidence_ids),
                        "refuting_evidence_ids": list(item.refuting_evidence_ids),
                        "neutral_evidence_ids": list(item.neutral_evidence_ids),
                        "limitations": list(item.limitations),
                    }
                    for item in report.assessments
                ],
                "limitations": list(report.limitations),
            }
        return result

    def _synthesis_data(self, report) -> dict[str, Any]:
        assessments = {
            item.hypothesis_id: item for item in report.assessments
        }
        conclusions = []
        for hypothesis in report.hypotheses[:32]:
            assessment = assessments[hypothesis.hypothesis_id]
            all_evidence_ids = sorted(set(
                assessment.supporting_evidence_ids
                + assessment.refuting_evidence_ids
                + assessment.neutral_evidence_ids
            ))
            evidence_ids = all_evidence_ids[:128]
            recommended = assessment.recommended_status.value
            disposition = {
                "supported": "supported",
                "contradicted": "refuted",
                "inconclusive": "mixed",
                "under_test": "unresolved",
            }.get(recommended, "unresolved")
            if not evidence_ids:
                disposition = "unresolved"
            rationale = (
                f"Python engine recommendation: {recommended}. "
                f"Evidence balance: {assessment.evidence_balance:.3f}; "
                f"independent source count: {assessment.independent_source_count}. "
                + " ".join(assessment.limitations)
            )
            conclusions.append({
                "id": hypothesis.hypothesis_id,
                "statement": hypothesis.statement[:4_000],
                "disposition": disposition,
                "rationale": rationale[:4_000],
                "evidence_ids": evidence_ids,
                "confidence": min(1.0, abs(float(assessment.evidence_balance))),
                "hypothesis_id": None,
                "limitations": list(assessment.limitations[:24]),
            })

        if report.status.value == "completed" and conclusions:
            synthesis_status = "completed"
        elif conclusions:
            synthesis_status = "partial"
        else:
            synthesis_status = "inconclusive"
        summary = (
            f"Research cycle {report.status.value}; "
            f"{len(report.questions)} question(s), "
            f"{len(report.hypotheses)} hypothesis candidate(s), "
            f"{len(report.assessments)} evidence assessment(s)."
        )
        methodology = list(report.limitations)
        if len(report.hypotheses) > 32:
            methodology.append(
                "Only the first 32 conclusions are included in the bounded synthesis."
            )
        if any(
            len(assessment.supporting_evidence_ids)
            + len(assessment.refuting_evidence_ids)
            + len(assessment.neutral_evidence_ids) > 128
            for assessment in report.assessments
        ):
            methodology.append(
                "Evidence references per conclusion are capped at 128 entries."
            )
        return {
            "schema_version": 1,
            "status": synthesis_status,
            "executive_summary": summary,
            "conclusions": conclusions,
            "generated_at": self._clock().isoformat(),
            "unresolved_questions": [
                item.prompt[:2_000] for item in report.questions[:48]
            ],
            "methodology_notes": methodology[:32],
        }

    @staticmethod
    def _snapshot_data(snapshot) -> dict[str, Any]:
        return {
            "request_id": snapshot.request_id,
            "status": snapshot.status.value,
            "phase": snapshot.phase.value,
            "steps_used": snapshot.steps_used,
            "question_count": snapshot.question_count,
            "hypothesis_count": snapshot.hypothesis_count,
            "assessment_count": snapshot.assessment_count,
            "next_question_index": snapshot.next_question_index,
            "next_hypothesis_index": snapshot.next_hypothesis_index,
        }

    @staticmethod
    def _question_data(item) -> dict[str, Any]:
        return {
            "question_id": item.question_id,
            "prompt": item.prompt,
            "rationale": item.rationale,
            "priority": item.priority,
            "status": item.status.value,
            "created_at": item.created_at.isoformat(),
            "context_refs": list(item.context_refs),
        }

    @staticmethod
    def _plan_observations(plan: Any) -> tuple[KnowledgeObservation, ...]:
        if plan is None:
            return ()
        required = {
            "schema_version", "research_question", "objective", "hypotheses",
            "evidence_requirements", "steps", "constraints",
        }
        if not isinstance(plan, dict) or set(plan) != required or plan.get("schema_version") != 1:
            raise ValueError("research_plan does not match schema version 1")
        hypotheses = plan.get("hypotheses")
        if not isinstance(hypotheses, list) or len(hypotheses) > 12:
            raise ValueError("research_plan hypotheses must be a bounded array")
        observations = []
        for item in hypotheses:
            if not isinstance(item, dict) or set(item) != {"id", "statement", "rationale"}:
                raise ValueError("each planned hypothesis must contain id, statement, and rationale")
            hypothesis_id = ResearchSessionRuntimeAdapter._required_text(
                item["id"], "research_plan.hypothesis.id", 128
            )
            statement = ResearchSessionRuntimeAdapter._required_text(
                item["statement"], "research_plan.hypothesis.statement", 4_000
            )
            rationale = item.get("rationale", "")
            if not isinstance(rationale, str) or len(rationale) > 2_000:
                raise ValueError("research_plan hypothesis rationale is invalid")
            content = statement if not rationale.strip() else f"{statement} Rationale: {rationale.strip()}"
            observations.append(KnowledgeObservation(
                observation_id=f"plan_{hypothesis_id}",
                category="planned_hypothesis",
                content=content,
                confidence=0.5,
                verification_status="proposed",
            ))
        return tuple(observations)

    @staticmethod
    def _project_observation(data: Any) -> KnowledgeObservation:
        if not isinstance(data, dict) or data.get("kind") != "python_static_analysis":
            raise ValueError("project_context must be a Python static-analysis summary")
        if data.get("source_contents_included") is not False:
            raise ValueError("project_context must not include source contents")
        analysis = data.get("analysis")
        if not isinstance(analysis, dict):
            raise ValueError("project_context.analysis must be an object")
        serialized = json.dumps(
            analysis, ensure_ascii=False, sort_keys=True, separators=(",", ":"), allow_nan=False
        )
        if len(serialized.encode("utf-8")) > 256 * 1024:
            raise ValueError("project analysis summary exceeds 256 KiB")
        return KnowledgeObservation(
            observation_id="project_static_analysis",
            category="project_analysis",
            content=serialized,
            confidence=0.5,
            verification_status="unverified",
        )

    @staticmethod
    def _observation(data: Any) -> KnowledgeObservation:
        required = {"observation_id", "category", "content", "confidence", "verification_status"}
        if isinstance(data, dict) and set(data) == required:
            return KnowledgeObservation(**data)
        if not isinstance(data, dict):
            raise ValueError("each observation must be an object")

        record_type = data.get("record_type")
        if record_type == "research_observation":
            required_fields = {
                "record_type", "id", "content", "observed_at", "observation_type",
                "source", "related_step_ids", "related_evidence_ids", "limitations",
            }
            if set(data) != required_fields:
                raise ValueError("research observation has missing or unknown fields")
            content = ResearchSessionRuntimeAdapter._required_text(
                data["content"], "observation.content", 4_000
            )
            context = {
                "observed_at": data["observed_at"],
                "source": data["source"],
                "related_step_ids": data["related_step_ids"],
                "related_evidence_ids": data["related_evidence_ids"],
                "limitations": data["limitations"],
            }
            return KnowledgeObservation(
                observation_id=ResearchSessionRuntimeAdapter._required_text(data["id"], "observation.id", 128),
                category=ResearchSessionRuntimeAdapter._required_text(data["observation_type"], "observation.observation_type", 64),
                content=content + " Context: " + json.dumps(context, ensure_ascii=False, separators=(",", ":")),
                confidence=0.5,
                verification_status="unverified",
            )

        if record_type == "research_evidence":
            required_fields = {
                "record_type", "id", "title", "summary", "source", "source_type",
                "author", "published_at", "retrieved_at", "assessment",
            }
            if set(data) != required_fields:
                raise ValueError("research evidence has missing or unknown fields")
            assessment = data["assessment"]
            if assessment is not None and not isinstance(assessment, dict):
                raise ValueError("research evidence assessment must be an object")
            details = {
                "source": data["source"],
                "source_type": data["source_type"],
                "author": data["author"],
                "published_at": data["published_at"],
                "retrieved_at": data["retrieved_at"],
                "assessment": assessment,
            }
            if not isinstance(data["source"], str) or not data["source"].strip() or len(data["source"]) > 2_048:
                raise ValueError("research evidence source is invalid")
            if not isinstance(data["source_type"], str) or not data["source_type"].strip() or len(data["source_type"]) > 64:
                raise ValueError("research evidence source_type is invalid")
            for date_field in ("retrieved_at", "published_at"):
                date_value = data[date_field]
                if date_value is not None:
                    ResearchSessionRuntimeAdapter._parse_datetime(
                        date_value, f"evidence.{date_field}"
                    )
            confidence = 0.5
            verification_status = "unverified"
            if assessment is not None:
                disposition = assessment.get("disposition")
                if disposition not in {"supports", "refutes", "neutral", "insufficient"}:
                    raise ValueError("research evidence assessment disposition is invalid")
                for score_name in ("reliability", "relevance"):
                    score = assessment.get(score_name)
                    if isinstance(score, bool) or not isinstance(score, (int, float)) or not 0 <= score <= 1:
                        raise ValueError(f"research evidence assessment {score_name} is invalid")
                verification_status = "needs_review"
            return KnowledgeObservation(
                observation_id=ResearchSessionRuntimeAdapter._required_text(data["id"], "evidence.id", 128),
                category="research_evidence",
                content=(
                    ResearchSessionRuntimeAdapter._required_text(data["title"], "evidence.title", 4_000)
                    + ": "
                    + ResearchSessionRuntimeAdapter._required_text(data["summary"], "evidence.summary", 4_000)
                    + " Provenance: "
                    + json.dumps(details, ensure_ascii=False, separators=(",", ":"))
                ),
                confidence=confidence,
                verification_status=verification_status,
            )

        if record_type == "hypothesis_evaluation":
            required_fields = {
                "record_type", "hypothesis_id", "status", "confidence", "rationale",
                "assessed_at", "supporting_evidence_ids", "refuting_evidence_ids",
                "unresolved_questions",
            }
            if set(data) != required_fields:
                raise ValueError("hypothesis evaluation has missing or unknown fields")
            confidence = data["confidence"]
            if isinstance(confidence, bool) or not isinstance(confidence, (int, float)) or not 0 <= confidence <= 1:
                raise ValueError("hypothesis evaluation confidence must be between 0 and 1")
            if data["status"] not in {"untested", "supported", "refuted", "inconclusive"}:
                raise ValueError("hypothesis evaluation status is invalid")
            if not isinstance(data["rationale"], str) or not data["rationale"].strip() or len(data["rationale"]) > 4_000:
                raise ValueError("hypothesis evaluation rationale is invalid")
            if not isinstance(data["supporting_evidence_ids"], list) or not isinstance(data["refuting_evidence_ids"], list):
                raise ValueError("hypothesis evaluation evidence references must be arrays")
            if not isinstance(data["unresolved_questions"], list):
                raise ValueError("hypothesis evaluation unresolved questions must be an array")
            content = {
                "hypothesis_id": data["hypothesis_id"],
                "status": data["status"],
                "confidence": confidence,
                "rationale": data["rationale"],
                "assessed_at": data["assessed_at"],
                "supporting_evidence_ids": data["supporting_evidence_ids"],
                "refuting_evidence_ids": data["refuting_evidence_ids"],
                "unresolved_questions": data["unresolved_questions"],
            }
            return KnowledgeObservation(
                observation_id="evaluation_" + ResearchSessionRuntimeAdapter._required_text(
                    data["hypothesis_id"], "evaluation.hypothesis_id", 128
                ),
                category="hypothesis_evaluation",
                content=json.dumps(content, ensure_ascii=False, separators=(",", ":")),
                confidence=float(confidence),
                verification_status="needs_review",
            )

        raise ValueError("observation does not match a supported SYNAPSE observation contract")

    @staticmethod
    def _evidence(data: Any) -> Evidence:
        required = {
            "evidence_id", "hypothesis_id", "source_kind", "source_reference",
            "title", "excerpt", "relation", "reliability", "collected_at",
            "methodology_notes",
        }
        if not isinstance(data, dict) or set(data) != required:
            raise ValueError("each evidence item must contain exactly the evidence contract fields")
        values = dict(data)
        values["source_kind"] = EvidenceSourceKind(values["source_kind"])
        values["relation"] = EvidenceRelation(values["relation"])
        values["collected_at"] = ResearchSessionRuntimeAdapter._parse_datetime(
            values["collected_at"], "evidence.collected_at"
        )
        return Evidence(**values)

    @staticmethod
    def _parse_datetime(value: Any, name: str) -> datetime:
        if not isinstance(value, str):
            raise ValueError(f"{name} must be an ISO-8601 string")
        parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
        if parsed.tzinfo is None or parsed.utcoffset() is None:
            raise ValueError(f"{name} must include a timezone")
        return parsed

    @staticmethod
    def _required_text(value: Any, name: str, maximum: int) -> str:
        if not isinstance(value, str) or not value.strip() or len(value) > maximum:
            raise ValueError(f"{name} must be a non-empty string of at most {maximum} characters")
        return value

    @staticmethod
    def _error(
        request_id: str,
        code: str,
        message: str,
        *,
        retryable: bool = False,
    ) -> dict[str, Any]:
        return {
            "protocol_version": PROTOCOL_VERSION,
            "request_id": request_id,
            "success": False,
            "result": {},
            "error": {
                "code": code,
                "message": message,
                "retryable": retryable,
                "details": {},
            },
        }
