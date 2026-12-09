# SYNAPSE Python Research Engine

Portable Python package for SYNAPSE's research and discovery core.

## Current scope

This initial milestone defines immutable, validated data contracts for:
- bounded research requests;
- generated research questions;
- competing hypotheses;
- sourced evidence and its relationship to a hypothesis;
- structured research results;
- deterministic offline question generation from unverified, low-confidence, limitation, and objective records.

The question generator accepts read-only knowledge observations from the host, ranks proposals by explicit heuristics, deduplicates prompts, retains source observation IDs, and enforces a caller-supplied output limit. It does not decide that a claim is false, and it does not fetch evidence or invoke an AI model.

The hypothesis generator creates small competing sets using transparent templates for verification questions, known limitations, and objectives. Each candidate includes a rationale, a testable prediction, and a discriminating test. Candidates begin as proposed with a deliberately low prior confidence; no candidate is treated as established. This baseline is heuristic and is not a substitute for a future reasoning model or domain-specific proposal strategies.

The evidence evaluator compares supporting and refuting evidence using recorded reliability weights. It deduplicates repeated evidence by normalized source reference, counts independent references conservatively, and recommends supported, contradicted, inconclusive, or under-test status. Its evidence-balance score is not a probability, and distinct references are not guaranteed to be independent studies. Evaluation is read-only and never changes a hypothesis automatically.

`ExperimentDesigner` converts one hypothesis into a deterministic, reviewable experiment-plan skeleton. It records a proposed method, candidate variables, baseline/control conditions, procedure, predeclared support/refutation criteria, confounders, safety constraints, and reproducibility requirements. It always marks human approval as required. The generated plan is a template, not proof of scientific validity or authorization to conduct an experiment; the engine does not execute experiments or collect data.

The first `ResearchCycleController` now coordinates a bounded question → hypothesis → evidence-assessment pass. It accepts explicit observations and evidence from the host, enforces an operation-step ceiling and input-count limits, and returns an immutable report with questions, hypotheses, assessments, and limitations. When no knowledge-gap question is generated, it uses the explicit research objective as a fallback question. It never fabricates evidence, accesses the network, persists data, or executes experiments. The request's time budget is surfaced as a host responsibility; this synchronous first version does not enforce a wall-clock deadline.

A versioned `ResearchCycleCheckpoint` envelope is available for bounded JSON state. It validates checkpoint identity, phase, progress counters, timestamps, schema version, and a 1 MiB state ceiling; it supports JSON serialization/restoration and performs no persistence itself.

`ResearchCycleSession` adds incremental execution. Each `advance()` performs at most one operation (question generation, hypothesis generation, or one evidence assessment); the host can pause, resume, or cancel between operations and inspect an immutable progress snapshot. A terminal report preserves partial work on cancellation. The session now serializes its complete bounded state—including request, supplied observations/evidence, generated questions/hypotheses, assessments, cursors, counters, and status—through `to_checkpoint()`. `from_checkpoint()` validates the checkpoint and embedded records before restoring; active sessions are restored paused so the host must explicitly resume them. The checkpoint remains host-persisted JSON; the engine performs no file or database I/O. It does not create background tasks or enforce wall-clock deadlines.

Checkpoint recovery validates phase-specific progress, including candidate ownership, assessment cursors, and the relationship between assessed hypotheses and their candidates. Completed question transitions clear the prior candidate cursor. Hosts may optionally supply `now` and a non-negative `max_age` to reject stale checkpoints; `now` must be timezone-aware, and future-dated checkpoints are rejected. Without that policy, restore does not assume a device clock or arbitrary expiry window.

The package uses only the Python standard library. It does not perform network access, execute submitted source code, call language models, or modify the Android application.

## Architecture boundary

The Python engine is intended to run behind SYNAPSE's versioned runtime protocol. It must not access SQLite directly in this initial design. The Flutter/Dart host remains the owner of persistence, permissions, scheduling, and user approval.

The package is source-only at this stage. Python embedding and Android deployment remain deferred until the CodeAssist native-runtime feasibility gate is passed.

## Development

The package targets Python 3.10+ and has no runtime dependencies. The contracts are deliberately separate from research algorithms so their shapes can be reviewed before task execution is implemented.

## Runtime session protocol target

The Dart host now defines a runtime-facing session controller. The dependency-free `ResearchSessionRuntimeAdapter` now implements these version-1 operations as an in-process, transport-neutral Python handler:

| Operation | Required payload | Successful result |
|---|---|---|
| `research.session.start` | `session_id`, `request`, `observations`, `evidence` | `checkpoint_json` plus snapshot |
| `research.session.advance` | `session_id` | `checkpoint_json` plus optional snapshot/report |
| `research.session.pause` | `session_id` | `checkpoint_json` plus optional snapshot |
| `research.session.resume` | `session_id` | `checkpoint_json` plus optional snapshot |
| `research.session.cancel` | `session_id` | `checkpoint_json` plus optional snapshot/report |
| `research.session.restore` | `session_id`, `expected_request_id`, `checkpoint_json` | `checkpoint_json` plus optional snapshot |

Every successful state-changing operation must return the full serialized checkpoint envelope in `result.checkpoint_json`. The host validates and persists it before reporting the operation as successful. The start payload's `session_id` and checkpoint envelope's `request_id` must equal the stable session ID. The transport request ID is separately sequenced as `<session_id>:runtime:<sequence>` and is checked against that session prefix. A restore operation must reconstruct the session in the paused state; only a separate resume operation may continue it.

