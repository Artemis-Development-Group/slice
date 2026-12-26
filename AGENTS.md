# Slice — agent handoff

Slice is a from-scratch reimplementation of Android's Soong build
system, written in [Blood](https://blood-lang.org/) (verified on
v0.0.23; also builds on 0.0.22). It parses `Android.bp` (+ a native
`Android.mk` subset), resolves modules/variants/deps, and streams a
Ninja manifest. Goals: 100% Soong parity, faster than Soong,
<16 GiB RAM.

## Status (2026-12-25, strict generation DONE; compile-at-scale in progress)

Strict full-tree generation is complete on two trees (artemisOS
no-product, and the `artemis_gsi_a64` build tree at
`/run/media/guesty/ArtemisBuild/.../tree`), ~186 numbered blockers
fixed in total (see `git log`; HEAD moves fast — do not pin a hash
here). Kati delegation is fully working (bridges staged under
`<out>/soong/`, make-only delegation list, `AndroidProducts.mk`
registry staging, combined wrapper subninjas the Kati manifest).

- `blood check` passes; **283 tests pass** (native).
- Full-tree GSI cold gen (`slice-full-1mAEX2`, `--force --lenient
  --product artemis_gsi_a64 -j 32`, 15,703 `Android.bp`, 68 `Android.mk`,
  72,631 modules → 149,834 instances, 1,585,200 edges): **2m01.11s wall**,
  **8.52 GiB peak RSS**, **3.3 GiB `build.ninja`** (down from 27 GiB /
  9m59s before cc flag hoisting, `gen_headers` phony grouping, and O(N²)
  `by_base` indexing in `emit_module_info_inner`). Stage split:
  discovery 3.4s, load 0.6s, graph 58.7s, emit `build.ninja` 53.5s,
  make-stubs + `module-info.json` (82,988 entries, 266 MiB) + wrappers
  4.9s. Prior strict full-tree runs: artemisOS 6m12s / 8.95 GiB /
  1,535,468 edges + 413 MiB Kati manifest; GSI 7m39s / 9.04 GiB /
  1,578,685 edges. No-op rerun 10.2s. Do not trust timings taken while
  a real Soong/siso build is running — the machine swaps/freezes.
- Module parity vs Soong (GSI, **actual measured**): **73,664 / 74,761 =
  98.53% recall, 88.76% precision** (82,988 unique entries, 0 dupes;
  1,097 missing in `/tmp/opencode/gap_actual.txt`), up from 79.5% recall
  / 86.6% precision. `.ndk`, `_denylist`, `.docs`, `.xml`, and
  `droidstubs.api.contribution` are all at **0 remaining**. Remaining
  1,097: `api.contribution` (316), `stubs.source` (278), `prebuilt_*`
  (252), `prebuilt_*.stubs*` (176), `other` (47), `wear-sdk*.api.*`
  (12), `compat_test` (8), `*-tradefed-gen` (8).
- Module parity vs Soong (artemisOS `sdk_phone64_x86_64`, **actual
  measured** against the 73,888 `module_name=` tags in
  `out/soong/build.sdk_phone64_x86_64.{0..9}.ninja`): companion-
  synthesis campaign (`SLICE_VERSION_NUM` 29) lifts **precision 93.87%
  → 99.13%** (648 extra) at **99.79% recall** (157 missing), 0 dupes,
  74,379 `module-info.json` entries, cold gen 1m56s / 8.87 GiB. Fixed
  (Soong-faithful): aconfig `-aconfig-{java,cc,rust}` companions are no
  longer Soong modules (`_info_skip`, ~927 gone); AIDL unversioned
  `-<backend>[-source]` only for `unstable:true`, bare `-V<n>`
  `_info_skip`; HIDL drops unversioned `-cpp`/`-java`, `-Vx.y-cpp`,
  `_genc++_sources`, unversioned `-java-constants`, and gates java
  companions on `gen_java`; `sdk_<scope>_current_*` limited to enabled
  scopes. Residual extras are stale-reference Dec-21 tree modules
  (Apollo/Browser/… + RROs), kati/toybox names with no Soong tag, and
  product-conditional `java_sdk_library` `.xml` / `sdk_*` snapshots.
  Benchmark reference is the stale Dec-20 shards; regenerate Soong
  output (or remount `/dev/sda1` for GSI) before chasing the last mile.
