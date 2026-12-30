# Servare API

All namespaces (`Servare`, `Servare.Array`, `Servare.Dictionary`, `Servare.Set`)
are frozen tables exported from [src/init.luau](../src/init.luau).

- `Servare.List` is an alias for `Servare.Array`.
- `Servare.Dict` is an alias for `Servare.Dictionary`.

## Top-Level Helpers

| Symbol | Signature | Description |
| --- | --- | --- |
| `VERSION` | `string` | Semantic version (`"0.1.1"`). |
| `None` | `Servare.None` | Unique frozen sentinel (`tostring` = `"Servare.None"`) for explicit key deletion and element omission. |
| `isNone` | `(value: unknown) -> boolean` | Returns `true` iff `value == Servare.None`. |
| `isEmpty` | `(t: { [any]: any }) -> boolean` | O(1) emptiness check (`next(t) == nil`). |
| `copy` | `<T>(t: T) -> T` | Shallow mutable clone (`table.clone`). |
| `copyDeep` | `<T>(t: T) -> T` | Cycle-safe deep mutable clone (preserves shared DAG identity and clones table keys). |
| `freeze` | `<T>(t: T) -> T` | Idempotent shallow `table.freeze` (safe if already frozen). |
| `freezeDeep` | `<T>(t: T) -> T` | Cycle-safe recursive `table.freeze` on all reachable keys and values. |
| `equals` | `(a: unknown, b: unknown) -> boolean` | Shallow value equality with reference fast path. |
| `equalsDeep` | `(a: unknown, b: unknown) -> boolean` | Cycle-safe structural equality (zero-allocation fast path for acyclic trees of depth `< 8`). |

## `Servare.Array` (`Servare.List`)

Functions accepting an `index` support negative indices (`-1` = last element,
`-n` = first element). Mutators marked **(shared on no-op)** return the
original table reference untouched when no change occurs.

### Access & Construction

- **`at(list, index)` / `get(list, index)`** — Returns element at `index` (supports negative indices) or `nil`.
- **`first(list)` / `last(list)`** — Returns `list[1]` or `list[#list]`.
- **`create(count, value)`** — Pre-sized array of `count` copies of `value` (`{}` if `count <= 0`, `nil`, or `None`).
- **`range(start, stop?, step?)`** — Pre-sized numeric sequence. With one argument returns `1..start`; infers `step = -1` when `start > stop`. Throws if `step == 0`. A step away from `stop` gives `{}`; otherwise a step or sequence length that is not finite throws.
- **`copy(list)` / `copyDeep(list)` / `freeze(list)` / `freezeDeep(list)`** — Shallow/deep copy and freeze.
- **`equals(a, b)` / `equalsDeep(a, b)`** — Array equality (`#a == #b` and `1..n` comparison).

### Combining & Slicing

- **`concat(...)` / `join(...)`** — Concatenates any number of arrays and scalar values into one pre-sized array, skipping `nil` and `None` arguments and `None` elements inside arrays.
- **`push(list, ...)`** — Appends values to the end (skipping `nil`/`None`), using `table.create` + `table.move`.
- **`unshift(list, ...)`** — Prepends values to the front (skipping `nil`/`None`).
- **`pop(list, count?)`** — Removes `count` (default `1`) trailing elements.
- **`shift(list, count?)`** — Removes `count` (default `1`) leading elements.
- **`slice(list, fromIndex?, toIndex?)`** — Inclusive slice supporting negative indices via `table.move`.
- **`insert(list, index, ...)`** — Inserts values at `index` (clamped to `[1, #list + 1]`).
- **`splice(list, startIndex, deleteCount?, ...)`** — Removes `deleteCount` elements starting at `startIndex` and inserts any trailing values in one allocation.
- **`zip(...)`** — Zips arrays element-wise up to the shortest input length.
- **`chunk(list, size)`** — Splits `list` into slices of length `size` (last chunk may be shorter). Throws if `size` is not a positive integer.

### Updating & Removing

- **`set(list, index, value)`** *(shared on no-op)* — Returns a copy with `index` set to `value` (or removed if `value == None`). Throws if the resolved index is `< 1` or not a whole number.
- **`update(list, index, updater, fallback?)`** *(shared on no-op)* — Replaces `index` with `updater(existing, resolvedIndex)` (or `fallback(resolvedIndex)` when absent). Returning `None` removes the element.
- **`removeIndex(list, index)`** *(shared on no-op)* — Removes the element at `index`; returns `list` if out of bounds.
- **`removeIndices(list, ...)`** *(shared on no-op)* — Removes all specified indices in a single pass.
- **`removeValue(list, value)`** *(shared on no-op)* — Removes every occurrence of `value`.
- **`removeValues(list, ...)`** *(shared on no-op)* — Removes every occurrence of any specified value.

### Transforming & Querying

