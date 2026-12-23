# Slice — agent handoff

Slice is a from-scratch reimplementation of Android's Soong build
system, written in [Blood](https://blood-lang.org/) (verified on
v0.0.21; also builds on 0.0.19). It parses `Android.bp` (+ a native
`Android.mk` subset), resolves modules/variants/deps, and streams a
Ninja manifest. Goals: 100% Soong parity, faster than Soong,
<16 GiB RAM.

## Status (2026-12-23, round 7 landed, `c111d98`)

- `blood check` passes; **235/235 tests pass** (native).
- Full-tree generation over artemisOS (15,643 `Android.bp`, 64
  `Android.mk`, ~66,837 modules): 70,212 instances, 499,835 edges,
  **7.7 GiB peak RSS** (lenient). An earlier uncontended run took
  33.1s @ 216% CPU (381k edges, pre-round-7); do not trust timings
  taken while a real Soong/siso build is running — the machine
  swaps and freezes (see below).
- End-to-end compiled: `examples/mini*` fixtures and real-tree leaf
  targets (`mkbootfs`, `fastboot`, `zlib_bench`, `mkbootimg`, arm64
  `libz.so` vs NDK sysroot). Full-image compilation is NOT yet done.
- Git: `origin` = Artemis-Development-Group/slice, commits authored
  as GuestyMC (git config already set). **Never commit
  `.slice-trial/`** (toolchains, reference clone, multi-GB trial
  outputs). HEAD: `51dec54` (README refresh).

## Building & testing Slice

Needs Blood 0.0.21 (Linux/macOS binaries; on Windows use WSL2 Ubuntu)
and Clang 16+ for linking tests/binaries:

```sh
PATH="$PWD/.slice-trial/toolchain:/usr/lib64/rocm/llvm/bin:$PATH" blood check
PATH="$PWD/.slice-trial/toolchain:/usr/lib64/rocm/llvm/bin:$PATH" blood test
PATH="$PWD/.slice-trial/toolchain:/usr/lib64/rocm/llvm/bin:$PATH" blood build slice.main -o slice
./slice --help
```

On this machine: Blood 0.0.21 lives at `.slice-trial/toolchain/blood`
(0.0.19 backup in `.slice-trial/toolchain019-backup`); Clang is the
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
`/tmp/opencode/diffharness2/diff3.py` (outputs in `out3/`). Canonical
manifest is `<out>/slice/build.ninja` (~500k edges); Soong's is
~1.69M edges — remaining gap is concentrated in java/copy_prebuilt/
aidl/aconfig/license/cc_compile/kotlin/dex outputs.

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
| `fingerprint.blood` | FNV-1a hashing, generation fingerprint (`SLICE_VERSION_NUM` currently 16), parse cache |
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
1. Strict-mode (non-lenient) full-tree generation: config
   completeness, differing-duplicate errors, Kati-only constructs.
2. Compile at scale with the real sysroot/tools (thousands of edges);
   every leaf target so far is a small subset.
3. Edge-parity gaps vs Soong: java (largest), copy_prebuilt, aidl,
   aconfig, license_metadata, cc_compile variants, kotlin, dex.
4. Missing machinery: dexpreopt, R8 shrinking, aapt2 splits/
   overlays/RRO variants, bootclasspath modeling, sanitize/LTO/
   native-bridge/host-cross dep transitions in families `find_inst`
   (graph side done), apex validation/compression completeness,
   HIDL companions graph-side, packaging/dist/image assembly.
5. Kati invocation verified only with a fake ckati — test against a
   real product-config run. Per-package Ninja shards, finder cache,
   generation perf (glob expansion in `module_outputs`/`src_files`
   is the known hot spot; graph+emit stages dominate when uncontended).

Conventions learned the hard way:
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
