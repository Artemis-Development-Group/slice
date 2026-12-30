# Slice

Slice is a from-scratch reimplementation of [Soong](https://android.googlesource.com/platform/build/soong),
the Android build system, written in [Blood](https://blood-lang.org/).
It reads `Android.bp` files (Blueprint syntax) and — for backward
compatibility — the older `Android.mk` files, resolves the module graph,
and streams a Ninja build file you can feed to `ninja`.

Slice aims to match Soong’s features and improve generation speed while
keeping combined Slice and Kati memory below 4 GB during generation.

## Status

**Keep Soong for production Android builds.** Slice can generate full
graphs and compile selected targets. Some modules still produce phony or
partial rules, and a complete Android image has yet to build with Slice.
Use a separate output directory when testing against an existing checkout.

Slice is at **v0.1** and is developed against Blood **0.0.26**
(`blood check` clean, **347 tests passing**). Strict full-tree generation
with Kati succeeds on `artemis_gsi_a64` and `sdk_phone64_x86_64`. Both
runs use the Android tree's prebuilt `ckati` and emit over 1.37 million
Slice Ninja edges each. Sampled peak RSS for Slice and Kati combined
was **3.23 GB on GSI** and **3.28 GB on SDK** during cold generation.

On December 28, 2026, Slice reached **100% module-name precision and recall**
on both measured products. The GSI index matched all **74,778** names in
the December 27 Soong shards. The SDK index matched all **75,112** names
in freshly generated December 28 shards. Neither comparison had extra or
missing names. See the [comparison procedure](docs/ROADMAP.md).

Matching names does not establish equivalent variants, build commands,
dependencies or installed files.

On Android 11, `aosp_n112` passes strict full-tree generation with Kati.
The combined Ninja manifest builds seven `liblog` and eight `libbase` shared
libraries plus both host and device Wi-Fi certificate bundles. Targeted
Ninja builds also complete for `libcutils`, `libutils`, `libbinder`,
`servicemanager`, `libcrypto`, `apexd` and `init_second_stage` (including
both normal and recovery `init` binaries). See
[Android 11 readiness](docs/ROADMAP.md#android-11-readiness).

Earlier artemisOS benchmark figures remain in the
handoff notes in [`AGENTS.md`](AGENTS.md).

Historical stage split on the lenient `artemis_gsi_a64` run (`slice-full-1mAEX2`):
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
compile-at-scale now builds the Android 11 `liblog`, `libbase`,
`libcutils`, `libutils`, `libbinder`, `servicemanager`, `libcrypto`,
`apexd` and `init_second_stage` closures with Ninja, but full-image
compilation and the Java/framework subset remain the next frontier
(see the numbered blocker log); dexpreopt, R8, and aapt2 splits/overlays
exist only in minimal form (round 8); packaging/image assembly is not
yet done; plus assorted long-tail family details (api-txt synthesis,
vndk naming, hidl companion naming).
The design is in [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md).
AI agents: start with [`AGENTS.md`](AGENTS.md) (build/test commands,
Blood gotchas, full-tree test procedure).

## Building Slice

Slice needs the Blood compiler (pinned to v0.0.26) plus Clang 16+:

```sh
blood test          # run the test suite
blood build slice.main -o slice
./slice --help
```

> Blood is pre-alpha and changes quickly. Slice is verified against
> the Blood 0.0.26 API.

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
and turns it into the same module graph as `Android.bp`. For unsupported
constructs in strict full-tree runs, Slice looks for `ckati` or `kati` on
`PATH`, then tries the Android tree's build-tools prebuilt. Use `--kati off`
to disable delegation. See [Architecture](docs/ARCHITECTURE.md).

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
