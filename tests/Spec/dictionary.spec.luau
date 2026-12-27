--!strict
-- Comprehensive Servare.Dictionary / Servare.Dict tests (including deep path
-- operations and copy-on-write structural sharing).

local Loader = require("../Harness/Loader")
local Servare = Loader.new():require("src/init.luau")
local Dict = Servare.Dictionary
local None = Servare.None

local function test(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	assert(ok, `FAIL [{name}]: {err}`)
end

local function eq(a: any, b: any, msg: string?)
	assert(Servare.equalsDeep(a, b), msg or "dictionaries not equal")
end

test("has / includes / count / keys / values / entries / fromEntries / fromArrays / flip", function()
	local d = { a = 1, b = 2, c = 3 }
	assert(Dict.has(d, "a") and not Dict.has(d, "z"))
	assert(Dict.includes(d, 2) and not Dict.includes(d, 99))
	assert(Dict.count(d) == 3)
	assert(Dict.count(d, function(v)
		return v >= 2
	end) == 2)

	assert(Servare.Set.equals(Servare.Array.toSet(Dict.keys(d)), { a = true, b = true, c = true }))
	assert(Servare.Set.equals(Servare.Array.toSet(Dict.values(d)), { [1] = true, [2] = true, [3] = true }))
	eq(Dict.fromEntries(Dict.entries(d)), d)
	eq(Dict.fromArrays({ "x", "y", "z" }, { 10, None, 30 }), { x = 10, z = 30 })
	eq(Dict.flip({ a = "x", b = "y" }), { x = "a", y = "b" })
end)

test("merge / join with None deletion and nil args", function()
	local a = table.freeze({ x = 1, y = 2, keep = true })
	local b = { y = 20, z = 30, keep = None }
	local merged = Dict.merge(nil, a, nil, b)
	eq(merged, { x = 1, y = 20, z = 30 })
	assert(a.y == 2 and a.keep == true)
	eq(Dict.join({ a = None, b = 1 }), { b = 1 })
	eq(Dict.merge(), {})
end)

test("mergeDeep cleans the first dictionary without mutating shared branches", function()
	local clean = table.freeze({ keep = 1 })
	local child: any = { remove = None, clean = clean }
	child.self = child
	table.freeze(child)
	local base = table.freeze({ a = child, b = child, clean = clean, remove = None })
	local out = Dict.mergeDeep(nil, base, { extra = true })
	assert(out.remove == nil and out.a.remove == nil and child.remove == None)
	assert(out.a == out.b and out.a.self == out.a)
	assert(out.clean == clean and out.a.clean == clean and out.extra)
end)

test("mergeDeep rescans mutable descendants of a frozen root", function()
	local child = { x = 1 }
	local root = table.freeze({ child = child })
	assert(Dict.mergeDeep(root).child == child)
	child.x = None
	assert(Dict.mergeDeep(root).child.x == nil and child.x == None)
end)

test("mergeDeep preserves frozen inputs, strips None, and shares untouched branches", function()
	local untouched = table.freeze({ hp = 100, mp = 50 })
	local ui = table.freeze({ open = false, tab = "home", legacy = true })
	local state = table.freeze({
		stats = untouched,
		ui = ui,
		version = 1,
	})
	local nextState = Dict.mergeDeep(state, {
		ui = { open = true, legacy = None },
		extra = { created = true, drop = None },
	})
	eq(nextState, {
		stats = { hp = 100, mp = 50 },
		ui = { open = true, tab = "home" },
		version = 1,
		extra = { created = true },
	})
	-- Untouched branch stays structurally shared!
	assert(nextState.stats == untouched, "untouched subtree should be structurally shared")
	assert(nextState.ui ~= ui and ui.open == false and ui.legacy == true)
end)

test("set / update / removeKey / removeKeys / pick / removeValue with structural sharing", function()
	local d = table.freeze({ a = 1, b = 2, c = 2 })
	-- Structural sharing on no-ops
	assert(Dict.set(d, "a", 1) == d)
	assert(Dict.set(d, "missing", None) == d)
	eq(Dict.set(d, "a", 10), { a = 10, b = 2, c = 2 })
	eq(Dict.set(d, "a", None), { b = 2, c = 2 })

	assert(Dict.update(d, "a", function(v)
		return v
	end) == d)
	eq(
		Dict.update(d, "a", function(v)
			return v + 5
		end),
		{ a = 6, b = 2, c = 2 }
	)
	eq(
		Dict.update(d, "z", function(v)
			return v
		end, function()
			return 99
		end),
		{ a = 1, b = 2, c = 2, z = 99 }
	)
	eq(
		Dict.update(d, "a", function()
			return None
		end),
		{ b = 2, c = 2 }
	)

	assert(Dict.removeKey(d, "missing") == d)
	eq(Dict.removeKey(d, "a"), { b = 2, c = 2 })
	assert(Dict.removeKeys(d, "x", "y") == d)
	eq(Dict.omit(d, "a", "c"), { b = 2 })
	eq(Dict.pick(d, "a", "c", "missing"), { a = 1, c = 2 })
	eq(Dict.withKeys(d, "b"), { b = 2 })

	assert(Dict.removeValue(d, 999) == d)
	eq(Dict.removeValue(d, 2), { a = 1 })
	assert(Dict.removeValues(d, 888, 999) == d)
	eq(Dict.removeValues(d, 1, 2), {})
end)

test("map / filter / every / some / flatten", function()
	local d = { a = 1, b = 2, c = 3 }
	eq(
		Dict.map(d, function(v, k)
			if v == 2 then
				return None
			end
			return v * 10, string.upper(k)
		end),
		{ A = 10, C = 30 }
	)
	eq(
		Dict.filter(d, function(v)
			return v >= 2
		end),
		{ b = 2, c = 3 }
	)
	assert(Dict.every(d, function(v)
		return v > 0
	end) == true)
	assert(Dict.some(d, function(v)
		return v == 3
	end) == true)
	eq(Dict.flatten({ a = 1, nested = { b = 2, deep = { c = 3 } } }), { a = 1, b = 2, c = 3 })
	eq(Dict.flatten({ a = 1, nested = { b = 2, deep = { c = 3 } } }, 1), { a = 1, b = 2, deep = { c = 3 } })
end)

test("deep path ops: getIn / hasIn / setIn / updateIn / deleteIn with copy-on-write", function()
	local sibling = table.freeze({ keep = true })
	local state = table.freeze({
		player = table.freeze({
			profile = table.freeze({ name = "Alex", level = 5 }),
			inventory = table.freeze({ gold = 100 }),
		}),
		world = sibling,
	})

	assert(Dict.getIn(state, { "player", "profile", "level" }) == 5)
	assert(Dict.getIn(state, { "player", "missing", "x" }, "fallback") == "fallback")
	assert(Dict.hasIn(state, { "player", "profile", "name" }) == true)
	assert(Dict.hasIn(state, { "player", "profile", "nope" }) == false)

	-- No-op setIn returns exact original reference!
	assert(Dict.setIn(state, { "player", "profile", "level" }, 5) == state)

	-- Copy-on-write setIn clones ONLY the changed spine
	local nextState = Dict.setIn(state, { "player", "profile", "level" }, 6)
	assert(nextState ~= state)
	assert(nextState.world == sibling, "untouched sibling branch must be shared")
	assert(nextState.player.inventory == state.player.inventory, "untouched nested branch must be shared")
	assert(nextState.player.profile.level == 6 and state.player.profile.level == 5)

	-- Creating missing intermediate tables
	local created = Dict.setIn(state, { "settings", "audio", "volume" }, 0.8)
	assert(Dict.getIn(created, { "settings", "audio", "volume" }) == 0.8)
	assert(created.world == sibling)

	-- updateIn with structural sharing
	assert(Dict.updateIn(state, { "player", "profile", "level" }, function(v)
		return v
	end) == state)
	local leveled = Dict.updateIn(state, { "player", "profile", "level" }, function(v)
		return v + 1
	end)
	assert(leveled.player.profile.level == 6 and leveled.world == sibling)

	local withFallback = Dict.updateIn(state, { "player", "profile", "rank" }, function(v)
		return v
	end, function()
		return "Gold"
	end)
	assert(Dict.getIn(withFallback, { "player", "profile", "rank" }) == "Gold")

	-- deleteIn (and no-op when path doesn't exist)
	assert(Dict.deleteIn(state, { "player", "nope", "x" }) == state)
	local deleted = Dict.deleteIn(state, { "player", "profile", "name" })
	assert(deleted ~= state and deleted.world == sibling)
	assert(Dict.hasIn(deleted, { "player", "profile", "name" }) == false)
	assert(Dict.getIn(deleted, { "player", "profile", "level" }) == 5)
end)

print("dictionary.spec.luau passed")
