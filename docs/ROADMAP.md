# Slice parity roadmap

Slice aims for 100% Soong feature parity. This file is the honest
ledger: what v0.1 does, and what remains, roughly in priority order.
Items marked ✅ are implemented and tested; everything else is
planned work, not vapour — the module/property model in `value.blood`
was designed so each item slots in without restructuring.

## Android 11 readiness

The Android 11 `aosp_n112` probe now evaluates 1,691 Android.mk files
and loads 22,053 modules across Make and 6,159 Blueprint files. Inline
Make eval handling fixes the repeated expansion that previously took
more than 6 GB. Targeted strict generation for `liblog` took 6.73 seconds
and peaked at 312,368 KiB sampled RSS. This measures the targeted run only.
Ninja completed 2,880 steps and produced seven shared libraries across
arm64 (normal, recovery, ramdisk), Linux and Windows (x86 and x86_64).
An immediate Ninja rerun had no work.

From the Slice checkout, set T to the Android 11 root and run when no
other Android build is active. Use fresh output for each cold probe.

```sh
D=$(mktemp -d "$PWD/.slice-trial/strict9-eleven-XXXXXX")
nice -n 10 ./slice --force -v --product aosp_n112 -j 12 --kati on \
  --config "$T/out-n112/soong/soong.variables" --top "$T" --out "$D/out" liblog &&
  (cd "$T" && nice -n 10 ninja -f "$D/out/combined-aosp_n112.ninja" liblog)
```

Omit the trailing target from the Slice command to exercise full Kati
integration. The strict cold run took 26.42 seconds and peaked at
1,490,972 KiB combined RSS sampled every 200 ms across the process tree.
Slice emitted 450,691 edges, 17,878 Make stubs and 24,349 module-index
entries. From the Android root, the combined manifest passed this check
using the fresh, untargeted output directory from the Slice command above.

```sh
nice -n 10 ninja -j12 -f "$D/out/combined-aosp_n112.ninja" \
  libbase liblog cacerts_wfa cacerts_wfa-host
```

Ninja completed 3,106 steps, producing eight `libbase` and seven `liblog`
shared libraries. All three files in each Wi-Fi certificate installation
matched the sources byte for byte. Both Ninja and Slice (without `--force`)
reported no work on rerun.

Android 11 device C++ builds use the tree's libc++ headers when present.
Platform C++ compiles carry Soong's `CommonClangGlobalCppflags`
(`-D_LIBCPP_ENABLE_THREAD_SAFETY_ANNOTATIONS`, `-Wimplicit-fallthrough`,
`-Wsign-promo`) and device `-fvisibility-inlines-hidden`, plus the
`-Ilibnativehelper/include_jni` platform include. Device platform
libc++ links add `libc++demangle` as a real graph dependency. Android
and Linux links propagate the minimal UBSan runtime through transitive
static dependencies (using the `lib64/clang` prebuilt layout on Android)
and pass `--exclude-libs`. Windows links import archives after the static
C++ runtime. Ninja tracks those archives as implicit outputs of the
shared library link.

On 2026-12-29 targeted Android 11 builds completed for `libcutils`,
`libutils`, `libbinder`, `servicemanager`, `libcrypto`, `apexd` and
`init_second_stage` (normal and recovery `init` binaries). The probe
manifest for `init_second_stage` had 4,677 Slice edges; `apexd` had
2,318. `apexd` exercised `cc_object` partial linking with
`linker_script: "fips_shared.lds"` (producing `bcm_object.o` with
`-Wl,-T`), whole-archive link ordering before ordinary static archives,
and transitive minimal-UBSan runtime propagation from `libdm`.
`init_second_stage` additionally exercised ART load hooks (`ART_TARGET_ANDROID`,
ART stack-gap/base-address/codegen flags for `art_global_defaults` and
debug flags for `art_debug_defaults`), generated AIDL/sysprop headers,
the platform nativehelper include and `libc++demangle`. Immediate reruns
of both Slice and Ninja report no work.

