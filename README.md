# Servare

*Servare*, Latin "to preserve". Fast, strictly typed immutable collections for
Roblox and Luau — a single-file, zero-dependency replacement for Cryo, Sift,
Llama, and TableUtil.

Part of [Struere](https://github.com/struere), built alongside
[Nuntiare](https://github.com/struere/nuntiare),
[Purgare](https://github.com/struere/purgare), and
[Celer](https://github.com/struere/celer). · [Docs & benchmarks](https://struere.github.io/servare/)

## Quick start

### Immutable state updates

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Servare = require(ReplicatedStorage.Servare)
local Dict = Servare.Dictionary
local Array = Servare.Array

local state = Servare.freezeDeep({
	player = { name = "Alex", level = 5, tags = { "starter" } },
	world = { seed = 42 },
})

-- Copy-on-write nested update: only the changed spine is cloned; `world` stays shared.
local nextState = Dict.updateIn(state, { "player", "level" }, function(level: number)
	return level + 1
end)
assert(nextState.world == state.world)

-- Removing a key with `Servare.None`
local patched = Dict.merge(nextState.player, { tags = Array.push(nextState.player.tags, "vip"), old = Servare.None })
```

### Arrays & Sets

```lua
local Servare = require(ReplicatedStorage.Servare)
local Array = Servare.Array
local Set = Servare.Set

-- Single-buffer flatten, chunking, partitioning, and grouping
local flat = Array.flatten({ 1, { 2, { 3, 4 } }, 5 })
local evens, odds = Array.partition(flat, function(n)
	return n % 2 == 0
end)
local pages = Array.chunk(flat, 2)

-- O(min(|a|, |b|)) intersection regardless of argument order
local online = Set.fromArray({ "u1", "u2", "u3", "u4" })
local admins = Set.fromArray({ "u2", "u9" })
local onlineAdmins = Set.intersection(online, admins)
```

### Deep copy, freeze & structural equality

```lua
local Servare = require(ReplicatedStorage.Servare)

-- Cycle-safe deep clone, deep freeze, and structural equality
local snapshot = Servare.freezeDeep(Servare.copyDeep(state))
assert(Servare.equalsDeep(state, snapshot))

-- Structural sharing on no-ops: returns the original reference with zero allocations
assert(Servare.Dictionary.set(snapshot, "world", snapshot.world) == snapshot)
```

## Why Servare

Existing Roblox immutable table libraries (Cryo, Sift, Llama, TableUtil) leave
performance, ergonomics, or safety gaps:

- **Structural sharing on no-ops.** Mutators (`set`, `update`, `removeKey`,
  `removeKeys`, `removeIndex`, `removeValue`, `setIn`, `updateIn`, `deleteIn`,
  `Set.add`, `Set.delete`) return the original table untouched when nothing
  changes — so React/Roact/Flux/Reflex reference checks (`next == prev`)
  short-circuit with **zero allocations** (**10.6× faster than Sift** and
  **47× faster than Cryo** on no-op `Dictionary.set` in native mode).
- **Copy-on-write deep paths & `mergeDeep`.** Built-in `getIn`, `hasIn`,
  `setIn`, `updateIn`, and `deleteIn` clone only the modified spine while
  leaving sibling subtrees shared. `Dictionary.mergeDeep` preserves untouched
  subtrees and removes nested `None` markers even in the first dictionary.
  Fully frozen, marker-free states can skip repeated scans.
- **Native Luau C fast paths.** Uses `table.create`, `table.move`,
  `table.clone`, `table.find`, and `select("#", ...)` everywhere (zero
  `{ ... }` vararg table allocations), single-buffer `Array.flatten` (**6.7×
  faster than Sift** in native mode), and lockstep `O(min(|a|, |b|))`
  `Set.intersection` (**5.5× faster native, 9.9× faster interpreted**).
- **Cycle-safe deep helpers.** `copyDeep`, `freezeDeep`, and `equalsDeep`
  never stack-overflow on cyclic tables, while `equalsDeep` and `freezeDeep`
  use a zero-allocation depth threshold (`< 8`) for typical state trees
  (**1.45× faster than Sift and Llama**).
- **Single file, zero dependencies, strict Luau types.** Ships as one
  `--!native --!optimize 2` `ModuleScript` with Cryo/Sift drop-in aliases
  (`Array`/`List`, `Dictionary`/`Dict`, `Set`, `None`) verified against
  `luau-lsp`.

## Installing

Grab `Servare.rbxm` (minified) or `Servare-source.rbxm` (readable source) from
the release artifacts and drop it into `ReplicatedStorage`, or copy
[src/init.luau](src/init.luau) directly into your Rojo/Argon project.

## Documentation

- [API reference](docs/API.md) — every top-level, `Array`/`List`, `Dictionary`/`Dict`, and `Set` function with signatures and semantics.
- [Design & benchmarks](docs/DESIGN.md) — implementation notes and 5-way P-core benchmark results against Cryo, Sift, Llama, and TableUtil.
- [Migrating](docs/MIGRATING.md) — side-by-side mapping from Cryo, Sift, Llama, and TableUtil.
- [Changelog](CHANGELOG.md) — release history.

## Verification & benchmarks

```bash
lune run tools/verify.luau          # Toolchain, specs, typecheck, Darklua, Argon models, minified specs
lune run tools/typecheck.luau       # Strict luau-lsp positive & negative fixtures
```

Pinned 11-round benchmarks (Windows P-cores):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File benchmarks/pinned.ps1 lune run benchmarks/bench.luau --mode interpreted --rounds 11
powershell -NoProfile -ExecutionPolicy Bypass -File benchmarks/pinned.ps1 luneblox run benchmarks/bench.luau --mode native --rounds 11
```

## License

MIT — see [LICENSE](LICENSE).
