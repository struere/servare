# Servare design

Servare is a standalone Roblox/Luau immutable collections library
([src/init.luau](../src/init.luau)) built for
[Struere](https://github.com/struere).

Existing Luau table libraries (Cryo, Sift, Llama, TableUtil) either predate
modern Luau C table primitives (`table.create`, `table.clone`, `table.move`,
`table.freeze`), allocate intermediate tables across multi-module boundaries,
or unconditionally clone even on no-op writes. Servare combines strict
immutability with copy-on-write structural sharing and native-codegen-friendly
loops in a single zero-dependency file.

## Architecture & Key Techniques

### 1. Structural Sharing on No-Ops & Copy-on-Write Spines
- Mutators (`Array.set`, `Array.update`, `Array.removeIndex`, `Array.removeValue`,
  `Dictionary.set`, `Dictionary.update`, `Dictionary.removeKey`,
  `Dictionary.removeKeys`, `Dictionary.setIn`, `Dictionary.updateIn`,
  `Dictionary.deleteIn`, `Set.add`, `Set.delete`) check whether the operation
  actually changes anything before cloning. When unchanged, they return the
  original table reference directly — zero allocations and immediate `==`
  short-circuiting in React/Roact/Flux/Reflex selectors.
- `Dictionary.mergeDeep` scans the first dictionary for nested `None` values.
  It copies affected paths back to the root, preserving shared children and
  cycles during cleanup. The initial scan costs O(nodes + edges). A weak-key
  cache skips repeat scans only for marker-free graphs where every table is
  frozen and has no metatable. Later patches clone branches on write.
  The deep merge benchmark reuses a fully frozen base after warmup.
- `Dictionary.setIn`, `updateIn`, and `deleteIn` recurse down only the path
  segments, unwinding without cloning if the leaf was unchanged.

### 2. Zero-Vararg-Pack C Fast Paths (`table.create`, `table.move`, `select`)
- Variadic functions (`concat`, `push`, `unshift`, `insert`, `splice`,
  `removeIndices`, `removeValues`, `merge`, `mergeDeep`, `pick`, `omit`,
  `Set.add`, `Set.delete`, `Set.intersection`) walk arguments with
  `select("#", ...)` / `select(i, ...)` instead of allocating a temporary
  `{ ... }` table per call.
- `Array.concat` computes exact total length in one pass, allocates one
  `table.create(total)` buffer, and bulk-copies each array via C `table.move`
  whenever `table.find(arr, None) == nil`.
- `Array.slice`, `pop`, `shift`, `push`, `unshift`, `insert`, `splice`,
  `removeIndex`, and `chunk` size their output with `table.create` and copy
  contiguous ranges via `table.move`.
- `Array.map` and `Array.filter` pre-size with `table.create(n)` and use
  numeric `for i = 1, n` loops so Luau `--!native` emits tight unboxed code
  with zero array growth rehashes.

### 3. Single-Buffer Recursive `flatten` & `flatMap`
- Sift and Llama allocate a fresh intermediate array at every recursive level
  of `flatten` and copy each sub-result up the call stack. Servare writes leaf
  values directly into one pre-sized output buffer via `flattenInto(list,
  depth, out, pos)` — **6.7× faster than Sift** and **5.1× faster than Llama**
  in native mode.

### 4. Lockstep `O(min(|a|, |b|))` Set Operations
- `Set.intersection(a, b)` and `Set.isDisjoint(a, b)` advance `next(a, ka)`
  and `next(b, kb)` in lockstep without pre-counting either set. The moment
  the smaller set reaches `nil`, Servare iterates only the smaller set against
  the larger hash table — independent of argument order (**5.5× faster native,
  9.9× faster interpreted** on `256 × 8` sets).
- Multi-set `Set.intersection(s1, s2, ...)` caps each size count at the best
  `smallestCount` seen so far, aborting early on large sets.

### 5. Depth-Bounded Zero-Allocation Cycle Safety
- `equalsDeep` and `freezeDeep` recurse directly with an integer `depth`
  counter for `depth < 8`, allocating **zero** tracking tables on normal state
  trees (**1.45× faster than Sift and Llama**). If recursion ever reaches
  `depth == 8` (deep trees or cyclic references), they start again from the top
  with one visited map (`equalsDeepCyclic`, `freezeDeepCyclic`), so cyclic
  tables terminate and each table is walked once. A map for each branch at
  depth 8 walked a tree of 40 children with parent links 2.7 million times.
- `copyDeep` lazily allocates its `seen` map only when encountering nested
  tables or table keys, preserving shared DAG references and handling frozen
  sub-tables and cycles safely.

Four-value pushes read the arguments once and fall back to compaction for
nil or None. Dense maps write at the input index until the first omission,
then compact the suffix without replaying callbacks. Filter still needs an
output cursor for arbitrary predicate results. A table.insert map slowed
native execution and was discarded.

Three alternating 11-round comparisons against the previous source showed
11-13% lower interpreted push time and 6-8% lower interpreted map time.
Native differences ranged from under 1% to 3%. Separate five-way runs
varied more, even on unchanged operations.

### Compiled code and hardening notes (December 2026)
- `luau-compile` (`x64_ms` and `a64`, `-O2`) compiles all 114 functions with 0 skipped
  functions, 0 regalloc errors, and 0 lowering errors. `[top level]` is 61 KB on `x64_ms`
  (51 KB on `a64`), linear in the 111 exported/helper closures; full load+compile takes
  ~11.3 ms native and ~2.8 ms interpreted.
- `tools/lib/native.luau` checks the `--!native` / `--!optimize 2` header and verifies
  `Array.flatten` runs at least 2.0× faster natively (measured 5.5× paired). Other
  workloads are allocation/call-heavy (1.3–3.5×) and are not gated to avoid flakiness.
- **Rejected on ARM64:** packing the arguments of `Array.zip` into a table. 0-3% faster on 3 x 64
  items and 9-13% slower on 2 x 2.
- **Rejected experiments** (paired 11-round alternating runs, pinned P-cores):
  switching `Array.filter`, `Array.map`, and `Array.flatten` from numeric `for i = 1, n`
  to generic `for i, v in list` gained 2.8–9.5% interpreted but lost **10–35% natively**
  (`0.777×`, `0.743×`, `0.909×`), so numeric loops were kept.

## 5-Way Benchmark Results

Measured with [benchmarks/bench.luau](../benchmarks/bench.luau) pinned to
performance cores via [benchmarks/pinned.ps1](../benchmarks/pinned.ps1)
(`0x5555`), alternating library order, median of 11 rounds, verifying exact
output checksums on every workload.

The 27 December 2026 rerun of `dict_merge_deep_state` measures repeated
merges after warmup on the same fully frozen base. It excludes the initial
scan and does not measure mutable inputs. Other rows are from 26 December.

### Native (`--!native`, `luneblox` — Roblox Server) — ms (lower is better)

| Workload | **Servare** | Sift | Cryo | Llama | TableUtil |
| --- | ---: | ---: | ---: | ---: | ---: |
| `array_concat_3x32` | **3.534** | 5.664 | 4.190 | 5.363 | 5.620 |
| `array_push_4_onto_64` | **1.951** | 2.394 | 4.753 | 3.930 | n/a |
| `array_map_64` | **3.811** | 6.149 | 4.757 | 4.874 | 4.683 |
| `array_filter_64` | **3.797** | 5.091 | 4.137 | 4.162 | 4.532 |
| `array_slice_32_of_128` | **1.467** | 4.607 | n/a | 3.647 | n/a |
| `array_remove_index_64` | **1.655** | 1.953 | 3.765 | 3.576 | n/a |
| `array_flatten_3lvl_64` | **2.027** | 13.521 | n/a | 10.249 | n/a |
| `dict_merge_3x16_none` | **3.368** | 4.362 | 4.408 | 4.243 | n/a |
| `dict_merge_deep_state` | **1.580** | 9.391 | n/a | 19.676 | n/a |
| `dict_set_noop_sharing` | **0.332** | 3.526 | 15.619 | 12.447 | n/a |
| `set_intersect_256x8` | **4.082** | 22.393 | n/a | 22.884 | n/a |
| `equals_deep_state` | **5.574** | 8.067 | n/a | 8.116 | n/a |

### Interpreted (`lune` — Roblox Client) — ms (lower is better)

| Workload | **Servare** | Sift | Cryo | Llama | TableUtil |
| --- | ---: | ---: | ---: | ---: | ---: |
| `array_concat_3x32` | **5.284** | 12.820 | 14.503 | 15.786 | 8.177 |
| `array_push_4_onto_64` | **2.237** | 3.049 | 14.279 | 7.360 | n/a |
| `array_map_64` | **12.457** | 14.884 | 14.589 | 14.682 | 8.270 |
| `array_filter_64` | **10.700** | 10.792 | 11.140 | 11.238 | 9.707 |
| `array_slice_32_of_128` | **2.446** | 9.115 | n/a | 9.037 | n/a |
| `array_remove_index_64` | **2.472** | 2.380 | 11.675 | 11.221 | n/a |
| `array_flatten_3lvl_64` | **11.007** | 26.318 | n/a | 25.867 | n/a |
| `dict_merge_3x16_none` | **5.685** | 7.775 | 7.679 | 7.593 | n/a |
| `dict_merge_deep_state` | **2.991** | 19.126 | n/a | 38.367 | n/a |
| `dict_set_noop_sharing` | **0.764** | 4.021 | 25.356 | 19.712 | n/a |
| `set_intersect_256x8` | **7.472** | 73.855 | n/a | 74.245 | n/a |
| `equals_deep_state` | **13.120** | 19.165 | n/a | 19.353 | n/a |