- Compile-at-scale in progress (blockers 82–186): manifest parses
  under ninja; host `liblog.so` builds; device `libc.so` links
  through the bionic bootstrap (whole_static_libs object merging,
  `-nodefaultlibs -nostdlib`, `system_shared_libs: []` suppression,
  in-graph `libdl.so`, `target.bionic` conditionals, rust rlib
  closure + named `rust_alloc_shim` partial gap + platform
  `libc++abi.a`). Full targeted `liblog` and `libbase` closures now
  build with `ninja` rc=0 across all variants; `apexd` is the next
  frontier (sysprop_library C++ backend, cc_library aidl sources,
  symlink-discovery parity, AIDL companion variants, static closure,
  `target.linux_*` for Android, `native_bridge` squashing,
  `rust_protobuf` codegen).
  `rust_protobuf` now emits real edges (protoc + protoc-gen-rs ->
  `mod_<source_stem>.rs` -> rlib; grpc + header_libs/proto_flags
  supported; tools staged from `<top>/out/host`, same contract as
  sysprop_cpp), and rust library output filenames follow Soong's
  exact stem rule (`libapex_manifest_rs.rlib`, not `lib<crate_name>`).
  Current `apexd` blocker: cc-side proto codegen — host
  `stats-log-api-gen` (a `tools:` dep of an apexd genrule) needs
  `protoc --cpp_out` for `libstats_proto_host`'s `.proto` srcs with
  `export_proto_headers`; Slice has no cc proto support yet (only
  java `--java_out` and the new rust `--rs_out`). Mini fixtures +
  leaf targets (`mkbootfs`, `fastboot`, `zlib_bench`, `mkbootimg`,
  arm64 `libz.so`) compile. Full-image compilation is NOT yet done.
- Handoff (2026-12-24): compile smoke loop is `slice --force
  --product artemis_gsi_a64 --top <GSI tree> liblog` (targeted,
  ~1–2 min) then `ninja -f out/combined-artemis_gsi_a64.ninja
  liblog` from the tree root (tools resolve from tree prebuilts;
  no PATH setup needed). Frontier: `apexd` closure (`rust_protobuf`
  landed; next: cc-side proto codegen — `protoc --cpp_out` +
  `export_proto_headers` propagation for `stats-log-api-gen` /
  `libstats_proto_host` — then generated/proto/rust deps), then
  java subset. Swarm/subagents are allowed; if used, user requires
  Hy4.1 flash Free on High model only.
- Git: `origin` = Artemis-Development-Group/slice, commits authored
  as GuestyMC (git config already set). **Never commit
  `.slice-trial/`** (toolchains, reference clone, multi-GB trial
  outputs). HEAD moves fast — see `git log` (do not pin a hash here).

## Building & testing Slice

Needs Blood 0.0.23 (Linux/macOS binaries; on Windows use WSL2 Ubuntu)
and Clang 16+ for linking tests/binaries:

```sh
PATH="$PWD/.slice-trial/toolchain:/usr/lib64/rocm/llvm/bin:$PATH" blood check
PATH="$PWD/.slice-trial/toolchain:/usr/lib64/rocm/llvm/bin:$PATH" blood test
PATH="$PWD/.slice-trial/toolchain:/usr/lib64/rocm/llvm/bin:$PATH" blood build slice.main -o slice
./slice --help
```

On this machine: Blood 0.0.23 lives at `.slice-trial/toolchain/blood`
(0.0.22 backup in `.slice-trial/toolchain022-backup`); Clang is the
ROCm LLVM in `/usr/lib64/rocm/llvm/bin` (not on PATH by default —
tests refuse to link without it). Trial outputs go in NEW unique
dirs under `.slice-trial/`; never reuse an old `artemis-graph-*` out
dir for a cold run. **WARNING: do not run Slice generation while a
real Soong/siso build is in progress** — the machine (31 GiB RAM)
swaps itself to a crawl/freeze. One heavy generator at a time.
If your PC already has a full AOSP checkout (e.g.
`/home/guesty/artemisOS`), run Slice against it directly:

