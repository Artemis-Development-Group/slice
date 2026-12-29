# Slice architecture

Slice mirrors Soong's pipeline — discover, parse, resolve, generate,
execute (via Ninja) — with the expensive parts redesigned for speed
and a combined Slice and Kati generation target below 4 GB.

## Pipeline

```
config ──► discover Android.bp / Android.mk under the top directory
        ──► fingerprint(inputs) ── unchanged? ──yes──► "up to date", stop
                                        │no
        ◄── parse cache (content-addressed) or fresh parse
        ──► defaults merge ──► conditional properties (arch/os/product_variables)
        ──► variant expansion ──► dependency graph ──► target closure
        ──► streaming Ninja emission ──► out/slice/build.ninja (+ atomic rename)
        ──► makevars bridge (out/slice/makevars.mk) + module-info.json
        ──► [optional] ninja -f build.ninja <targets>
```

Soong phases and their Slice counterparts: Blueprint parsing →
`bp.blood`; Soong mutators (ArchMutator, ProductVariableMutator, …) →
the resolve stage in `graph.blood`; module `GenerateAndroidBuildActions`
→ emitters in `emit.blood`; Blueprint's Ninja writer → the streaming
writer (Soong materialises one giant string; Slice flushes every MiB);
`soong_ui`/`m` → `main.blood`.

## The three incremental guarantees

Soong achieves these with a regeneration check in `soong_ui` plus
Ninja's own `.ninja_log`/`.ninja_deps`. Slice keeps the same contract
but makes generation itself content-addressed:

1. **Clean build works.** `slice --run <target>` generates
   `out/slice/build.ninja` and invokes Ninja. Rules carry depfiles
   (`-MMD -MF $out.d`) and `restat = 1`.
2. **Second run does no Slice work.** Every input (each `.bp`/`.mk`
   file, the config, Slice's own version) is hashed (FNV-1a-64 with a
   SplitMix64 finaliser — a fingerprint, not cryptography). The
   fingerprint is stored next to `build.ninja`. If it matches and
   `build.ninja` exists, Slice exits without rewriting anything.
   Unchanged files are not even re-parsed: parsed modules live in a
   content-addressed cache under `out/slice/cache/`, keyed by the same
   hash. Editing one `.bp` file re-parses only that file.
3. **An edit rebuilds only dependents.** Source edits are invisible to
   Slice (only `.bp`/`.mk`/config files feed the fingerprint); Ninja
   re-runs exactly the edges whose inputs changed (command hash in
   `.ninja_log`, header deps in `.ninja_deps`). A `.bp` edit
   regenerates `build.ninja` and Ninja prunes the rest.

## Generation memory

Soong's Go process holds a reflected struct tree per module, builds a
6–10 GiB `build.ninja` as one string per product, and parses every
`Android.bp` file even for unrelated targets. Slice instead:

- stores one flat `Vec<Module>` of owned values (no GC, no reflection);
- streams Ninja output in 1 MiB chunks, never holding the whole file;
- hoists per-module cc flags (`cv_<idx>{s|d}_*`) and groups repeated
  generated-header implicit deps behind a single per-module `phony`
  target (`$gd/.gen_deps_${cv_pfx}`), keeping the full-tree
  `artemis_gsi_a64` `build.ninja` at **3.3 GiB** (down from 27 GiB;
  ~half of Soong's 6.11–7.2 GiB shards);
- indexes `emit_module_info_inner` by base name (`by_base: Map<str, Vec<u64>>`)
  so the earlier GSI benchmark’s bridge + `module-info.json` (82,988 entries, 266 MiB) + wrappers
  finish in **4.9s** (total cold gen **2m01.11s**, **8.52 GiB peak RSS**);
- only *emits* the dependency closure of the requested targets
  (parsing is still whole-tree — names must resolve — but emission,
  the expensive half, is scoped);
- caches parsed modules on disk, so warm runs mostly hash files;
- has no per-property Go interface overhead: `Value` is one enum.

Discovery skips directories marked with `.out-dir` or `.find-ignore`,
including Android output directories with custom names. Glob matching
removes complete literal directory segments before allocating its one-byte
memo cells. Only wildcard patterns enter the expansion cache.

Defaults templates keep the first occurrence of each contributor in
preorder. A shared ancestor therefore occupies one block per template
even in a layered diamond. The height check still uses every child path.
The resolver builds ancestor lookup keys only for names used in qualified
references. It includes image and Rust fallback names. During rendering,
Slice caches shared dependency exports and static closures. Each C/C++
flavour consumes its own flattened include and link lists immediately.
After writing the module index, Slice releases the graph and emission
caches before launching Kati. It packs the alias names into one buffer and
keeps only the formatted warning summaries. The alias lookup table is
built after Kati exits.
After staging the Make files, a small C helper calls `malloc_trim(0)` on
glibc hosts to release unused heap pages. It does nothing on other C
libraries. Unless the caller sets `MALLOC_CONF`, the Kati child requests
immediate reclamation of unused jemalloc pages between phases.

## Variants

Like Soong, `cc_*` modules are expanded per (OS, arch) pair from the
config: a device `cc_binary` links the `android/arm64` variant of its
`shared_libs`, a host tool the `linux/x86_64` one. Variant-qualified
names (`libfoo` vs `:libfoo` host/device selectors, `-host` suffixes)
resolve through the same table. Non-CC families (java, genrule, …)
have a single variant, as in Soong.

## `Android.mk` backward compatibility

Soong never parsed `Android.mk` itself: Kati (a GNU-make clone)
converted it to Ninja (`out/build-<product>.ninja`), and Soong bridged
the two worlds with the makevars file (`out/soong/makevars-*.mk`,
generated by the `AndroidMk` singleton) plus stub modules. Slice
keeps that contract and adds a fast path:

1. **Native subset evaluator** (`mk.blood`) for the dialect that
   covers the overwhelming majority of the tree:
   `LOCAL_PATH := $(call my-dir)`, `include $(CLEAR_VARS)`,
   `include $(BUILD_SHARED_LIBRARY|BUILD_STATIC_LIBRARY|BUILD_EXECUTABLE|BUILD_HOST_*|BUILD_JAVA_LIBRARY|BUILD_PACKAGE|BUILD_PREBUILT|…)`,
   `:=`/`=`/`+=` assignments, `$(VAR)`, `$(call addprefix|addsuffix|…,)`
   with a small known-function table (`my-dir`, `all-makefiles-under`,
   `all-subdir-makefiles`, `firstword`, `lastword`, `filter`,
   `filter-out`, `patsubst`, `word`, `words`, `dir`, `notdir`,
   `addprefix`, `addsuffix`, `subst`, `wildcard`, `strip`),
   `ifeq`/`ifneq`/`ifdef`/`ifndef`/`else`/`endif`, `$(shell)` is
   *rejected* with a clear error (see tier 2), line continuations,
   comments. Evaluated modules enter the same graph as `.bp` modules,
   so both dialects link against each other.
2. **Kati delegation** (`--kati auto|on|off`, default `auto`) handles
   constructs outside the native subset in strict full-tree runs. Slice
   searches `PATH` for `ckati` or `kati`, then checks the host prebuilt under
   `prebuilts/build-tools`. Without Kati the error names the file and line.
   Kati retains its original `out/build-<product>.ninja`. When Make and
   Slice both export a single-output phony for a module, the combined
   wrapper includes `out/slice/kati.ninja` instead. In that copy, only the
   colliding Make outputs move under `out/slice/kati-phony/`. The public
   name selects all Slice variants. Make-only targets and edge bindings
   stay intact, and Ninja still diagnoses duplicate real outputs.

   Android Make defines `PROTOC`. Slice exports `HOST_AR`, `TARGET_AR`
   and the installed `soong_zip` path to match the Android Make interface.

   When available, `soong_cc_rust_prebuilt.mk` registers architecture-specific
   native stubs with Make using the link type and shared dependencies from
   Slice. Generic prebuilt rules can inject platform STL dependencies into
   vendor and product variants. Trees without the Soong template retain
   the generic fallback. Template presence participates in the fingerprint.
   Stubs are uninstallable and expose built files only. Supplying a nominal
   installed path overrides that setting in Android Make and creates
   spurious packaging records.

   Filegroups, license declarations and aconfig value providers contribute
   source files to Slice consumers. They have no prebuilt to register in
   Make. The bridge keeps explicit requirements separate from build inputs
   and link libraries. It passes `LOCAL_SOONG_LICENSE_METADATA` so Android
   Make copies Slice's metadata instead of expanding a duplicate rule for
   each module. Modules sharing an output retain distinct metadata edges.
   The bridge defers expansion of `#` in image paths until Make evaluates
   the copy rule. Paths containing `=`, such as sanitizer variants, use
   Make's notice rule because Kati reads them as variable assignments.
   Slice resolves the staged `build_license_metadata` host
   tool when available and respects configured tool paths.

Tier 1 covers real trees quickly; tier 2 is the correctness escape
hatch and the long-term parity path (Kati itself is eventually
replaced by completing tier 1; see the roadmap).

## Outputs

| File | Soong equivalent |
| --- | --- |
| `out/slice/build.ninja` | `out/soong/build.ninja` |
| `out/slice/fingerprint.txt` | (Soong keeps this inside `soong_ui` state) |
| `out/slice/Android-<product>.mk` | `out/soong/Android-<product>.mk` (androidmk singleton) |
| `out/slice/make_vars-<product>.mk` | `out/soong/make_vars-<product>.mk` (makevars singleton) |
| `out/slice/module-info.json` | `out/module-info.json` (partial) |
| `out/slice/cache/<hash>.bp` | — (new; Soong re-parses every run) |

Paths use the `out/` root by default, matching Android's layout, so a
tree can be generated by Slice and consumed by unmodified `ninja`.

## Config format

`--config file.json` accepts a JSON object; recognised keys mirror
`soong.variables`:

```json
{
  "product": "aosp_arm64",
  "target_arch": "arm64",
  "target_os": "android",
  "host_arch": "x86_64",
  "host_os": "linux",
  "out_dir": "out",
  "product_variables": { "debuggable": true, "eng": false },
  "cc": "clang", "cxx": "clang++", "ar": "llvm-ar",
  "javac": "javac", "jar": "jar"
}
```

A kati-style `soong.variables` file with the same keys works unchanged
for the subset Slice reads today.
