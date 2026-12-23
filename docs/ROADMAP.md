# Slice parity roadmap

Slice aims for 100% Soong feature parity. This file is the honest
ledger: what v0.1 does, and what remains, roughly in priority order.
Items marked ✅ are implemented and tested; everything else is
planned work, not vapour — the module/property model in `value.blood`
was designed so each item slots in without restructuring.

## Implemented in v0.1

- ✅ Blueprint (`.bp`) parser: modules, nested structs, lists, ints,
  bools, top-level variables with `+=`, `//` and `/* */` comments,
  `select()` values (parser + `arch()`/`os()`/`target()` evaluation).
- ✅ `*_defaults` modules with Soong's prepend list order.
- ✅ Conditional properties: `arch{}`, `target{}`, `os{}`,
  `product_variables{}`.
- ✅ Variant expansion for `cc_*` (device arches × host), variant-aware
  dependency resolution, `:name` and `name:file` source references.
- ✅ Emitters: `cc_library` (shared+static), `cc_library_shared/static`,
  `cc_binary`, `cc_test` (+`_host`), `cc_object`, `genrule`, `gensrcs`,
  `filegroup`, `*_genrule`, `java_library`, `java_binary`, `android_app`
  (jar stage), `java_import`, `prebuilt_*`, `cc_prebuilt_*`, `phony`,
  basic `rust_*` / `python_*` / `sh_*`, and `ndk_library` companions.
  Unknown module types degrade to phony stubs over their resolved
  dependencies (counted and reported, never silently dropped).
- ✅ `Android.mk` tier-1 native evaluator (`CLEAR_VARS`, all common
  `BUILD_*`, `:=`/`=`/`+=`/`?=`, conditionals, the common `$(call …)`
  and text functions, `define`/`endef` templates, `$(eval …)`,
  `$(foreach …)`, substitution references `$(VAR:.c=.o)`, computed
  names `$($(x))`) feeding the same graph as `.bp`.
- ✅ Companion module types may share a name (`cc_library` +
  `ndk_library`, source + prebuilt); same-kind duplicates still error.
- ✅ Unknown `defaults` and (with `--lenient`) unknown module deps
  become warnings, so partial trees generate instead of failing.
- ✅ `soong_config_module_type` with string/bool/value/list variables
  (`soong_config_variables{}`), and `select(soong_config_variable(...))`.
- ✅ Tier-2 Kati delegation (`--kati auto|on|off`): constructs outside
  the subset run through `ckati`/`kati` when present on `PATH`.
- ✅ Incremental generation: content-hash fingerprint (`.bp`/`.mk`
  contents + config + glob results), per-file parse cache, no-op
  second run, Ninja depfiles + `restat` for edit-only-dependents.
- ✅ Bridge outputs: `Android-<product>.mk` stubs, `make_vars-<product>.mk`,
  `module-info.json`.
