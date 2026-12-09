#include "synapse_compute.h"

#include <cmath>
#include <limits>

namespace {
int fail(const char* message) {
    (void)message;
    return 1;
}
}

int main() {
    if (synapse_compute_abi_version() != SYNAPSE_COMPUTE_ABI_VERSION) {
        return fail("ABI version mismatch");
    }

    const double values[] = {1.0, 2.0, 3.0, 4.0};
    SynapseVectorStats stats{};
    if (synapse_vector_stats(values, 4, &stats) != SYNAPSE_COMPUTE_OK) {
        return fail("vector statistics failed");
    }
    if (stats.count != 4 || stats.minimum != 1.0 ||
        stats.maximum != 4.0 || std::abs(stats.mean - 2.5) > 1e-12 ||
        std::abs(stats.population_variance - 1.25) > 1e-12) {
        return fail("vector statistics mismatch");
    }

    const double left[] = {1.0, 2.0, 3.0};
    const double right[] = {4.0, 5.0, 6.0};
    double dot = -1.0;
    if (synapse_dot_product(left, right, 3, &dot) != SYNAPSE_COMPUTE_OK ||
        dot != 32.0) {
        return fail("dot product mismatch");
    }

    if (synapse_vector_stats(nullptr, 1, &stats) !=
        SYNAPSE_COMPUTE_INVALID_ARGUMENT) {
        return fail("null vector was accepted");
    }
    if (synapse_vector_stats(values, 0, &stats) !=
        SYNAPSE_COMPUTE_INVALID_ARGUMENT) {
        return fail("empty vector was accepted");
    }
    if (synapse_vector_stats(values, SYNAPSE_COMPUTE_MAX_VECTOR_LENGTH + 1,
                             &stats) != SYNAPSE_COMPUTE_INVALID_ARGUMENT) {
        return fail("oversized vector was accepted");
    }

    const double non_finite[] = {
        1.0, std::numeric_limits<double>::infinity()
    };
    stats.count = 77;
    if (synapse_vector_stats(non_finite, 2, &stats) !=
        SYNAPSE_COMPUTE_NON_FINITE_INPUT || stats.count != 77) {
        return fail("non-finite vector value or output preservation failed");
    }

    dot = 456.0;
    if (synapse_dot_product(nullptr, right, 1, &dot) !=
        SYNAPSE_COMPUTE_INVALID_ARGUMENT || dot != 456.0) {
        return fail("null dot-product input was accepted or output changed");
    }
    if (synapse_dot_product(left, right, 0, &dot) !=
        SYNAPSE_COMPUTE_INVALID_ARGUMENT || dot != 456.0) {
        return fail("empty dot product was accepted or output changed");
    }
    if (synapse_dot_product(left, right,
                            SYNAPSE_COMPUTE_MAX_VECTOR_LENGTH + 1, &dot) !=
        SYNAPSE_COMPUTE_INVALID_ARGUMENT || dot != 456.0) {
        return fail("oversized dot product was accepted or output changed");
    }
    if (synapse_dot_product(non_finite, right, 2, &dot) !=
        SYNAPSE_COMPUTE_NON_FINITE_INPUT || dot != 456.0) {
        return fail("non-finite dot-product input was accepted or output changed");
    }

    const double huge_left[] = {1e308};
    const double huge_right[] = {1e308};
    dot = 123.0;
    if (synapse_dot_product(huge_left, huge_right, 1, &dot) !=
        SYNAPSE_COMPUTE_NUMERIC_OVERFLOW || dot != 123.0) {
        return fail("dot-product multiplication overflow contract failed");
    }

    const double accumulation_left[] = {1e308, 1e308};
    const double accumulation_right[] = {1.0, 1.0};
    if (synapse_dot_product(accumulation_left, accumulation_right, 2, &dot) !=
        SYNAPSE_COMPUTE_NUMERIC_OVERFLOW || dot != 123.0) {
        return fail("dot-product accumulation overflow contract failed");
    }

    const double extreme_values[] = {-1e308, 1e308};
    stats.count = 88;
    if (synapse_vector_stats(extreme_values, 2, &stats) !=
        SYNAPSE_COMPUTE_NUMERIC_OVERFLOW || stats.count != 88) {
        return fail("vector-statistics overflow contract failed");
    }

    return 0;
}
