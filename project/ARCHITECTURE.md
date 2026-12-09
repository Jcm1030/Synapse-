# SYNAPSE Unified Application Architecture

SYNAPSE is one Android application. Flutter/Dart is the application shell and
central coordinator; Python and C++ are internal engines, not separate apps.

## Runtime layers

1. **Flutter application** — interface, navigation, permissions, lifecycle.
2. **SYNAPSE Core (Dart)** — engine catalog, runtime registry, task routing,
   protocol validation, health monitoring, and service coordination.
3. **Python Intelligence Engine** — research planning, evidence evaluation,
   hypothesis workflows, and project analysis.
4. **C++ Computational Engine** — native numerical and performance-sensitive
   algorithms exposed through a stable C ABI.
5. **Unified local storage** — SQLite owned by the Dart application. Engines
   receive bounded inputs and return structured outputs; they do not open the
   application database directly.
6. **Optional cloud services** — supplemental capabilities when configured
   and approved. Core application data remains local-first.

## Engine integration rule

Every engine must implement or adapt to the versioned language-neutral
SYNAPSE runtime contract. Engine source code is not equivalent to a packaged
runtime. The application must report an engine as ready only after a real
runtime gateway has initialized successfully.

## Self-healing and integrity

The self-healing service registers explicit health probes for components.
Failures are recorded in the local system_incidents table. A component may
provide a safe recovery callback; recovery is attempted at most once per
inspection and is subject to a per-component cooldown. Recovery is verified
by rerunning the health probe.

Self-healing does not silently rewrite application code, delete user data,
modify the database schema, or install updates. Risky repairs require explicit
approval and a recoverable backup.

## Current integration truth

- Dart application core and runtime protocol abstractions exist.
- Python research engine source and a loopback bridge exist, but the current
  bridge requires a separately launched host and is not an all-in-one packaged
  Android runtime.
- The C++ computational library has source, C ABI, CMake configuration, and
  a Dart FFI adapter for its scalar operations. It has not been compiled or
  linked into the APK; native calls remain unavailable until packaging is done.
- The self-healing foundation monitors the local database and records incidents.
  Additional engine, storage-integrity, task, and memory probes remain to be
  registered.
- No claim of successful native Python/C++ execution should be made until
  Android packaging and runtime integration are verified.

## Design constraints

- One app, one navigation system, one application-owned SQLite database.
- No engine directly owns user-facing UI or persistent application storage.
- Bounded messages, explicit permissions, structured errors, and traceable
  recovery actions.
- Local operation wherever the capability permits; cloud access is optional.
