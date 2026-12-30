# Changelog

All notable changes to Servare are documented here.

## 0.1.2 - 29 December 2026

- `Dictionary.mergeDeep` looks for `None` markers in the first dictionary before it records any
  parents or copies. Mutable first dictionaries without markers merge 1.36 times as fast
  interpreted and 1.46 times native. One that does hold markers takes about 1.2 times as long, and
  frozen ones already remembered as clean are unchanged (Apple M1, Lune 0.11.2, median of 3 processes).
- `Dictionary.equals` and `Set.equals` count the second table's keys instead of looking each one up,
  when neither table has a metatable: 1.33 and 1.41 times as fast native, 1.08 and 1.01 times
  interpreted.
- `Set.intersection` of three or more sets is 1.10 times as fast native and 1.03 times interpreted.

- Fixed `equalsDeep` and `freezeDeep` taking exponential time on trees whose nodes link back to their
  parent. 40 children took 2.7 million table walks; each table is now walked once.
- Fixed `Dictionary.mergeDeep` leaving a frozen first dictionary that holds itself pointing at the
  original from the second merge on, and calling a custom `__eq` on the first dictionary.
- `Array.set` and `Array.update` reject fractional and infinite indices, which used to write outside
  the array. `Array.removeIndex` and `Array.removeIndices` ignore them.
- `Array.set` and `Array.update` return the same array when they write `nil` past its end.
- `Array.deduplicate`, `Array.removeValues` and `Dictionary.removeValues` no longer throw on `NaN`.

## 0.1.1 - 29 December 2026

- Accelerated four-value pushes and dense maps. Added tests for omissions, false values and callback order. Refreshed all five-library medians.
- Fixed `Dictionary.mergeDeep` leaving `None` markers in nested tables of the first dictionary. The cleaned copy keeps shared tables and cycles, and a frozen base that needs no cleaning is remembered.
- Rejected `NaN` indices in `Array.set` / `Array.update` / `Array.removeIndex`, and steps or limits in `Array.range` that give no finite sequence. Preserved nested DAG identity inside `Dictionary.mergeDeep` patches (`copyDeepStripNone`).
- Added a `Native.check` release-gate step verifying `--!native` / `--!optimize 2` and a ≥2.0× native speedup for `Array.flatten` (measured ~5.5×). Added `tests/Spec/hardening.spec.luau` covering R2 caller-line errors, cycles past depth 8, DAG identity, and structural sharing.

## 0.1.0 - 25 December 2026

Initial release.

- Single-file, zero-dependency `--!native --!optimize 2` immutable collections module ([src/init.luau](src/init.luau)) with strict Luau public types (`Array`, `List`, `Dictionary`, `Dict`, `Set`, `None`).
- Top-level cycle-safe `copyDeep`, `freezeDeep`, and `equalsDeep` (with zero-allocation depth-bounded fast paths for normal state trees), plus `copy`, `freeze`, `equals`, `isEmpty`, and `isNone`.
- Complete `Servare.Array` (`Servare.List`) suite using `table.create`, `table.move`, `table.clone`, single-buffer `flatten`/`flatMap`, plus `groupBy`, `partition`, and `chunk`.
- Complete `Servare.Dictionary` (`Servare.Dict`) suite including copy-on-write `mergeDeep` (preserving untouched subtrees) and nested path operations (`getIn`, `hasIn`, `setIn`, `updateIn`, `deleteIn`).
- Complete `Servare.Set` suite with lockstep `O(min(|a|, |b|))` `intersection` and `isDisjoint`.
- Structural sharing on no-op writes across `Array`, `Dictionary`, and `Set`.
- Automated verification gate (`tools/verify.luau`), strict `luau-lsp` fixtures (`tests/Types/`), 5-way pinned P-core benchmark suite (`benchmarks/bench.luau`), and Astro Starlight documentation site (`tools/site/`).
