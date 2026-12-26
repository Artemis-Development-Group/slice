# Slice

Slice is a from-scratch reimplementation of [Soong](https://android.googlesource.com/platform/build/soong),
the Android build system, written in [Blood](https://blood-lang.org/).
It reads `Android.bp` files (Blueprint syntax) and — for backward
compatibility — the older `Android.mk` files, resolves the module graph,
and streams a Ninja build file you can feed to `ninja`.

The goal is feature parity with Soong while being faster and fitting in
16 GiB of RAM, so a full Android build fits on a midrange laptop.

## Status

Slice is at **v0.1** and is developed against Blood **0.0.23**
(`blood check` clean, **283 `blood test` cases passing**). Strict
(non-lenient) full-tree generation is **complete** on two trees
(artemisOS and an `artemis_gsi_a64` build tree): 15,703
`Android.bp` / 68 `Android.mk` files, 72,631 modules → 149,834
instances incl. synthesized companions, 1,585,200 Ninja edges in a
**3.3 GiB `build.ninja`** (down from 27 GiB; ~half of Soong's
6.11–7.2 GiB shards), generated **cold in 2m01s** at **8.52 GiB peak
RSS** — well inside the 16 GiB goal — plus a full Kati manifest for
the mk-only modules and the Soong-compat outputs
(`build-<product>.ninja`, `soong/build.ninja`, `combined<suffix>.ninja`,
`Android-<product>.mk`, `make_vars`, `module-info.json`) that `m`,
Kati, and atest expect.
Module-name parity vs Soong on the GSI tree is **98.53% actual recall**
(73,664 / 74,761 names, **88.76% precision**, 0 duplicates, 1,097
remaining — see [`docs/ROADMAP.md`](docs/ROADMAP.md) for the exact
residual buckets).

On the on-disk `sdk_phone64_x86_64` (artemisOS) tree — benchmarked
against the 73,888 unique `module_name=` tags in
`out/soong/build.sdk_phone64_x86_64.{0..9}.ninja` — the companion-
synthesis campaign (aconfig / AIDL / HIDL / `sdk_<scope>_current_*`
faithfulness, `SLICE_VERSION_NUM` 29) lifts precision from 93.87% to
**99.13%** (648 extra) while holding **99.79% recall** (157 missing),
0 duplicates, 74,379 `module-info.json` entries, cold gen **1m56s** at
8.87 GiB peak RSS. The residual extra/missing buckets are dominated by
(a) genuinely-new Dec-21 tree modules absent from the stale Dec-20
shards (Apollo/Browser/Email/… + their RROs), (b) kati/toybox modules
that have no Soong shard tag, and (c) product/variant-conditional
`java_sdk_library` `.xml` / `sdk_<scope>_current_*` snapshots — see
[`docs/ROADMAP.md`](docs/ROADMAP.md).

Stage split on the `artemis_gsi_a64` cold gen (`slice-full-1mAEX2`):
discovery 3.4s, load 0.6s, graph ready 58.7s, emit `build.ninja`
(3.3 GiB) 53.5s, `Android-<product>.mk` + `module-info.json` (82,988
entries, 266 MiB) + wrappers 4.9s → **2m01.11s total** (down from
9m58.96s / 27 GiB before hoisting cc flags + `gen_headers` phony
grouping and fixing the O(N²) `module-info.json` scan).

Implemented: the Blueprint parser (vars, `select()`, additive
expressions), defaults/conditionals/`soong_config` resolution,
variant axes (host/device, multilib, image, SDK, sanitize, LTO),
namespaces and visibility, parallel discovery/instance-building/
emission, the module families (`cc_*` incl. `static:`/`shared:`
stanzas and STL/version-script/system-lib handling, `java_*`/
`android_app` with the aapt2/javac/d8/signapk pipeline, `apex` +
`prebuilt_apex` packaging, `aidl_interface` + companions, `aconfig_*`,
`hidl_interface`, `rust_*`, `python_*`, `sh_binary`, `genrule`,
`filegroup`, `prebuilt_*`), a native `Android.mk` evaluator (incl. a
restricted `$(shell)` emulator and `inherit-product`) with Kati
delegation, and the content-hash incremental fingerprint (an
unchanged second run does no generation work). End-to-end compiled
so far: the `examples/mini*` fixtures plus real-tree leaf targets
such as `mkbootfs`, `fastboot`, `zlib_bench`, `mkbootimg`, an
Android arm64 `libz.so` against the NDK sysroot, and the bionic
`libc.so` bootstrap link.

Not yet complete — tracked in [`docs/ROADMAP.md`](docs/ROADMAP.md):
compile-at-scale is in progress (host `liblog.so` builds; device
`libc.so` links through the bionic bootstrap; full targeted `liblog`
and `libbase` closures build with Ninja; `apexd` is the next frontier
— see the numbered blocker log); dexpreopt, R8, and aapt2 splits/overlays
exist only in minimal form (round 8); full compilation of a
complete Android image and packaging/image assembly are not yet
done; plus assorted long-tail family details (api-txt synthesis,
vndk naming, hidl companion naming).
The design is in [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md).
AI agents: start with [`AGENTS.md`](AGENTS.md) (build/test commands,
Blood gotchas, full-tree test procedure).

## Building Slice

Slice needs the Blood compiler (developed and verified against
v0.0.23) plus Clang 16+:

```sh
blood test          # run the test suite
blood build slice.main -o slice
./slice --help
```

> Blood is pre-alpha and changes quickly. Slice is verified against
> the Blood 0.0.23 API (verified: 283/283 tests pass; also builds with 0.0.22).

## Using Slice

```sh
# Generate out/slice/build.ninja from the Android.bp/Android.mk tree
# rooted at the current directory (like soong_build + soong_ui):
slice

# Generate, then build with Ninja:
slice --run my_binary           # targets are module names

# Only generate for one target and its dependencies:
slice --emit library_name
```

A second run with no changed inputs does no generation work at all: it
prints `slice: up to date` and leaves `build.ninja` untouched (Ninja
itself then reports no work). Editing a source file rebuilds only the
targets that depend on it, exactly as with Soong — Ninja depfiles track
headers, and `restat` keeps downstream edges clean when a command's
output did not actually change.

### Configuration

Configuration comes from (highest wins first):

1. command-line flags (`--arch`, `--product`, `--out`, `--config`, …)
2. a JSON file passed with `--config` (a subset of Soong's
   `soong.variables` layout — see `docs/ARCHITECTURE.md`)
3. environment (`SLICE_OUT`, `TARGET_PRODUCT`, `TARGET_ARCH`, …)
4. built-in defaults (host-appropriate tools, `arm64`/`x86_64`)

### `Android.mk` compatibility

Slice evaluates the common `Android.mk` dialect natively
(`include $(CLEAR_VARS)`, `BUILD_SHARED_LIBRARY`, `$(call my-dir)`, …)
and turns it into the same module graph as `Android.bp`. Constructs
outside the supported subset fail with a precise message; if `kati`
is on your `PATH`, pass `--kati auto` (the default) and Slice delegates
to it instead, the same way Soong does. See `docs/ARCHITECTURE.md`.

## Layout

| File | What |
| --- | --- |
| `main.blood` / `cli.blood` | entrypoint, flags, driver |
| `value.blood` | the property value + module model |
| `bp.blood` | Blueprint (`.bp`) lexer/parser |
| `json.blood` | the small JSON reader used for config |
| `config.blood` | build configuration |
| `graph.blood` | defaults, conditionals, variants, deps |
| `mk.blood` | `Android.mk` subset evaluator |
| `emit.blood` | streaming Ninja writer, rules, glob expansion |
| `families.blood` | per-family emitters (cc/java/android/apex/aidl/rust/python/sh/prebuilt/genrule) + bridge outputs |
| `fsx.blood` | fault-converting filesystem wrappers |
| `fingerprint.blood` | hashing, parse cache, no-op detection |
| `docs/` | design and parity roadmap |

## License

MIT. Slice is an independent reimplementation; Android, Soong and
Blueprint are trademarks of Google LLC. This project is not affiliated
with Google.
