--!strict
-- Positive type-check fixture: must produce zero luau-lsp diagnostics.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Servare = require(ReplicatedStorage.Servare)

local _version: string = Servare.VERSION
local _none: Servare.None = Servare.None
local _isN: boolean = Servare.isNone(Servare.None)
local _empty: boolean = Servare.isEmpty({})

local nums: { number } = { 1, 2, 3 }
local pushed: { number } = Servare.Array.push(nums, 4, 5)
local unshifted: { number } = Servare.Array.unshift(nums, 0)
local sliced: { number } = Servare.Array.slice(nums, 1, 2)
local mapped: { string } = Servare.Array.map(nums, function(n: number, _i: number): string?
	return tostring(n)
end)
local filtered: { number } = Servare.Array.filter(nums, function(n: number): boolean
	return n > 1
end)
local sum: number = Servare.Array.reduce(nums, function(acc: number, n: number): number
	return acc + n
end, 0)
local foundIdx: number?, foundVal: number? = Servare.Array.findWhere(nums, function(n: number): boolean
	return n == 2
end)
local rngList: { number } = Servare.Array.range(1, 10, 2)
local evens: { number }, odds: { number } = Servare.Array.partition(nums, function(n: number): boolean
	return n % 2 == 0
end)
local chunks: { { number } } = Servare.Array.chunk(nums, 2)
local grouped: { [string]: { number } } = Servare.Array.groupBy(nums, function(n: number): string
	return tostring(n)
end)
local asSet: { [number]: boolean } = Servare.Array.toSet(nums)

-- List alias
local reversed: { number } = Servare.List.reverse(nums)

-- Dictionary & Dict alias
local scores: { [string]: number } = { alice = 10, bob = 20 }
local scoreKeys: { string } = Servare.Dictionary.keys(scores)
local scoreVals: { number } = Servare.Dictionary.values(scores)
local picked: { [string]: number } = Servare.Dict.pick(scores, "alice")
local omitted: { [string]: number } = Servare.Dict.omit(scores, "bob")
local updatedScores: { [string]: number } = Servare.Dictionary.set(scores, "alice", 15)
local filteredScores: { [string]: number } = Servare.Dictionary.filter(scores, function(v: number, _k: string): boolean
	return v >= 10
end)

type State = { player: { level: number } }
local state: State = { player = { level = 1 } }
local nextState: State = Servare.Dictionary.setIn(state, { "player", "level" }, 2)
local nextState2: State = Servare.Dictionary.updateIn(state, { "player", "level" }, function(v)
	return (v :: number) + 1
end)
local nextState3: State = Servare.Dictionary.deleteIn(state, { "player", "level" })
local _hasPath: boolean = Servare.Dictionary.hasIn(state, { "player", "level" })

-- Set
local tags: { [string]: boolean } = Servare.Set.fromArray({ "a", "b" })
local tags2: { [string]: boolean } = Servare.Set.add(tags, "c")
local tags3: { [string]: boolean } = Servare.Set.intersection(tags, tags2)
local tagArr: { string } = Servare.Set.toArray(tags3)
local _sub: boolean = Servare.Set.isSubset(tags, tags2)
local _disj: boolean = Servare.Set.isDisjoint(tags, tags2)

local _: { any } = {
	_version,
	_none,
	_isN,
	_empty,
	pushed,
	unshifted,
	sliced,
	mapped,
	filtered,
	sum,
	foundIdx,
	foundVal,
	rngList,
	evens,
	odds,
	chunks,
	grouped,
	asSet,
	reversed,
	scoreKeys,
	scoreVals,
	picked,
	omitted,
	updatedScores,
	filteredScores,
	nextState,
	nextState2,
	nextState3,
	_hasPath,
	tagArr,
	_sub,
	_disj,
}
