# Slice

Slice is a from-scratch reimplementation of [Soong](https://android.googlesource.com/platform/build/soong),
the Android build system, written in [Blood](https://blood-lang.org/).
It reads `Android.bp` files (Blueprint syntax) and — for backward
compatibility — the older `Android.mk` files, resolves the module graph,
and streams a Ninja build file you can feed to `ninja`.

The goal is feature parity with Soong while being faster and fitting in
16 GiB of RAM, so a full Android build fits on a midrange laptop.

## Status

Slice is at **v0.1**, verified building and testing with Blood 0.0.19
(in WSL2 Ubuntu: `blood check`, 29/29 `blood test`, and end-to-end
`slice --run` builds of `examples/mini`, `mkbootfs`, `fastboot`,
`zlib_bench`, `mkbootimg`, and an Android arm64 `libz.so` against the
NDK sysroot — all from a real AOSP tree subset). Implemented: the Blueprint
parser, module/defaults/conditional resolution, variant-aware
dependency graph, the main module families (`cc_*`, `java_*`,
`genrule`, `filegroup`, `prebuilt_*`), a native `Android.mk` subset
evaluator with Kati delegation, streaming Ninja emission, and the
incremental-generation fingerprint. Remaining parity work is tracked
in [`docs/ROADMAP.md`](docs/ROADMAP.md); the design is in
[`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md).
AI agents: start with [`AGENTS.md`](AGENTS.md) (build/test commands,
Blood gotchas, full-tree test procedure).

## Building Slice

Slice needs the Blood compiler (v0.0.19 or later) plus Clang 16+:

```sh
blood test          # run the test suite
blood build slice.main -o slice
./slice --help
```

> Blood is pre-alpha and changes quickly. Slice pins the v0.0.19 API.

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
| `emit.blood` | Ninja writer + module emitters |
| `fingerprint.blood` | hashing, parse cache, no-op detection |
| `docs/` | design and parity roadmap |

## License

MIT. Slice is an independent reimplementation; Android, Soong and
Blueprint are trademarks of Google LLC. This project is not affiliated
with Google.
