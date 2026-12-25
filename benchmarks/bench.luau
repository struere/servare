--!strict
-- Comparative 5-way benchmark for Servare vs faithful reference implementations
-- of Roblox/Luau immutable table libraries:
--   Cryo      (Roblox/cryo: classic pairs/ipairs loops, unsized tables)
--   Sift      (csqrl/sift: vararg `{ ... }` packs, recursive temp tables)
--   Llama     (freddylist/llama: copy helpers, per-call allocations)
--   TableUtil (Sleitnick: Copy/Extend/Map/Filter/Reconcile)
--
-- Usage:
--   powershell -NoProfile -ExecutionPolicy Bypass -File benchmarks/pinned.ps1 lune run benchmarks/bench.luau --mode interpreted --rounds 11
--   powershell -NoProfile -ExecutionPolicy Bypass -File benchmarks/pinned.ps1 luneblox run benchmarks/bench.luau --mode native --rounds 11

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")

local mode = "interpreted"
local rounds = 11
local warmup = 2
local matchFilter: string? = nil
local csvPath: string? = nil
local csvAppend = false

do
	local args = process.args
	local i = 1
	while i <= #args do
		local a = args[i]
		if a == "--mode" then
			i += 1
			mode = args[i]
		elseif a == "--rounds" then
			i += 1
			rounds = assert(tonumber(args[i]), "bad --rounds")
		elseif a == "--warmup" then
			i += 1
			warmup = assert(tonumber(args[i]), "bad --warmup")
		elseif a == "--match" then
			i += 1
			matchFilter = args[i]
		elseif a == "--csv" then
			i += 1
			csvPath = args[i]
		elseif a == "--append" then
			csvAppend = true
		else
			error(`unknown arg: {a}`)
		end
		i += 1
	end
end

local isNative = mode == "native"
assert(mode == "interpreted" or mode == "native", `--mode must be interpreted or native, got {mode}`)

local function compileSource(name: string, source: string, native: boolean): any
	local body = string.gsub(source, "^%s*(%-%-![^\n]*\n)+", "")
	local header = if native then "--!native\n--!optimize 2\n" else "--!optimize 2\n"
	local wrapped = `{header}return function()\n{body}\nend`
	local chunk = luau.load(wrapped, { debugName = name, codegenEnabled = native })
	return (chunk :: any)()()
end

-- 1. Cryo (Roblox/cryo faithful reference: unsized tables, ipairs/pairs loops)
local CRYO_SRC = [=[
local None = newproxy(true)
local List = {}
function List.join(...)
	local new = {}
	local len = 1
	for listKey = 1, select("#", ...) do
		local list = select(listKey, ...)
		if list ~= nil then
			for key = 1, #list do
				if list[key] ~= None then
					new[len] = list[key]
					len = len + 1
				end
			end
		end
	end
	return new
end
function List.map(list, callback)
	local new = {}
	local idx = 1
	for i = 1, #list do
		local mapped = callback(list[i], i)
		if mapped ~= nil and mapped ~= None then
			new[idx] = mapped
			idx = idx + 1
		end
	end
	return new
end
function List.filter(list, callback)
	local new = {}
	local idx = 1
	for i = 1, #list do
		if callback(list[i], i) then
			new[idx] = list[i]
			idx = idx + 1
		end
	end
	return new
end
function List.removeIndex(list, index)
	local new = {}
	local idx = 1
	for i = 1, #list do
		if i ~= index then
			new[idx] = list[i]
			idx = idx + 1
		end
	end
	return new
end
function List.replaceIndex(list, index, value)
	local new = {}
	for i = 1, #list do
		new[i] = list[i]
	end
	new[index] = value
	return new
end
local Dictionary = {}
function Dictionary.join(...)
	local new = {}
	for i = 1, select("#", ...) do
		local source = select(i, ...)
		if source ~= nil then
			for key, value in pairs(source) do
				if value == None then
					new[key] = nil
				else
					new[key] = value
				end
			end
		end
	end
	return new
end
return { None = None, List = List, Dictionary = Dictionary }
]=]