```sh
D=$(mktemp -d "$PWD/.slice-trial/artemis-XXXXXX")
/usr/bin/time -v ./slice -v --log "$D/slice.log" --force --lenient -j 32 \
  --top /home/guesty/artemisOS --out "$D/out" > "$D/time.log" 2>&1
grep -E "Maximum resident|Elapsed" "$D/time.log"
./slice --lenient --run mkbootfs   # smoke compile targets (strict probes: drop --lenient)
```

Manifest diffs vs Soong on the same tree use the streaming differ in
`/tmp/opencode/diffharness2/diff3.py` (outputs in `out-gsi/`).
Canonical manifest is `<out>/slice/build.ninja` (1.58M edges on
artemisOS); Soong's combined shards carry ~2.07M outputs — module
parity is the meaningful metric today (97.9% predicted recall after
the module-info synthesis campaign, see Status; residual 1,558 names
listed in `/tmp/opencode/gap2.txt`).

Notes: `--lenient` downgrades unknown-module/duplicate errors to
warnings (needed on partial trees). `--force` regenerates even when
the fingerprint matches (needed after generator changes — see below).
Android device variants need an NDK sysroot:
`--sysroot <ndk>/toolchains/llvm/prebuilt/linux-x86_64/sysroot`
plus `android_cc`/`android_cxx` in `--config` JSON pointing at the
NDK clang (see `docs/ARCHITECTURE.md`).

## Layout

| File | Role |
| --- | --- |
| `main.blood` / `cli.blood` | entrypoint, flags, driver (discovery → fingerprint → load → resolve → emit → optional ninja) |
| `value.blood` | `Value`/`Prop`/`Module` model + rendering |
| `bp.blood` | Blueprint (`.bp`) lexer/parser (vars, `select()`, additive exprs) |
| `json.blood` | config JSON reader |
| `config.blood` | `Config`, `Variant{os,arch,image,sdk,sanitize,lto}`, triples, product/soong_config vars, tool fields |
| `graph.blood` | defaults/templates, conditionals, soong_config (scoped), `select()` eval, variants, deps, topo, namespaces/visibility, parallel instance building |
| `mk.blood` | `Android.mk` evaluator (`define`/`eval`/`foreach`, restricted `$(shell)` emulator, `inherit-product`, `$(origin)`, `$(file)`) |
| `emit.blood` | streaming Ninja writer, rules (incl. `slice_hidl`/`slice_cc_as`/`slice_strip`), DP glob matcher, escaping |
| `families.blood` | per-family emitters (cc incl. stanzas/STL, java/android aapt2→javac→d8→signapk, apex, aidl/hidl, aconfig, rust, python, sh, prebuilt, genrule) + bridge outputs (`EmitCache` threaded through) |
| `fingerprint.blood` | FNV-1a hashing, generation fingerprint (`SLICE_VERSION_NUM` currently 24), parse cache |
| `fsx.blood` | fault-converting fs wrappers |
| `main.blood` logging | `-v` stage banners, `--log FILE` (buffered `Logger`; live tail is stderr/time.log) |
| `docs/ARCHITECTURE.md` | design + incremental guarantees |
| `docs/ROADMAP.md` | parity ledger — read this first for what's left (partially stale vs code) |
| `examples/mini*/` | tiny self-contained trees: `mini`, `mini-aconfig`, `mini-aidl`, `mini-apex`, `mini-app`, `mini-hidl`, `mini-sdk` |
| `.slice-trial/reference/android_build_soong` | pinned Soong reference (LineageOS `lineage-24.0`, `e25cd8c`) for parity checks — do not commit |

## Blood gotchas (learned the hard way — compiler is strict)

- Return type precedes effects: `fn f() -> T fails { E }`, never
  `fails { E } -> T`.
