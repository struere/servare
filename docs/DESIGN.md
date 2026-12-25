# Servare Design & Performance Findings

Servare is a standalone Roblox/Luau immutable collections library
([src/init.luau](../src/init.luau)) built for
[Iterum](https://gitlab.com/adiont/iterum).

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
- `Dictionary.mergeDeep` tracks an `owned` set of freshly cloned tables and
  clones nested tables strictly on write. Untouched sibling branches stay
  structurally shared with the base state instead of deep-cloning the entire
  tree (delivering **5.4× over Sift** and **11.0× over Llama** in native mode).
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
  depth, out, pos)` — **6.6× faster than Sift** and **5.0× faster than Llama**
  in native mode.

### 4. Lockstep `O(min(|a|, |b|))` Set Operations
- `Set.intersection(a, b)` and `Set.isDisjoint(a, b)` advance `next(a, ka)`
  and `next(b, kb)` in lockstep without pre-counting either set. The moment
  the smaller set reaches `nil`, Servare iterates only the smaller set against
  the larger hash table — independent of argument order (**5.6× faster native,
  9.2× faster interpreted** on `256 × 8` sets).
- Multi-set `Set.intersection(s1, s2, ...)` caps each size count at the best
  `smallestCount` seen so far, aborting early on large sets.

### 5. Depth-Bounded Zero-Allocation Cycle Safety
- `equalsDeep` and `freezeDeep` recurse directly with an integer `depth`
  counter for `depth < 8`, allocating **zero** tracking tables on normal state
  trees (**1.44× faster than Sift and Llama**). If recursion ever reaches
  `depth == 8` (deep trees or cyclic references), they seamlessly switch to
  visited-map tracking (`equalsDeepCyclic`, `freezeDeepCyclic`) so cyclic
  tables terminate cleanly without stack overflow.
- `copyDeep` lazily allocates its `seen` map only when encountering nested
  tables or table keys, preserving shared DAG references and handling frozen
  sub-tables and cycles safely.

## 5-Way Benchmark Results

Measured with [benchmarks/bench.luau](../benchmarks/bench.luau) pinned to
performance cores via [benchmarks/pinned.ps1](../benchmarks/pinned.ps1)
(`0x5555`), alternating library order, median of 11 rounds, verifying exact
output checksums on every workload.

### Native (`--!native`, `luneblox` — Roblox Server) — ms (lower is better)

| Workload | **Servare** | Sift | Cryo | Llama | TableUtil |
| --- | ---: | ---: | ---: | ---: | ---: |
| `array_concat_3x32` | **3.706** | 6.360 | 4.846 | 7.744 | 6.443 |
| `array_push_4_onto_64` | **2.801** | 2.588 | 5.399 | 4.231 | n/a |
| `array_map_64` | **4.468** | 6.776 | 5.391 | 5.413 | 5.148 |
| `array_filter_64` | **3.953** | 5.622 | 4.576 | 4.464 | 4.851 |
| `array_slice_32_of_128` | **1.605** | 4.996 | n/a | 3.970 | n/a |
| `array_remove_index_64` | **1.860** | 2.452 | 4.677 | 4.056 | n/a |
| `array_flatten_3lvl_64` | **2.202** | 14.566 | n/a | 10.995 | n/a |
| `dict_merge_3x16_none` | **3.634** | 5.511 | 4.765 | 4.624 | n/a |
| `dict_merge_deep_state` | **1.207** | 6.547 | n/a | 13.299 | n/a |
| `dict_set_noop_sharing` | **0.356** | 3.943 | 16.877 | 13.059 | n/a |
| `set_intersect_256x8` | **4.284** | 23.941 | n/a | 24.042 | n/a |
| `equals_deep_state` | **6.017** | 8.661 | n/a | 8.662 | n/a |

### Interpreted (`lune` — Roblox Client) — ms (lower is better)

| Workload | **Servare** | Sift | Cryo | Llama | TableUtil |
| --- | ---: | ---: | ---: | ---: | ---: |
| `array_concat_3x32` | **4.999** | 13.581 | 15.394 | 16.405 | 8.668 |
| `array_push_4_onto_64` | **3.188** | 3.232 | 14.874 | 7.781 | n/a |
| `array_map_64` | **14.452** | 16.109 | 15.825 | 16.040 | 9.215 |
| `array_filter_64` | **11.566** | 11.622 | 12.115 | 12.110 | 10.554 |
| `array_slice_32_of_128` | **2.640** | 9.738 | n/a | 9.758 | n/a |
| `array_remove_index_64` | **2.495** | 2.518 | 12.739 | 12.005 | n/a |
| `array_flatten_3lvl_64` | **11.686** | 27.861 | n/a | 27.614 | n/a |
| `dict_merge_3x16_none` | **6.109** | 8.587 | 8.116 | 8.294 | n/a |
| `dict_merge_deep_state` | **2.541** | 14.536 | n/a | 29.880 | n/a |
| `dict_set_noop_sharing` | **0.848** | 4.442 | 30.809 | 22.467 | n/a |
| `set_intersect_256x8` | **9.307** | 85.737 | n/a | 86.894 | n/a |
| `equals_deep_state` | **14.263** | 21.380 | n/a | 21.418 | n/a |
