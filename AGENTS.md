# Slice — agent handoff

Slice is a from-scratch reimplementation of Android's Soong build
system, written in [Blood](https://blood-lang.org/) (v0.0.19 API).
It parses `Android.bp` (+ a native `Android.mk` subset), resolves
modules/variants/deps, and streams a Ninja manifest. Goals: 100%
Soong parity, faster than Soong, <16 GiB RAM.

## Status (2026-12-23)

- `blood check` passes; **29/29 tests pass** (native).
- End-to-end compiled from a real AOSP subset: `mkbootfs`,
  `fastboot`, `zlib_bench`, `mkbootimg` (python), and an Android
  arm64 `libz.so` (NDK sysroot). See `docs/ROADMAP.md`.
- Generation over a 1,253-file subset: **4m11s cold, 31 MB peak RSS**;
  no-op second run **0.9s**. Full-tree test is the main open item.

## Building & testing Slice

Needs Blood 0.0.19 (Linux/macOS binaries; on Windows use WSL2 Ubuntu)
and Clang 16+ for linking tests/binaries:

```sh
blood check
blood test
blood build slice.main -o slice
./slice --help
```

On this machine (Windows + WSL2): Blood lives at `/opt/blood/blood`
inside Ubuntu; the repo is synced to `~/Slice` in WSL for builds;
helper scripts are in `C:\Users\f1094\blood-tools\wsl-*.sh`
(machine-specific, recreate as needed). **If your PC already has a
full AOSP checkout**, run Slice against it directly:

```sh
cd <aosp-tree>
/usr/bin/time -v <path-to-slice> --lenient > /tmp/slice-gen.log 2>&1
grep -E "Maximum resident|Elapsed" /tmp/slice-gen.log
<path-to-slice> --lenient --run mkbootfs   # smoke compile targets
```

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
| `config.blood` | `Config`, variants, triples, product/soong_config vars |
| `graph.blood` | defaults, conditionals, soong_config, `select()` eval, variants, deps, topo |
| `mk.blood` | `Android.mk` subset evaluator (`define`/`eval`/`foreach`, substitution refs) |
| `emit.blood` | streaming Ninja writer, rules, glob expansion |
| `families.blood` | per-family emitters (cc/java/genrule/prebuilt/rust/python/sh) + bridge outputs |
| `fingerprint.blood` | FNV-1a hashing, generation fingerprint, parse cache |
| `fsx.blood` | fault-converting fs wrappers |
| `docs/ARCHITECTURE.md` | design + incremental guarantees |
| `docs/ROADMAP.md` | parity ledger — read this first for what's left |
| `examples/mini/` | tiny self-contained tree (bp + mk + genrule + java + prebuilt) |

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
- Tests: `blood test` (native; some tests need native engine).
  `blood test --engine vm` works without a linker on Windows.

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

From `docs/ROADMAP.md`: full-tree generation test + stub-count drive
to zero (apex family, aapt2/APK pipeline, aidl/hidl, sdk snapshots),
namespaces/visibility, per-package Ninja shards, `$(shell)`-stamp
evaluation for `.mk`, finder cache, generation perf profiling
(`module_outputs`/`src_files` glob expansion is the known hot spot).

A partial shallow sync of `android17-release` may exist at
`~/aospfull` on the original machine (~22 GB, killed mid-sync);
delete it or `repo sync` to resume. Disk was the constraint there.
