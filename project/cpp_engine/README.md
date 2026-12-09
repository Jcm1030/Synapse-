# SYNAPSE C++ Computational Engine

This is the first native computational module inside the existing SYNAPSE
project. It is a library component, not a separate application.

## Initial capabilities

- Stable C ABI with a Dart FFI adapter in `lib/core/runtime/cpp_compute_service.dart`.
- ABI version query.
- Vector statistics using a numerically stable online mean/variance algorithm.
- Dot product for bounded numerical workloads.
- Scalar add, multiply, and hypotenuse operations for an initial FFI integration path.
- Explicit invalid-argument, non-finite-input, and overflow status codes.
- A shared maximum vector length of 1,000,000 elements enforced by both the
  C++ ABI and the Python/Dart host-side reference boundaries.
- C++17 and standard-library-only implementation.

## Integration boundary

The Flutter/Dart application remains the owner of user interaction, permissions,
task coordination, and persistent storage. The C++ library receives explicit
input buffers and returns results; it does not access SQLite, the filesystem,
the network, or user data.

The Dart adapter now declares FFI bindings for vector statistics and dot
product, validates inputs before allocation, caps vectors at one million
elements, checks native status/output values, and releases allocated buffers
in `finally` blocks. It resolves the C runtime allocator only after confirming
the native library and ABI version. This is source-level integration; it has
not been compiled or invoked on-device.

Initialization is single-flight: concurrent callers await the same load attempt.
The service exposes an `initializing` state, resolves all required symbols
before publishing availability, retains both dynamic-library handles, and
clears retained handles after a failed attempt so a later call can retry.
Calls fail closed unless the service is available and both library handles
remain present. Native allocation guards reject invalid buffer sizes and
include requested byte counts in allocation-failure messages.

Python remains the research and analysis engine. Both engines are intended to
be coordinated through SYNAPSE Core and the versioned, language-neutral runtime
contract.

## Native ABI symbol visibility

The public C ABI declarations use an explicit export macro. CMake builds the
shared library with hidden-by-default C++ symbol visibility and exports only
the declared ABI entry points. This keeps implementation details private and
makes the Dart FFI symbol contract explicit across supported shared-library
toolchains. The library target defines `SYNAPSE_COMPUTE_BUILD` so the same
header can distinguish library compilation from consumer imports on Windows.

## Native/Dart structure layout contract

The C++ implementation contains compile-time assertions for the
`SynapseVectorStats` structure used by Dart FFI. They check standard-layout
requirements, the pointer-sized `count` field, alignment and offsets of all
four double fields, and the final structure size. The status enum is also
required to remain 32-bit, matching Dart's `Int32` mapping.

These checks are evaluated by the compiler for each target ABI when the native
library is built. They have not yet been compiled for Android ABIs; the ABI
version remains unchanged because no public field or function signature has
been changed.

## Build and packaging status

This module has source, CMake configuration, and a Dart FFI adapter. It has
not been compiled, linked into the Android APK, or invoked on-device. The FFI
adapter deliberately reports the engine unavailable when the shared library
is absent or its ABI does not match. Android NDK and exported Gradle CMake
integration must be verified before enabling native execution.

## Reference implementation and equivalence target

The portable Python reference implementation is in
`python_engine/synapse_engine/numerical_reference.py`.

It defines the expected behavior for:
- vector count, minimum, maximum, mean, and population variance;
- equal-length vector dot products;
- rejection of empty and non-finite inputs;
- explicit numeric-overflow detection.

The Python implementation is a correctness reference, not a performance claim.
Compare floating-point results with a documented tolerance rather than exact
bitwise equality. The C++ vector-statistics implementation uses the same
Welford online method. The C++ dot product must match the reference's input
length and finite-number contract at the host boundary.

## Native contract test (not yet executed)

An optional standalone CMake test target is available:
- Source: `cpp_engine/tests/synapse_compute_contract_test.cpp`
- Configure with `-DSYNAPSE_BUILD_CONTRACT_TESTS=ON`.
- The option defaults to OFF so normal library packaging does not add a test
  executable to the Android application.

The contract test covers ABI version, representative results, invalid
arguments, maximum vector length, non-finite inputs, multiplication and
accumulation overflow, intermediate statistics overflow, and preservation of
caller outputs when an operation fails. It has not been compiled or executed.

The Python reference regression suite contains matching overflow cases. The
C++ dot-product implementation checks each multiplication result before
adding it to the running sum, making the error boundary explicit.

## Benchmark protocol (not yet executed)

Before claiming a native performance benefit, benchmark the Python reference
and C++ implementation with identical generated inputs at multiple sizes
(e.g. 1,000; 100,000; and 1,000,000 elements), after warm-up and repeated runs.
Record device/CPU, compiler and optimization flags, input size, median runtime,
peak memory where measurable, and result error. Keep data generation outside
the timed region. If native execution is not faster or materially more
resource-efficient on the target device, retain the simpler implementation
for that workload.

No benchmark or test has been run yet, in accordance with the project-wide
verification hold until all implementation phases are complete.
