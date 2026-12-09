# SYNAPSE Implementation Plan v0.2

Status: Updated to implement the approved multi-language architecture
Date: 2026-12-08

## Guiding rules

- Preserve the approved SYNAPSE research-intelligence vision.
- Build incrementally in CodeAssist on the Android device.
- Keep Flutter/Dart as the stable application host.
- Add Python and C++ only behind explicit interfaces and after Android packaging feasibility is demonstrated.
- No unapproved dependencies or paid services.
- Do not claim tests passed unless they were actually executed.
- Prefer small changes, diagnostics, review, and meaningful milestone app runs over repeated manual test requests.
- Preserve existing SQLite data and use additive schema migrations.

## Current implementation status

### Stage 0 — Project verification
Completed. Project structure and Flutter app startup/database initialization were verified by the user.

### Stage 1 — Testing and foundation
In progress / partially implemented:
- Flutter test dependency and test files exist.
- Knowledge model and repository are implemented.
- Some tests were run and passed by the user; later additions and dashboard tests have not all been executed.
- Do not represent the entire test suite as passing.

### Stage 2 — Cognitive infrastructure
Core implementation present:
- SQLite research task table and migration.
- ResearchTask model and repository.
- Task coordinator with handler registration, pause/resume, and one-task execution.
- Coordinator is currently explicitly invoked; it is not yet an autonomous Android background worker.

### Stage 3 — Self-model and memory
Core implementation present:
- Persistent self-model table and additive migration.
- SelfModelRecord model and repository.
- SelfModelSnapshot and SelfModelService.
- Idempotent baseline bootstrap is connected to app startup.
- Baseline distinguishes implemented capabilities from known limitations and planned Python/C++ runtimes.
- Runtime execution health and ongoing capability reassessment remain future work.

## Revised stages

### Stage 3A — Complete self-model bootstrap
- Inspect actual project configuration and implemented services.
- Create idempotent baseline records for identity, architecture, implemented capabilities, known limitations, and objectives.
- Mark evidence source and verification state accurately.
- Avoid duplicate records on repeated initialization.
- Add service-level summary and review operations.
- Run Dart diagnostics on changed files.

Exit criteria: a repeatable bootstrap produces no duplicate baseline entries and the self-model accurately distinguishes implemented, planned, and unverified items.

### Stage 4 — Multi-language runtime contracts
In progress:
- Runtime lifecycle status model implemented.
- Versioned JSON request/response/error contracts implemented with field validation.
- Common SynapseRuntime interface implemented for future Python and C++ adapters.
- FakeSynapseRuntime provides deterministic health, echo, and numeric-add operations.
- RuntimeGateway enforces ready-state checks, response request-ID/protocol correlation, timeout handling, and structured exception responses.
- RuntimeRegistry manages explicitly registered gateways, rejects duplicate IDs, exposes runtime status, and initializes/shuts down engines independently while collecting failures.
- RuntimeOrchestrator routes requests by explicit runtime ID or configurable task-type mapping; missing routes and unavailable engines return structured errors. It does not silently substitute one engine for another.
- RuntimePayloadValidator enforces JSON-safe values, finite numbers, string/key limits, cycle rejection, nesting and node-count limits, and a 2 MiB encoded-message limit (with a 1 MiB maximum string for checkpoint envelopes).
- RuntimeGateway validates requests before dispatch and validates responses before returning them to the app.
- No Python or C++ engine is registered by default; the registry remains empty until a real adapter is implemented and verified.
- ResearchTaskCoordinator can register runtime-backed handlers through RuntimeOrchestrator; task requests carry task identity, description, type, and attempt number.
- Successful runtime result JSON is persisted on the task before the coordinator marks it complete; runtime errors flow through the existing retry/failure lifecycle.
- SQLite schema version 4 adds nullable `result_json` with additive migration from existing version 2 and 3 databases; version 1 creates the current task schema directly.
- Added `PythonRuntimeTransport` as a host-supplied, one-request/one-response JSON transport contract and `TransportedPythonRuntime` as its `SynapseRuntime` adapter. It serializes versioned requests, bounds both directions to 2 MiB, parses structured responses, and serializes exchanges so a transport cannot accidentally interleave messages. The adapter does not select or implement a socket, process, platform channel, or embedded interpreter.
- Added `MethodChannelPythonRuntimeTransport` using Flutter's built-in `MethodChannel` (`synapse/python_runtime`) with `probe`, `open`, `exchange`, and `close` methods. It implements the existing transport interface without adding dependencies.
- Registered the matching native handler in `MainActivity`. Its version-1 `probe` handshake reports the Python engine as unavailable with reason `runtime_not_packaged`; `open` and valid `exchange` calls fail closed with `PYTHON_RUNTIME_UNAVAILABLE`, while `close` is idempotent.
- Dart now validates the handshake protocol version, engine identity, and availability before opening. A missing, malformed, incompatible, or unavailable handshake prevents the runtime from becoming ready.
- This completes the native MethodChannel boundary and availability handshake only. No Python interpreter is packaged or initialized, so Python execution remains unavailable from Android.
- Corrected Python adapter message-limit error text to match the actual 2 MiB limit.
- Added `test/runtime_contract_test.dart` with focused coverage for valid/unsupported protocol requests, cyclic and non-finite payload rejection, inconsistent responses, not-ready runtime handling, successful fake-runtime execution, and timeout conversion. CodeAssist Dart diagnostics report no issues for this test file. The Flutter test suite has not yet been executed, so these tests are not yet recorded as passing. Remaining: execute the Flutter tests, add any missing contract cases exposed by results, implement a concrete host transport, and register real runtimes only after Stage 5 feasibility checks.
- Keep storage ownership in Dart/repositories initially.

Exit criteria: Dart orchestration can use a fake engine through the same interface intended for Python/C++ and handle invalid responses and runtime failures safely.