-- 2. Sift (csqrl/sift faithful reference: vararg tables, multi-pass flatten/set, always-clone set)
local SIFT_SRC = [=[
local None = newproxy(true)
local function copyDeep(t)
	local new = table.clone(t)
	for k, v in pairs(t) do
		if type(v) == "table" then
			new[k] = copyDeep(v)
		end
	end
	return new
end
local function equalsDeep(a, b)
	if a == b then return true end
	if type(a) ~= "table" or type(b) ~= "table" then return false end
	for k, v in pairs(a) do
		if not equalsDeep(v, b[k]) then return false end
	end
	for k in pairs(b) do
		if a[k] == nil then return false end
	end
	return true
end
local Array = {}
function Array.concat(...)
	local result = {}
	for i = 1, select("#", ...) do
		local item = select(i, ...)
		if type(item) == "table" then
			for _, v in ipairs(item) do
				if v ~= None then
					table.insert(result, v)
				end
			end
		elseif item ~= nil and item ~= None then
			table.insert(result, item)
		end
	end
	return result
end
function Array.push(array, ...)
	local result = table.clone(array)
	for _, v in ipairs({ ... }) do
		if v ~= None then
			table.insert(result, v)
		end
	end
	return result
end
function Array.map(array, mapper)
	local result = {}
	for i, v in ipairs(array) do
		local mapped = mapper(v, i)
		if mapped ~= nil and mapped ~= None then
			table.insert(result, mapped)
		end
	end
	return result
end
function Array.filter(array, predicate)
	local result = {}
	for i, v in ipairs(array) do
		if predicate(v, i) then
			table.insert(result, v)
		end
	end
	return result
end
function Array.slice(array, from, to)
	local len = #array
	local s = from or 1
	local e = to or len
	if s < 0 then s = len + s + 1 end
	if e < 0 then e = len + e + 1 end
	local result = {}
	for i = s, e do
		table.insert(result, array[i])
	end
	return result
end
function Array.removeIndex(array, index)
	local result = table.clone(array)
	table.remove(result, index)
	return result
end
function Array.flatten(array, depth)
	local d = depth or math.huge
	local result = {}
	for _, v in ipairs(array) do
		if type(v) == "table" and d > 0 then
			local sub = Array.flatten(v, d - 1)
			for _, sv in ipairs(sub) do
				table.insert(result, sv)
			end
		elseif v ~= None then
			table.insert(result, v)
		end
	end
	return result
end
function Array.set(array, index, value)
	local result = table.clone(array)
	result[index] = value
	return result
end
local Dictionary = {}
function Dictionary.merge(...)
	local result = {}
	for i = 1, select("#", ...) do
		local dict = select(i, ...)
		if type(dict) == "table" then
			for k, v in pairs(dict) do
				if v == None then
					result[k] = nil
				else
					result[k] = v
				end
			end
		end
	end
	return result
end
function Dictionary.mergeDeep(...)
	local result = {}
	for i = 1, select("#", ...) do
		local dict = select(i, ...)
		if type(dict) == "table" then
			for k, v in pairs(dict) do
				if v == None then
					result[k] = nil
				elseif type(v) == "table" then
					if type(result[k]) == "table" then
						result[k] = Dictionary.mergeDeep(result[k], v)
					else
						result[k] = copyDeep(v)
					end
				else
					result[k] = v
				end
			end
		end
	end
	return result
end
function Dictionary.set(dict, key, value)
	local result = table.clone(dict)
	if value == None then
		result[key] = nil
	else
		result[key] = value
	end
	return result
end
local Set = {}
function Set.intersection(...)
	local sets = { ... }
	local first = sets[1]
	if not first then return {} end
	local result = {}
	for k in pairs(first) do
		local ok = true
		for i = 2, #sets do
			if not sets[i][k] then
				ok = false
				break
			end
		end
		if ok then
			result[k] = true
		end
	end
	return result
end
return { None = None, Array = Array, Dictionary = Dictionary, Set = Set, copyDeep = copyDeep, equalsDeep = equalsDeep }
]=]

