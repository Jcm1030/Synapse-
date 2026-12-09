# SYNAPSE Multi-Language Architecture v0.2

Status: Approved direction
Date: 2026-12-08

## Decision

SYNAPSE will use a hybrid, local-first, multi-language architecture:

- **Flutter/Dart** is the Android application, user interface, lifecycle owner, task orchestrator, permissions boundary, and integration host.
- **Python** is the primary research and intelligence runtime for research workflows, hypothesis management, evidence analysis, experiment orchestration, evaluation, and optional machine-learning components.
- **C++** is an optional computational runtime for performance-sensitive algorithms, numerical methods, simulations, and optimization.
- **SQLite** remains the authoritative local persistence layer for application state, knowledge, tasks, self-model, experiments, and audit records.
- **Cloud services/models** are optional collaborators. The core application must remain useful offline.

This decision extends the approved SYNAPSE Architecture v0.1; it does not replace the product vision or discard the existing Flutter implementation.

## Responsibilities and boundaries

### Dart / Flutter host

Dart owns:
- Android UI and user interaction.
- Application lifecycle and platform permissions.
- Task scheduling requests, prioritization, pause/resume, and resource policy.
- Stable service interfaces to the intelligence and compute runtimes.
- SQLite access and authoritative state transitions.
- Runtime health, capability reporting, and audit logging.
- Validation of all requests and results crossing runtime boundaries.

Dart must not assume that Python or C++ is always running. It must detect unavailable runtimes, handle timeouts, and preserve queued work for later resumption.

### Python intelligence runtime

Python owns:
- Autonomous curiosity and research-cycle logic.
- Research question generation and prioritization.
- Hypothesis creation, comparison, and revision.
- Evidence/source analysis and contradiction tracking.
- Experiment design and orchestration.
- Research synthesis and evaluation workflows.
- Optional scientific and machine-learning libraries, added only when justified.

Python is not the authority for application permissions, irreversible actions, or direct unrestricted device access. It requests actions through validated host interfaces.

### C++ computational runtime

C++ owns only workloads that benefit materially from native performance, such as:
- Numerical and scientific computation.
- Simulations and optimization.
- Specialized algorithms and data processing.
- Benchmarked hot paths identified by profiling.

C++ is not the default place for ordinary business logic. A pure Dart or Python implementation remains preferable unless measurements justify native code.

### Shared persistence

SQLite remains the canonical durable store. Runtime components must not maintain conflicting independent copies of authoritative records.

Cross-runtime writes should pass through a defined repository/service boundary. Long-running jobs must checkpoint progress so Android process termination does not destroy research state.

## Runtime communication

Use versioned, language-neutral request/response contracts.

Initial contract format:
- JSON objects with a protocol version.
- Explicit operation name and request ID.
- Typed input fields and structured result/error fields.
- Bounded payload sizes and execution timeouts.
- No executable code or shell commands in ordinary task messages.
- Validate all data at the Dart host boundary.

The first implementation should define Dart interfaces and protocol models before selecting a concrete Python embedding or process transport.

For C++, prefer a narrow native interface through Dart FFI when supported by the final Android build. Keep the public interface small and versioned.

## Android deployment constraints and feasibility gate

A Flutter app does not automatically include a Python interpreter. Android packaging, ABI compatibility, native build support, app size, memory, startup time, and CodeAssist's build environment must be verified before committing to a Python embedding strategy.

Potential Python deployment approaches to evaluate:
1. An embedded CPython runtime packaged with the Android application.
2. A supported Android Python integration layer if compatible with the current Flutter/Gradle toolchain.
3. A separately packaged local runtime only if Android lifecycle, permissions, installation, and reliability are acceptable.

Do not assume a Termux Python installation is accessible to the installed SYNAPSE app. Android app sandboxing prevents treating Termux as an automatic in-app runtime.

For C++, verify Android NDK availability, ABI targets, native library packaging, and Dart FFI compatibility. Do not introduce native build configuration until the feasibility spike confirms the toolchain.

The app's current CodeAssist Flutter player documentation says plugins with Android code do not work in the player. Native Python/C++ integration must therefore be validated with an installed debug APK, not inferred from hot reload or player success.

## Reliability, security, and autonomy

- Local-first operation remains a requirement.
- Runtime crashes must not corrupt SQLite or lose queued tasks.
- Use timeouts, bounded retries, health checks, and resumable checkpoints.
- Python and C++ receive only the capabilities explicitly exposed by the host.
- No unrestricted filesystem, network, shell, spending, or external-action access.
- Self-modification must occur in isolated workspaces with review, tests, and rollback.
- Never treat a generated claim or successful execution as proof of scientific correctness.
- Track provenance, confidence, and verification status separately.
- Android background execution is best-effort and must respect OS scheduling and battery restrictions.

## Integration sequence

1. Complete the existing self-model foundation and accurately record current capabilities/limitations.
2. Define runtime interfaces, protocol schemas, error handling, and fake/in-process adapters in Dart.
3. Perform a minimal Android packaging feasibility spike for Python and C++ before selecting dependencies.
4. Add a portable Python package and test its research-engine contract independently.
5. Integrate Python into the Android app using the verified packaging strategy.
6. Add a small C++ library only for a measured computational use case; expose it through a narrow FFI API.
7. Integrate runtime health, checkpointing, resource controls, and audit events.
8. Gradually move approved research and experiment workflows into Python while Dart remains the coordinator.

## Acceptance criteria

The architecture is considered integrated only when:
- The app can start without either optional runtime and report their unavailable status safely.
- Dart can send a versioned request and receive a validated response from Python.
- A Python task can checkpoint and resume after process interruption.
- The C++ library can be loaded safely on supported device ABIs and returns validated results.
- Runtime failures do not corrupt existing SQLite records.
- Offline core features continue to work.
- Runtime capabilities and limitations are reflected honestly in the self-model.