Android 11 uses the first Android.mk in each subtree,
including distinct symlink paths to shared board selectors. Slice's
312-entry Make list matches the product's Soong list byte for byte.
The graph now includes individual CA certificate prebuilts, test helper
APKs and Java test helper JARs. Tradefed still lacks generated suite
metadata. The generator skipped 1,564 modules with duplicate outputs,
emitted 5,439 phony instances and used partial rules for 2,921 instances.
Android 11 module-name parity and full image compilation remain unverified.

## Module-name coverage on 2026-12-28

Both products reached **100% precision and 100% recall** for unique module
names. Neither index had missing or extra names.

| Product | Soong shards | Matched | Slice mode |
| --- | --- | ---: | --- |
| `artemis_gsi_a64` | December 27 | 74,778 / 74,778 | Strict, Kati on |
| `sdk_phone64_x86_64` | December 28 | 75,112 / 75,112 | Strict, Kati on |

The fresh SDK reference includes 17 names absent from the December 24
shards. Slice now accounts for host opt-in, device architecture, product
partition settings, selected defaults and source/prebuilt naming. It keeps
synthetic dependency aliases out of the index.

The comparison covers the module index. Both strict runs also completed
Kati delegation. Using Soong's native prebuilt template fixed the 3,437
GSI partition-link errors caused by Make adding platform STL dependencies.
Android links now use the regular compiler-rt builtins by default and
honor the exported suffix when explicitly requested. The combined wrapper
keeps Slice's module aliases public when Make exports the same names.
Android x86_64 uses bionic's `asm-x86` headers. The `nocrt` property skips
startup objects while `no_libcrt` separately controls compiler-rt builtins.

The combined manifests built `liblog` in 2,979 steps on GSI and 3,007 on
SDK. The next Slice and Ninja runs did no work on either product.
GSI still reports 3,019 duplicate output skips,
9,913 stub instances and 11,087 reduced instances. Eight unresolved defaults
remain, including qualified CHRE and native bridge defaults. Make still warns
about `general-tests`, the GSI debug policy and missing OTA kernel metadata.
The bridge retains its existing missing-dependency allowances. Variant and
edge parity and full-image builds remain open. Older measurements below
are historical baselines.

## Combined generation memory on 2026-12-28

Initial strict cold runs with Blood 0.0.26 and `--force --kati on -j 32` stayed
below 4 GB on Linux with glibc. Both peaks occurred during Kati, when
Slice retained 146–148 MiB. The Make bridge now reuses Slice's license
metadata. Audits found no missing outputs for metadata dependencies,
Make stub references or copy sources. After normalizing output paths,
both module indexes and the non-license portions of the Slice manifests
matched the previous runs.

| Product | Peak combined RSS (KiB) | Decimal GB |
| --- | ---: | ---: |
| `artemis_gsi_a64` | 3,206,556 | 3.28 |
| `sdk_phone64_x86_64` | 3,239,760 | 3.32 |

We sampled `VmRSS` from Linux `/proc` every 200 ms and summed concurrent
RSS for Slice, its children and the timing wrapper. This can count shared
pages twice and miss short spikes. The figures exclude subsequent Ninja
compilation. The target is measured on these products, with no enforced cap.

Follow-up runs with packed alias names peaked at **3,157,192 KiB
(3.23 GB) on GSI** and **3,205,916 KiB (3.28 GB) on SDK**. Slice retained
93 MiB and 112 MiB respectively at those peaks. Both module indexes and
both Slice manifests matched after output path normalization. Building
`liblog` together with vendor and common license copies took 3,050 steps
on GSI and 3,078 on SDK. Slice and Ninja did no work on repeat runs.

Make prebuilt paths now preserve image names such as
`#vendor`. With `--kati off`, the combined wrapper ignores old Make
manifests. A focused test of 20,000 long paths against `**/*.java` took
37–38 ms after shrinking the glob table and skipping literal directories,
down from 352–356 ms. Both full runs paused for other builds, so their
wall times cannot establish an end-to-end speedup.

## Reproducing the module-name comparison

