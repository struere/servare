--!strict
-- Comprehensive Servare.Array / Servare.List tests.

local Loader = require("../Harness/Loader")
local Servare = Loader.new():require("src/init.luau")
local Array = Servare.Array
local None = Servare.None

local function test(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	assert(ok, `FAIL [{name}]: {err}`)
end

local function eq(a: any, b: any, msg: string?)
	assert(Servare.equalsDeep(a, b), msg or "arrays not equal")
end

test("at / get / first / last / create", function()
	local list = { 10, 20, 30 }
	assert(Array.at(list, 1) == 10 and Array.at(list, -1) == 30 and Array.at(list, -3) == 10)
	assert(Array.get(list, 2) == 20 and Array.get(list, 99) == nil)
	assert(Array.first(list) == 10 and Array.last(list) == 30)
	assert(Array.first({}) == nil and Array.last({}) == nil)
	eq(Array.create(3, "x"), { "x", "x", "x" })
	eq(Array.create(0, "x"), {})
	eq(Array.create(3, None), {})
end)

test("concat / join with tables, scalars, nil, None", function()
	eq(Array.concat({ 1, 2 }, { 3, 4 }, { 5 }), { 1, 2, 3, 4, 5 })
	eq(Array.join({ 1, None, 2 }, nil, None, { 3 }, 4), { 1, 2, 3, 4 })
	eq(Array.concat(), {})
end)

test("push / unshift / pop / shift", function()
	local base = table.freeze({ 1, 2, 3 })
	eq(Array.push(base, 4, None, 5), { 1, 2, 3, 4, 5 })
	eq(Array.push(base, 4, false, 6, 7), { 1, 2, 3, 4, false, 6, 7 })
	eq(Array.push(base, nil, 4, None, 5), { 1, 2, 3, 4, 5 })
	eq(Array.unshift(base, -1, None, 0), { -1, 0, 1, 2, 3 })
	eq(Array.pop(base), { 1, 2 })
	eq(Array.pop(base, 2), { 1 })
	eq(Array.pop(base, 10), {})
	eq(Array.pop(base, 0), { 1, 2, 3 })
	eq(Array.shift(base), { 2, 3 })
	eq(Array.shift(base, 2), { 3 })
	eq(Array.shift(base, 10), {})
	eq(Array.shift(base, 0), { 1, 2, 3 })
end)

test("slice / insert / splice", function()
	local base = { 10, 20, 30, 40, 50 }
	eq(Array.slice(base, 2, 4), { 20, 30, 40 })
	eq(Array.slice(base, -2), { 40, 50 })
	eq(Array.slice(base, 2, -2), { 20, 30, 40 })
	eq(Array.slice(base, 4, 2), {})
	eq(Array.slice({}, 1, 3), {})

	eq(Array.insert(base, 1, 0), { 0, 10, 20, 30, 40, 50 })
	eq(Array.insert(base, 3, 25, None, 26), { 10, 20, 25, 26, 30, 40, 50 })
	eq(Array.insert(base, -1, 45), { 10, 20, 30, 40, 45, 50 })
	eq(Array.insert(base, 99, 60), { 10, 20, 30, 40, 50, 60 })

	eq(Array.splice(base, 2, 2, 21, 31), { 10, 21, 31, 40, 50 })
	eq(Array.splice(base, 3), { 10, 20 })
	eq(Array.splice(base, -2, 1, 99), { 10, 20, 30, 99, 50 })
	eq(Array.splice(base, 2, 0, 15), { 10, 15, 20, 30, 40, 50 })
end)

test("set / update with structural sharing and None", function()
	local base = { "a", "b", "c" }
	-- Structural sharing on unchanged value
	assert(Array.set(base, 2, "b") == base)
	assert(Array.set(base, -1, "c") == base)
	eq(Array.set(base, 2, "B"), { "a", "B", "c" })
	eq(Array.set(base, -1, "C"), { "a", "b", "C" })
	eq(Array.set(base, 2, None), { "a", "c" })
	assert(not pcall(Array.set, base, -10, "x"))

	assert(Array.update(base, 2, function(v)
		return v
	end) == base)
	eq(
		Array.update(base, 2, function(v)
			return string.upper(v)
		end),
		{ "a", "B", "c" }
	)
	eq(
		Array.update(base, 4, function(v)
			return v
		end, function()
			return "d"
		end),
		{ "a", "b", "c", "d" }
	)
	eq(
		Array.update(base, 1, function()
			return None
		end),
		{ "b", "c" }
	)
end)

test("removeIndex / removeIndices / removeValue / removeValues with structural sharing", function()
	local base = { 10, 20, 30, 20, 40 }
	assert(Array.removeIndex(base, 0) == base)
	assert(Array.removeIndex(base, 99) == base)
	eq(Array.removeIndex(base, 1), { 20, 30, 20, 40 })
	eq(Array.removeIndex(base, -1), { 10, 20, 30, 20 })
	eq(Array.removeIndex({ 42 }, 1), {})

	assert(Array.removeIndices(base, 99, 100) == base)
	eq(Array.removeIndices(base, 2, 4, -1), { 10, 30 })
	eq(Array.removeIndices({ 1, 2 }, 1, 2), {})

	assert(Array.removeValue(base, 999) == base)
	eq(Array.removeValue(base, 20), { 10, 30, 40 })

	assert(Array.removeValues(base, 998, 999) == base)
	eq(Array.removeValues(base, 10, 20, 40), { 30 })
end)

test("map / filter / reduce / reduceRight / count / every / some", function()
	local nums = { 1, 2, 3, 4, 5 }
	local calls = 0
	eq(Array.map(nums, function(_, i)
		calls += 1
		assert(i == calls)
		return if i == 1 then nil elseif i == 3 then None elseif i == 4 then false else i
	end), { 2, false, 5 })
	assert(calls == 5)
	eq(
		Array.map(nums, function(v, i)
			if v % 2 == 0 then
				return None
			end
			return v * 10 + i
		end),
		{ 11, 33, 55 }
	)
	eq(
		Array.filter(nums, function(v)
			return v > 2
		end),
		{ 3, 4, 5 }
	)
	assert(Array.reduce(nums, function(acc, v)
		return acc + v
	end, 0) == 15)
	assert(Array.reduce(nums, function(acc, v)
		return acc + v
	end) == 15)
	assert(Array.reduce({}, function(acc, v)
		return acc + v
	end) == nil)
	assert(Array.reduceRight({ "a", "b", "c" }, function(acc, v)
		return acc .. v
	end, "") == "cba")
	assert(Array.reduceRight({ "a", "b", "c" }, function(acc, v)
		return acc .. v
	end) == "cba")
	assert(Array.count(nums) == 5)
	assert(Array.count(nums, function(v)
		return v >= 4
	end) == 2)
	assert(Array.every(nums, function(v)
		return v > 0
	end) == true)
	assert(Array.every(nums, function(v)
		return v < 5
	end) == false)
	assert(Array.some(nums, function(v)
		return v == 3
	end) == true)
	assert(Array.some(nums, function(v)
		return v == 9
	end) == false)
end)

test("find / findLast / findWhere / findWhereLast / includes", function()
	local list = { "a", "b", "c", "b", "d" }
	assert(Array.find(list, "b") == 2)
	assert(Array.find(list, "b", 3) == 4)
	assert(Array.find(list, "b", -2) == 4)
	assert(Array.findLast(list, "b") == 4)
	assert(Array.findLast(list, "b", 3) == 2)
	assert(Array.includes(list, "c") == true)
	assert(Array.includes(list, "z") == false)

	local idx, val = Array.findWhere({ 10, 25, 30, 45 }, function(v)
		return v > 20
	end)
	assert(idx == 2 and val == 25)
	local idx2, val2 = Array.findWhereLast({ 10, 25, 30, 45 }, function(v)
		return v < 40
	end)
	assert(idx2 == 3 and val2 == 30)
end)

test("flatten / flatMap / reverse / sort / shuffle / deduplicate", function()
	local tree = { 1, { 2, { 3, { 4 } }, None }, 5 }
	eq(Array.flatten(tree), { 1, 2, 3, 4, 5 })
	eq(Array.flatten(tree, 1), { 1, 2, { 3, { 4 } }, 5 })
	eq(Array.flatten(tree, 0), tree)

	eq(
		Array.flatMap({ 1, 2, 3 }, function(v)
			if v == 2 then
				return None
			end
			return { v, v * 10 }
		end),
		{ 1, 10, 3, 30 }
	)

	eq(Array.reverse({ 1, 2, 3, 4 }), { 4, 3, 2, 1 })
	local unsorted = { 3, 1, 4, 1, 5 }
	eq(Array.sort(unsorted), { 1, 1, 3, 4, 5 })
	eq(unsorted, { 3, 1, 4, 1, 5 }, "sort must not mutate input")
	eq(Array.deduplicate({ 1, 2, 1, 3, 2, 4 }), { 1, 2, 3, 4 })

	local rng = {
		seed = 17,
		NextInteger = function(self, lo: number, hi: number): number
			self.seed = (self.seed * 1103515245 + 12345) % 2147483648
			return lo + (self.seed % (hi - lo + 1))
		end,
	}
	local src = { 1, 2, 3, 4, 5, 6 }
	local shuffled = Array.shuffle(src, rng :: any)
	eq(src, { 1, 2, 3, 4, 5, 6 })
	eq(Array.sort(shuffled), src)
end)

test("range / toSet / zip / groupBy / partition / chunk", function()
	eq(Array.range(4), { 1, 2, 3, 4 })
	eq(Array.range(2, 6, 2), { 2, 4, 6 })
	eq(Array.range(5, 1, -2), { 5, 3, 1 })
	eq(Array.range(5, 3), { 5, 4, 3 })
	eq(Array.range(5, 1, 1), {})
	assert(not pcall(Array.range, 1, 5, 0))

	assert(Servare.Set.equals(Array.toSet({ "a", "b", "a" }), { a = true, b = true }))
	eq(Array.zip({ 1, 2, 3 }, { "a", "b" }), { { 1, "a" }, { 2, "b" } })
	eq(Array.zip(), {})

	local grouped = Array.groupBy({ "ant", "ape", "bat", "cat", "bee" }, function(s)
		return string.sub(s, 1, 1)
	end)
	eq(grouped, { a = { "ant", "ape" }, b = { "bat", "bee" }, c = { "cat" } })

	local evens, odds = Array.partition({ 1, 2, 3, 4, 5 }, function(n)
		return n % 2 == 0
	end)
	eq(evens, { 2, 4 })
	eq(odds, { 1, 3, 5 })

	eq(Array.chunk({ 1, 2, 3, 4, 5 }, 2), { { 1, 2 }, { 3, 4 }, { 5 } })
	eq(Array.chunk({}, 3), {})
	assert(not pcall(Array.chunk, { 1, 2 }, 0))
end)

print("array.spec.luau passed")
