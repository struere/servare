--!strict
-- Comprehensive Servare.Set tests.

local Loader = require("../Harness/Loader")
local Servare = Loader.new():require("src/init.luau")
local Set = Servare.Set
local None = Servare.None

local function test(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	assert(ok, `FAIL [{name}]: {err}`)
end

test("add / delete / has / count with structural sharing", function()
	local base = table.freeze({ a = true, b = true })
	assert(Set.has(base, "a") and not Set.has(base, "z"))
	assert(Set.count(base) == 2)
	assert(Set.count(base, function(v)
		return v == "a"
	end) == 1)

	-- No-op add / delete returns original set
	assert(Set.add(base, "a", "b", None) == base)
	assert(Set.delete(base, "x", "y") == base)

	local added = Set.add(base, "c", "d", None)
	assert(Set.equals(added, { a = true, b = true, c = true, d = true }))
	assert(not Set.has(base, "c"))

	local deleted = Set.delete(added, "b", "d")
	assert(Set.equals(deleted, { a = true, c = true }))
end)

test("merge / union / intersection / difference / differenceSymmetric", function()
	local a = { x = true, y = true, z = true }
	local b = { y = true, z = true, w = true }
	local c = { z = true, w = true, q = true }

	assert(Set.equals(Set.union(a, b), { x = true, y = true, z = true, w = true }))
	assert(Set.equals(Set.merge(a, c), { x = true, y = true, z = true, w = true, q = true }))

	-- 2-arg and N-arg intersection, including highly asymmetric sizes in both orders
	assert(Set.equals(Set.intersection(a, b), { y = true, z = true }))
	assert(Set.equals(Set.intersection(a, b, c), { z = true }))
	assert(Set.equals(Set.intersection(), {}))
	assert(Set.equals(Set.intersection(a), a))

	local big: { [number]: boolean } = {}
	for i = 1, 500 do
		big[i] = true
	end
	local small = { [10] = true, [250] = true, [999] = true }
	assert(Set.equals(Set.intersection(big, small), { [10] = true, [250] = true }))
	assert(Set.equals(Set.intersection(small, big), { [10] = true, [250] = true }))

	assert(Set.equals(Set.difference(a, b), { x = true }))
	assert(Set.equals(Set.difference(a, b, c), { x = true }))
	assert(Set.equals(Set.differenceSymmetric(a, b), { x = true, w = true }))
end)

test("isSubset / isSuperset / isDisjoint / filter / map / every / some / conversions", function()
	local a = { x = true, y = true }
	local b = { x = true, y = true, z = true }
	local c = { p = true, q = true }

	assert(Set.isSubset(a, b) and not Set.isSubset(b, a))
	assert(Set.isSuperset(b, a) and not Set.isSuperset(a, b))
	assert(Set.isDisjoint(a, c) and not Set.isDisjoint(a, b))
	assert(Set.isDisjoint({}, {}) and not Set.isDisjoint(a, a))

	assert(Set.equals(
		Set.filter({ [1] = true, [2] = true, [3] = true, [4] = true }, function(n)
			return n % 2 == 0
		end),
		{ [2] = true, [4] = true }
	))
	assert(Set.equals(
		Set.map({ [1] = true, [2] = true, [3] = true }, function(n)
			return if n == 2 then None else n * 10
		end),
		{ [10] = true, [30] = true }
	))
	assert(Set.every({ [2] = true, [4] = true }, function(n)
		return n % 2 == 0
	end))
	assert(Set.some({ [1] = true, [4] = true }, function(n)
		return n % 2 == 0
	end))

	local fromArr = Set.fromArray({ "a", "b", "a" })
	assert(Set.equals(fromArr, { a = true, b = true }))
	local back = Set.toArray(fromArr)
	table.sort(back)
	assert(Servare.Array.equals(back, { "a", "b" }))
end)

print("set.spec.luau passed")