- ✅ Streaming Ninja emission (1 MiB flush), target-directed module
  closure (only requested targets' dependencies are emitted).

## Parity work remaining

### Soong module families not yet emitted (fall back to phony stubs today)

- `apex` family (`apex`, `prebuilt_apex`, `apex_key`, `apex_set`,
  `override_apex`, image/multilib variant machinery).
- `android_app` full pipeline: `aapt2` resource compilation, APK
  packaging/signing (`certificate`), `dex` via `d8`, splits.
- `android_library`, `android_test`, `android_robolectric_test`,
  `runtime_resource_overlay`, `override_*` types.
- Java depth: `java_sdk_library` (stubs/impl variants), `android_library_import`
  AARs, annotation `plugins`, `aidl`/`proto`/`logtags` source handling,
  `kotlinc`, dexpreopt.
- `rust_*` depth (proc-macro flag handling, edition/features, test
  harness), `python_*`/`sh_*` depth, `aidl_interface`, `hidl_*` families.
- `sdk`/`sdk_snapshot`/`module_exports`, `license`, `csuite_config`,
  `vts_config`, selinux/bpf/vintf/xsd/kernel single-purpose types.
- `cc` depth: `export_*` transitivity beyond one hop, `stl` selection,
  `sanitize`/`lto`/`pgo` flag generation, version scripts, VNDK/LLNDK,
  `sdk_version` stub variants, `apex_available` checking, `ndk_library`.
- `soong_config_*` depth: `soong_config_module_type_import`, declared
  value validation (`soong_config_string_variable` values).
- Namespaces/visibility (`soong_namespace`, `//pkg:name` resolution,
  `visibility` enforcement) — names resolve globally today.
- `select()` beyond `arch()`/`os()`/`target()`/`soong_config_variable`:
  release flags, `+`-appending selects, `any @var: expr` binding.

### Android.mk depth (tier 1 → tier 2 → native parity)

- `$(shell …)` evaluation with a Kati-style recorded stamp, instead of
  refusing (today: tier-2 Kati fallback when available).
- Real `$(wildcard …)` results during evaluation (today patterns echo
  back and `srcs` globs expand at emission; assignments that branch on
  wildcard results can differ).
- `include` of sibling `.mk` files and `all-makefiles-under` walking
  (today: reported for the Kati fallback).
- `LOCAL_*` long tail: module tags/variant filtering, `LOCAL_MULTILIB`,
  partition placement (`LOCAL_VENDOR_MODULE` etc.), stem/suffix
  defaults per `BUILD_*` template, `LOCAL_EXPORT_*` transitivity.
- Combined graph: `subninja`-merge Slice + Kati outputs into
  `out/combined-<product>.ninja` like `core/ninja.mk` (today Kati runs
  standalone; its outputs are not yet merged into Slice's manifest).
- NDK dialect prelude (`Application.mk`, `APP_*`, `import-module`).

### Generation/platform

- Per-package Ninja shards with a bootstrap manifest (Soong's
  `build.{0..9}.ninja` split) so editing one package regenerates only
  its shard; today the whole manifest regenerates (still skipped
  entirely on hash-identical runs).
- Finder cache (`out/.module_paths`-style) keyed by directory mtime;
  today discovery walks the tree every run (hashing is the cheap part).
- Shared property arena: variant instances currently clone the module
  tree; a future pass should share immutable prop values.
- Windows/macOS host toolchains in `Config.cc_target` (extend triples),
  `soong.environment.used`-style env tracking (today: whole-config
  fingerprint), `bpfmt`-equivalent formatter, `slice query` module-graph
  dumps, trace/metrics output.

### Verification against real AOSP

Status (2026-12-23): shallow subset cloned (build/, system/core,
system/libbase, system/logging, system/libziparchive, system/extras,
system/tools/mkbootimg, external/zlib+sqlite+fmtlib+boringssl+avb+
lz4+libusb+googletest, packages/apps/Settings, frameworks/base —
1,253+ `Android.bp` files). `slice --lenient` generates the full
subset manifest (~9.9k edges, 25.5k-line `build.ninja`, second run
no-op) with only warnings for out-of-subset deps. Compiled end-to-end
from the subset: `mkbootfs`, `fastboot`, `zlib_bench`
(`--target-os linux`), `mkbootimg` (python zipapp), and an Android
arm64 `libz.so` (NDK sysroot via `--sysroot` + `android_cc` config).
Remaining against this tree:

- Drive the unknown-type stub count (1,483 modules) toward zero:
  apex family, java/app pipelines, aidl/hidl, sdk snapshots — see the
  family list above, ordered by stub hits in the subset log.
- Compile more host targets from the subset (done so far: mkbootfs,
  fastboot, zlib_bench, mkbootimg, libz android), fixing header
  propagation, genrule tools, and default-flag gaps as they surface.
  Generation of the subset takes ~2 min cold; profile and speed up
  `module_outputs`/`src_files` glob expansion (currently repeated
  per instance) and the discovery hash walk.
- Diff Slice's `build.ninja` edge set against Soong's for the same
  tree (same outputs, modulo ordering) once `soong_build` is available
  in-tree (needs the `build/soong` bootstrap + product config).
- Benchmark: clean generation time/RAM, null-run time, single-header
  edit edge count (`ninja -d explain`), at 16 GiB budget. Measured
  2026-12-23 on the subset (WSL2, cold out/): full generation
  **4m11s wall, 31 MB peak RSS**; no-op second run **0.9s, 14 MB**.
  Clean compiles: mkbootfs ~11s, fastboot ~2m16s (480 edges),
  zlib_bench ~13s, libz (android) ~2.5s, mkbootimg ~2s.