- `let mut` was removed: plain `let` is mutable until borrowed.
- `fails` functions propagate with `?` even inside `try {}` — write
  `try { f()? } catch { ... }`.
- Reads/moves are call-site conventions: read params borrow; kept
  values need `.clone()` or `from {}` on the signature; views cannot
  escape (clone slices you store/return).
- String interpolation is `$ident` or `${expr}` only — `$obj.field`
  and `$s[0..idx]` do **not** do what you expect; brace them.
  Literal `$` in a string is `$$`, or use `\u{24}`.
- `${` as literal text opens a hole — compare bytes instead.
- Cross-file private dot-calls can fail: e.g. `Logger.flush_quiet`
  needed a free-function wrapper (`log_flush`); `Logger.open` is `pub`.
- `for_n_bounded` returns results in index order (verified in std).
- Concurrent agents hammering the Blood store make `blood test`
  refuse (`executed=0`); retry when quiet, or verify in an isolated
  copy with a real clang shim. VM lane: `blood test --engine vm`.
- Tests: `blood test` (native; some tests need native engine).

## Incremental model (the three guarantees)

1. Clean build works (`slice --run <target>`).
2. Second run does no Slice work: content-hash fingerprint of all
   `.bp`/`.mk` files + config + glob results; unchanged ⇒ exit early.
   **Bump `SLICE_VERSION_NUM` in `fingerprint.blood` whenever generator
   output changes** (the fingerprint does not hash Slice's own code).
3. Edits rebuild only dependents: Ninja depfiles + `restat`; only
   `.bp`/`.mk`/config feed the fingerprint (source edits don't
   trigger regeneration).

## Remaining work (priority order)

Encounter-driven from here — run strict generation + real compiles,
fix the top blocker, repeat:
1. ✅ **Strict-mode (non-lenient) full-tree generation** — done
   (rc=0 on artemisOS + GSI tree, incl. Kati stage). Regression-check
   with a strict probe after generator changes.
2. Compile at scale with the real sysroot/tools — in progress
   (blockers 82–187 cleared; bionic bootstrap links, `rust_protobuf`
   codegen + Soong-exact rust output naming landed; the `apexd`
   closure is the current frontier — next blocker: cc-side proto
   codegen, `protoc --cpp_out` + `export_proto_headers` propagation).
   Keep fix-one-blocker-at-a-time: targeted
   gen + `ninja <target>` on the GSI tree, then larger closures.
3. Edge-parity gaps vs Soong: api-txt synthesis, vndk naming,
   hidl companion naming, java (largest), copy_prebuilt, aidl,
   aconfig, license_metadata, cc_compile variants, kotlin, dex.
4. Missing/minimal machinery: dexpreopt stamps, R8 edge, and aapt2
   splits/overlays landed **minimal** in round 8 (`d41d9bb`) — full
   fidelity still open; bootclasspath modeling, sanitize/LTO/
   native-bridge/host-cross dep transitions in families `find_inst`
   (graph side done), apex validation/compression completeness,
   HIDL companions graph-side, packaging/dist/image assembly.
5. ✅ Kati invocation verified against real product-config runs
   (ckati from the tree on both test trees). Per-package Ninja
   shards, finder cache, generation perf (emit is the hot spot:
   sequential render ~84s of ~143s slice-time idle; parallel
   render measured slower + 21 GiB RSS, reverted — glob expansion
   in `module_outputs`/`src_files` is the known remaining cost).

Strict-probe loop (round 9 onward): one blocker at a time — run a
strict probe, fix only the top blocker, re-probe. Always
`nice -n 10`, always a NEW unique dir
(`.slice-trial/strict9-<n>-XXXXXX` via `mktemp -d`), never reuse an
old out dir for a cold run, and **never run concurrent with the
user's Soong/siso build or another Slice generation** (one heavy
generator at a time; the machine swaps/freezes):

```sh
D=$(mktemp -d "$PWD/.slice-trial/strict9-XXXXXX")
nice -n 10 /usr/bin/time -v ./slice -v --log "$D/slice.log" --force -j 32 \
  --top /home/guesty/artemisOS --out "$D/out" > "$D/time.log" 2>&1
```

