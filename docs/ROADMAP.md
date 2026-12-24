# Slice parity roadmap

Slice aims for 100% Soong feature parity. This file is the honest
ledger: what v0.1 does, and what remains, roughly in priority order.
Items marked ✅ are implemented and tested; everything else is
planned work, not vapour — the module/property model in `value.blood`
was designed so each item slots in without restructuring.

## Implemented in v0.1 (status as of 2026-12-23, rounds 7–9 in progress)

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
- ✅ Round 7 (`c111d98`): sanitize/LTO axes, AIDL companion synthesis,
  `cc` stanzas/STL/version-script handling, java/android aapt2→javac
  pipeline, apex completion, restricted `Android.mk` `$(shell)`
  emulator + `inherit-product`.
- ✅ Round 8 (`d41d9bb`, 254 tests): versioned AIDL companions,
  aconfig/HIDL companions, `copy_prebuilt` two-edge install, license
  metadata edges, **minimal** dexpreopt stamps, an R8 edge into APK
  assembly, aapt2 splits/overlay `-R`, `javac -bootclasspath`, and a
  broader deterministic `$(shell)` emulator (`find`/`ls`/`cat`/…)
  that never executes commands. These dex/R8/split paths are present
  but minimal — not yet validated for full Soong fidelity at scale.
- ✅ Round 9 strict-mode series (`869d24d..494723f`, in progress;
  lenient full-tree generation already works, strict generation is
  being driven forward blocker-by-blocker — see Verification):
  package-scoped duplicate modules coexist (warning, not failure);
  `.bp` wins over a same-dir `Android.mk` translation; release-flag
  defaults seeded from `build/release/flag_declarations/*.textproto`;
  product variables fall back to `<top>/out/soong` variables files;
  visibility semantics (same-package, `//visibility:override`
  discarding preceding rules, `any_*_partition`, inherited
  `:__subpackages__` resolved against the defining package,
  top-relative dirs, and dep-tag exemptions — see `AGENTS.md`);
  `recovery:true` / device-tests-only host-variant suppression;
  host→primary-device dep fallback; same-package preference for bare
  dep names (dir-keyed map); `#impl`/`#stub` dep-suffix stripping;
  visibility pseudo-targets excluded from dep extraction; Blueprint
  `build=[...]` sibling `.bp` discovery (and loading all `*.bp`, not
  only `Android.bp`); synthesized modules (round 8: versioned AIDL;
  round 9: `java_sdk_library` stub companions,
  `sdk_<kind>_current_<base>` snapshots, `dump-oat-<image>` phonies);
  cycle errors now print the DFS path.

## Parity work remaining

### Soong module families: emitted, but depth/parity gaps remain

Rounds 7–8 landed emitters/companions for the families below, so the
list is now about fidelity and edge parity (Slice ~500k edges vs
Soong ~1.69M on the same tree), not absence. Remaining gaps:

- `apex` family: validation/compression completeness; image/multilib
  machinery depth.
- `android_app`: minimal dexpreopt stamps, R8 edge, aapt2
  splits/overlays/RRO variants (round 8) — full dexpreopt, R8
  shrinking, and split/overlay/RRO fidelity still open.
- Java depth (largest edge gap): `java_sdk_library` stubs/impl
  fidelity, `android_library_import` AARs, annotation `plugins`,
  `kotlinc`, dex edges.
- `copy_prebuilt`, `aidl`, `aconfig`, `license_metadata`,
  `cc_compile` variants, kotlin: edge-parity gaps vs Soong.
- `rust_*`/`python_*`/`sh_*` depth, `hidl_*` companions (graph side).
- `sdk`/`sdk_snapshot`/`module_exports`, `csuite_config`,
  `vts_config`, selinux/bpf/vintf/xsd/kernel single-purpose types.
- `cc` depth: `export_*` transitivity, VNDK/LLNDK, `sdk_version`
  stub variants, `apex_available` checking, sanitize/LTO and
  native-bridge/host-cross transitions in families `find_inst`
  (graph side done).
- `soong_config_*` depth: `soong_config_module_type_import`, declared
  value validation (`soong_config_string_variable` values).
- Namespaces/visibility: **done in round 9** (same-package,
  `override`, `any_*_partition`, inherited `:__subpackages__` vs
  defining package, top-relative dirs, dep-tag exemptions) — residual
  work is whatever strict full-tree probes still surface.
- `select()` beyond `arch()`/`os()`/`target()`/`soong_config_variable`:
  release-flag *declaration defaults* landed in round 9; deeper
  release-flag/`+`-appending select fidelity may remain.

### Android.mk depth (tier 1 → tier 2 → native parity)

- ✅ `$(shell …)` restricted emulator (rounds 7–8: deterministic
  `find`/`ls`/`cat`/`head`/`tail`/`grep`/`wc` + pipelines, never
  executes). Remaining: Kati-style recorded-stamp fidelity for
  constructs outside the emulator (tier-2 Kati fallback when available).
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

Status (2026-12-23, rounds 7–9): `slice --lenient` generates the full
artemisOS tree (15,643 `Android.bp`, 64 `Android.mk`, ~66,837 modules
→ 70,212 instances, 499,835 edges, 7.7 GiB peak RSS; second run
no-op). **Strict (non-lenient) full-tree generation is in progress**:
round 9 fixed ~27 blockers one at a time (see Implemented above);
the current known frontier is `apex_test` resolution from a
`cc_genrule`, with the remaining blockers still unknown until probed.
Compiled end-to-end so far are only leaf targets (`mkbootfs`,
`fastboot`, `zlib_bench`, `mkbootimg`, and an Android arm64 `libz.so`
vs the NDK sysroot) — compile-at-scale is **not yet done**, and
full-image compilation is not done. Remaining against this tree:

- Finish strict-mode full-tree generation (one blocker at a time;
  frontier: `apex_test` from `cc_genrule`), then driven stub-count /
  edge-parity reduction (java largest) against Soong's manifest.
- Compile at scale with the real sysroot/tools (thousands of edges),
  fixing header propagation, genrule tools, and default-flag gaps as
  they surface; profile glob expansion in `module_outputs`/`src_files`.
- Diff Slice's `build.ninja` edge set against Soong's for the same
  tree (same outputs, modulo ordering) — differ harness exists; the
  ~1.69M-vs-~500k edge gap is concentrated in java/copy_prebuilt/
  aidl/aconfig/license/cc_compile/kotlin/dex outputs.
- Benchmark: clean generation time/RAM, null-run time, single-header
  edit edge count (`ninja -d explain`), at 16 GiB budget. Historical,
  measured 2026-12-23 on the pre-round-7 shallow subset (WSL2, cold
  out/; superseded for generation by the full-tree lenient numbers
  above): full generation
  **4m11s wall, 31 MB peak RSS**; no-op second run **0.9s, 14 MB**.
  Clean compiles: mkbootfs ~11s, fastboot ~2m16s (480 edges),
  zlib_bench ~13s, libz (android) ~2.5s, mkbootimg ~2s.