- **`map(list, mapper)`** — Maps `(value, index)` into a pre-sized dense array, omitting `nil` and `None` results.
- **`filter(list, predicate)`** — Keeps elements where `predicate(value, index)` is truthy.
- **`flatMap(list, mapper)`** — Maps each element and flattens one level directly into a single output array.
- **`flatten(list, depth?)`** — Recursively flattens nested arrays up to `depth` (default `math.huge`) into a single output buffer with zero intermediate tables.
- **`reduce(list, reducer, initial?)` / `reduceRight(list, reducer, initial?)`** — Left and right folds `(accumulator, value, index) -> accumulator`.
- **`partition(list, predicate)`** — Splits `list` into `(matching, nonMatching)` in one pass.
- **`groupBy(list, keySelector)`** — Groups elements into `{ [key]: { T } }`, skipping `nil`/`None` keys.
- **`reverse(list)`** — Reversed copy.
- **`sort(list, comparator?)`** — Sorted copy without mutating `list`.
- **`shuffle(list, rng?)`** — Fisher-Yates shuffled copy using optional `Random` (or `math.random`).
- **`deduplicate(list)`** — Preserves first-seen order in O(N).
- **`count(list, predicate?)`** — Length, or count of matching elements.
- **`every(list, predicate)` / `some(list, predicate)`** — Short-circuiting quantifiers.
- **`find(list, value, fromIndex?)` / `findLast(list, value, fromIndex?)`** — Index of first/last match.
- **`findWhere(list, predicate, fromIndex?)` / `findWhereLast(list, predicate, fromIndex?)`** — Returns `(index, value)` of first/last element satisfying `predicate`, or `(nil, nil)`.
- **`includes(list, value)`** — `table.find(list, value) ~= nil`.
- **`toSet(list)`** — Converts an array into `{ [T]: true }`.

## `Servare.Dictionary` (`Servare.Dict`)

### Inspection & Conversions

- **`has(dict, key)` / `includes(dict, value)`** — Key presence / linear value search.
- **`count(dict, predicate?)`** — Count of all keys, or keys where `predicate(value, key)` is truthy.
- **`keys(dict)` / `values(dict)` / `entries(dict)`** — Array of keys, values, or `{ key, value }` pairs.
- **`fromEntries(entries)` / `fromArrays(keys, values)`** — Builds a dictionary, skipping `nil`/`None` values.
- **`flip(dict)`** — Swaps keys and values.
- **`copy(dict)` / `copyDeep(dict)` / `freeze(dict)` / `freezeDeep(dict)` / `equals(a, b)` / `equalsDeep(a, b)`** — Shallow and deep helpers.

### Merging & Updating

- **`merge(...)` / `join(...)`** — Shallow-merges any number of dictionaries left-to-right (skipping `nil`). Setting a key to `Servare.None` deletes it.
- **`mergeDeep(...)` / `joinDeep(...)`** — Copy-on-write deep merge. Untouched sub-tables from the base dictionary remain structurally shared; modified paths and frozen sub-tables are cloned safely; `Servare.None` deletes keys at any depth.
- **`set(dict, key, value)`** *(shared on no-op)* — Sets `key` to `value`, or deletes `key` if `value` is `nil`/`None`.
- **`update(dict, key, updater, fallback?)`** *(shared on no-op)* — Functional update `(existing, key) -> nextValue`; returning `nil`/`None` deletes `key`.
- **`removeKey(dict, key)` / `removeKeys(dict, ...)` / `omit(dict, ...)`** *(shared on no-op)* — Removes specified key(s).
- **`pick(dict, ...)` / `withKeys(dict, ...)`** — Returns a new dictionary containing only the listed keys present in `dict`.
- **`removeValue(dict, value)` / `removeValues(dict, ...)`** *(shared on no-op)* — Removes entries matching the given value(s).
- **`map(dict, mapper)`** — `mapper(value, key) -> newValue, newKey?`; omits `nil`/`None` results.
- **`filter(dict, predicate)` / `every(dict, predicate)` / `some(dict, predicate)`** — Predicate over `(value, key)`.
- **`flatten(dict, depth?)`** — Flattens nested dictionaries up to `depth` (default `math.huge`).

### Deep Path Operations (Copy-on-Write)

- **`getIn(dict, path, defaultValue?)`** — Safe nested lookup along `path` without nil-indexing errors.
- **`hasIn(dict, path)`** — Returns `true` iff every segment in `path` resolves to a non-nil value.
- **`setIn(dict, path, value)`** *(shared on no-op)* — Copy-on-write nested update. Clones only tables along `path`, creates missing intermediate tables, deletes the leaf when `value` is `nil`/`None`, and returns `dict` unchanged if the leaf already equals `value`.
- **`updateIn(dict, path, updater, fallback?)`** *(shared on no-op)* — Copy-on-write nested functional update.
- **`deleteIn(dict, path)`** *(shared on no-op)* — Equivalent to `setIn(dict, path, Servare.None)`; returns `dict` unchanged if the path does not exist.

## `Servare.Set`

Sets are represented as `{ [T]: true }` tables.

- **`fromArray(list)` / `fromList(list)`** — Builds a set from an array.
- **`toArray(set)` / `toList(set)`** — Extracts elements into an array.
- **`copy(set)` / `freeze(set)` / `has(set, value)` / `count(set, predicate?)`** — Basic operations.
- **`add(set, ...)` / `delete(set, ...)`** *(shared on no-op)* — Adds or deletes any number of elements without allocating a vararg table.
- **`merge(...)` / `union(...)`** — Union of any number of sets.
- **`intersection(...)`** — Intersection of any number of sets. Uses lockstep `O(min(|a|, |b|))` stepping for 2 sets and smallest-set-first selection for `N` sets.
- **`difference(set, ...)`** — Elements in `set` absent from all subsequent sets.
- **`differenceSymmetric(a, b)`** — Elements present in exactly one of `a` or `b`.
- **`equals(a, b)` / `isSubset(sub, super)` / `isSuperset(super, sub)` / `isDisjoint(a, b)`** — Set relations (`isDisjoint` steps both sets in lockstep for `O(min(|a|, |b|))`).
- **`filter(set, predicate)` / `map(set, mapper)` / `every(set, predicate)` / `some(set, predicate)`** — Functional transforms and quantifiers.
