# Migrating to Servare

Servare provides drop-in aliases (`Servare.List` for `Servare.Array`, `Servare.Dict`
for `Servare.Dictionary`, `Servare.None`, `join` / `merge`, `fromList` /
`fromArray`) so migrating from Cryo, Sift, Llama, or TableUtil is mostly a
require swap.

## From Cryo

| Cryo | Servare | Notes |
| --- | --- | --- |
| `Cryo.None` | `Servare.None` | Same key-deletion & element-omission sentinel. |
| `Cryo.isEmpty(t)` | `Servare.isEmpty(t)` | Identical. |
| `Cryo.List.join(...)` | `Servare.List.join(...)` / `Array.concat(...)` | Pre-sized `table.move` fast path. |
| `Cryo.List.map(list, fn)` | `Servare.List.map(list, fn)` | Omits `nil` and `None`. |
| `Cryo.List.filter(list, fn)` | `Servare.List.filter(list, fn)` | Pre-sized output. |
| `Cryo.List.filterMap(list, fn)` | `Servare.List.map(list, fn)` | `map` already omits `nil` and `None`. |
| `Cryo.List.foldLeft(list, fn, init)` | `Servare.List.reduce(list, fn, init)` | `init` is optional. |
| `Cryo.List.foldRight(list, fn, init)` | `Servare.List.reduceRight(list, fn, init)` | `init` is optional. |
| `Cryo.List.replaceIndex(list, i, v)` | `Servare.List.set(list, i, v)` | Returns `list` unchanged if `list[i] == v`. |
| `Cryo.List.removeIndex(list, i)` | `Servare.List.removeIndex(list, i)` | Supports negative indices; no-op returns `list`. |
| `Cryo.List.removeValue(list, v)` | `Servare.List.removeValue(list, v)` | No-op returns `list`. |
| `Cryo.List.find(list, v)` | `Servare.List.find(list, v)` | Uses `table.find`. |
| `Cryo.List.findWhere(list, fn)` | `Servare.List.findWhere(list, fn)` | Returns `(index, value)`. |
| `Cryo.List.getRange(list, a, b)` | `Servare.List.slice(list, a, b)` | Supports negative indices. |
| `Cryo.List.toSet(list)` | `Servare.List.toSet(list)` | Identical. |
| `Cryo.Dictionary.join(...)` | `Servare.Dictionary.join(...)` / `merge(...)` | Supports `Servare.None` deletion. |
| `Cryo.Dictionary.keys(d)` / `values(d)` | `Servare.Dictionary.keys(d)` / `values(d)` | Identical. |

## From Sift

| Sift | Servare | Notes |
| --- | --- | --- |
| `Sift.None` | `Servare.None` | Identical semantics. |
| `Sift.Array.*` | `Servare.Array.*` | Same names; `flatten` uses a single output buffer; mutators preserve structural sharing on no-ops. |
| `Sift.Dictionary.merge` / `mergeDeep` | `Servare.Dictionary.merge` / `mergeDeep` | `mergeDeep` shares untouched subtrees instead of cloning the whole tree. |
| `Sift.Dictionary.withKeys` / `removeKeys` | `Servare.Dictionary.pick` / `omit` (`withKeys` / `removeKeys` aliases included) | `removeKeys` returns `dict` if no key existed. |
| `Sift.Set.*` | `Servare.Set.*` | `intersection` & `isDisjoint` run in `O(min(|a|, |b|))`. |
| `Sift.Array.equalsDeep` / `Dictionary.equalsDeep` | `Servare.equalsDeep` (also on `Array` & `Dictionary`) | Cycle-safe with zero-allocation depth `< 8` fast path. |

> **Behavioral note on structural sharing:** Unlike Sift (which always clones in
> `set`, `update`, `removeKey`, `Set.add`, and `Set.delete`), Servare returns
> the input table unchanged when a mutator is a no-op. If you explicitly want a
> fresh mutable clone to mutate locally, call `Servare.copy(t)` or
> `Servare.copyDeep(t)`.

## From Llama

- Replace `Llama.List` → `Servare.List` (or `Servare.Array`), `Llama.Dictionary` → `Servare.Dictionary`, `Llama.Set` → `Servare.Set`, and `Llama.None` → `Servare.None`.
- `Llama.Dictionary.join` and `joinDeep` map directly to `Servare.Dictionary.join` and `joinDeep`.
- Nested manual merges can be simplified to `Servare.Dictionary.setIn`, `updateIn`, and `deleteIn`.

## From TableUtil

- `TableUtil.Copy(t, false)` → `Servare.copy(t)`; `TableUtil.Copy(t, true)` → `Servare.copyDeep(t)` (now cycle-safe).
- `TableUtil.Extend(a, b)` → `Servare.Array.concat(a, b)` (never mutates `a`).
- `TableUtil.Map(t, fn)` / `Filter(t, fn)` → `Servare.Array.map` / `filter` (arrays) or `Servare.Dictionary.map` / `filter` (dictionaries).
- `TableUtil.Truncate(t, n)` → `Servare.Array.slice(t, 1, n)`.
- `TableUtil.Lock(t)` → `Servare.freezeDeep(t)`.
