# synapse

SYNAPSE is one local-first Android research-intelligence application. Flutter/Dart is the application shell and coordinator; Python is the research engine and C++ is the computational engine. Both are internal components of the same app. Native packaging and runtime activation are still in progress.

- `lib/main.dart` is the app. Press Run: it starts in the player, and every file you save hot-reloads
  into it, keeping its state. In the Run console, type `r` to hot reload, `R` to restart, `q` to quit.
- Functions marked `@Preview` show in "Preview widgets" in the Run menu: every preview in `lib/` in one
  gallery, hot-reloading as you save.
- Add packages in `pubspec.yaml`; saving it runs `pub get` and restarts the app. Packages with their own
  Android code (plugins) do not work in the player.
- `android/app` is the app's Android side. Run Debug builds an APK that installs and runs without the
  player, in Flutter's debug mode; Run Release compiles the app ahead of time to machine code, as
  `flutter build apk --release` does, for a smaller, faster APK. Either is for this device's ABI, and
  the module's manifest, theme and icon are ordinary Android files.

## Stage 0 — Project verification (2026-12-08)

This section records the initial read-only inspection for the SYNAPSE implementation plan.
No source files were changed during this verification.

### Verified baseline

- Project: Flutter/Dart Android application.
- Dart SDK constraint: `^3.9.0`; resolved package metadata indicates Dart `>=3.12.0` and Flutter `>=3.44.0`.
- Direct dependencies: Flutter, `cupertino_icons`, `sqflite`, and `path`.
- SQLite database: schema version 1.
- Existing database tables: `knowledge_nodes`, `knowledge_edges`, `experiments`,
  `hypotheses`, `evidence`, and `memory_records`.
- Existing knowledge model and repository provide knowledge-node mapping and CRUD/search operations.
- Existing test files are present: `test/dashboard_test.dart`, `test/knowledge_node_test.dart`, and `test/knowledge_repository_test.dart`. Their current pass/fail status has not yet been freshly verified.
- The four inspected application Dart files had no reported Dart diagnostics.

### Findings requiring follow-up

1. **Database migrations:** the current database setup has no `onUpgrade` migration path. Add versioned migrations before changing the schema.
2. **Automated tests:** add tests before implementing new behavior, following the approved test-first workflow.
3. **Android plugin diagnostics:** CodeAssist reported unresolved Java symbols in generated `sqflite_android` plugin sources. These are not Dart diagnostics and have not yet been confirmed as an actual build failure.
4. **Runtime database check:** startup code attempts to initialize SQLite, but successful initialization has not yet been confirmed from the Run console.

### Runtime verification checkpoint

Run the app in CodeAssist and inspect the Run console.

Expected success message:

```text
SYNAPSE database ready. Tables:
```

If initialization fails, capture the message beginning with:

```text
SYNAPSE database initialization failed:
```

**Status:** Stage 0 static inspection recorded; runtime verification remains pending.
No database migration or production implementation has been performed as part of Stage 0.

## Complete project structure and paths

Project root (CodeAssist):

`/storage/emulated/0/Android/data/com.tyron.code/files/codeassist/projects/synapse`

The following tree records the source, configuration, documentation, and test paths found during the directory inspection. Generated/cache/build folders such as `.dart_tool/`, `.platform/`, and `android/app/build/` are intentionally summarized rather than expanded.

