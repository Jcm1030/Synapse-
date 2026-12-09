#ifndef SYNAPSE_COMPUTE_H
#define SYNAPSE_COMPUTE_H

#include <stddef.h>

#if defined(_WIN32)
  #if defined(SYNAPSE_COMPUTE_BUILD)
    #define SYNAPSE_COMPUTE_API __declspec(dllexport)
  #else
    #define SYNAPSE_COMPUTE_API __declspec(dllimport)
  #endif
#elif defined(__GNUC__) || defined(__clang__)
  #define SYNAPSE_COMPUTE_API __attribute__((visibility("default")))
#else
  #define SYNAPSE_COMPUTE_API
#endif

#ifdef __cplusplus
extern "C" {
#endif

#define SYNAPSE_COMPUTE_ABI_VERSION 1
/* Keep in sync with CppComputeService.maximumVectorLength. */
#define SYNAPSE_COMPUTE_MAX_VECTOR_LENGTH 1000000

typedef enum SynapseComputeStatus {
    SYNAPSE_COMPUTE_OK = 0,
    SYNAPSE_COMPUTE_INVALID_ARGUMENT = 1,
    SYNAPSE_COMPUTE_NON_FINITE_INPUT = 2,
    SYNAPSE_COMPUTE_NUMERIC_OVERFLOW = 3
} SynapseComputeStatus;

typedef struct SynapseVectorStats {
    size_t count;
    double minimum;
    double maximum;
    double mean;
    double population_variance;
} SynapseVectorStats;

SYNAPSE_COMPUTE_API int synapse_compute_abi_version(void);

SYNAPSE_COMPUTE_API SynapseComputeStatus synapse_vector_stats(
    const double* values,
    size_t count,
    SynapseVectorStats* output
);

SYNAPSE_COMPUTE_API SynapseComputeStatus synapse_dot_product(
    const double* left,
    const double* right,
    size_t count,
    double* output
);

/* Scalar FFI entry points. Return NaN for invalid or overflowing inputs. */
SYNAPSE_COMPUTE_API double synapse_add(double left, double right);
SYNAPSE_COMPUTE_API double synapse_multiply(double left, double right);
SYNAPSE_COMPUTE_API double synapse_hypotenuse(double x, double y);

#ifdef __cplusplus
}
#endif

#endif
