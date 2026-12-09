"""Versioned, bounded checkpoint envelope for resumable research cycles.

The envelope is persistence-neutral: callers store the JSON string and pass it
back to the engine. It performs no file, database, or network I/O.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime
from enum import Enum
import json
from typing import Any
from uuid import uuid4


CHECKPOINT_SCHEMA_VERSION = 1
MAX_CHECKPOINT_BYTES = 1_048_576


class ResearchCheckpointPhase(str, Enum):
    QUESTION_GENERATION = "question_generation"
    HYPOTHESIS_GENERATION = "hypothesis_generation"
    EVIDENCE_ASSESSMENT = "evidence_assessment"
    COMPLETED = "completed"


@dataclass(frozen=True, slots=True)
class ResearchCycleCheckpoint:
    """Immutable JSON checkpoint envelope; state_json contains engine state."""

    checkpoint_id: str
    request_id: str
    phase: ResearchCheckpointPhase
    next_question_index: int
    steps_used: int
    created_at: datetime
    updated_at: datetime
    state_json: str
    schema_version: int = CHECKPOINT_SCHEMA_VERSION

    def __post_init__(self) -> None:
        if not isinstance(self.checkpoint_id, str) or not self.checkpoint_id.strip():
            raise ValueError("checkpoint_id must be a non-empty string")
        if len(self.checkpoint_id) > 256:
            raise ValueError("checkpoint_id exceeds 256 characters")
        if not isinstance(self.request_id, str) or not self.request_id.strip():
            raise ValueError("request_id must be a non-empty string")
        if len(self.request_id) > 256:
            raise ValueError("request_id exceeds 256 characters")
        if not isinstance(self.phase, ResearchCheckpointPhase):
            raise ValueError("phase must be a ResearchCheckpointPhase")
        for name, value in (
            ("next_question_index", self.next_question_index),
            ("steps_used", self.steps_used),
        ):
            if isinstance(value, bool) or not isinstance(value, int) or value < 0:
                raise ValueError(f"{name} must be a non-negative integer")
        for name, value in (
            ("created_at", self.created_at),
            ("updated_at", self.updated_at),
        ):
            if not isinstance(value, datetime) or value.tzinfo is None:
                raise ValueError(f"{name} must be timezone-aware")
            if value.utcoffset() is None:
                raise ValueError(f"{name} must have a valid UTC offset")
        if self.updated_at < self.created_at:
            raise ValueError("updated_at cannot be earlier than created_at")
        if isinstance(self.schema_version, bool) or not isinstance(self.schema_version, int) or self.schema_version != CHECKPOINT_SCHEMA_VERSION:
            raise ValueError("unsupported checkpoint schema version")
        if not isinstance(self.state_json, str):
            raise ValueError("state_json must be a string")
        encoded = self.state_json.encode("utf-8")
        if len(encoded) > MAX_CHECKPOINT_BYTES:
            raise ValueError("checkpoint state exceeds the 1 MiB limit")
        try:
            state = json.loads(self.state_json)
        except (TypeError, ValueError) as error:
            raise ValueError("state_json must contain valid JSON") from error
        if not isinstance(state, dict):
            raise ValueError("checkpoint state must be a JSON object")
        if self.phase is ResearchCheckpointPhase.COMPLETED and (
            state.get("complete") is not True
        ):
            raise ValueError("completed checkpoint state must set complete=true")

    @classmethod
    def create(
        cls,
        *,
        request_id: str,
        phase: ResearchCheckpointPhase,
        next_question_index: int,
        steps_used: int,
        created_at: datetime,
        updated_at: datetime,
        state: dict[str, Any],
        checkpoint_id: str | None = None,
    ) -> "ResearchCycleCheckpoint":
        if not isinstance(state, dict):
            raise ValueError("state must be a dictionary")
        try:
            state_json = json.dumps(
                state,
                ensure_ascii=False,
                sort_keys=True,
                separators=(",", ":"),
                allow_nan=False,
            )
        except (TypeError, ValueError) as error:
            raise ValueError("state must contain only finite JSON-compatible values") from error
        return cls(
            checkpoint_id=checkpoint_id or "cp_" + uuid4().hex,
            request_id=request_id,
            phase=phase,
            next_question_index=next_question_index,
            steps_used=steps_used,
            created_at=created_at,
            updated_at=updated_at,
            state_json=state_json,
        )

    @property
    def state(self) -> dict[str, Any]:
        """Return a fresh decoded copy so callers cannot mutate this checkpoint."""
        value = json.loads(self.state_json)
        return value

    def to_json(self) -> str:
        payload = {
            "schema_version": self.schema_version,
            "checkpoint_id": self.checkpoint_id,
            "request_id": self.request_id,
            "phase": self.phase.value,
            "next_question_index": self.next_question_index,
            "steps_used": self.steps_used,
            "created_at": self.created_at.isoformat(),
            "updated_at": self.updated_at.isoformat(),
            "state": self.state,
        }
        serialized = json.dumps(
            payload,
            ensure_ascii=False,
            sort_keys=True,
            separators=(",", ":"),
            allow_nan=False,
        )
        if len(serialized.encode("utf-8")) > MAX_CHECKPOINT_BYTES:
            raise ValueError("serialized checkpoint exceeds the 1 MiB limit")
        return serialized

    @classmethod
    def from_json(cls, serialized: str) -> "ResearchCycleCheckpoint":
        if not isinstance(serialized, str):
            raise ValueError("serialized checkpoint must be a string")
        if len(serialized.encode("utf-8")) > MAX_CHECKPOINT_BYTES:
            raise ValueError("serialized checkpoint exceeds the 1 MiB limit")
        try:
            payload = json.loads(serialized)
        except (TypeError, ValueError) as error:
            raise ValueError("serialized checkpoint is not valid JSON") from error
        if not isinstance(payload, dict):
            raise ValueError("serialized checkpoint must be a JSON object")
        required = {
            "schema_version",
            "checkpoint_id",
            "request_id",
            "phase",
            "next_question_index",
            "steps_used",
            "created_at",
            "updated_at",
            "state",
        }
        if set(payload) != required:
            raise ValueError("serialized checkpoint has missing or unknown fields")
        try:
            state_json = json.dumps(
                payload["state"],
                ensure_ascii=False,
                sort_keys=True,
                separators=(",", ":"),
                allow_nan=False,
            )
            return cls(
                checkpoint_id=payload["checkpoint_id"],
                request_id=payload["request_id"],
                phase=ResearchCheckpointPhase(payload["phase"]),
                next_question_index=payload["next_question_index"],
                steps_used=payload["steps_used"],
                created_at=datetime.fromisoformat(payload["created_at"]),
                updated_at=datetime.fromisoformat(payload["updated_at"]),
                state_json=state_json,
                schema_version=payload["schema_version"],
            )
        except (KeyError, TypeError, ValueError) as error:
            raise ValueError(f"invalid checkpoint payload: {error}") from error