```text
synapse/
├── README.md
├── ARCHITECTURE.md
├── ARCHITECTURE_v0.2.md
├── IMPLEMENTATION_PLAN_v0.2.md
├── GRADLE_BUILD_MIGRATION.md
├── module.toml
├── pubspec.yaml
├── pubspec.lock
│
├── android/
│   └── app/
│       ├── module.toml
│       └── src/
│           └── main/
│               ├── AndroidManifest.xml
│               ├── java/
│               │   ├── com/synapse/research/
│               │   │   └── MainActivity.java
│               │   ├── io/flutter/plugins/
│               │   │   └── GeneratedPluginRegistrant.java
│               │   └── Expr.java
│               └── res/
│                   ├── drawable/
│                   ├── mipmap-anydpi-v26/
│                   ├── values/
│                   └── values-night/
│
├── lib/
│   ├── main.dart
│   ├── core/
│   │   ├── database/
│   │   │   └── synapse_database.dart
│   │   ├── health/
│   │   │   ├── self_healing_service.dart
│   │   │   └── system_health_repository.dart
│   │   └── runtime/
│   │       ├── cpp_compute_service.dart
│   │       ├── engine_catalog.dart
│   │       ├── fake_synapse_runtime.dart
│   │       ├── method_channel_python_runtime_transport.dart
│   │       ├── python_runtime_registration.dart
│   │       ├── python_runtime_transport.dart
│   │       ├── runtime_gateway.dart
│   │       ├── runtime_message.dart
│   │       ├── runtime_orchestrator.dart
│   │       ├── runtime_payload_validator.dart
│   │       ├── runtime_registry.dart
│   │       ├── runtime_status.dart
│   │       ├── socket_python_runtime_transport.dart
│   │       ├── synapse_runtime.dart
│   │       ├── synapse_runtime_service.dart
│   │       └── transported_python_runtime.dart
│   ├── features/
│   │   ├── knowledge/
│   │   │   └── data/
│   │   │       ├── knowledge_repository.dart
│   │   │       ├── knowledge_edge_repository.dart
│   │   │       ├── knowledge_claim_review_repository.dart
│   │   │       └── knowledge_claim_evidence_link_repository.dart
│   │   ├── python_reader/
│   │   │   ├── data/
│   │   │   │   ├── python_code_understanding_analyzer.dart
│   │   │   │   ├── python_cross_file_analyzer.dart
│   │   │   │   ├── python_dependency_graph_builder.dart
│   │   │   │   ├── python_file_reader.dart
│   │   │   │   ├── python_intelligence_pipeline.dart
│   │   │   │   ├── python_object_flow_analyzer.dart
│   │   │   │   ├── python_project_analyzer.dart
│   │   │   │   ├── python_project_indexer.dart
│   │   │   │   └── python_semantic_analyzer.dart
│   │   │   └── domain/
│   │   │       ├── python_code_understanding.dart
│   │   │       ├── python_cross_file_index.dart
│   │   │       ├── python_dependency_graph.dart
│   │   │       ├── python_intelligence_report.dart
│   │   │       ├── python_lexer.dart
│   │   │       ├── python_object_flow.dart
│   │   │       ├── python_project_intelligence.dart
│   │   │       ├── python_semantic_analysis.dart
│   │   │       ├── python_source_document.dart
│   │   │       ├── python_source_reader.dart
│   │   │       ├── python_structure_analyzer.dart
│   │   │       ├── python_symbol.dart
│   │   │       └── python_token.dart
│   │   ├── research/
│   │   │   ├── data/
│   │   │   │   ├── evidence_contradiction_repository.dart
│   │   │   │   ├── research_checkpoint_repository.dart
│   │   │   │   ├── research_evidence_repository.dart
│   │   │   │   ├── research_synthesis_repository.dart
│   │   │   │   └── research_reproducibility_review_repository.dart
│   │   │   ├── domain/
│   │   │   │   ├── evidence_corroboration_analyzer.dart
│   │   │   │   ├── research_evidence.dart
│   │   │   │   ├── research_observation.dart
│   │   │   │   ├── research_plan.dart
│   │   │   │   ├── research_runtime_session_controller.dart
│   │   │   │   ├── research_session_persistence_service.dart
│   │   │   │   └── research_synthesis.dart
│   │   │   └── presentation/
│   │   │       └── runtime_connection_screen.dart
│   │   ├── self_model/
│   │   │   ├── data/
│   │   │   │   └── self_model_repository.dart
│   │   │   └── domain/
│   │   │       └── self_model_service.dart
│   │   └── tasks/
│   │       ├── data/
│   │       │   └── research_task_repository.dart
│   │       └── domain/
│   │           └── research_task_coordinator.dart
│   └── shared/
│       └── models/
│           ├── knowledge_node.dart
│           ├── knowledge_claim_review.dart
│           ├── knowledge_claim_evidence_link.dart
│           ├── knowledge_claim_hypothesis_link.dart
│           ├── knowledge_edge.dart
│           ├── evidence_contradiction.dart
│           ├── research_checkpoint_record.dart
│           ├── research_synthesis_record.dart
│           ├── research_reproducibility_review.dart
│           ├── research_task.dart
│           ├── self_model_record.dart
│           └── self_model_snapshot.dart
│
├── python_engine/
│   ├── pyproject.toml
│   ├── README.md
│   └── synapse_engine/
│       ├── __init__.py
│       ├── __main__.py
│       ├── contracts.py
│       ├── evidence_evaluator.py
│       ├── experiment_designer.py
│       ├── hypothesis_generator.py
│       ├── question_generator.py
│       ├── research_checkpoint.py
│       ├── research_cycle.py
│       ├── research_session.py
│       ├── runtime_adapter.py
│       ├── stdio_host.py
│       ├── tcp_host.py
│       ├── pyproject.toml
│       └── README.md
│
├── cpp_engine/
│   ├── CMakeLists.txt
│   ├── README.md
│   ├── include/
│   │   └── synapse_compute.h
│   └── src/
│       └── synapse_compute.cpp
│
└── test/
    ├── dashboard_test.dart
    ├── knowledge_node_test.dart
    ├── knowledge_repository_test.dart
    ├── knowledge_claim_review_test.dart
    ├── knowledge_claim_evidence_link_test.dart
    ├── knowledge_claim_hypothesis_link_test.dart
    └── research_synthesis_record_test.dart
```