### Stage 5 — Android native-runtime feasibility spike
In progress — read-only configuration inspection completed:
- CodeAssist project uses its generated `android/app/module.toml` Android module configuration; conventional Gradle build files and a Gradle wrapper are not present in the project tree.
- Declared Android configuration: compile SDK 36, minimum SDK 26, target SDK 36, Java language level 8, application ID `com.synapse.research`.
- CodeAssist SDK metadata lists an Android boot classpath but reports no configured Android build-tools path. It does not establish NDK availability.
- `android/app/src/main/jniLibs` is empty; no native C/C++ libraries are currently packaged.
- The generated Android module declares the `sqflite_android` plugin and Flutter embedding artifacts. This does not prove arbitrary native plugin or Python runtime packaging is supported.
- Flutter embedding artifacts use engine revision `89c39edfdfae2949f6806e4a315c0c08522238b7`; the exact Flutter SDK version and Android ABI filters are not exposed by the inspected files.
- Device context: Android ARM64/aarch64. This alone does not prove CodeAssist can compile or package ARM64 native libraries.
- CodeAssist advertises `assemble:app:debug` and `assemble:app:release` tasks, so APK assembly is exposed by the IDE; these tasks have not been executed. Their presence does not establish native NDK or Python embedding support.
- CodeAssist's module-type registry exposes `java-lib`, `android-app`, `android-lib`, `dart-package`, and `kotlin-multiplatform`. The Android library type is a Java/Android module with namespace/SDK/manifest settings; its advertised settings contain no NDK, CMake, ndk-build, ABI-filter, or C++ toolchain configuration. This confirms Android library-module support, but not native C++ compilation or `.so` packaging.
- The module-type registry does not expose a dedicated Python module type or an Android Python-runtime/embedding configuration. Python packaging therefore remains unproven; a generic Android library module alone would not solve Python interpreter distribution.
- No application source or native configuration files were changed during this inspection; only this implementation-plan record was updated. No build was run.
- Python embedding options reviewed against the current CodeAssist build model (2026-12-08):
  - **Chaquopy is the leading candidate for the existing Flutter app if a real Gradle build is available.** Its official plugin supports Android application/library modules, minSdk 24+, and Android Gradle Plugin 7.3–9.5 for the current release; its FAQ explicitly says it can work with Flutter when the project can add Gradle build configuration and call Java methods. SYNAPSE's minSdk 26 is compatible, but the project currently has no Gradle build scripts and CodeAssist's native build engine does not execute arbitrary Gradle plugins.
  - **CodeAssist's Gradle compatibility is an importer/exporter, not a Gradle runtime.** Its build-system documentation says Gradle scripts are statically read into the project model and then built with CodeAssist's native engine. Therefore adding the Chaquopy Gradle plugin declaration alone would not install or run Chaquopy in the current CodeAssist build.
  - **Briefcase** produces a standalone Android Gradle project; it is a Python-first packaging workflow, not a drop-in interpreter plugin for this existing Flutter app. Adopting it would require a larger app/build architecture change.
  - **python-for-android/Buildozer** cross-compiles Python and packages Python-first Android apps. It is not currently a demonstrated embedding route for this Flutter project and would require a separate build pipeline.
  - **Manual CPython embedding** requires an Android CPython distribution plus native JNI glue to invoke the embedding API. No NDK/C++ build path is currently configured in this project, so this route is not ready.
  - **Termux Python** may be useful as a development-only external engine, but it is not bundled in SYNAPSE and cannot be treated as a standalone production runtime. It would add an external-app/service dependency and a separate Android inter-app communication/security boundary.
- **Feasibility decision: NO-GO for embedding Python directly into the current CodeAssist-native build at this stage.** Do not add Chaquopy, Gradle plugin declarations, native libraries, or speculative dependencies to the active project. Keep the Python engine source-only and preserve the versioned transport boundary.
- **Recommended production route:** retain Flutter/Dart as the app, and evaluate a separate Gradle-based build/export pipeline for the same source tree. If that route is accepted and reproducible, Chaquopy can be evaluated in that Gradle build, with the existing Java MethodChannel handler changed to start Python and dispatch JSON. Keep CodeAssist as the editor only if it can continue to edit/sync the same source without being expected to build the Chaquopy variant.
- **Recommended immediate route:** continue Python engine development and source-level validation independently, while keeping the Android handshake unavailable. Revisit packaging only after a real Gradle build pipeline and its ABI/artifact delivery are demonstrated.
- Remaining: establish a repeatable Gradle-based Android build route, verify its Flutter/AGP compatibility and ARM64 artifact, measure APK and memory overhead, then implement and verify the Chaquopy-backed native handler. C++ remains separately gated on an actual NDK/FFI build path.
- Do not add Python/C++ dependencies or native source until the toolchain path is demonstrated.

Exit criteria: documented go/no-go decision for Python and C++ integration, with a reproducible packaging path. If one runtime cannot be packaged reliably in this environment, retain its interface and defer deployment rather than destabilizing the app.

