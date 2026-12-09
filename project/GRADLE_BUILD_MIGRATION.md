# SYNAPSE Gradle Build Migration

Status: Export pipeline identified; export artifact not yet available
Date: 2026-12-08

## Goal

Keep CodeAssist on Android as the day-to-day editor while using a conventional Gradle build on a CI runner to package the same Flutter/Android source tree with an embedded Python runtime. Do not replace the working CodeAssist-native project or add build-only plugins to its native module model.

## Verified facts

- CodeAssist supports exporting a native project as a Gradle project ZIP from its project export/share screen.
- The export is generated from the CodeAssist workspace model and module metadata. It includes Gradle settings and module build scripts, a Gradle wrapper properties file, source files, and a `GRADLE-EXPORT.md` report.
- The documented exporter does not include the Gradle wrapper launch scripts. The CI job must install/provision Gradle itself or generate wrapper scripts in the exported copy.
- CodeAssist's own build engine is not Gradle and does not execute arbitrary Gradle plugins. The exported project is the correct place to add Gradle-only build logic.
- Chaquopy 17.2 supports AGP 7.3–9.5 and minSdk 24+. SYNAPSE currently declares minSdk 26, but the exported AGP and Gradle versions must be checked before choosing the plugin.
- Chaquopy can be used with Flutter when the Android build files can be edited and Java methods can be called. The native MethodChannel already defines the intended boundary.
- Chaquopy's Python interpreter is a native component. The final build must explicitly select Android ABIs; start with `arm64-v8a` for the user's ARM64 device, and add other ABIs only when required and build-tested.

## Separation of concerns

1. **CodeAssist working tree:** remains the source-editing project and continues using its existing native build. Do not put Chaquopy plugin declarations into `android/app/module.toml`.
2. **Gradle export:** generated snapshot used for CI/packaging. Add Chaquopy and Gradle-only files only to this exported copy or its dedicated Git branch.
3. **CI build:** checks out the exported Gradle project, provisions Java, Android SDK, Flutter SDK, and Gradle, then builds a debug APK first. Release signing is a later separate task.
4. **Runtime handshake:** keep `probe` returning unavailable until the embedded interpreter actually starts successfully. Only then implement `open` and `exchange` by dispatching JSON requests to `ResearchSessionRuntimeAdapter`.
5. **Source synchronization:** after any successful Gradle-only changes, keep a clear record of which files are packaging-specific. Never copy generated Gradle files back into the CodeAssist-native project unless they are intentionally supported there.

## Export intake checklist

When the export ZIP becomes available, inspect these before changing anything:

- `GRADLE-EXPORT.md` and any warnings about omitted dependencies or build features.
- `settings.gradle` or `settings.gradle.kts`.
- Root and app `build.gradle` / `build.gradle.kts`.
- `gradle/wrapper/gradle-wrapper.properties` and whether wrapper JAR/scripts exist.
- `gradle.properties`.
- Exported `pubspec.yaml`, Flutter module layout, Android manifest and Java MainActivity.
- Exact AGP, Kotlin, Gradle, Java, Flutter and compile/min SDK versions.
- Whether the exporter preserved the existing Flutter source/module relationship and plugin-generated dependencies.

Do not guess or overwrite versions before inspecting the export.

## Planned CI sequence

1. Import/export smoke check: validate the unmodified Gradle export builds first, without Chaquopy. This proves the exported baseline independently.
2. Pin the matching Flutter and Java toolchains; provision a compatible Gradle distribution on the CI runner.
3. Add Chaquopy 17.2 only if the exported AGP version is within its supported range; otherwise select a documented compatible Chaquopy release or update AGP in a separate reviewed change.
4. Configure Python source packaging for the existing `python_engine/synapse_engine` package and select `arm64-v8a` initially.
5. Add a minimal Python startup/health probe. Confirm the interpreter can import the package before connecting the full research adapter.
6. Implement native `open` and `exchange` using Chaquopy Java APIs and strict JSON input/output limits. Keep structured errors and session persistence in the existing protocol.
7. Configure Android `externalNativeBuild` to point at `../../cpp_engine/CMakeLists.txt` from the app module, and select the same supported ABI set as the Python runtime.
8. Verify that the CMake target packages `libsynapse_compute.so` and that its exported C ABI symbols match the Dart adapter in `lib/core/runtime/cpp_compute_service.dart`.
9. Build a debug APK in CI, inspect packaged native ABIs and APK size, then install/run on the Android device at a meaningful milestone.
10. Only after successful device validation, enable the native handshake's `available: true` and report C++ as ready only after the FFI ABI probe succeeds. Never mark either engine ready merely because a Gradle build succeeded.

## Current blockers

- No SYNAPSE GitHub repository is currently visible in the connected GitHub account's repository list.
- The Gradle export ZIP has not yet been created or inspected.
- Exact exported AGP/Gradle/Flutter versions are unknown.
- No CI workflow has been added because it would be speculative without the export artifact and repository target.
- No Chaquopy plugin or Python binary has been added to the active project.

## Next required input

Export SYNAPSE using CodeAssist's project export/share screen and provide the resulting Gradle ZIP here. The export archive is needed to inspect the generated build scripts and produce a correct CI workflow without guessing versions or paths.