### Module/path responsibilities

| Path | Responsibility |
|---|---|
| `lib/main.dart` | Flutter application entry point and dashboard |
| `lib/core/database/` | Local SQLite database and schema |
| `lib/core/runtime/` | Runtime contracts, engine registry, orchestration, and Python/C++ transports |
| `lib/core/health/` | System health monitoring and self-healing services |
| `lib/features/knowledge/` | Knowledge-node persistence |
| `lib/features/python_reader/` | Python source reading, parsing, indexing, semantic and cross-file analysis |
| `lib/features/research/` | Research planning, evidence, synthesis, checkpoints, and runtime UI |
| `lib/features/self_model/` | Persistent self-model repository and service |
| `lib/features/tasks/` | Research task persistence and coordination |
| `lib/shared/models/` | Shared application data models |
| `python_engine/synapse_engine/` | Python research engine: questions, hypotheses, experiments, evidence, cycles, sessions, and host adapters |
| `cpp_engine/include/` and `cpp_engine/src/` | C++ computational engine interface and implementation |
| `android/app/src/main/` | Android manifest, native activity, generated plugin registration, and resources |
| `test/` | Flutter/Dart automated tests |

**Inventory note:** this tree is a directory snapshot from the Stage 0 inspection. Empty directories are shown where present; generated files, hidden cache contents, and build outputs are not exhaustively listed. The tree documents file locations, not proof that every engine is already integrated or operational.
## Stage 8 progress — reproducible research synthesis

- `lib/shared/models/research_synthesis_record.dart` defines an immutable synthesis record.
- `lib/features/research/data/research_synthesis_repository.dart` saves each synthesis with its session identity, method version, optional checkpoint and knowledge-claim links, and exact input snapshots.
- The input snapshot preserves evidence source metadata and assessment JSON, hypothesis records, and cited contradiction records as they existed when the synthesis was created.
- New assessments or later conclusions do not overwrite an earlier synthesis. A reassessment is stored as a new record that may reference the prior record through `supersedes_id`.
- SQLite schema version 9 adds the `research_syntheses` table and indexes.
- `test/research_synthesis_record_test.dart` contains model serialization tests; it has not been executed.

**Verification status:** source files and migration were added through CodeAssist. No tests, diagnostics, builds, or app runs were performed, in accordance with the instruction to defer verification until all implementation phases are complete.

### Evidence-backed claim review foundation

- SQLite schema version 10 adds `knowledge_claim_reviews`, an append-only audit log for claim-status decisions.
- Each event captures the knowledge claim, previous and new status, rationale, a supplied reviewer label (not authenticated identity), optional synthesis reference, evidence and contradiction ID snapshots, rules version, and timestamp.
- Database triggers reject updates and deletes to review events. A correction must be represented by a later event rather than rewriting history.
- Supported target statuses: `proposed`, `supported`, `contested`, and `verified`.
- This is only the persistence foundation. No claim is automatically promoted, and a confidence score alone is not sufficient for verification.
- SQLite schema version 10 is source-level only; no migration or runtime test has been executed.