To repeat the name comparison, set `SOONG` to the reference Soong output
directory, `PRODUCT` to the product name and `OUT` to Slice's output directory.
Use a reference generated from the same sources and product configuration.
In Bash, the first `comm` lists missing names and the second lists extras.

```bash
set -eo pipefail
export LC_ALL=C
work=$(mktemp -d)
rg -j1 --no-filename -o 'module_name=[^; ]+' "$SOONG"/build."$PRODUCT".{0..9}.ninja |
  cut -d= -f2- | sort -u > "$work/soong"
jq -r '.[] | keys[]' "$OUT/slice/module-info.json" | sort -u > "$work/slice"
wc -l "$work/soong" "$work/slice"
comm -23 "$work/soong" "$work/slice"
comm -13 "$work/soong" "$work/slice"
```

## Implemented in v0.1 (status as of 2026-12-25, 2m01s cold gen & 98.53% actual recall)

- **GSI full-tree benchmark (`artemis_gsi_a64`, `slice-full-1mAEX2`)**:
  **2m01.11s** cold gen, **8.52 GiB peak RSS**, **3.3 GiB `build.ninja`**
  (1,585,200 edges; down from 27 GiB / 9m58.96s via hoisted per-module
  cc flags, `gen_headers` phony grouping, and O(N) `by_base` indexing in
  `emit_module_info_inner`). Stage split: discovery 3.4s, load 0.6s,
  graph 58.7s, emit `build.ninja` 53.5s, make-stubs + `module-info.json`
  (82,988 entries, 266 MiB) + wrappers 4.9s.
- **Actual module-name parity vs Soong (GSI)**: **73,664 / 74,761 =
  98.53% recall, 88.76% precision** (0 duplicates; 1,097 remaining in
  `/tmp/opencode/gap_actual.txt`), up from 79.5% recall / 86.6% precision.
  Cleared to 0 remaining: `.ndk`, `_denylist`, `.docs`, `.xml`,
  `droidstubs.api.contribution`. Remaining: `api.contribution` (316),
  `stubs.source` (278), `prebuilt_*` (252), `prebuilt_*.stubs*` (176),
  `other` (47), `wear-sdk*.api.*` (12), `compat_test` (8),
  `*-tradefed-gen` (8).
