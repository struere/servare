--!strict
-- Checks R2 error levels (errors point to the caller line in both interpreted
-- and native mode) and edge cases across Array, Dictionary, and Set.

local Loader = require("../Harness/Loader")
local Servare = Loader.new():require("src/init.luau")
local Array = Servare.Array
local Dict = Servare.Dictionary
local Set = Servare.Set
local None = Servare.None

local function test(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	assert(ok, `FAIL [{name}]: {err}`)
end

local function checkCallerError(label: string, substr: string, fn: () -> any)
	local ok, err = pcall(fn)
	assert(not ok, `{label}: expected error`)
	local msg = tostring(err)
	assert(string.find(msg, substr, 1, true) ~= nil, `{label}: expected "{substr}" in "{msg}"`)
	local matchLine = tonumber(string.match(msg, ":(%d+):"))
	assert(matchLine ~= nil, `{label}: missing file:line in "{msg}"`)
	local fnLine = debug.info(fn, "l") :: number
	assert(matchLine == fnLine + 1 or matchLine == fnLine, `{label}: wrong line {matchLine} vs fn {fnLine} in "{msg}"`)
end

test("R2 error levels report caller line", function()
	checkCallerError("Array.set negative oob", "Servare.Array.set: index out of bounds", function() return Array.set({ 1 }, -5, 2) end)
	checkCallerError("Array.set zero", "Servare.Array.set: index out of bounds", function() return Array.set({ 1 }, 0, 2) end)
	checkCallerError("Array.set NaN", "Servare.Array.set: index out of bounds", function() return Array.set({ 1 }, 0 / 0, 2) end)
	checkCallerError("Array.update oob", "Servare.Array.update: index out of bounds", function() return Array.update({ 1 }, -5, function(v) return v end) end)
	checkCallerError("Array.update NaN", "Servare.Array.update: index out of bounds", function() return Array.update({ 1 }, 0 / 0, function(v) return v end) end)
	checkCallerError("Array.range step 0", "Servare.Array.range: step cannot be 0", function() return Array.range(1, 5, 0) end)
	checkCallerError("Array.range step NaN", "Servare.Array.range: step must be finite", function() return Array.range(1, 5, 0 / 0) end)
	checkCallerError("Array.range step inf", "Servare.Array.range: step must be finite", function() return Array.range(1, 5, math.huge) end)
	assert(#Array.range(5, 1, math.huge) == 0 and #Array.range(1, 5, -math.huge) == 0, "a step away from stop gives an empty range")
	checkCallerError("Array.range to infinity", "Servare.Array.range: range is not finite", function() return Array.range(1, math.huge) end)
	checkCallerError("Array.chunk 0", "Servare.Array.chunk: size must be a positive integer", function() return Array.chunk({ 1 }, 0) end)
	checkCallerError("Array.chunk float", "Servare.Array.chunk: size must be a positive integer", function() return Array.chunk({ 1 }, 1.5) end)
	checkCallerError("Array.chunk NaN", "Servare.Array.chunk: size must be a positive integer", function() return Array.chunk({ 1 }, 0 / 0) end)
	assert(#Array.chunk({ 1, 2, 3 }, math.huge) == 1, "an infinite chunk size gives one chunk")
end)

test("NaN, deep cycles, and aliasing/structural sharing edge cases", function()
	local base = table.freeze({ 1, 2, 3 })
	assert(Array.removeIndex(base, 0 / 0) == base)

	-- Depth > 8 cycle safety in equalsDeep & freezeDeep
	local function makeDeep(depth: number, leaf: any): any
		local cur: any = { v = leaf }
		for i = 1, depth do
			cur = { child = cur, level = i }
		end
		return cur
	end
	local d1 = makeDeep(12, 1)
	local d2 = makeDeep(12, 1)
	local d3 = makeDeep(12, 2)
	assert(Servare.equalsDeep(d1, d2))
	assert(not Servare.equalsDeep(d1, d3))
	Servare.freezeDeep(d1)
	assert(table.isfrozen(d1))
	local cur = d1
	for _ = 1, 12 do
		cur = cur.child
		assert(table.isfrozen(cur))
	end

	-- Cycle starting beyond depth 8
	local cA: any = { v = 1 }
	cA.loop = cA
	local cB: any = { v = 1 }
	cB.loop = cB
	assert(Servare.equalsDeep(makeDeep(10, cA), makeDeep(10, cB)))

	-- mergeDeep with cyclic base containing None and shared DAG
	local shared = { drop = None, keep = 7 }
	local cyclicBase: any = { a = shared, b = shared, rootDrop = None }
	cyclicBase.self = cyclicBase
	local merged = Dict.mergeDeep(cyclicBase, { extra = 1 })
	assert(merged.rootDrop == nil and cyclicBase.rootDrop == None)
	assert(merged.a == merged.b and merged.a.drop == nil and shared.drop == None)
	assert(merged.self == merged and cyclicBase.self == cyclicBase)
	assert(merged.extra == 1 and cyclicBase.extra == nil)

	-- mergeDeep patch with cyclic table does not stack overflow
	local cycPatch: any = { x = 1, y = None }
	cycPatch.self = cycPatch
	local outPatch = Dict.mergeDeep({ base = 1 }, { p = cycPatch })
	assert(outPatch.p ~= cycPatch and outPatch.p.self == outPatch.p and outPatch.p.y == nil and cycPatch.y == None)

	-- mergeDeep patch preserves nested DAG identity
	local leaf = { val = 5 }
	local dagPatch = { nested = { one = leaf, two = leaf } }
	local outDag = Dict.mergeDeep({}, { wrap = dagPatch })
	assert(outDag.wrap.nested.one ~= leaf and outDag.wrap.nested.one == outDag.wrap.nested.two)

	-- Reentrant Array.map/filter and Set.intersection with 3+ sets
	local s1 = table.freeze({ a = true, b = true, c = true, d = true, e = true })
	local s2 = table.freeze({ b = true, c = true })
	local s3 = table.freeze({ c = true, d = true, e = true, f = true })
	assert(Set.equals(Set.intersection(s1, s2, s3), { c = true }))
	assert(Set.equals(Set.intersection(s1, {}, s3), {}))
	assert(Set.isDisjoint({ a = true, b = true }, { c = true, d = true }))
	assert(not Set.isDisjoint({ a = true, b = true }, { b = true, c = true }))

	-- Structural sharing across Dict.setIn/updateIn/deleteIn with non-table intermediate
	local nonTbl = table.freeze({ a = 5 })
	assert(Dict.updateIn(nonTbl, { "a", "b" }, function() return None end) == nonTbl)
	assert(Dict.setIn(nonTbl, { "a", "b" }, None) == nonTbl)
	assert(Dict.deleteIn(nonTbl, { "a", "b" }) == nonTbl)
	assert(Dict.setIn(nonTbl, {}, 99) == nonTbl)

	-- Structural sharing for Set.add/delete no-ops on frozen sets
	local fset = table.freeze({ x = true })
	assert(Set.add(fset, "x", None) == fset)
	assert(Set.delete(fset, "y", None) == fset)
	assert(Set.add(fset) == fset)
	assert(Set.delete(fset) == fset)

	-- Re-export identity: Array/List, Dictionary/Dict
	assert(Servare.List == Servare.Array and Servare.Dict == Servare.Dictionary)
end)

test("equality counts keys only where that is safe", function()
	assert(not Dict.equals({ a = 1 }, { a = 1, b = 2 }) and not Dict.equals({ a = 1, b = 2 }, { a = 1 }))
	assert(not Dict.equals({ a = 0 / 0 }, { a = 0 / 0 }))
	-- `b` answers for "a" through __index and holds another key, so the sizes match.
	local proxy = setmetatable({ z = 1 }, { __index = { a = 1 } }) :: any
	assert(not Dict.equals({ a = 1 }, proxy) and not Set.equals({ a = true }, proxy))
	assert(not Set.equals({ a = true }, { a = true, b = true }))
	-- A false member is absent.
	assert(not Set.equals({ a = false } :: any, { a = true }))
	assert(not Set.equals({ a = true }, { a = false } :: any))
end)

test("mergeDeep strips markers it finds late in a mutable base", function()
	local shared = { deep = { gone = None, keep = 1 } }
	local base: any = { first = { x = 1 }, a = shared, b = shared }
	base.self = base
	local merged: any = Dict.mergeDeep(base, { first = { y = 2 } })
	assert(merged.a.deep.gone == nil and merged.a.deep.keep == 1 and merged.a == merged.b)
	assert(merged.first.x == 1 and merged.first.y == 2 and base.first.y == nil)
	assert(shared.deep.gone == None, "the input is untouched")
	-- Without a marker, a base that holds itself still has to hold the copy afterwards.
	local cyclic: any = { x = 1 }
	cyclic.self = cyclic
	local copied: any = Dict.mergeDeep(cyclic, { y = 2 })
	assert(copied.self == copied and copied ~= cyclic and cyclic.y == nil)
end)

print("hardening.spec.luau passed")
