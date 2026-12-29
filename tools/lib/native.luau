--!strict
-- Checks that Servare's source asks for native codegen and that its recursive
-- Array.flatten kernel actually compiles natively instead of silently falling
-- back to the interpreter.

local fs = require("@lune/fs")

local Loader = require("../../tests/Harness/Loader")

-- Measured ratio for Array.flatten (3-level 64-leaf tree) is ~5.5x, so 2.0x
-- stays well under half the ratio to avoid noisy failures.
local MINIMUM_SPEEDUP = 2.0

local Native = {}

local function loadServare(native: boolean): any
	local loader = Loader.new()
	loader.native = native
	return loader:require("src/init.luau")
end

local function makeNestedTree(): { any }
	local tree = {}
	for i = 1, 4 do
		local mid = {}
		for j = 1, 4 do
			local leaf = {}
			for k = 1, 4 do
				leaf[k] = (i - 1) * 16 + (j - 1) * 4 + k
			end
			mid[j] = leaf
		end
		tree[i] = mid
	end
	return tree
end

local function timeFlatten(flatten: ({ any }) -> { any }, tree: { any }): (number, number)
	local best = math.huge
	local checksum = 0
	for _ = 1, 5 do
		local t0 = os.clock()
		local sum = 0
		for _ = 1, 1000 do
			sum += #flatten(tree)
		end
		local dt = os.clock() - t0
		if dt < best then
			best = dt
		end
		checksum = sum
	end
	return best, checksum
end

function Native.check(): { string }
	local source = string.gsub(fs.readFile("src/init.luau"), "\r\n", "\n")
	assert(
		string.find(source, "^%-%-!native\n%-%-!optimize 2\n") ~= nil,
		"src/init.luau is missing --!native / --!optimize 2 header"
	)

	local interpreted = loadServare(false)
	local native = loadServare(true)
	local tree = makeNestedTree()

	-- Warm up both paths once and confirm identical output.
	local exp = #interpreted.Array.flatten(tree)
	local got = #native.Array.flatten(tree)
	assert(exp == got and exp == 64, `Array.flatten mismatch: {exp} vs {got}`)

	local slow, slowSum = timeFlatten(interpreted.Array.flatten, tree)
	local fast, fastSum = timeFlatten(native.Array.flatten, tree)
	assert(slowSum == fastSum, "Array.flatten checksum mismatch")

	local speedup = slow / fast
	assert(
		speedup >= MINIMUM_SPEEDUP,
		string.format("Array.flatten is only %.1fx faster as native code; is codegen disabled?", speedup)
	)
	return { string.format("Array.flatten is %.1fx faster as native code", speedup) }
end

return Native