- **Companion-synthesis parity campaign (artemisOS `sdk_phone64_x86_64`,
  `SLICE_VERSION_NUM` 29, 2026-12-26)**: benchmarked against the 73,888
  unique `module_name=` tags in the on-disk
  `out/soong/build.sdk_phone64_x86_64.{0..9}.ninja` shards. Precision
  **93.87% → 99.13%** (4,812 → 648 extra) at **99.79% recall** (157
  missing), 0 duplicates, 74,379 `module-info.json` entries, cold gen
  1m56s / 8.87 GiB peak RSS / 3.2 GiB `build.ninja` / 1,515,496 edges.
  Soong-faithful fixes in `synthesize_companions` (`graph.blood`):
  - `aconfig_declarations` no longer mints `-aconfig-{java,cc,rust}`
    Soong modules (real ones are declared in-tree); instances kept for
    dep resolution but `_info_skip` (~927 extras removed).
  - AIDL: unversioned `-<backend>[-source]` companions only for
    `unstable:true` interfaces; bare `-V<n>` `_info_skip`; versioned
    `-V<n>-<backend>[-source]` + `cpp-analyzer` unchanged.
  - HIDL: dropped unversioned `-cpp`/`-java`, `-Vx.y-cpp`,
    `_genc++_sources`, and the wrong unversioned `pkg@x.y-java-constants`
    (real name is `pkg-Vx.y-java-constants`); java companions
    (`-Vx.y-java[-shallow|_gen_java]`) gated on `gen_java` (default
    true); `-hidl-lint` / `-inheritance-hierarchy` / `_hal` / `_genc++`
    / `_genc++_headers` / `-java-constants*` kept.
  - `sdk_<scope>_current_<base>` limited to the library's enabled
    scopes (jar-backed names also come from the `prebuilt_apis` glob).
  Residual 648 extras / 157 missing are NOT companion bugs: stale
  Dec-21 tree modules absent from the Dec-20 shards (Apollo/Browser/
  Email/… + `__auto_generated_rro_*`), kati/toybox names with no Soong
  shard tag, and product/variant-conditional `java_sdk_library` `.xml`
  (sdkLibraryXml) / `sdk_<scope>_current_*` snapshots. Last mile needs
  a refreshed Soong reference (regenerate, or remount `/dev/sda1`).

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
  the subset run through `ckati`/`kati` on PATH or in tree prebuilts.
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
- ✅ Round 9 strict-mode series (`869d24d..494723f`):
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
- ✅ Rounds 9–10 completion (`d4afac2..9e7ab35`, ~40 further blockers):
  strict full-tree generation rc=0 on artemisOS (no product) and on
  the `artemis_gsi_a64` build tree; complete Kati delegation (bridge
  staging under `<out>/soong/`, `OUT_DIR/TMPDIR/BUILD_DATETIME_FILE`
  env, `.module_paths/Android.mk.list` + `AndroidProducts.mk.list`,
  make-only delegation semantics, ancestor-dir delegation for
  conditional subdir fragments, `release-config` staging,
  `soong_api.zip`); combined manifest subninjas the Kati manifest;
  autogen RRO companions; `rust_proc_macro`/`rust_bindgen` host
  variants; `prefer:false` prebuilt shadowing; STL as a real graph
  dep. Compile-at-scale is now the active front (blockers 82–186):
  manifest parses under ninja, host `liblog.so` builds, device
  `libc.so` links through the bionic bootstrap (whole-archive
  merging, `target.bionic`, rust rlib closure + named allocator-shim
  partial gap, platform `libc++abi.a`); `libm.so`, the full targeted
  `liblog` and `libbase` closures build with `ninja` rc=0 across all
  variants. Android 11 `aosp_n112` targeted builds now also complete for
  `libcutils`, `libutils`, `libbinder`, `servicemanager`, `libcrypto`,
  `apexd` and `init_second_stage`; the next frontier is the Java/framework
  subset and full-image compilation (AIDL/cc-aidl, sysprop, discovery/
  symlink parity, static closure, target.linux/* squashing, `rust_protobuf`
  codegen, `cc_object` partial linking, whole-archive link ordering,
  transitive UBSan runtime propagation, ART load hooks, nativehelper
  include, global C++ flags and `libc++demangle` are in). `rust_protobuf`
  now emits real edges
  (protoc + protoc-gen-rs -> `mod_<source_stem>.rs` -> rlib; tools
  staged from `<top>/out/host`) and rust library output filenames
  follow Soong's exact stem rule. C++ protobuf generation supports full and
  lite schemas, root- and module-relative paths, import depfiles and
  exported headers. Nanopb and custom C++ plugins remain open.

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
- ✅ Combined graph: `subninja`-merge Slice + Kati outputs into
  `out/combined-<product>.ninja` (Kati manifest subninja-ed from the
  combined wrapper since `2d56982`).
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
- Windows/macOS host toolchains in `Config.cc_target` (mingw triples
  landed; windows sysroot headers for cross compiles still open),
  `soong.environment.used`-style env tracking (today: whole-config
  fingerprint), `bpfmt`-equivalent formatter, `slice query` module-graph
  dumps, trace/metrics output.


### Known-gaps ledger (named, not silent)

Principle: a gap is acceptable only if it is **named here with a
count and a cause**. Silent skips are bugs. Slice already fails
loudly where it can (strict dep errors, stub/partial counters in
every run summary); this ledger is the remaining known list,
measured on the GSI tree (2026-12-24):

Module-name parity gaps (Soong-only names, 15,333):

- api-txt artifacts (`framework-*.api.*`, 5,470): Slice does not
  synthesize the `.api` txt modules Soong tags; logical coverage
  exists via stubs companions under different names.
- vndk-versioned libs (`*.vndk.30/31/32/33.*`, 3,718): naming
  scheme differs (Slice `vndk-v31-<lib>.so-license` style vs
  Soong `<lib>.vndk.31.<arch>`); same logical modules.
- `*_defaults` info entries (2,068): Soong tags defaults modules
  in shards; Slice's `module-info.json` omits defaults kinds.
- hidl-interface (`*_interface`, 645) + stubs (558): companion
  naming scheme differences (`<name>-java`/`-source` vs
  `<name>_genc++_*`).
- other (2,791): sepolicy compat tests, `*Defaults` groups,
  misc singletons.

Slice-only names (9,193), mostly naming-scheme mirrors of the
above plus per-module license stubs (2,558) Soong names
differently.

Compile-at-scale failure log (blockers 82–186, all fixed):
manifest `$`-escapes; prebuilt shared/static srcs; cross-host
`target.host` disabling; implicit toolchain deps
(`libc/libm/libdl`, crtbegin/crtend) + `prefer:false` shadowing;
`llvm_prebuilt_*`/`libclang_rt_prebuilt_*` convention srcs;
platform `-nostdlibinc` + bionic/clang includes (order matters:
libc++ dirs before bionic C dirs, bionic as `-isystem`);
`androideabi10000` triples; default `-std=gnu23/gnu++20`;
`$(in)` excludes tool outputs; shell-quoting of flag tokens;
`nocrt` modules skip graph crt inputs. Bionic bootstrap slice
(blockers 157–186): `clang_prebuilt_root` top-relative `c.cc`
resolution; clang `lib/clang/<ver>/lib/linux/<arch>` prebuilt
layout; `-nodefaultlibs -nostdlib` for platform links; skipping rust
rlibs in `cc_ar` object collection; `system_shared_libs: []`
suppressing `-l` syslibs; recursive `whole_static_libs` object
merging with absorbed proxies excluded (flattened rlib-only whole
closure); `--whole-archive` inputs as implicit Ninja deps; mingw
cross sysroot + clang libc++ headers for `windows_x86`; device
`-D_FORTIFY_SOURCE=3` (with module `-U` opt-out); `target.bionic`
matching Android variants; in-graph `libdl.so` on device links; rust
`compilerDeps` + injected `no_stdlibs` corelibs and shipped
`libstd.rlib` in the rlib closure; `-Wl,--allow-multiple-definition`
for `rust_begin_unwind`; named `rust_alloc_shim` partial gap +
platform `libc++abi.a` link. Android 11 follow-up fixes (2026-12-29)
added `cc_object` partial linking/linker scripts, whole-archive link
ordering, transitive minimal UBSan runtime propagation, ART load hooks,
platform nativehelper includes, global C++ flags, device
`libc++demangle`, and staged host-tool resolution; this made `apexd`
and `init_second_stage` build. Remaining known compile gaps are
encounter-driven (Java/framework subset, full-image device compilation,
and any armv7/long-tail modules surfaced by larger closures); each new
failure gets a numbered blocker commit and an entry here if it
generalizes.

Cold-start dependencies (named, to be removed): product
variables fall back to a prior Soong build's
`<top>/out/soong/*.variables`; `release-config` binary is staged
from the tree's existing `out/` (needs a Go build of
`cmd/release_config` or vendoring).

### Verification against real AOSP

Status (2026-12-24): **strict full-tree generation is DONE** on two
trees — rc=0 end-to-end including the Kati stage:

- artemisOS (no product): 15,643 `Android.bp`, 64 `Android.mk`;
  1,583,976 build edges in Slice's manifest (24 GiB) + 415 MiB Kati
  manifest; peak RSS 8.96 GiB; no-op second run 10.2s.
- GSI build tree (`--product artemis_gsi_a64`): 1,578,685 edges,
  26 GiB manifest + 553 MiB Kati manifest; peak RSS 9.04 GiB.

Benchmarks (all under load — a concurrent siso build was running;
`nice -n 10`, ~200–235% CPU — treat wall times as pessimistic;
no clean idle-machine benchmark of current code exists yet):

| Run | Wall | Peak RSS | Edges |
|---|---|---|---|
| Strict emit-all, artemisOS | 6m12s | 8.95 GiB | 1,583,976 |
| Strict emit-all regression rerun | 6m25s | 8.96 GiB | (rc=0) |
| Strict emit-all, GSI tree | 7m39s | 9.04 GiB | 1,578,685 |
| No-op rerun (fingerprint hit) | 10.2s | — | — |
| Lenient full-tree (earlier code) | 232s | 8.9 GiB | 1,152,401 |

Module parity vs Soong (GSI tree, `module-info.json` names vs
Soong shard `module_name=` tags): baseline Slice 68,666 modules,
Soong 74,761 → 79.5% recall / 86.6% precision. The module-info
synthesis campaign (defaults modules +3,030, vndk variant names
+3,718, `<name>_interface` +637, `prebuilt_apis` `.api.*`/`sdk_*`
names) lifts predicted recall to **97.92%** (73,203/74,761),
precision 88.78%; residual gap 1,558 names (api-residual 581,
`prebuilt_` renames 542, stubs-source 225, docs 77, ndk/denylist/
xml/compat/tradefed/product ~100, other 40 — listed in
`/tmp/opencode/gap2.txt`). The residual buckets are faithful-
emitter work (droidstubs/sdk_library/prebuilt-rename logic), not
info-only guessing: data-driven suffix rules measured ~580–1,365
false positives each. Differ:
`/tmp/opencode/diffharness2/diff3.py` (outputs in `out-gsi/`).

Compile-at-scale (in progress, blockers 82–187 cleared): manifest
parses under ninja; host `liblog.so` builds with tree clang;
device `libc.so` links through the bionic bootstrap (whole-archive
object merging, `target.bionic` conditionals, in-graph `libdl.so`,
rust rlib closure + named `rust_alloc_shim` partial gap +
`libc++abi.a`); targeted `libm.so`, `liblog` and `libbase` closures
build with `ninja` rc=0. On Android 11 (`aosp_n112`), `apexd` and
`init_second_stage` now build through Ninja: sysprop C++ backend,
cc_library aidl sources, symlink-pruned discovery, AIDL cpp companion
variants, static-closure root fix, `target.linux_*` for Android,
`native_bridge` squashing, `cc_object` partial linking/linker scripts,
whole-archive link ordering, transitive UBSan minimal-runtime
propagation, ART load hooks, nativehelper include, global C++ flags and
`libc++demangle` are in. `rust_protobuf` codegen (protoc +
protoc-gen-rs -> mod stem -> rlib, Soong-exact output naming) landed;
the GSI `apexd` probe on 2026-12-28 generated 329 C++ schema pairs
for `libstats_proto_host`. Ninja compiled `atom_field_options.pb.cc` and
`stats-log-api-gen`'s `Collation.cpp` in 464 steps. A second run had no
work. Resolving `prefer: false` native prebuilts to source variants before
walking the target closure restored `liblog.so` for `libbase`. Ninja then
planned all 6,758 steps. Slice discovers staged `aconfig`, `aprotoc`,
`sysprop_cpp`, `aidl` and `aapt2` host tools from the tree's configured
output root before computing its fingerprint. The full host tool link,
Java/framework subset and full-image device compilation remain to verify.

- Finish compile-at-scale with the Java/framework subset and larger
  native/image closures, fixing emitter
  gaps as they surface (genrule tools, rust links, python/sh,
  header propagation, packaging).
- Close the parity buckets above (api-txt synthesis, vndk
  naming, hidl companion naming) toward 100% module parity;
  then output-path-level diffing.
- Cold-start independence: drop reliance on a prior Soong build's
  `out/` (variables fallback, staged `release-config` binary).
- Packaging/dist/image assembly (systemimage, super/vbmeta).
- Clean idle-machine benchmark (generation + no-op + edit-rebuild
  edge counts) with combined generation RSS below 4 GB.