Conventions learned the hard way:
- Round-9 resolution/visibility semantics (all landed): duplicates
  are **package-scoped** (different packages coexist with a warning;
  `.bp` wins over a same-dir `Android.mk` translation); release-flag
  defaults come from `build/release/flag_declarations/*.textproto`;
  product variables fall back to `<top>/out/soong` variables files;
  bare dep names prefer the same package (dir-keyed map);
  `#impl`/`#stub` dep suffixes are stripped; visibility
  pseudo-targets (`//visibility:...`, `:__subpackages__`) are not
  module deps; cycle errors print the DFS path. `recovery:true` and
  device-tests-only modules get no host variant; host referrers fall
  back to the primary device variant.
- Visibility dep-tag exemptions (round 9): strict visibility is NOT
  enforced for `phony` `required` deps, genrule `tools`/`tool_files`,
  bootclasspath fragments, `ndk_translation_package` deps, deps on
  prebuilt / `java_import` / `android_app_certificate` / `apex_key`
  targets, `certificate:` deps, and `from_mk` (Android.mk-originated)
  edges. Semantics: same-package always passes;
  `//visibility:override` discards preceding rules; `any_*_partition`
  rules modeled; inherited `:__subpackages__` resolves against the
  **defining** package; relative entries are defining-package-relative
  and compared as top-relative dirs.
- Discovery (round 9): `Android.bp` files plus Blueprint
  `build=[...]`-listed sibling `.bp` files are loaded (NOT every
  `*.bp`: fragments like crosvm's cargo2android_arch.bp are not
  standalone and must be skipped).
- Synthesized modules (never declared in-tree): versioned-AIDL
  companions incl. nextVersion (last frozen + 1, unless
  `unstable:true`) and `-source` forms (rounds 8–10);
  `java_sdk_library` stub-scope companions (`.stubs[.exportable]<suffix>`,
  `.from-text/.from-source`, `.impl`), `sdk_<kind>_current_<base>`
  and demand-driven `sdk_<kind>_<level>_android[...]` snapshots,
  `dump-oat-<image>` phonies, HIDL `-V<ver>-<backend>` /
  `-java-constants` (when `gen_java_constants`) / `<name>.xml`
  companions, apex-variant `<module>.<apex>` clones, rust
  `prebuilt_<name>` toolchain companions, `sysprop_library`
  backend modules (cc `lib<Base>`, java-gen/java, rust; parent
  renamed `<Base>_sysprop_library`), and `combined_apis`
  generated modules (merged-txt formula + fixed-name stubs/impl).
  Keep synthesized clones free of inherited dep props (incl.
  nested struct fields and scalar `:mod` refs like jarjar_rules)
  that would create self-cycles.
- Dep resolution fallbacks (rounds 9–10): arch-less referrers try
  primary-device + image variants; non-device referrers fall back
  to primary device (all arches, then images); host-secondary /
  cross-host referrers with a known-but-variantless target are
  skipped silently (Soong lazy variants). `apex`/`apex_test` take
  the arch-less common variant (Soong `android_common`);
  `prebuilt_apex` stays per-arch. `recovery:true` and
  device-tests-only modules get no host variant. Fullname
  `//dir:name` refs search every ancestor dir of the module.
- Emitter must use graph-resolved deps (`find_inst_dep` over
  `g.deps[depender]`), not bare-name re-resolution — the round-10
  Java classpath bug came from re-resolving by name globally.
- Identical duplicate module definitions dedupe even in strict mode;
  differing duplicates still error. `--lenient` additionally
  downgrades unknown deps / unsupported `.mk` / per-file `.bp`
  parse errors to warnings — strict mode must fail loudly.
- `certificate:` on `android_app_certificate` is a keystore name,
  not a module dep (excluding it fixed a spurious apex cycle).
- Output layout: canonical manifest `<out>/slice/build.ninja`;
  Soong-compat wrappers subninja it top-relative.
- Swarm agents: single-owner file assignments, `blood check` +
  targeted tests in isolated copies when the shared store contends.