-- 3. Llama (freddylist/llama faithful reference)
local LLAMA_SRC = [=[
local None = newproxy(true)
local function copy(t)
	local new = {}
	for k, v in pairs(t) do new[k] = v end
	return new
end
local function copyDeep(t)
	local new = {}
	for k, v in pairs(t) do
		new[k] = if type(v) == "table" then copyDeep(v) else v
	end
	return new
end
local function equalsDeep(a, b)
	if a == b then return true end
	if type(a) ~= "table" or type(b) ~= "table" then return false end
	for k, v in pairs(a) do
		if not equalsDeep(v, b[k]) then return false end
	end
	for k in pairs(b) do
		if a[k] == nil then return false end
	end
	return true
end
local List = {}
function List.concat(...)
	local new = {}
	local idx = 1
	for i = 1, select("#", ...) do
		local arr = select(i, ...)
		if type(arr) == "table" then
			for j = 1, #arr do
				if arr[j] ~= None then
					new[idx] = arr[j]
					idx += 1
				end
			end
		end
	end
	return new
end
function List.push(list, ...)
	local new = copy(list)
	local idx = #new + 1
	for i = 1, select("#", ...) do
		local v = select(i, ...)
		if v ~= None then
			new[idx] = v
			idx += 1
		end
	end
	return new
end
function List.map(list, fn)
	local new = {}
	local idx = 1
	for i = 1, #list do
		local v = fn(list[i], i)
		if v ~= nil and v ~= None then
			new[idx] = v
			idx += 1
		end
	end
	return new
end
function List.filter(list, fn)
	local new = {}
	local idx = 1
	for i = 1, #list do
		if fn(list[i], i) then
			new[idx] = list[i]
			idx += 1
		end
	end
	return new
end
function List.slice(list, from, to)
	local new = {}
	local idx = 1
	for i = from or 1, to or #list do
		new[idx] = list[i]
		idx += 1
	end
	return new
end
function List.removeIndex(list, index)
	local new = {}
	local idx = 1
	for i = 1, #list do
		if i ~= index then
			new[idx] = list[i]
			idx += 1
		end
	end
	return new
end
function List.flatten(list, depth)
	local d = depth or math.huge
	local new = {}
	local idx = 1
	for i = 1, #list do
		local v = list[i]
		if type(v) == "table" and d > 0 then
			local flat = List.flatten(v, d - 1)
			for j = 1, #flat do
				new[idx] = flat[j]
				idx += 1
			end
		elseif v ~= None then
			new[idx] = v
			idx += 1
		end
	end
	return new
end
function List.set(list, index, value)
	local new = copy(list)
	new[index] = value
	return new
end
local Dictionary = {}
function Dictionary.join(...)
	local new = {}
	for i = 1, select("#", ...) do
		local d = select(i, ...)
		if type(d) == "table" then
			for k, v in pairs(d) do
				if v == None then new[k] = nil else new[k] = v end
			end
		end
	end
	return new
end
function Dictionary.joinDeep(...)
	local new = {}
	for i = 1, select("#", ...) do
		local d = select(i, ...)
		if type(d) == "table" then
			for k, v in pairs(d) do
				if v == None then
					new[k] = nil
				elseif type(v) == "table" then
					if type(new[k]) == "table" then
						new[k] = Dictionary.joinDeep(new[k], v)
					else
						new[k] = copyDeep(v)
					end
				else
					new[k] = v
				end
			end
		end
	end
	return new
end
function Dictionary.set(dict, key, value)
	local new = copy(dict)
	new[key] = if value == None then nil else value
	return new
end
local Set = {}
function Set.intersection(...)
	local first = select(1, ...)
	if not first then return {} end
	local argc = select("#", ...)
	local new = {}
	for k in pairs(first) do
		local ok = true
		for i = 2, argc do
			if not select(i, ...)[k] then
				ok = false
				break
			end
		end
		if ok then new[k] = true end
	end
	return new
end
return { None = None, List = List, Dictionary = Dictionary, Set = Set, copyDeep = copyDeep, equalsDeep = equalsDeep }
]=]