### Stage 5A — Python source reader foundation
Implemented initial offline source-analysis foundation in Dart:
- `PythonToken` and token categories represent identifiers, keywords, numbers, strings, comments, operators, delimiters, indentation, newlines, end-of-file, and lexical errors.
- `PythonLexer` scans common Python lexical constructs, tracks source positions, handles indentation transitions, bracket nesting, comments, escaped characters, and single/triple-quoted strings.
- `PythonSourceDocument` holds an in-memory source document and exposes tokenization and basic source metrics.
- `PythonSourceReader` provides a bounded source-analysis entry point (default maximum 1 MiB) and returns token counts and lexical-error counts.
- This component does not execute Python and is not a complete Python grammar/parser. F-strings are currently treated as string tokens; advanced numeric grammar, indentation edge cases, and full Python lexical compatibility remain to be expanded.
- No dependencies were added. Diagnostics for all four new Dart files report no issues. No tests or app build were run, per the agreed workflow.
- Structural extraction is now implemented: `PythonSymbol` represents classes, functions, and import statements with source line, indentation, parent class, decorators, and a declaration signature. `PythonStructureAnalyzer` builds a lightweight index from lexer tokens, including async functions and `from ... import ...` statements.
- `PythonSourceAnalysis` now includes extracted symbols and class/function/import counts.
- Diagnostics for the new symbol/analyzer files and updated reader report no issues. No tests or app build were run.
- Known limits: this is not a complete Python AST; multi-line declarations, complex import grammar, nested function scopes, f-string internals, and full indentation/token edge cases need further work.
- Safe file ingestion is now implemented in `lib/features/python_reader/data/python_file_reader.dart`: callers must provide an explicitly approved root and a file; canonical path containment is enforced, symbolic-link files are rejected, only `.py` files are accepted, reads are capped at 1 MiB by default (including a streaming cap), and UTF-8 decoding is strict.
- The reader is read-only and only passes source text to the existing analyzer; it never executes or modifies Python code. No Android storage permissions or new dependencies were added.
- Android storage access remains intentionally limited: this service can read only files the app process can already access. A system document picker / Storage Access Framework integration is a separate future step; no broad storage permission is assumed.
- Project discovery is implemented in `lib/features/python_reader/data/python_project_indexer.dart`. It recursively indexes Python files under the approved root, sorts entries for deterministic traversal, skips symbolic links and hidden/known generated or dependency directories, and aggregates per-file analyses plus scan errors.
- Default scan bounds: 200 Python files, directory depth 12, and 500 visited directories. The result reports analyzed files, errors, skipped entries, visited directories, aggregate class/function/import counts, total bytes, and whether a scan limit was reached.
- No recursive scan is performed until the caller explicitly invokes `scan()`; no background scanning, source execution, or file modification occurs.
- Project-wide intelligence is implemented in `lib/features/python_reader/domain/python_project_intelligence.dart` and `lib/features/python_reader/data/python_project_analyzer.dart`.
- The analyzer converts indexed `.py` paths into dotted module names, recognizes package `__init__.py` files, and builds a deterministic module map.
- It extracts import references from the structural symbol index and classifies them as resolved local, unresolved local, or external/unknown. Relative imports are checked against project modules; absolute imports are marked unresolved only when their top-level name is already known to belong to the project. This avoids incorrectly flagging ordinary third-party and standard-library imports as missing.
- Import results retain source file, line, original import statement, module name, resolution, and resolved path where available. Aggregate project counts are included.
- This remains static, best-effort analysis based on the lightweight lexer and symbol extractor; it is not Python's full import resolver and does not execute code.
- Diagnostics for the project analyzer and intelligence models report no issues. No tests or app build were run.
- The structural analyzer now groups lexer tokens into logical statements, allowing declarations and imports spanning bracket-continued lines to be indexed as one unit.
- Class and function scopes are tracked by indentation, so nested functions no longer cause the enclosing class context to be lost; methods and imports retain their nearest enclosing class where applicable.
- Multi-line `from ... import (...)` and `import (...)` statements have surrounding parentheses removed from the structural import representation. Imported aliases are stripped when resolving imported module names.
- Declaration signatures now include tokens from the full logical declaration statement, rather than only the first physical line.
- Diagnostics for the updated structural analyzer and project analyzer report no issues. No tests or app build were run.
- Remaining grammar limitations include explicit backslash continuation indentation edge cases, decorators with complex multi-line expressions, full nested lexical scope semantics, conditional/type-checking imports, dynamic imports, and complete Python grammar.
- A directed dependency graph is now implemented in `lib/features/python_reader/domain/python_dependency_graph.dart` and `lib/features/python_reader/data/python_dependency_graph_builder.dart`.
- Graph edges point from the importing module to the resolved local module and retain source path, line, and original import text. Repeated import statements are retained as evidence edges; dependency/dependent counts use distinct neighboring modules.
- The graph reports modules with no incoming or outgoing edges, modules with no dependencies or no dependents, unresolved local-import count, and bounded breadth-first dependency chains.
- Circular dependencies are detected with Tarjan's strongly connected components algorithm. It reports each cyclic component (including self-import loops) rather than enumerating every simple cycle, avoiding combinatorial output.
- Graph output and traversal are deterministic. The builder consumes the existing static project intelligence and never executes Python code.
- Accuracy inherits the existing best-effort import resolver; package/file name collisions and dynamic import behavior remain limitations. Diagnostics are being checked for the new graph files; no tests or app build have been run.
- Static code-understanding models are now implemented in `lib/features/python_reader/domain/python_code_understanding.dart`, with extraction in `lib/features/python_reader/data/python_code_understanding_analyzer.dart`.
- The analyzer inventories class/function declarations, records simple assignment and augmented-assignment sites, and identifies bare and attribute-style call sites with source locations.
- Calls are conservatively classified as locally resolved project declarations, imported-or-external bindings, known builtins/language calls, attribute/dynamic calls, or potential unresolved calls. It does not claim cross-module resolution based only on matching names.
- Potential unresolved calls are review candidates, not proven undefined-name errors. Callable variables, parameters, conditional definitions, wildcard imports, dynamic imports, decorators, and Python lexical-scope rules can affect classification.
- Assignment extraction is syntactic and may include keyword-argument assignments or miss complex destructuring/annotated assignments; it is a candidate write-site index, not full data-flow analysis.
- No tests or app build have been run.
- A first semantic-analysis layer is implemented in `lib/features/python_reader/domain/python_semantic_analysis.dart` and `lib/features/python_reader/data/python_semantic_analyzer.dart`.
- The analyzer extracts function parameters (including basic variadic markers/default-value presence), return statements and whether they appear to return a value, plus simple variable assignment/reference occurrences with source locations and a module/function scope label.
- Method ownership remains available through the existing `PythonSymbol.parentName` class relationship; this semantic layer currently labels parameter/return records by function name and does not yet fully model class-qualified method identity.
- It reports `possible_unresolved_name` candidates only for names read inside a function that have no simple local definition, parameter, recognized import, module-level declaration, or known builtin. These are heuristic review candidates, never confirmed Python errors.
- Limitations: no full lexical/data-flow analysis; `global`/`nonlocal`, closures, comprehensions, exception targets, pattern matching, walrus expressions, destructuring, annotations, dynamic imports, and conditional bindings can affect results. Attribute references are excluded from simple name checks. Assignment/reference pairing is not yet flow-sensitive.
- Diagnostics for both new semantic-analysis files report no issues. No tests or app build have been run.
- The semantic model now exposes class-qualified function names for methods through `className` and `qualifiedFunctionName`; method ownership is sourced from the existing structural symbol's nearest enclosing class.
- Function parameter and return records preserve the owning class where available, while variable occurrences use class-qualified function scope labels to reduce collisions between same-named methods.
- Added heuristic `possible_unused_variable` findings for simple local assignments that have no detected read in the same function scope. Underscore-prefixed names and `_` are intentionally ignored.
- Added separate aggregate counts for potential unresolved names and potential unused variables.
- Import alias parsing now uses whitespace-aware alias splitting.
- These checks remain conservative approximations: control-flow branches, closures, class attributes, nested functions, `global`/`nonlocal`, comprehensions, and dynamic binding can cause false positives or missed findings. An unused assignment may still be intentional (for example, a value retained for debugging or an API side effect); review candidates are not errors.
- Diagnostics for both updated semantic-analysis files report no issues. No tests or app build have been run.
- A cross-file semantic index is now implemented in `lib/features/python_reader/domain/python_cross_file_index.dart` and `lib/features/python_reader/data/python_cross_file_analyzer.dart`.
- The index inventories project declarations with module/path/line and class-qualified names, then scans call sites and attempts import-aware resolution for `from module import name [as alias]` and `import module [as alias]` patterns.
- Recognized imported functions/classes and module-alias function calls can resolve to declarations in other indexed project files. Calls through object attributes, dynamic imports, wildcard imports, runtime monkey-patching, and unresolved external dependencies remain dynamic or unknown.
- Results distinguish resolved declarations, unresolved project targets, imported/external unknown calls, and dynamic attribute calls; source locations and imported aliases are retained.
- Module resolution prefers the explicitly imported project module before using a resolved child path, preventing a `from package import member` import from being incorrectly treated as a call into the child module.
- Diagnostics for both cross-file index files report no issues. No tests or app build have been run.

