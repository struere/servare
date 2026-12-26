# Changelog

All notable changes to Servare are documented in this file.

## Unreleased

- Accelerated four-value pushes and dense maps. Added tests for omissions, false values and callback order. Refreshed all five-library medians.

## 0.1.0 — 2026-12-25

Initial release.

- Single-file, zero-dependency `--!native --!optimize 2` immutable collections module ([src/init.luau](src/init.luau)) with strict Luau public types (`Array`, `List`, `Dictionary`, `Dict`, `Set`, `None`).
- Top-level cycle-safe `copyDeep`, `freezeDeep`, and `equalsDeep` (with zero-allocation depth-bounded fast paths for normal state trees), plus `copy`, `freeze`, `equals`, `isEmpty`, and `isNone`.
- Complete `Servare.Array` (`Servare.List`) suite using `table.create`, `table.move`, `table.clone`, single-buffer `flatten`/`flatMap`, plus `groupBy`, `partition`, and `chunk`.
- Complete `Servare.Dictionary` (`Servare.Dict`) suite including copy-on-write `mergeDeep` (preserving untouched subtrees) and nested path operations (`getIn`, `hasIn`, `setIn`, `updateIn`, `deleteIn`).
- Complete `Servare.Set` suite with lockstep `O(min(|a|, |b|))` `intersection` and `isDisjoint`.
- Structural sharing on no-op writes across `Array`, `Dictionary`, and `Set`.
- Automated verification gate (`tools/verify.luau`), strict `luau-lsp` fixtures (`tests/Types/`), 5-way pinned P-core benchmark suite (`benchmarks/bench.luau`), and Astro Starlight documentation site (`tools/site/`).