### Reproducibility review foundation

- Added `ResearchReproducibilityReview` and `ResearchReproducibilityReviewRepository` at `lib/shared/models/research_reproducibility_review.dart` and `lib/features/research/data/research_reproducibility_review_repository.dart`.
- The repository compares a stored synthesis snapshot with explicitly supplied later evidence and contradiction IDs. It records missing/added evidence, changed assessments, changed source provenance, missing/added contradictions, and changed contradiction status/description.
- Outcomes are `unchanged`, `changed`, `incomplete`, or `inconclusive`. `unchanged` means only that compared inputs match; it is not proof of independent scientific reproduction.
- SQLite schema version 11 adds an append-only `research_reproducibility_reviews` table, index, and update/delete protection triggers. Original synthesis and input snapshots remain untouched.
- Added `test/research_reproducibility_review_test.dart`; serialization and validation tests are authored but not executed.
- `KnowledgeClaimReviewRepository` records explicit status decisions and enforces evidence-backed promotion. Supported/verified decisions require a linked synthesis and supporting evidence assessments; verification additionally requires two distinct source references and no unresolved claim contradictions.
- Claim review events are append-only. The repository never automatically promotes a claim, and confidence scores alone cannot establish verification.
- Ordinary knowledge CRUD cannot set or alter a claim's verification status; status changes must pass through the audited review repository. Claim deletion is restricted once review history exists.
- Added `test/knowledge_claim_review_test.dart`; it is authored but not executed.

### Research-to-knowledge-graph provenance links

- SQLite schema version 12 adds `knowledge_claim_evidence_links`, a typed join table connecting a knowledge claim to evidence cited by a specific persisted synthesis conclusion. Schema version 13 adds `knowledge_claim_hypothesis_links` for hypotheses explicitly evaluated by synthesis conclusions.
- Each immutable link records the claim ID, evidence ID, synthesis ID, conclusion ID, relationship, and timestamp. Relationship semantics are `supports`, `refutes`, `qualifies`, or `unresolved`.
- `KnowledgeClaimEvidenceLinkRepository.linkSynthesisToClaim` validates the claim, synthesis, conclusion references, frozen evidence and hypothesis snapshots, and continued existence of referenced records before creating links. It creates typed claim-to-hypothesis `evaluates` links when a conclusion identifies a hypothesis.
- Repeating the same link request is idempotent. Links are append-only and protected against update/delete; they do not alter claim status or claim-review history.
- Added `test/knowledge_claim_evidence_link_test.dart` and `test/knowledge_claim_hypothesis_link_test.dart` for model serialization and relation validation. They are authored but not executed.
- This is a provenance bridge between claims, evidence, hypotheses, and synthesis conclusions. Hypotheses remain separately stored research objects and are not falsely represented as knowledge nodes; the `evaluates` relationship records traceability, not proof.
- SQLite schema version 13 and all new code remain source-level only. No migration, diagnostics, tests, builds, or app runs have been executed.

### Contradiction propagation into knowledge claims

- `EvidenceContradictionRepository.getForKnowledgeNode` now returns conflicts linked directly to a claim and conflicts inherited through either evidence endpoint in `knowledge_claim_evidence_links`.
- `KnowledgeClaimReviewRepository` uses the same direct-or-inherited relationship when reviewing a claim. Caller-supplied contradiction IDs must belong to that claim's conflict set.
- Every new claim-review event captures the full known contradiction set for that claim, including resolved conflicts, preserving context in the append-only review history.
- `contested` requires at least one open/contested conflict. `supported` and `verified` remain blocked while any directly or indirectly linked conflict is unresolved.
- Resolving a contradiction updates its current review state but does not delete its record or remove it from historical claim-review snapshots.
- A source-level scope issue in the claim-review repository was also corrected by keeping the supported-conclusion evidence set in the transaction scope where the promotion gate consumes it.
- No tests, diagnostics, builds, migrations, or app runs were executed. These changes are not runtime-verified.