-- 4. TableUtil (Sleitnick faithful reference)
local TABLEUTIL_SRC = [=[
local TableUtil = {}
function TableUtil.Copy(t, deep)
	if not deep then
		return table.clone(t)
	end
	local function deepCopy(tbl)
		local clone = table.clone(tbl)
		for k, v in clone do
			if type(v) == "table" then
				clone[k] = deepCopy(v)
			end
		end
		return clone
	end
	return deepCopy(t)
end
function TableUtil.Extend(target, extension)
	local tbl = table.clone(target)
	for _, v in extension do
		table.insert(tbl, v)
	end
	return tbl
end
function TableUtil.Map(t, f)
	local newT = table.create(#t)
	for k, v in t do
		newT[k] = f(v, k)
	end
	return newT
end
function TableUtil.Filter(t, predicate)
	local newT = table.create(#t)
	if #t > 0 then
		local n = 0
		for i, v in t do
			if predicate(v, i) then
				n += 1
				newT[n] = v
			end
		end
	else
		for k, v in t do
			if predicate(v, k) then
				newT[k] = v
			end
		end
	end
	return newT
end
function TableUtil.Truncate(t, len)
	return table.move(t, 1, len, 1, table.create(len))
end
return TableUtil
]=]

local Servare = compileSource("Servare", fs.readFile("src/init.luau"), isNative)
local Cryo = compileSource("Cryo", CRYO_SRC, isNative)
local Sift = compileSource("Sift", SIFT_SRC, isNative)
local Llama = compileSource("Llama", LLAMA_SRC, isNative)
local TableUtil = compileSource("TableUtil", TABLEUTIL_SRC, isNative)

local LIBS = { "Servare", "Sift", "Cryo", "Llama", "TableUtil" }

-- Shared fixture data (frozen so no library can accidentally mutate inputs)
local arr32a = table.create(32)
local arr32b = table.create(32)
local arr32c = table.create(32)
for i = 1, 32 do
	arr32a[i] = i
	arr32b[i] = i + 32
	arr32c[i] = i + 64
end
table.freeze(arr32a)
table.freeze(arr32b)
table.freeze(arr32c)

local arr64 = table.create(64)
for i = 1, 64 do
	arr64[i] = i
end
table.freeze(arr64)

local arr128 = table.create(128)
for i = 1, 128 do
	arr128[i] = i
end
table.freeze(arr128)

-- 3-level nested 64-leaf tree for flatten
local nestedTree = {}
for i = 1, 4 do
	local mid = {}
	for j = 1, 4 do
		local leaf = {}
		for k = 1, 4 do
			leaf[k] = (i - 1) * 16 + (j - 1) * 4 + k
		end
		mid[j] = leaf
	end
	nestedTree[i] = mid
end

-- Dictionaries for merge (3 x 16 keys)
local dict1: { [string]: any } = {}
local dict2: { [string]: any } = {}
local dict3: { [string]: any } = {}
for i = 1, 16 do
	dict1["k" .. i] = i
	dict2["k" .. (i + 8)] = i * 10
	dict3["k" .. (i + 16)] = i * 100
end
table.freeze(dict1)

local function makeDeletePatch(none: any): { [string]: any }
	local p = table.clone(dict3)
	p.k1 = none
	p.k2 = none
	return table.freeze(p)
end
local delServare = makeDeletePatch(Servare.None)
local delSift = makeDeletePatch(Sift.None)
local delCryo = makeDeletePatch(Cryo.None)
local delLlama = makeDeletePatch(Llama.None)

-- Large state tree with 8 untouched sibling subtrees + 1 active subtree
local bigState: { [string]: any } = {}
for i = 1, 8 do
	local branch: { [string]: any } = {}
	for j = 1, 16 do
		branch["f" .. j] = i * 100 + j
	end
	bigState["branch" .. i] = table.freeze(branch)
end
bigState.ui = table.freeze({
	modal = table.freeze({ open = false, tab = "general", count = 3 }),
	theme = "Dark",
})
table.freeze(bigState)

local bigStateClone = Servare.copyDeep(bigState)

local deepPatch = table.freeze({
	ui = table.freeze({
		modal = table.freeze({ open = true, count = 4 }),
	}),
})

-- Sets for asymmetric intersection (256-item vs 8-item)
local bigSet: { [number]: boolean } = {}
for i = 1, 256 do
	bigSet[i] = true
end
table.freeze(bigSet)
local smallSet = table.freeze({
	[10] = true,
	[50] = true,
	[100] = true,
	[150] = true,
	[200] = true,
	[250] = true,
	[300] = true,
	[400] = true,
})

local function double(v: number): number
	return v * 2
end

local function isEven(v: number): boolean
	return v % 2 == 0
end

type Workload = {
	name: string,
	expected: number,
	runners: { [string]: () -> number },
}

local workloads: { Workload } = {
	{
		name = "array_concat_3x32",
		expected = 96 * 4000,
		runners = {
			Servare = function()
				local sum = 0
				for _ = 1, 4000 do
					local r = Servare.Array.concat(arr32a, arr32b, arr32c)
					sum += #r
				end
				return sum
			end,
			Sift = function()
				local sum = 0
				for _ = 1, 4000 do
					local r = Sift.Array.concat(arr32a, arr32b, arr32c)
					sum += #r
				end
				return sum
			end,
			Cryo = function()
				local sum = 0
				for _ = 1, 4000 do
					local r = Cryo.List.join(arr32a, arr32b, arr32c)
					sum += #r
				end
				return sum
			end,
			Llama = function()
				local sum = 0
				for _ = 1, 4000 do
					local r = Llama.List.concat(arr32a, arr32b, arr32c)
					sum += #r
				end
				return sum
			end,
			TableUtil = function()
				local sum = 0
				for _ = 1, 4000 do
					local r = TableUtil.Extend(TableUtil.Extend(arr32a, arr32b), arr32c)
					sum += #r
				end
				return sum
			end,
		},
	},
	{
		name = "array_push_4_onto_64",
		expected = 68 * 5000,
		runners = {
			Servare = function()
				local sum = 0
				for _ = 1, 5000 do
					local r = Servare.Array.push(arr64, 65, 66, 67, 68)
					sum += #r
				end
				return sum
			end,
			Sift = function()
				local sum = 0
				for _ = 1, 5000 do
					local r = Sift.Array.push(arr64, 65, 66, 67, 68)
					sum += #r
				end
				return sum
			end,
			Cryo = function()
				local sum = 0
				for _ = 1, 5000 do
					local r = Cryo.List.join(arr64, { 65, 66, 67, 68 })
					sum += #r
				end
				return sum
			end,
			Llama = function()
				local sum = 0
				for _ = 1, 5000 do
					local r = Llama.List.push(arr64, 65, 66, 67, 68)
					sum += #r
				end
				return sum
			end,
		},
	},
	{
		name = "array_map_64",
		expected = 128 * 4000,
		runners = {
			Servare = function()
				local sum = 0
				for _ = 1, 4000 do
					local r = Servare.Array.map(arr64, double)
					sum += r[64]
				end
				return sum
			end,
			Sift = function()
				local sum = 0
				for _ = 1, 4000 do
					local r = Sift.Array.map(arr64, double)
					sum += r[64]
				end
				return sum
			end,
			Cryo = function()
				local sum = 0
				for _ = 1, 4000 do
					local r = Cryo.List.map(arr64, double)
					sum += r[64]
				end
				return sum
			end,
			Llama = function()
				local sum = 0
				for _ = 1, 4000 do
					local r = Llama.List.map(arr64, double)
					sum += r[64]
				end
				return sum
			end,
			TableUtil = function()
				local sum = 0
				for _ = 1, 4000 do
					local r = TableUtil.Map(arr64, double)
					sum += r[64]
				end
				return sum
			end,
		},
	},
	{
		name = "array_filter_64",
		expected = 32 * 4000,
		runners = {
			Servare = function()
				local sum = 0
				for _ = 1, 4000 do
					local r = Servare.Array.filter(arr64, isEven)
					sum += #r
				end
				return sum
			end,
			Sift = function()
				local sum = 0
				for _ = 1, 4000 do
					local r = Sift.Array.filter(arr64, isEven)
					sum += #r
				end
				return sum
			end,
			Cryo = function()
				local sum = 0
				for _ = 1, 4000 do
					local r = Cryo.List.filter(arr64, isEven)
					sum += #r
				end
				return sum
			end,
			Llama = function()
				local sum = 0
				for _ = 1, 4000 do
					local r = Llama.List.filter(arr64, isEven)
					sum += #r
				end
				return sum
			end,
			TableUtil = function()
				local sum = 0
				for _ = 1, 4000 do
					local r = TableUtil.Filter(arr64, isEven)
					sum += #r
				end
				return sum
			end,
		},
	},
	{
		name = "array_slice_32_of_128",
		expected = 32 * 10000,
		runners = {
			Servare = function()
				local sum = 0
				for _ = 1, 10000 do
					local r = Servare.Array.slice(arr128, 49, 80)
					sum += #r
				end
				return sum
			end,
			Sift = function()
				local sum = 0
				for _ = 1, 10000 do
					local r = Sift.Array.slice(arr128, 49, 80)
					sum += #r
				end
				return sum
			end,
			Llama = function()
				local sum = 0
				for _ = 1, 10000 do
					local r = Llama.List.slice(arr128, 49, 80)
					sum += #r
				end
				return sum
			end,
		},
	},
	{
		name = "array_remove_index_64",
		expected = 63 * 6000,
		runners = {
			Servare = function()
				local sum = 0
				for _ = 1, 6000 do
					local r = Servare.Array.removeIndex(arr64, 32)
					sum += #r
				end
				return sum
			end,
			Sift = function()
				local sum = 0
				for _ = 1, 6000 do
					local r = Sift.Array.removeIndex(arr64, 32)
					sum += #r
				end
				return sum
			end,
			Cryo = function()
				local sum = 0
				for _ = 1, 6000 do
					local r = Cryo.List.removeIndex(arr64, 32)
					sum += #r
				end
				return sum
			end,
			Llama = function()
				local sum = 0
				for _ = 1, 6000 do
					local r = Llama.List.removeIndex(arr64, 32)
					sum += #r
				end
				return sum
			end,
		},
	},
	{
		name = "array_flatten_3lvl_64",
		expected = 64 * 2500,
		runners = {
			Servare = function()
				local sum = 0
				for _ = 1, 2500 do
					local r = Servare.Array.flatten(nestedTree)
					sum += #r
				end
				return sum
			end,
			Sift = function()
				local sum = 0
				for _ = 1, 2500 do
					local r = Sift.Array.flatten(nestedTree)
					sum += #r
				end
				return sum
			end,
			Llama = function()
				local sum = 0
				for _ = 1, 2500 do
					local r = Llama.List.flatten(nestedTree)
					sum += #r
				end
				return sum
			end,
		},
	},
	{
		name = "dict_merge_3x16_none",
		expected = 100 * 3000,
		runners = {
			Servare = function()
				local sum = 0
				for _ = 1, 3000 do
					local r = Servare.Dictionary.merge(dict1, dict2, delServare)
					sum += r.k17
				end
				return sum
			end,
			Sift = function()
				local sum = 0
				for _ = 1, 3000 do
					local r = Sift.Dictionary.merge(dict1, dict2, delSift)
					sum += r.k17
				end
				return sum
			end,
			Cryo = function()
				local sum = 0
				for _ = 1, 3000 do
					local r = Cryo.Dictionary.join(dict1, dict2, delCryo)
					sum += r.k17
				end
				return sum
			end,
			Llama = function()
				local sum = 0
				for _ = 1, 3000 do
					local r = Llama.Dictionary.join(dict1, dict2, delLlama)
					sum += r.k17
				end
				return sum
			end,
		},
	},
	{
		name = "dict_merge_deep_state",
		expected = 4 * 2000,
		runners = {
			Servare = function()
				local sum = 0
				for _ = 1, 2000 do
					local r = Servare.Dictionary.mergeDeep(bigState, deepPatch)
					sum += r.ui.modal.count
				end
				return sum
			end,
			Sift = function()
				local sum = 0
				for _ = 1, 2000 do
					local r = Sift.Dictionary.mergeDeep(bigState, deepPatch)
					sum += r.ui.modal.count
				end
				return sum
			end,
			Llama = function()
				local sum = 0
				for _ = 1, 2000 do
					local r = Llama.Dictionary.joinDeep(bigState, deepPatch)
					sum += r.ui.modal.count
				end
				return sum
			end,
		},
	},
	{
		name = "dict_set_noop_sharing",
		expected = 1 * 20000,
		runners = {
			Servare = function()
				local sum = 0
				for _ = 1, 20000 do
					local r = Servare.Dictionary.set(dict1, "k1", 1)
					sum += r.k1
				end
				return sum
			end,
			Sift = function()
				local sum = 0
				for _ = 1, 20000 do
					local r = Sift.Dictionary.set(dict1, "k1", 1)
					sum += r.k1
				end
				return sum
			end,
			Cryo = function()
				local sum = 0
				for _ = 1, 20000 do
					local r = Cryo.Dictionary.join(dict1, { k1 = 1 })
					sum += r.k1
				end
				return sum
			end,
			Llama = function()
				local sum = 0
				for _ = 1, 20000 do
					local r = Llama.Dictionary.set(dict1, "k1", 1)
					sum += r.k1
				end
				return sum
			end,
		},
	},
	{
		name = "set_intersect_256x8",
		expected = 6 * 5000,
		runners = {
			Servare = function()
				local sum = 0
				for _ = 1, 5000 do
					local r = Servare.Set.intersection(bigSet, smallSet)
					if r[10] then
						sum += 6
					end
				end
				return sum
			end,
			Sift = function()
				local sum = 0
				for _ = 1, 5000 do
					local r = Sift.Set.intersection(bigSet, smallSet)
					if r[10] then
						sum += 6
					end
				end
				return sum
			end,
			Llama = function()
				local sum = 0
				for _ = 1, 5000 do
					local r = Llama.Set.intersection(bigSet, smallSet)
					if r[10] then
						sum += 6
					end
				end
				return sum
			end,
		},
	},
	{
		name = "equals_deep_state",
		expected = 2000,
		runners = {
			Servare = function()
				local sum = 0
				for _ = 1, 2000 do
					if Servare.equalsDeep(bigState, bigStateClone) then
						sum += 1
					end
				end
				return sum
			end,
			Sift = function()
				local sum = 0
				for _ = 1, 2000 do
					if Sift.equalsDeep(bigState, bigStateClone) then
						sum += 1
					end
				end
				return sum
			end,
			Llama = function()
				local sum = 0
				for _ = 1, 2000 do
					if Llama.equalsDeep(bigState, bigStateClone) then
						sum += 1
					end
				end
				return sum
			end,
		},
	},
}

local function measure(fn: () -> number, expected: number): number
	local t0 = os.clock()
	local got = fn()
	local dt = (os.clock() - t0) * 1000
	assert(got == expected, `checksum mismatch: expected {expected}, got {got}`)
	return dt
end

local function median(samples: { number }): number
	table.sort(samples)
	return samples[(#samples + 1) // 2]
end

local function mean(samples: { number }): number
	local sum = 0
	for _, v in samples do
		sum += v
	end
	return sum / #samples
end

local csvLines: { string } = {}
if csvPath ~= nil and not csvAppend then
	table.insert(csvLines, "lib,mode,workload,rounds,median_ms,mean_ms,min_ms,max_ms,status")
end

print(`Servare 5-way benchmark (ms, lower is better) | mode={mode} | rounds={rounds} | pinned={process.env.CELER_PINNED or "no"}`)
local header = string.format("%-24s", "Workload")
for _, lib in LIBS do
	header ..= string.format(" | %9s", lib)
end
print(header)
print(string.rep("-", #header))

for _, w in workloads do
	if matchFilter and not string.find(w.name, matchFilter, 1, true) then
		continue
	end

	for _ = 1, warmup do
		for _, lib in LIBS do
			local fn = w.runners[lib]
			if fn then
				measure(fn, w.expected)
			end
		end
	end

	local samples: { [string]: { number } } = {}
	for _, lib in LIBS do
		if w.runners[lib] then
			samples[lib] = {}
		end
	end

	for r = 1, rounds do
		if r % 2 == 1 then
			for _, lib in LIBS do
				local fn = w.runners[lib]
				if fn then
					table.insert(samples[lib], measure(fn, w.expected))
				end
			end
		else
			for idx = #LIBS, 1, -1 do
				local lib = LIBS[idx]
				local fn = w.runners[lib]
				if fn then
					table.insert(samples[lib], measure(fn, w.expected))
				end
			end
		end
	end

	local line = string.format("%-24s", w.name)
	for _, lib in LIBS do
		local s = samples[lib]
		if s then
			local med = median(s)
			local avg = mean(s)
			line ..= string.format(" | %9.3f", med)
			if csvPath ~= nil then
				table.insert(
					csvLines,
					string.format("%s,%s,%s,%d,%.3f,%.3f,%.3f,%.3f,ok", lib, mode, w.name, rounds, med, avg, s[1], s[#s])
				)
			end
		else
			line ..= " |       n/a"
			if csvPath ~= nil then
				table.insert(csvLines, string.format("%s,%s,%s,%d,,,,,skip", lib, mode, w.name, rounds))
			end
		end
	end
	print(line)
end

if csvPath ~= nil then
	local dir = string.match(csvPath, "^(.*)/[^/]+$")
	if dir and not fs.isDir(dir) then
		fs.writeDir(dir)
	end
	local content = table.concat(csvLines, "\n") .. "\n"
	if csvAppend and fs.isFile(csvPath) then
		fs.writeFile(csvPath, fs.readFile(csvPath) .. content)
	else
		fs.writeFile(csvPath, content)
	end
end
