"""Portable reference algorithms for SYNAPSE native-compute equivalence.

These implementations favor clarity and validation over native performance.
They define the expected behavior for the C++ vector-statistics and dot-product
operations. No NumPy or other third-party package is required.
"""
from __future__ import annotations

import math
from collections.abc import Sequence
from dataclasses import dataclass


MAX_VECTOR_LENGTH = 1_000_000


@dataclass(frozen=True, slots=True)
class VectorStatistics:
    count: int
    minimum: float
    maximum: float
    mean: float
    population_variance: float


def _validated_vector(values: Sequence[float], name: str) -> tuple[float, ...]:
    if isinstance(values, (str, bytes, bytearray)):
        raise TypeError(f"{name} must be a numeric sequence")
    try:
        length = len(values)
    except TypeError as error:
        raise TypeError(f"{name} must be a sized numeric sequence") from error
    if length > MAX_VECTOR_LENGTH:
        raise ValueError(
            f"{name} exceeds the maximum length of {MAX_VECTOR_LENGTH}"
        )
    try:
        result = tuple(float(value) for value in values)
    except (TypeError, ValueError, OverflowError) as error:
        raise ValueError(f"{name} must contain only numeric values") from error
    if not result:
        raise ValueError(f"{name} must not be empty")
    if any(not math.isfinite(value) for value in result):
        raise ValueError(f"{name} must contain only finite values")
    return result


def vector_statistics(values: Sequence[float]) -> VectorStatistics:
    """Return min/max/mean/population variance using Welford's stable method."""
    vector = _validated_vector(values, "values")
    mean = 0.0
    sum_squared_delta = 0.0
    minimum = math.inf
    maximum = -math.inf

    for index, value in enumerate(vector, start=1):
        minimum = min(minimum, value)
        maximum = max(maximum, value)
        delta = value - mean
        mean += delta / index
        delta_after_update = value - mean
        sum_squared_delta += delta * delta_after_update
        if not math.isfinite(mean) or not math.isfinite(sum_squared_delta):
            raise OverflowError("vector statistics exceeded finite numeric range")

    variance = sum_squared_delta / len(vector)
    if not math.isfinite(variance):
        raise OverflowError("population variance exceeded finite numeric range")

    return VectorStatistics(
        count=len(vector),
        minimum=minimum,
        maximum=maximum,
        mean=mean,
        population_variance=variance,
    )


def dot_product(left: Sequence[float], right: Sequence[float]) -> float:
    """Return a validated dot product with explicit overflow detection."""
    left_values = _validated_vector(left, "left")
    right_values = _validated_vector(right, "right")
    if len(left_values) != len(right_values):
        raise ValueError("left and right vectors must have equal lengths")

    total = 0.0
    for left_value, right_value in zip(left_values, right_values):
        product = left_value * right_value
        if not math.isfinite(product):
            raise OverflowError("dot-product multiplication overflowed")
        total += product
        if not math.isfinite(total):
            raise OverflowError("dot-product accumulation overflowed")
    return total
