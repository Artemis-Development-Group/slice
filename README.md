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
(artemisOS and an `artemis_gsi_a64` build tree): 15,643
`Android.bp` files, ~67k modules → ~147k instances incl. synthesized
companions, ~1.58M Ninja edges, **~9 GiB peak RSS** — well inside
the 16 GiB goal — plus a full Kati manifest for the mk-only modules
and the Soong-compat outputs (`build-<product>.ninja`,
`soong/build.ninja`, `combined<suffix>.ninja`, `Android-<product>.mk`,
`make_vars`, `module-info.json`) that `m`, Kati, and atest expect.
Module-name parity vs Soong on the GSI tree is 97.9% predicted
recall / 88.8% precision after the module-info synthesis campaign
(see `docs/ROADMAP.md` for the residual buckets).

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