Object/type-flow analysis is now implemented in `lib/features/python_reader/domain/python_object_flow.dart` and `lib/features/python_reader/data/python_object_flow_analyzer.dart`.
- The analyzer recognizes simple local class construction assignments (for example, `worker = Worker()`) and statically imported class aliases, recording inferred variable-to-class bindings with source locations and heuristic confidence.
- It recognizes method calls on variables whose class was inferred from a constructor assignment, then resolves the method against indexed class methods.
- It also attempts to resolve `self.method()` calls using the nearest preceding method declaration and its owning class.
- Calls are classified as resolved methods, unresolved methods on a known inferred class, or calls with an unknown receiver.
- This is a deliberately small static approximation, not Python type inference.
- Object bindings and method calls are now processed in token source order. A later assignment no longer retroactively changes the inferred type used for an earlier call.
- Reassignment first invalidates the prior inferred type; a recognized constructor assignment can establish a new type, while a simple alias assignment can copy a type known at that point.
- Added conservative same-module factory-return inference: when a function contains a direct `return ClassName()`, an assignment such as `worker = make_worker()` can inherit that class type and support subsequent method resolution.
- Factory inference is static and heuristic. It supports direct constructor returns and simple local constructor/alias returns, plus resolved cross-file factory imports described below. Conditional/multiple return paths, returned parameters, annotated types, and nested-scope precision are not established.
- Added bounded parameter propagation for unambiguous same-file top-level functions: a parameter can inherit a type when a module-level call passes a previously inferred object variable as a simple positional argument. Function-body method calls can then use that inferred parameter type.
- Parameter propagation deliberately excludes keyword arguments, complex expressions, methods, nested functions, cross-file calls, and control-flow-sensitive argument inference. It is a heuristic, not a proof of runtime type.
- Factory return inference now also follows a simple locally constructed variable returned by an unambiguous same-file top-level function (for example, `def make(): worker = Worker(); return worker`). Straight-line local constructor assignments and simple local aliases are considered in source order; the resulting factory type can then be used by a caller assignment.
- Factory inference remains deliberately conservative: conditional or multiple return paths, branch/loop flow, nested functions, imported or cross-file factories, parameters returned unchanged, and complex expressions are not inferred. Unknown returns remain unknown rather than inheriting a stale type.
- Cross-file factory return propagation is now supported for resolved local imports. A consumer can infer the result of `from module import make_factory` (including a simple alias) or an explicitly aliased module call such as `import module as mod; item = mod.make_factory()`, provided the target module contains an unambiguous factory recognized by this analyzer.
- Cross-file propagation reuses the target module's static factory result; it does not execute imports or Python code. Unresolved imports, ambiguous module/function names, implicit package-root aliases, dynamic imports, and conditional/multiple return paths remain unknown.
- Added conservative cross-file parameter propagation for direct `from local_module import function` calls at module scope. A simple object variable passed positionally can seed the imported function's parameter type in its defining module, including when the object was constructed from a locally imported class or factory.
- Cross-file parameter propagation requires a uniquely indexed top-level target function, a resolved local import, simple variable arguments, and an object type already known at the call site. It supports both direct imports (\`from module import process\`) and explicitly aliased module imports (\`import module as mod; mod.process(worker)\`). Positional arguments map in declaration order; named keyword arguments map by parameter name, including mixed positional/keyword calls when unambiguous. Complex expressions, starred argument expansion, methods, nested functions, control-flow joins, implicit package-root aliases, and ambiguous declarations remain unsupported; inferred types remain heuristic evidence, not runtime guarantees.

- Cross-file returned-parameter propagation is now supported for simple identity-style functions. If a resolved imported top-level function receives a known object variable and every simple return in that function returns the same inferred parameter type, the call result can inherit that type. Both direct imports and explicit module aliases are supported, including keyword arguments at the call site.
- This return inference rejects nested function bodies, non-identifier return expressions, unknown return variables, and conflicting return types observed across call sites. It does not yet model branch-sensitive returns, `None`/exception paths, overloads, generic type variables, or call-specific polymorphic results; ambiguous cases remain unresolved.
- Cross-file return knowledge now propagates through bounded repeated project passes (at most the number of indexed files). A module can use a previously established imported-function return type when assigning a call result, and that inferred object can seed a later cross-module call. This supports simple staged chains without depending on file enumeration order.
- The bounded propagation is still limited to the analyzer's recognized module-level call/assignment patterns. It now also recognizes a narrow wrapper body that returns a direct call to a locally imported helper with one simple parameter argument, when that helper returns the corresponding parameter unchanged. This lets a wrapper transfer a caller's known object type through one imported helper; repeated project passes can then carry the resulting type into later modules.
- Wrapper-return validation now requires every detected return in the target function to use the same simple imported-helper call and the same single identifier argument. Bare returns, additional return expressions, differing helper calls/arguments, trailing expressions, and nested function bodies invalidate this inference rather than allowing the first matching return to dominate.
- This is still not complete control-flow analysis: it cannot prove branch reachability, account for exceptions or implicit None paths, or interpret try/finally, generators, or complex expressions. The stricter rule reduces unsafe positive inferences but does not make the lightweight token scan equivalent to Python's AST or runtime semantics.
- Nested call expressions, module-qualified helper calls inside function bodies, multiple helper arguments, recursion, and arbitrary interprocedural data flow remain unsupported. Unresolved or ambiguous chains remain unknown.

- Assignments to unrecognized values deliberately clear the previous inferred class instead of retaining stale information.
- This improves local straight-line flow only. Branches, loops, exceptions, function boundaries, parameter/return propagation, and Python's full scope rules are still not modeled. Reassignment, branch-sensitive flow, parameters/return types, inheritance, descriptors, factories, containers, dynamic imports, nested-scope boundaries, and arbitrary attribute chains are not modeled. The `self` owner heuristic can be ambiguous in complex nested scopes. Confidence values are heuristic indicators, not calibrated probabilities.
- No Python source is executed or modified. No dependencies were added. Dart diagnostics for the two new files report no issues; no tests or app build were run.

Exit criteria: SYNAPSE can ingest bounded Python source, produce position-aware tokens, report lexical errors, and never execute the source.

### Stage 6 — Python research engine
In progress — package foundation and domain contracts created:
- Added a portable source package under `python_engine/synapse_engine`, with no Android-specific assumptions in its core.
- Added package metadata targeting Python 3.10+ with no runtime dependencies; the package currently uses only the Python standard library.
- Added immutable validated contracts for bounded research requests, research questions, hypotheses, evidence, and structured research results.
- Question and hypothesis states are explicit enums; evidence records preserve source kind/reference, relation to a hypothesis, reliability estimate, collection time, and methodology notes. Research questions can retain references to the knowledge observations that motivated them.
- Request contracts enforce maximum step and time budgets. Confidence, priority, and reliability values are range-checked.
- Added `AutonomousQuestionGenerator`: a deterministic offline curiosity baseline that proposes questions from unverified/needs-review records, low-confidence claims, known limitations, and active objectives.
- The generator ranks proposals using transparent heuristics, deduplicates normalized prompts, preserves source observation IDs, and caps the number of returned questions. It does not assert claims are false, search the internet, or call a language model.
- Added `HypothesisGenerator`: creates bounded competing candidate explanations for verification questions, known limitations, and objectives. Each candidate includes a rationale, testable prediction, and discriminating test; all begin in proposed status with deliberately low confidence.
- Hypothesis templates are explicit heuristics, not semantic reasoning. They must be evaluated against evidence, and domain-specific/model-generated candidate strategies remain future work.
- Added `EvidenceEvaluator` and immutable `EvidenceAssessment`: compares support/refutation using recorded reliability weights, deduplicates repeated evidence by normalized source reference, and requires a configurable minimum number of independent references before recommending supported/contradicted status.
- The evidence-balance score is explicitly not a probability. Source-reference uniqueness is only an approximation of independence, neutral evidence cannot prove a claim, and evaluation never mutates hypothesis status or confidence.
- The Python package does not access SQLite, perform network access, execute submitted source code, or modify the Android application. Flutter/Dart remains responsible for persistence, permissions, scheduling, and host/runtime integration.
- The package is source-only. Python embedding and Android deployment remain deferred until Stage 5 feasibility is passed.
- Added `ResearchCycleController` as the first bounded orchestration pass: supplied knowledge observations produce questions, questions produce two competing hypotheses each, and only caller-supplied evidence is assessed. The immutable report preserves questions, hypotheses, assessments, step usage, and explicit limitations.
- The controller caps observations at 1,000, evidence items at 5,000, and generated questions at 20. Its operation-step budget reserves one step for question generation and three steps per question (hypothesis generation plus two evidence assessments). Requests too small for one complete question return an explicit insufficient-budget report.
- If no question is generated from supplied observations, the controller creates one transparent fallback question from the explicit research objective. This is not evidence and does not imply the objective is achievable.
- The controller is offline and read-only. It does not fetch sources, run experiments, fabricate evidence, persist state, or enforce the wall-clock budget; those remain host/runtime responsibilities.
- Added `ResearchCycleCheckpoint` and `ResearchCheckpointPhase` in `research_checkpoint.py`. The immutable checkpoint envelope carries schema version, checkpoint/request IDs, phase, progress counters, timezone-aware creation/update timestamps, and canonical JSON state.
- Checkpoints support JSON serialization/restoration, reject malformed payloads and unknown/missing top-level fields, reject non-finite JSON values, and enforce a 1 MiB size ceiling. The host remains responsible for durable storage.
- Added `ResearchCycleSession` as an incremental in-memory state machine. Each `advance()` performs at most one bounded operation: generate questions, generate a question's competing hypotheses, or assess one hypothesis against host-supplied evidence.
- Added explicit running, paused, completed, insufficient-budget, and cancelled states; pause/resume/cancel are only applied between operations. An immutable snapshot exposes progress counters and the current phase.
- Terminal reports retain partial work after cancellation and distinguish cancellation from successful completion. The existing synchronous `ResearchCycleController.run()` remains available for compatibility.
- Connected `ResearchCycleSession.to_checkpoint()` and `ResearchCycleSession.from_checkpoint()` to the versioned checkpoint envelope. The serialized state includes the validated request, supplied observations/evidence, generated questions/hypotheses, assessments, phase/status, progress indices, step count, and limitations.
- Restore validates the embedded data contracts, request identity, collection limits, progress counters, assessment-to-hypothesis correspondence, phase consistency, completion flag, and checkpoint envelope metadata. Restored active sessions enter the paused state and require explicit host resume.
- The checkpoint JSON is still persisted by the host; the Python engine performs no file/database I/O. The envelope retains its 1 MiB ceiling, so oversized sessions fail explicitly rather than being truncated.
- Hardened recovery with phase-specific invariants for question generation, hypothesis generation, evidence assessment, candidate ownership, and assessed-candidate cursor alignment. Prior candidate state is cleared when a question's assessment stage completes, keeping subsequent checkpoints unambiguous.
- Added an optional caller-controlled staleness policy to `from_checkpoint(now=..., max_age=...)`. It requires an aware timestamp and non-negative `timedelta`, rejects future-dated checkpoints, and rejects checkpoints older than the supplied maximum age. No implicit clock or expiry policy is imposed when these arguments are omitted.
- No background scheduler, network access, automatic persistence, experiments, or wall-clock deadline enforcement was added.
- Focused Python regression tests are now scaffolded under `python_engine/tests/test_runtime_adapter.py` for duplicate JSON keys at envelope and nested-payload levels, plus non-finite JSON constants. Per the user's instruction, no tests or app builds will be run until all implementation phases are complete.
- Hardened `ResearchSessionRuntimeAdapter.handle_json`: duplicate object keys are rejected during JSON decoding, non-standard NaN/Infinity constants are rejected, parser error text is bounded, and serialized responses are checked against the same 2 MiB message ceiling with a structured `RESPONSE_TOO_LARGE` fallback. This closes ambiguity and response-size gaps at the Python protocol boundary. These changes are source-level only and have not been executed.
- Added `ExperimentDesign` and `ExperimentDesigner` in `python_engine/synapse_engine/experiment_designer.py`. The deterministic designer turns a hypothesis into a reviewable plan skeleton with candidate variables, controls, procedure, support/refutation criteria, confounders, safety constraints, and reproducibility requirements.
- Every generated plan requires human approval and explicitly avoids authorizing experiments involving people, animals, hazardous materials, financial transactions, external accounts, or production systems. The designer does not execute experiments, gather data, or claim that a plan is scientifically validated.
- Exported `ExperimentDesign` and `ExperimentDesigner` from the Python package. Source diagnostics are clean; no Python tests or Android build were run.
- Added the Dart-side `ResearchCheckpointRecord` model and `ResearchCheckpointRepository` at `lib/shared/models/research_checkpoint_record.dart` and `lib/features/research/data/research_checkpoint_repository.dart`.
- The repository accepts the Python checkpoint JSON envelope, validates its exact field set, schema version, phase, counters, timestamps, state object, completed-state flag, and 1 MiB UTF-8 size ceiling before writing.
- Checkpoints are stored in a dedicated SQLite `research_checkpoints` table with an index for request history. Schema version 5 adds the table through a non-destructive migration; fresh databases create it directly.
- Repository operations support save, lookup by checkpoint ID, listing by request ID, and deletion. Re-saving an ID cannot change its request owner or overwrite a newer timestamp with older progress.
- This is the durable Dart/SQLite storage boundary only. It does not yet invoke Python, automatically checkpoint active sessions, or restore sessions on app startup.
- Added `ResearchSessionPersistenceService` at `lib/features/research/domain/research_session_persistence_service.dart` to coordinate checkpoint saves, lookup, history listing, deletion, and newest-checkpoint selection for recovery.
- Recovery selection optionally enforces a caller-supplied age policy, rejects future-dated checkpoints, and requires `now` and `maxAge` to be supplied together. No default expiry is imposed.
- The service returns the validated JSON envelope; Python's `ResearchCycleSession.from_checkpoint()` remains responsible for validating internal session state and restoring active sessions as paused. The host must explicitly resume.
- This is a host-side persistence/recovery API, not automatic periodic checkpointing: no active Python session can currently be invoked because Python runtime embedding remains deferred by Stage 5.
- Added `ResearchRuntimeSessionController` at `lib/features/research/domain/research_runtime_session_controller.dart`. It routes start, advance, pause, explicit resume, cancel, and recovery operations to a caller-selected runtime ID through `RuntimeOrchestrator`.
- Successful state-changing operations must return `result.checkpoint_json`; the controller validates the envelope's session/request identity and persists it through `ResearchSessionPersistenceService` before returning success. Missing, malformed, mismatched, or unpersistable checkpoints become structured failures.
- Recovery loads the newest saved checkpoint, optionally applies the existing staleness policy, and sends it to the selected runtime's restore operation. Restore does not auto-resume; resume is a separate explicit operation.
- Defined the target operation names and payload/result contract in `python_engine/README.md`. These are protocol requirements for a future adapter, not implemented Python endpoints.
- The fake runtime does not implement research session operations, and no real Python runtime is registered. This controller is integration scaffolding only; it does not yet execute research cycles.
- Dart diagnostics for the new controller report no issues. No tests or app build were run.
- Added `python_engine/synapse_engine/runtime_adapter.py` with `ResearchSessionRuntimeAdapter`, a transport-neutral implementation of the six version-1 research session operations: start, advance, pause, resume, cancel, and restore.
- The adapter validates the protocol envelope, operation payloads, session identity, ISO-8601 timestamps, observations, evidence enums/contracts, and bounded JSON input. It returns structured protocol errors rather than leaking exceptions through the boundary.
- Every successful state transition returns a full checkpoint envelope and a progress snapshot; terminal sessions also return structured questions, hypotheses, assessments, and limitations. Restore uses `ResearchCycleSession.from_checkpoint()`, which restores active sessions paused.
- In-memory sessions are capped at 32. At capacity, only a terminal session may be evicted; active sessions are never discarded by the adapter. The host must persist every returned checkpoint.
- Exported `ResearchSessionRuntimeAdapter` from the Python package.
- Corrected the Dart start payload to include the stable `session_id`.
- Resolved a protocol-size mismatch: the Dart runtime gateway and Python adapter now allow bounded 2 MiB protocol messages so a checkpoint up to the existing 1 MiB limit can be returned inside a response. Runtime string limit is 1 MiB; checkpoint limit remains unchanged.
- Updated the Python README with the implemented adapter behavior and host/runtime boundary.
- Diagnostics for the Python adapter, package exports, Dart session controller, and Dart payload validator report no issues. No tests or app build were run.
- The adapter is Python source code only. It is not yet invoked from Android; Stage 5 native-runtime feasibility and actual runtime registration remain unresolved.

- Implement research task execution, question generation, hypothesis lifecycle, evidence analysis, and structured outputs.
- Keep all research writes behind validated host contracts initially.
- Add cancellation, checkpoints, bounded resource use, and resumability.
- Establish offline-capable baseline workflows before optional network research.
- Integrate into Android only using the Stage 5 verified approach.

Exit criteria: Python completes a bounded research task, returns a validated result, and can resume from a persisted checkpoint.

### Stage 7 — C++ computational engine
In progress — reference behavior defined; native equivalence and performance verification pending.
- Selected vector statistics and dot product as candidate numerical workloads already represented in the C++ ABI.
- Added the dependency-free Python reference module at `python_engine/synapse_engine/numerical_reference.py`, defining input validation, Welford vector statistics, equal-length dot products, and explicit overflow behavior.
- Added `python_engine/tests/test_numerical_reference.py` with seven regression cases for known results, single-value statistics, empty/non-finite input, vector length mismatch, and overflow.
- Documented floating-point tolerance and a reproducible multi-size benchmark protocol in `cpp_engine/README.md`. Benchmark execution and C++ compilation are deferred until the all-phases verification window, per user instruction.
- The existing C++ ABI and Dart FFI adapter remain source-only; no native library packaging or runtime activation is claimed.
- Added Dart FFI bindings for `synapse_vector_stats` and `synapse_dot_product` in `lib/core/runtime/cpp_compute_service.dart`, including a Dart result model, ABI-sized pointer/count mappings, finite/non-empty/equal-length validation, a one-million-element cap, native status translation, output validation, and deterministic native-buffer cleanup.
- The FFI adapter resolves `malloc`/`free` from Android's C runtime only after the native library and ABI version are confirmed. This is source-level wiring only; the native symbols have not been loaded or called on-device.
- Added a shared one-million-element vector limit to the C ABI and Python reference, matching the existing Dart FFI guard. Oversized requests are rejected before native iteration or Python sequence materialization.
- Added optional native contract-test source at `cpp_engine/tests/synapse_compute_contract_test.cpp` and an opt-in CMake target (`SYNAPSE_BUILD_CONTRACT_TESTS`, default OFF). It covers ABI version, known numerical outputs, invalid pointers/counts, vector-size limits, non-finite input, multiplication/accumulation overflow, intermediate statistics overflow, and output preservation. The test target has not been built or run.
- Tightened C++ dot-product overflow handling to reject a non-finite multiplication result before accumulation, matching the Python reference's explicit product check.
- Added explicit C ABI export annotations and configured hidden-by-default C++ symbol visibility in CMake. Only the declared ABI entry points are intended to remain visible to Dart FFI; this packaging-readiness change has not been compiled or inspected in a shared-library symbol table.
- Added C++ compile-time ABI layout assertions for `SynapseVectorStats` (standard layout, pointer-sized count, field offsets/alignment, and total size) and the 32-bit status enum expected by Dart FFI. These assertions are source-level safeguards and have not been compiled on any target ABI.
- Hardened Dart FFI initialization: concurrent callers share one in-flight load attempt; the service exposes an explicit `initializing` state; resolved compute/libc library handles are retained for the lifetime of the bindings; availability requires both retained handles; and failed attempts clear handles and remain retryable. Native buffer allocation now rejects invalid sizes and reports requested byte counts on allocation failure. These changes are source-level only and have not been run or diagnosed.
- Expanded Python reference regression coverage to nine cases, including dot-product accumulation overflow and vector-statistics intermediate overflow. These tests remain unexecuted.
- Remaining: review numerical edge-case parity, integrate CMake/NDK through the verified exported Gradle route, then benchmark and compare results after all phases are implemented.

- Select one genuinely performance-sensitive workload.
- Implement a reference algorithm in a higher-level language first.
- Benchmark before optimizing.
- Implement the native version with a narrow, versioned C ABI.
- Integrate through Dart FFI for supported Android ABIs.
- Validate inputs, outputs, errors, and library-load failures.

Exit criteria: C++ produces equivalent validated results and demonstrates a measured performance or resource benefit.

### Stage 8 — Knowledge, evidence, and scientific discovery
In progress — knowledge-graph relationship persistence foundation added:
- Added `KnowledgeEdge` at `lib/shared/models/knowledge_edge.dart` as a typed model for directed relationships between existing knowledge nodes. Confidence is explicitly an assessment, not proof.
- Added `KnowledgeEdgeRepository` at `lib/features/knowledge/data/knowledge_edge_repository.dart`. It validates identifiers, relation labels, finite confidence bounds, rejects self-links, verifies both endpoints inside a SQLite transaction, prevents duplicate directed relationships of the same type, supports bounded incident-edge lookup, and deletes individual edges.
- Reuses the existing `knowledge_edges` table; no schema migration or new dependency was introduced.
- No automatic relationship inference or claim verification is implied. Evidence provenance, independent-source grouping, contradiction analysis, and synthesis integration remain to be implemented.
- Tests have not been run, per the instruction to defer all testing and builds until every implementation phase is complete.

Remaining:
- Added `ResearchEvidenceRepository` at `lib/features/research/data/research_evidence_repository.dart`. It persists evidence source metadata, summary, source type, author, publication/retrieval timestamps, and a separately serialized assessment. It supports lookup by ID, listing, and hypothesis-scoped retrieval.
- Assessment updates modify only `assessment_json`; source metadata and captured summary/reference are not rewritten by that operation.
- Added SQLite schema version 7 with additive migration columns for evidence provenance and assessment data. Fresh database creation includes the same columns. Existing records are preserved; legacy titles and retrieval timestamps are backfilled from their prior description and creation timestamp.
- The repository reuses the existing evidence table and foreign-key links to hypotheses/experiments. No new dependency was added.
- Added `EvidenceCorroborationAnalyzer` at `lib/features/research/domain/evidence_corroboration_analyzer.dart`. It normalizes DOI/URL references, removes common tracking parameters, groups exact-source duplicates, flags highly similar titles across distinct references for review, and reports records without traceable references.
- The analyzer is deterministic and offline. It deliberately reports distinct references rather than claiming independent confirmations; distinct URLs and similar titles alone cannot establish shared or independent underlying research.
- Added `test/evidence_corroboration_analyzer_test.dart` for URL tracking normalization, DOI normalization, possible syndication flags, conservative distinct-reference counts, and missing provenance. The test file is authored but not executed.
- No tests, diagnostics, or builds have been run; defer verification until all implementation phases are complete.

- Added `EvidenceContradiction` at `lib/shared/models/evidence_contradiction.dart` and `EvidenceContradictionRepository` at `lib/features/research/data/evidence_contradiction_repository.dart`. A contradiction links two distinct, existing evidence records and can optionally attach to an existing knowledge claim.
- Contradiction records preserve both original evidence IDs and sources; creation does not choose a winner or rewrite evidence. Review state supports `open`, `contested`, and `resolved`; resolution requires an explanatory note.
- Added SQLite schema version 8 with a dedicated `evidence_contradictions` table, foreign keys to both evidence records and the optional knowledge node, status/self-link constraints, and lookup indexes. Existing evidence is not modified by this migration.
- Added `test/evidence_contradiction_test.dart` for model round-trip and invalid-status handling. Tests are authored but not executed.
- No tests, diagnostics, or builds have been run; defer verification until all implementation phases are complete.

Completed source-level synthesis persistence foundation:
- Added `ResearchSynthesisRecord` at `lib/shared/models/research_synthesis_record.dart` and `ResearchSynthesisRepository` at `lib/features/research/data/research_synthesis_repository.dart`.
- Each saved synthesis is append-only and records its research session ID, optional checkpoint, optional knowledge claim, synthesis method version, the complete synthesis output, and a bounded JSON snapshot of the exact evidence rows, hypothesis rows, and contradiction rows used at creation time.
- The repository validates the synthesis payload, verifies referenced evidence and hypotheses exist, checks optional checkpoint/session and knowledge-claim links, and requires both sides of every cited contradiction to be included in the conclusion evidence trail.
- Evidence source metadata and assessment JSON are copied into the snapshot. Later assessment changes therefore do not silently rewrite the historical synthesis basis.
- Revisions are represented by a new synthesis record with an optional `supersedes_id`; prior records are not updated in place. No automatic truth selection or contradiction resolution is performed.
- Added SQLite schema version 9 with `research_syntheses`, lookup indexes, and nullable foreign keys to checkpoint, knowledge claim, and superseded synthesis.
- Added `test/research_synthesis_record_test.dart` for snapshot round-trip and malformed JSON handling. Tests are authored but not executed.
- No tests, diagnostics, builds, or app runs have been performed.

Evidence-backed claim review implemented at source level:
- Added `KnowledgeClaimReview` at `lib/shared/models/knowledge_claim_review.dart` and `KnowledgeClaimReviewRepository` at `lib/features/knowledge/data/knowledge_claim_review_repository.dart`.
- Claim status transitions are explicit and recorded with a supplied reviewer label (not authenticated identity), rationale, prior/new status, rules version, synthesis ID, and evidence/contradiction ID snapshots.
- `supported` and `verified` require a synthesis explicitly linked to the claim, a traceable evidence snapshot, a supported conclusion, and at least one cited evidence assessment marked `supports`.
- `verified` additionally requires at least two distinct supporting source references and no unresolved contradictions linked to the claim. Distinct references are not treated as proof of independent research.
- `contested` requires at least one unresolved contradiction linked to the claim. A claim cannot be moved to supported/verified while linked contradictions remain open or contested.
- The reviewer must explicitly invoke the repository; no autonomous status promotion occurs. Confidence scores alone are not used as verification criteria.
- Ordinary `KnowledgeRepository.create` only permits new claims to begin as `unverified`/`proposed`; `KnowledgeRepository.update` rejects status changes, ensuring status transitions use the audited review repository.
- Claim deletion is restricted after review history exists so immutable audit events are not silently cascade-deleted.
- Added `test/knowledge_claim_review_test.dart` for review-record serialization and invalid persisted data. Tests are authored but not executed.
- SQLite schema version 10 provides append-only review events and database triggers that reject event updates/deletes.
- No tests, diagnostics, builds, or app runs have been performed.

Remaining:
- Added `ResearchReproducibilityReview` and `ResearchReproducibilityReviewRepository` at `lib/shared/models/research_reproducibility_review.dart` and `lib/features/research/data/research_reproducibility_review_repository.dart`.
- The repository compares an immutable synthesis snapshot with explicitly supplied later evidence and contradiction records. It records missing/added evidence, changed assessments, changed source provenance, missing/added contradictions, and changed contradiction status/description.
- Outcomes are `unchanged`, `changed`, `incomplete`, or `inconclusive`; an unchanged input comparison is not proof of independent scientific reproduction.
- Each comparison is appended to `research_reproducibility_reviews`; schema version 11 adds the table, index, and immutable update/delete triggers. Original synthesis records and snapshots are never overwritten.
- Added `test/research_reproducibility_review_test.dart` for serialization, invalid outcome, and malformed JSON cases. Tests remain unexecuted.
- Claim-review promotion now requires a completed synthesis for supported/verified decisions and uses assessments/provenance from the immutable synthesis snapshot. Contested review events capture all unresolved contradictions linked to the claim.
- No tests, diagnostics, builds, migrations, or app runs have been executed; verification remains deferred until all implementation phases are complete.

Research-to-knowledge-graph provenance links added:
- Added `KnowledgeClaimEvidenceLink` at `lib/shared/models/knowledge_claim_evidence_link.dart` and `KnowledgeClaimEvidenceLinkRepository` at `lib/features/knowledge/data/knowledge_claim_evidence_link_repository.dart`.
- SQLite schema version 12 adds `knowledge_claim_evidence_links`, a typed join table connecting a knowledge claim to each evidence item cited by a persisted synthesis conclusion. Schema version 13 adds `knowledge_claim_hypothesis_links`, connecting claims to hypotheses explicitly evaluated by synthesis conclusions.
- Links retain synthesis and conclusion IDs and distinguish `supports`, `refutes`, `qualifies`, and `unresolved` relationships.
- The repository validates claim and synthesis existence, conclusion structure, evidence membership in the immutable synthesis snapshot, and continued evidence-record existence. Repeated link requests are idempotent.
- Link history is append-only with database triggers preventing update/delete. Creating provenance links never changes claim verification status.
- Hypotheses remain distinct research records; this layer does not pretend they are knowledge nodes. A future explicit hypothesis-to-claim mapping can be added without conflating entity types.
- Added `test/knowledge_claim_evidence_link_test.dart` for model round-trip and invalid relation handling. It is authored but not executed.
- No migration, diagnostics, tests, builds, or app runs have been executed.
- Contradiction propagation is now implemented at repository level: claim conflict lookup includes contradictions attached directly to a claim or indirectly through either linked evidence endpoint. Claim reviews validate supplied contradiction IDs against this derived set and persist the full known contradiction set, including resolved conflicts, in each immutable review event.
- `contested` requires at least one open/contested conflict; `supported` and `verified` remain blocked while any directly or indirectly linked conflict is unresolved. Resolving a contradiction does not erase its record or prior review snapshots. No schema change was required.
- Corrected the supported-conclusion evidence set's lexical scope in `KnowledgeClaimReviewRepository` so the promotion gate can access it. Source-level only; no diagnostics or tests were run.

Exit criteria: knowledge claims and relationships retain traceable evidence provenance, conflicting evidence remains visible, and conclusions can be reproduced from their recorded inputs.

### Stage 9 — Autonomous curiosity and research cycles
- Generate research questions from gaps, contradictions, uncertainty, and cross-domain links.
- Prioritize by expected value, feasibility, novelty, and resource cost.
- Execute bounded research cycles through Python.
- Persist progress and resume interrupted work.
- Require evidence-based review before promoting conclusions.

### Stage 10 — Intelligence evaluation
- Add benchmarks, adversarial cases, regression tests, calibration, and capability tracking.
- Track performance over time without optimizing solely for self-generated tests.
- Use independent reviewers/models only when configured and permitted.

### Stage 11 — Self-healing and controlled self-evolution
- Monitor errors and runtime health.
- Diagnose root causes and propose isolated repairs.
- Test repairs before application; retain rollback.
- Require approval for protected architecture changes and irreversible actions.
- Evaluate proposed new modules against baselines before integration.

### Stage 12 — Internet, collaboration, and Android autonomy
- Add optional web research and external model collaboration with cost/permission controls.
- Implement Android-compatible scheduled work and resource-aware pause/resume.
- Respect battery, memory, thermal state, network availability, and OS background limits.
- Maintain offline operation for core memory, task management, and local reasoning.

## Current milestone

Stage 3A implementation is complete: the idempotent bootstrap is called during app startup and Dart diagnostics are clean. Runtime execution of the bootstrap still awaits the next meaningful app run.

Stage 4 runtime contracts and the Dart/Android MethodChannel handshake are implemented at source level. The native handshake correctly reports Python unavailable until an interpreter is packaged. Stage 5 feasibility review found that the active CodeAssist-native build does not execute arbitrary Gradle plugins, so Chaquopy cannot be added as a normal plugin in this build. A separate packaging route is now identified: CodeAssist can export the native project as a conventional Gradle project ZIP, which can be built on CI without changing the CodeAssist working tree. Chaquopy 17.2 is a candidate only after the export's AGP/Gradle/Flutter versions are inspected. See `GRADLE_BUILD_MIGRATION.md` for the intake checklist and staged CI plan. No CI workflow or Chaquopy configuration has been added yet because the export ZIP and repository target are not available. Keep the Python engine source-only and do not add Python/C++ runtime dependencies or native libraries to the active CodeAssist project yet.