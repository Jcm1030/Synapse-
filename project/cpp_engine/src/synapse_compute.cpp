#include "synapse_compute.h"

#include <cmath>
#include <cstddef>
#include <cstdint>
#include <limits>
#include <type_traits>

// Dart maps size_t through @UintPtr and status values through Int32.
static_assert(sizeof(size_t) == sizeof(uintptr_t),
              "size_t and uintptr_t must have matching widths");
static_assert(sizeof(SynapseComputeStatus) == sizeof(int32_t),
              "SynapseComputeStatus must remain 32-bit");

// Keep the native result layout compatible with Dart's @UintPtr/@Double
// Struct declaration. These checks run for every target ABI at compile time.
static_assert(std::is_standard_layout<SynapseVectorStats>::value,
              "SynapseVectorStats must remain standard-layout");
static_assert(
    offsetof(SynapseVectorStats, minimum) ==
        ((sizeof(size_t) + alignof(double) - 1) / alignof(double)) *
            alignof(double),
    "SynapseVectorStats.count/minimum layout changed");
static_assert(
    offsetof(SynapseVectorStats, maximum) ==
        offsetof(SynapseVectorStats, minimum) + sizeof(double),
    "SynapseVectorStats.minimum/maximum layout changed");
static_assert(
    offsetof(SynapseVectorStats, mean) ==
        offsetof(SynapseVectorStats, maximum) + sizeof(double),
    "SynapseVectorStats.maximum/mean layout changed");
static_assert(
    offsetof(SynapseVectorStats, population_variance) ==
        offsetof(SynapseVectorStats, mean) + sizeof(double),
    "SynapseVectorStats.mean/population_variance layout changed");
static_assert(
    sizeof(SynapseVectorStats) ==
        ((offsetof(SynapseVectorStats, population_variance) +
          sizeof(double) + alignof(SynapseVectorStats) - 1) /
         alignof(SynapseVectorStats)) * alignof(SynapseVectorStats),
    "SynapseVectorStats total size changed");

extern "C" int synapse_compute_abi_version(void) {
    return SYNAPSE_COMPUTE_ABI_VERSION;
}

extern "C" SynapseComputeStatus synapse_vector_stats(
    const double* values,
    const size_t count,
    SynapseVectorStats* output
) {
    if (values == nullptr || output == nullptr || count == 0 ||
        count > SYNAPSE_COMPUTE_MAX_VECTOR_LENGTH) {
        return SYNAPSE_COMPUTE_INVALID_ARGUMENT;
    }

    double mean = 0.0;
    double sum_squared_delta = 0.0;
    double minimum = std::numeric_limits<double>::infinity();
    double maximum = -std::numeric_limits<double>::infinity();

    for (size_t index = 0; index < count; ++index) {
        const double value = values[index];
        if (!std::isfinite(value)) {
            return SYNAPSE_COMPUTE_NON_FINITE_INPUT;
        }

        if (value < minimum) minimum = value;
        if (value > maximum) maximum = value;

        const double delta = value - mean;
        mean += delta / static_cast<double>(index + 1);
        const double delta_after_update = value - mean;
        sum_squared_delta += delta * delta_after_update;

        if (!std::isfinite(mean) || !std::isfinite(sum_squared_delta)) {
            return SYNAPSE_COMPUTE_NUMERIC_OVERFLOW;
        }
    }

    const double variance = sum_squared_delta / static_cast<double>(count);
    if (!std::isfinite(variance)) {
        return SYNAPSE_COMPUTE_NUMERIC_OVERFLOW;
    }

    output->count = count;
    output->minimum = minimum;
    output->maximum = maximum;
    output->mean = mean;
    output->population_variance = variance;
    return SYNAPSE_COMPUTE_OK;
}

extern "C" double synapse_add(const double left, const double right) {
    if (!std::isfinite(left) || !std::isfinite(right)) {
        return std::numeric_limits<double>::quiet_NaN();
    }
    const double result = left + right;
    return std::isfinite(result)
        ? result
        : std::numeric_limits<double>::quiet_NaN();
}

extern "C" double synapse_multiply(const double left, const double right) {
    if (!std::isfinite(left) || !std::isfinite(right)) {
        return std::numeric_limits<double>::quiet_NaN();
    }
    const double result = left * right;
    return std::isfinite(result)
        ? result
        : std::numeric_limits<double>::quiet_NaN();
}

extern "C" double synapse_hypotenuse(const double x, const double y) {
    if (!std::isfinite(x) || !std::isfinite(y)) {
        return std::numeric_limits<double>::quiet_NaN();
    }
    const double result = std::hypot(x, y);
    return std::isfinite(result)
        ? result
        : std::numeric_limits<double>::quiet_NaN();
}

extern "C" SynapseComputeStatus synapse_dot_product(
    const double* left,
    const double* right,
    const size_t count,
    double* output
) {
    if (left == nullptr || right == nullptr || output == nullptr ||
        count == 0 || count > SYNAPSE_COMPUTE_MAX_VECTOR_LENGTH) {
        return SYNAPSE_COMPUTE_INVALID_ARGUMENT;
    }

    double sum = 0.0;
    for (size_t index = 0; index < count; ++index) {
        if (!std::isfinite(left[index]) || !std::isfinite(right[index])) {
            return SYNAPSE_COMPUTE_NON_FINITE_INPUT;
        }

        const double product = left[index] * right[index];
        if (!std::isfinite(product)) {
            return SYNAPSE_COMPUTE_NUMERIC_OVERFLOW;
        }

        sum += product;
        if (!std::isfinite(sum)) {
            return SYNAPSE_COMPUTE_NUMERIC_OVERFLOW;
        }
    }

    *output = sum;
    return SYNAPSE_COMPUTE_OK;
}