The adapter validates versioned request envelopes, operation payloads, timestamps, observation/evidence contracts, session identity, and bounded JSON size. Its JSON-lines boundary rejects duplicate object keys (including nested payload keys) and non-finite JSON constants instead of silently accepting ambiguous or non-standard JSON. Serialized responses are also checked against the 2 MiB message ceiling and replaced with a structured `RESPONSE_TOO_LARGE` error when necessary. It keeps at most 32 sessions in memory; when full, it may discard an already-terminal in-memory session because the host is expected to have persisted its checkpoint after each operation. It never discards an active session. The Dart controller routes to one explicitly selected runtime ID and does not silently fall back to the fake runtime. The Python adapter is implemented as source code, but it is not yet invoked by the Android app: no Python embedding or runtime registration has been completed.

The runtime gateway message ceiling is 2 MiB so a checkpoint envelope (up to 1 MiB) can be returned inside a protocol response. This remains bounded and does not change the checkpoint's own 1 MiB limit.

On the Dart side, `PythonRuntimeTransport` defines the host-provided request/response channel and `TransportedPythonRuntime` adapts it to `SynapseRuntime`. The Flutter `MethodChannel` transport at `synapse/python_runtime` remains a fail-closed native boundary: Android `MainActivity` reports `available: false` and `reason: runtime_not_packaged`. A separate authenticated loopback TCP transport is now available for a Python host started independently on the same device. This avoids embedding CPython or relying on unsupported Gradle plugins. The app does not launch the Python process automatically; the user must start the host separately and inject its token into `SocketPythonRuntimeTransport`.

## Android packaging feasibility decision (2026-12-08)

Python embedding was reviewed against the current CodeAssist build model. Chaquopy is the strongest candidate for this existing Flutter app in a conventional Gradle build, but CodeAssist reads Gradle files statically and builds with its own native engine; it does not execute arbitrary Gradle plugins. Briefcase and python-for-android are Python-first app packaging workflows, not drop-in embedding solutions for this Flutter project. Manual CPython embedding would require native JNI build support which has not been demonstrated. Therefore Python embedding is currently a no-go in the active CodeAssist build. Keep this engine source-only and do not add speculative runtime dependencies. Revisit Chaquopy only after a separate, reproducible Gradle-based Android build pipeline is established.

## Research runtime integration milestone

The version-1 adapter accepts the Dart research-plan envelope alongside the engine's original low-level contracts:

- `request.research_plan` is schema-checked. Its research question becomes the default objective, and planned hypotheses are retained as proposed knowledge observations for question generation. They are not marked as proven or silently substituted for generated hypotheses.
- Typed Dart observations, evidence provenance, and hypothesis evaluations are normalized into bounded knowledge observations. Typed evidence remains provenance context; it is not misrepresented as hypothesis-linked evaluator evidence because the Dart evidence model does not identify a target hypothesis.
- `request.project_context` accepts only a bounded Python static-analysis summary with `source_contents_included: false`.
- Terminal reports include `result.research_synthesis` in the Dart synthesis schema. Conclusions retain evidence IDs, disposition, rationale, and a qualitative evidence-balance score. That score is not a probability.
- The evaluator still uses only native evidence records that explicitly identify a hypothesis. The adapter does not invent evidence links between generic provenance records and generated hypotheses.

A JSON-lines process boundary is available for development and future host integration:

```sh
PYTHONPATH=python_engine python -m synapse_engine
```

Send one version-1 JSON request per line and receive one version-1 response per line. Sessions remain in memory until the process exits. The stdio mode is intended for supervised process integration.

## Authenticated same-device TCP bridge

The optional TCP host lets the Flutter app communicate with a Python process started separately in Termux. It binds exclusively to \`127.0.0.1\`, requires a shared token of at least 32 characters, uses a one-line versioned authentication handshake, and then exchanges one JSON request/response per line. The adapter is protected by a process-wide lock because the research session store is shared by TCP connections. Requests and responses are bounded to 2 MiB.

Start it in the Python package environment:

\`\`\`sh
export SYNAPSE_BRIDGE_TOKEN="$(python -c 'import secrets; print(secrets.token_urlsafe(32))')"
PYTHONPATH=python_engine python -m synapse_engine --tcp --host 127.0.0.1 --port 8765
\`\`\`

Keep the token private and pass the same value to the app at runtime. If the environment variable is omitted, the host generates a token and prints it to stderr once at startup. Do not bind this host to \`0.0.0.0\` or a LAN interface; the server rejects non-loopback bind addresses.

Dart connection wiring:

\`\`\`dart
final gateway = registerLoopbackPythonRuntime(
  registry: registry,
  token: token,
);
await gateway.initialize();
\`\`\`

The token must come from a user-controlled secure configuration path; do not hardcode it in source or log it. The transport enforces loopback-only connections, a 3-second connection/handshake timeout, a 30-second exchange timeout, and the 2 MiB message ceiling. A failed exchange closes the socket to prevent response/request desynchronization.

This is a source-level bridge implementation, not yet a verified live connection. The app still does not start the Termux process automatically, and no end-to-end runtime test has been run. Android's native \`MethodChannel\` path remains unavailable; the new Dart socket transport bypasses that path when explicitly registered.
