# Servare

*Servare*, Latin "to preserve". Fast, strictly typed immutable collections for
Roblox and Luau — a single-file, zero-dependency replacement for Cryo, Sift,
Llama, and TableUtil.

Part of [Struere](https://github.com/struere), built alongside
[Nuntiare](https://github.com/struere/nuntiare),
[Purgare](https://github.com/struere/purgare), and
[Celer](https://github.com/struere/celer).

Release: [v0.1.2](https://github.com/struere/servare/releases/tag/v0.1.2) · [Documentation & benchmarks](https://struere.github.io/servare/)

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

## Install

Download `Servare.rbxm` from [the latest release](https://github.com/struere/servare/releases/latest),
or build it yourself with the tools pinned in `rokit.toml`:

```sh
rokit install
lune run tools/verify.luau   # checks everything, then writes both models to build/
```

This produces:
- `build/Servare.rbxm`: minified, with `--!native` and the Luau types kept.
- `build/Servare-source.rbxm`: readable source.

Put it in `ReplicatedStorage` (or anywhere both sides can require it) under the
name `Servare`.
You can also copy [src/init.luau](src/init.luau) straight into a Rojo or Argon
project.

## Documentation

- [docs/API.md](docs/API.md) — every top-level, `Array`/`List`, `Dictionary`/`Dict`, and `Set` function with signatures and semantics.
- [docs/DESIGN.md](docs/DESIGN.md) — implementation notes and 5-way P-core benchmark results against Cryo, Sift, Llama, and TableUtil.
- [docs/MIGRATING.md](docs/MIGRATING.md) — side-by-side mapping from Cryo, Sift, Llama, and TableUtil.
- [CHANGELOG.md](CHANGELOG.md) — release history.

## Development

The tools are pinned in `rokit.toml` (`rokit install`). Run the same release
gate CI runs:

```sh
lune run tools/verify.luau
```

`lune run tools/typecheck.luau` runs only the type fixtures.

### Benchmarks

Pinned to performance cores on Windows:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File benchmarks/pinned.ps1 lune run benchmarks/bench.luau --mode interpreted --rounds 11
powershell -NoProfile -ExecutionPolicy Bypass -File benchmarks/pinned.ps1 luneblox run benchmarks/bench.luau --mode native --rounds 11
```

### Documentation site

Built with Astro Starlight from the Markdown docs in this repository:

```sh
cd tools/site
npm ci
npm run dev      # live preview
npm run build    # sync docs, build, check links
```

## Licence

MIT. See [LICENSE](LICENSE).
