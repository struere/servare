--!native
--!optimize 2
-- Servare: fast, strictly typed immutable collection utilities for Roblox/Luau.
-- https://github.com/struere/servare (MIT)
--
-- Design guarantees:
--   * Immutability with structural sharing: copy-on-write mutators (`set`,
--     `update`, `removeKey`, `removeIndex`, `setIn`, `updateIn`, `deleteIn`,
--     `Set.add`, `Set.delete`) return the original table untouched on no-ops so
--     reference equality checks (`nextState == prevState`) short-circuit with
--     zero allocations.
--   * Native Luau fast paths: pre-sized `table.create`, C bulk-copy `table.move`,
--     `table.clone`, `select("#", ...)` vararg traversal (zero `{ ... }` packs),
--     single-buffer `Array.flatten` / `Array.flatMap`, and smallest-set-first
--     `Set.intersection` / `Set.isDisjoint`.
--   * Cycle-safe deep operations: `copyDeep`, `freezeDeep`, and `equalsDeep`
--     handle cyclic graphs and shared DAGs without stack overflow.
--   * Single standalone zero-dependency file with Cryo/Sift drop-in namespaces
--     (`Array` / `List`, `Dictionary` / `Dict`, `Set`, `None`).

local None: any
if type(newproxy) == "function" then
	None = newproxy(true)
	getmetatable(None).__tostring = function()
		return "Servare.None"
	end
else
	None = table.freeze(setmetatable({}, {
		__tostring = function()
			return "Servare.None"
		end,
	}))
end

local function isNone(value: any): boolean
	return value == None
end

local function isEmpty(t: any): boolean
	return next(t) == nil
end

local function copyShallow(t: any): any
	return table.clone(t)
end

local function copyDeepInner(t: any, seen: { [any]: any }): any
	local cached = seen[t]
	if cached ~= nil then
		return cached
	end
	local clone = table.clone(t)
	seen[t] = clone
	-- Collect any table keys first so mutating keys does not disturb iteration.
	local tableKeys: { any }? = nil
	for k, v in clone do
		if type(k) == "table" then
			if tableKeys == nil then
				tableKeys = { k }
			else
				table.insert(tableKeys, k)
			end
		elseif type(v) == "table" then
			clone[k] = copyDeepInner(v, seen)
		end
	end
	if tableKeys ~= nil then
		for i = 1, #tableKeys do
			local oldK = tableKeys[i]
			local oldV = clone[oldK]
			clone[oldK] = nil
			local newK = copyDeepInner(oldK, seen)
			clone[newK] = if type(oldV) == "table" then copyDeepInner(oldV, seen) else oldV
		end
	end
	return clone
end

local function copyDeep(t: any): any
	if type(t) ~= "table" then
		return t
	end
	-- Fast path: avoid allocating `seen` when the table is flat (no nested tables).
	local clone = table.clone(t)
	local seen: { [any]: any }? = nil
	local tableKeys: { any }? = nil
	for k, v in clone do
		if type(k) == "table" then
			if tableKeys == nil then
				tableKeys = { k }
			else
				table.insert(tableKeys, k)
			end
		elseif type(v) == "table" then
			local map = seen
			if map == nil then
				map = { [t] = clone }
				seen = map
			end
			clone[k] = copyDeepInner(v, map)
		end
	end
	if tableKeys ~= nil then
		local map = seen
		if map == nil then
			map = { [t] = clone }
			seen = map
		end
		for i = 1, #tableKeys do
			local oldK = tableKeys[i]
			local oldV = clone[oldK]
			clone[oldK] = nil
			local newK = copyDeepInner(oldK, map)
			clone[newK] = if type(oldV) == "table" then copyDeepInner(oldV, map) else oldV
		end
	end
	return clone
end

local function freezeShallow(t: any): any
	if not table.isfrozen(t) then
		table.freeze(t)
	end
	return t
end

local function freezeDeepCyclic(t: any, visited: { [any]: boolean })
	if visited[t] then
		return
	end
	visited[t] = true
	for k, v in t do
		if type(k) == "table" then
			freezeDeepCyclic(k, visited)
		end
		if type(v) == "table" then
			freezeDeepCyclic(v, visited)
		end
	end
	if not table.isfrozen(t) then
		table.freeze(t)
	end
end

-- False when `t` reaches past depth 8. The caller then starts again from the top with a
-- visited map: a map for each deep branch would walk a tree of parent links once per branch.
local function freezeDeepDepth(t: any, depth: number): boolean
	if depth >= 8 then
		return false
	end
	for k, v in t do
		if type(k) == "table" and not freezeDeepDepth(k, depth + 1) then
			return false
		end
		if type(v) == "table" and not freezeDeepDepth(v, depth + 1) then
			return false
		end
	end
	if not table.isfrozen(t) then
		table.freeze(t)
	end
	return true
end

local function freezeDeep(t: any): any
	if type(t) ~= "table" then
		return t
	end
	if not freezeDeepDepth(t, 0) then
		freezeDeepCyclic(t, {})
	end
	return t
end

local function equalsShallow(a: any, b: any): boolean
	if a == b then
		return true
	end
	if type(a) ~= "table" or type(b) ~= "table" then
		return false
	end
	local extra = 0
	for k, v in a do
		if b[k] ~= v then
			return false
		end
		extra -= 1
	end
	if getmetatable(a) == nil and getmetatable(b) == nil then
		-- `b` holds every key of `a`, so any other key makes it larger.
		for _ in b do
			extra += 1
		end
		return extra == 0
	end
	for k in b do
		if a[k] == nil then
			return false
		end
	end
	return true
end

local function equalsDeepCyclic(a: any, b: any, seen: { [any]: { [any]: boolean } }): boolean
	if a == b then
		return true
	end
	if type(a) ~= "table" or type(b) ~= "table" then
		return false
	end
	local seenA = seen[a]
	if seenA ~= nil then
		if seenA[b] then
			return true
		end
		seenA[b] = true
	else
		seen[a] = { [b] = true }
	end
	for k, va in a do
		local vb = b[k]
		if va ~= vb then
			if type(va) ~= "table" or type(vb) ~= "table" or not equalsDeepCyclic(va, vb, seen) then
				return false
			end
		end
	end
	for k in b do
		if a[k] == nil then
			return false
		end
	end
	return true
end

-- Nil when the answer lies past depth 8, for the same reason as `freezeDeepDepth`.
local function equalsDeepDepth(a: any, b: any, depth: number): boolean?
	if a == b then
		return true
	end
	if type(a) ~= "table" or type(b) ~= "table" then
		return false
	end
	if depth >= 8 then
		return nil
	end
	for k, va in a do
		local vb = b[k]
		if va ~= vb then
			if type(va) ~= "table" or type(vb) ~= "table" then
				return false
			end
			local same = equalsDeepDepth(va, vb, depth + 1)
			if not same then
				return same
			end
		end
	end
	for k in b do
		if a[k] == nil then
			return false
		end
	end
	return true
end

local function equalsDeep(a: any, b: any): boolean
	local same = equalsDeepDepth(a, b, 0)
	if same == nil then
		return equalsDeepCyclic(a, b, {})
	end
	return same
end

-- ============================================================================
-- Array / List
-- ============================================================================

local Array = {}

local function resolveIndex(n: number, index: number): number
	if index < 0 then
		return n + index + 1
	end
	return index
end

function Array.at(list: { any }, index: number): any
	local i = if index < 0 then #list + index + 1 else index
	return list[i]
end

Array.get = Array.at

function Array.first(list: { any }): any
	return list[1]
end

function Array.last(list: { any }): any
	return list[#list]
end

function Array.create(count: number, value: any): { any }
	if count <= 0 or value == nil or value == None then
		return {}
	end
	return table.create(count, value)
end

Array.copy = copyShallow
Array.copyDeep = copyDeep
Array.freeze = freezeShallow
Array.freezeDeep = freezeDeep

function Array.equals(a: { any }, b: { any }): boolean
	if a == b then
		return true
	end
	if type(a) ~= "table" or type(b) ~= "table" then
		return false
	end
	local n = #a
	if n ~= #b then
		return false
	end
	for i = 1, n do
		if a[i] ~= b[i] then
			return false
		end
	end
	return true
end

function Array.equalsDeep(a: { any }, b: { any }): boolean
	if a == b then
		return true
	end
	if type(a) ~= "table" or type(b) ~= "table" then
		return false
	end
	local n = #a
	if n ~= #b then
		return false
	end
	local seen: { [any]: { [any]: boolean } }? = nil
	for i = 1, n do
		local va = a[i]
		local vb = b[i]
		if va ~= vb then
			if type(va) ~= "table" or type(vb) ~= "table" then
				return false
			end
			local same = if seen == nil then equalsDeepDepth(va, vb, 1) else nil
			if same == nil then
				-- One map for every element: they may all link back to the same tables.
				local map = seen or {}
				seen = map
				same = equalsDeepCyclic(va, vb, map)
			end
			if not same then
				return false
			end
		end
	end
	return true
end

function Array.count(list: { any }, predicate: ((any, number) -> boolean)?): number
	local n = #list
	if predicate == nil then
		return n
	end
	local total = 0
	for i = 1, n do
		if predicate(list[i], i) then
			total += 1
		end
	end
	return total
end

function Array.concat(...: any): { any }
	local argc = select("#", ...)
	local total = 0
	for i = 1, argc do
		local arg = select(i, ...)
		if type(arg) == "table" then
			total += #arg
		elseif arg ~= nil and arg ~= None then
			total += 1
		end
	end
	if total == 0 then
		return {}
	end
	local out = table.create(total)
	local pos = 1
	for i = 1, argc do
		local arg = select(i, ...)
		if type(arg) == "table" then
			local len = #arg
			if len > 0 then
				if table.find(arg, None) == nil then
					table.move(arg, 1, len, pos, out)
					pos += len
				else
					for j = 1, len do
						local v = arg[j]
						if v ~= None then
							out[pos] = v
							pos += 1
						end
					end
				end
			end
		elseif arg ~= nil and arg ~= None then
			out[pos] = arg
			pos += 1
		end
	end
	return out
end

Array.join = Array.concat

function Array.push(list: { any }, ...: any): { any }
	local argc = select("#", ...)
	local n = #list
	if argc == 0 then
		return table.clone(list)
	end
	local out = table.create(n + argc)
	if n > 0 then
		table.move(list, 1, n, 1, out)
	end
	if argc == 4 then
		local a, b, c, d = ...
		if a ~= nil and a ~= None and b ~= nil and b ~= None and c ~= nil and c ~= None and d ~= nil and d ~= None then
			out[n + 1], out[n + 2], out[n + 3], out[n + 4] = a, b, c, d
			return out
		end
	end
	local pos = n
	for i = 1, argc do
		local v = select(i, ...)
		if v ~= nil and v ~= None then
			pos += 1
			out[pos] = v
		end
	end
	return out
end

function Array.unshift(list: { any }, ...: any): { any }
	local argc = select("#", ...)
	local n = #list
	if argc == 0 then
		return table.clone(list)
	end
	local out = table.create(n + argc)
	local pos = 0
	for i = 1, argc do
		local v = select(i, ...)
		if v ~= nil and v ~= None then
			pos += 1
			out[pos] = v
		end
	end
	if n > 0 then
		table.move(list, 1, n, pos + 1, out)
	end
	return out
end

function Array.pop(list: { any }, count: number?): { any }
	local n = #list
	local drop = if count == nil then 1 else count
	if drop <= 0 then
		return table.clone(list)
	end
	local keep = n - drop
	if keep <= 0 then
		return {}
	end
	local out = table.create(keep)
	table.move(list, 1, keep, 1, out)
	return out
end

function Array.shift(list: { any }, count: number?): { any }
	local n = #list
	local drop = if count == nil then 1 else count
	if drop <= 0 then
		return table.clone(list)
	end
	local keep = n - drop
	if keep <= 0 then
		return {}
	end
	local out = table.create(keep)
	table.move(list, drop + 1, n, 1, out)
	return out
end

function Array.slice(list: { any }, fromIndex: number?, toIndex: number?): { any }
	local n = #list
	if n == 0 then
		return {}
	end
	local start = if fromIndex == nil then 1 elseif fromIndex < 0 then n + fromIndex + 1 else fromIndex
	local finish = if toIndex == nil then n elseif toIndex < 0 then n + toIndex + 1 else toIndex
	if start < 1 then
		start = 1
	end
	if finish > n then
		finish = n
	end
	if start > finish then
		return {}
	end
	local count = finish - start + 1
	local out = table.create(count)
	table.move(list, start, finish, 1, out)
	return out
end

function Array.insert(list: { any }, index: number, ...: any): { any }
	local n = #list
	local at = resolveIndex(n, index)
	if at < 1 then
		at = 1
	elseif at > n + 1 then
		at = n + 1
	end
	local argc = select("#", ...)
	if argc == 0 then
		return table.clone(list)
	end
	local out = table.create(n + argc)
	local prefix = at - 1
	if prefix > 0 then
		table.move(list, 1, prefix, 1, out)
	end
	local pos = prefix
	for i = 1, argc do
		local v = select(i, ...)
		if v ~= nil and v ~= None then
			pos += 1
			out[pos] = v
		end
	end
	if at <= n then
		table.move(list, at, n, pos + 1, out)
	end
	return out
end

function Array.splice(list: { any }, startIndex: number, deleteCount: number?, ...: any): { any }
	local n = #list
	local start = resolveIndex(n, startIndex)
	if start < 1 then
		start = 1
	elseif start > n + 1 then
		start = n + 1
	end
	local removeN: number
	if deleteCount == nil then
		removeN = n - start + 1
	elseif deleteCount <= 0 then
		removeN = 0
	else
		removeN = math.min(deleteCount, n - start + 1)
	end
	local argc = select("#", ...)
	local tailStart = start + removeN
	local tailLen = if tailStart <= n then n - tailStart + 1 else 0
	local prefixLen = start - 1
	local out = table.create(prefixLen + argc + tailLen)
	if prefixLen > 0 then
		table.move(list, 1, prefixLen, 1, out)
	end
	local pos = prefixLen
	for i = 1, argc do
		local v = select(i, ...)
		if v ~= nil and v ~= None then
			pos += 1
			out[pos] = v
		end
	end
	if tailLen > 0 then
		table.move(list, tailStart, n, pos + 1, out)
	end
	return out
end

function Array.set(list: { any }, index: number, value: any): { any }
	local n = #list
	local i = resolveIndex(n, index)
	if not (i >= 1) then
		error("Servare.Array.set: index out of bounds", 2)
	elseif i % 1 ~= 0 then
		error("Servare.Array.set: index must be a whole number", 2)
	end
	if value == None then
		return Array.removeIndex(list, i)
	end
	if list[i] == value then
		return list
	end
	local out = table.clone(list)
	out[i] = value
	return out
end

function Array.update(list: { any }, index: number, updater: (any, number) -> any, fallback: ((number) -> any)?): { any }
	local n = #list
	local i = resolveIndex(n, index)
	if not (i >= 1) then
		error("Servare.Array.update: index out of bounds", 2)
	elseif i % 1 ~= 0 then
		error("Servare.Array.update: index must be a whole number", 2)
	end
	local existing = list[i]
	local nextValue: any
	if existing ~= nil then
		nextValue = updater(existing, i)
	elseif fallback ~= nil then
		nextValue = fallback(i)
	else
		nextValue = updater(nil, i)
	end
	if nextValue == None then
		return Array.removeIndex(list, i)
	end
	if existing == nextValue then
		return list
	end
	local out = table.clone(list)
	out[i] = nextValue
	return out
end

function Array.removeIndex(list: { any }, index: number): { any }
	local n = #list
	local i = resolveIndex(n, index)
	if not (i >= 1 and i <= n) or i % 1 ~= 0 then
		return list
	end
	if n == 1 then
		return {}
	end
	local out = table.create(n - 1)
	if i > 1 then
		table.move(list, 1, i - 1, 1, out)
	end
	if i < n then
		table.move(list, i + 1, n, i, out)
	end
	return out
end

function Array.removeIndices(list: { any }, ...: number): { any }
	local argc = select("#", ...)
	local n = #list
	if argc == 0 or n == 0 then
		return list
	end
	if argc == 1 then
		return Array.removeIndex(list, select(1, ...))
	end
	local skip: { [number]: boolean } = {}
	local removed = 0
	for i = 1, argc do
		local idx = resolveIndex(n, select(i, ...))
		if idx >= 1 and idx <= n and idx % 1 == 0 and not skip[idx] then
			skip[idx] = true
			removed += 1
		end
	end
	if removed == 0 then
		return list
	end
	if removed == n then
		return {}
	end
	local out = table.create(n - removed)
	local pos = 0
	for i = 1, n do
		if not skip[i] then
			pos += 1
			out[pos] = list[i]
		end
	end
	return out
end

function Array.removeValue(list: { any }, value: any): { any }
	local firstIdx = table.find(list, value)
	if firstIdx == nil then
		return list
	end
	local n = #list
	local out = table.create(n - 1)
	if firstIdx > 1 then
		table.move(list, 1, firstIdx - 1, 1, out)
	end
	local pos = firstIdx - 1
	for i = firstIdx + 1, n do
		local v = list[i]
		if v ~= value then
			pos += 1
			out[pos] = v
		end
	end
	return out
end

function Array.removeValues(list: { any }, ...: any): { any }
	local argc = select("#", ...)
	local n = #list
	if argc == 0 or n == 0 then
		return list
	end
	if argc == 1 then
		return Array.removeValue(list, select(1, ...))
	end
	local drop: { [any]: boolean } = {}
	for i = 1, argc do
		local v = select(i, ...)
		-- NaN equals nothing, so there is nothing for it to remove, and it cannot be a key.
		if v ~= nil and v == v then
			drop[v] = true
		end
	end
	-- Scan for first match before allocating so no-ops preserve structural sharing.
	local firstHit = 0
	for i = 1, n do
		if drop[list[i]] then
			firstHit = i
			break
		end
	end
	if firstHit == 0 then
		return list
	end
	local out = table.create(n - 1)
	if firstHit > 1 then
		table.move(list, 1, firstHit - 1, 1, out)
	end
	local pos = firstHit - 1
	for i = firstHit + 1, n do
		local v = list[i]
		if not drop[v] then
			pos += 1
			out[pos] = v
		end
	end
	return out
end

function Array.map(list: { any }, mapper: (any, number) -> any): { any }
	local n = #list
	if n == 0 then
		return {}
	end
	local out = table.create(n)
	-- Dense results keep their input index until the first omission.
	for i = 1, n do
		local mapped = mapper(list[i], i)
		if mapped == nil or mapped == None then
			local pos = i - 1
			for j = i + 1, n do
				local value = mapper(list[j], j)
				if value ~= nil and value ~= None then
					pos += 1
					out[pos] = value
				end
			end
			return out
		end
		out[i] = mapped
	end
	return out
end

function Array.filter(list: { any }, predicate: (any, number) -> boolean): { any }
	local n = #list
	if n == 0 then
		return {}
	end
	local out = table.create(n)
	local pos = 0
	for i = 1, n do
		local v = list[i]
		if predicate(v, i) then
			pos += 1
			out[pos] = v
		end
	end
	return out
end

function Array.reduce(list: { any }, reducer: (any, any, number) -> any, initial: any?): any
	local n = #list
	local acc = initial
	local start = 1
	if acc == nil then
		if n == 0 then
			return nil
		end
		acc = list[1]
		start = 2
	end
	for i = start, n do
		acc = reducer(acc, list[i], i)
	end
	return acc
end

function Array.reduceRight(list: { any }, reducer: (any, any, number) -> any, initial: any?): any
	local n = #list
	local acc = initial
	local start = n
	if acc == nil then
		if n == 0 then
			return nil
		end
		acc = list[n]
		start = n - 1
	end
	for i = start, 1, -1 do
		acc = reducer(acc, list[i], i)
	end
	return acc
end

function Array.every(list: { any }, predicate: (any, number) -> boolean): boolean
	for i = 1, #list do
		if not predicate(list[i], i) then
			return false
		end
	end
	return true
end

function Array.some(list: { any }, predicate: (any, number) -> boolean): boolean
	for i = 1, #list do
		if predicate(list[i], i) then
			return true
		end
	end
	return false
end

function Array.find(list: { any }, value: any, fromIndex: number?): number?
	if fromIndex == nil then
		return table.find(list, value)
	end
	local n = #list
	local start = resolveIndex(n, fromIndex)
	if start < 1 then
		start = 1
	end
	return table.find(list, value, start)
end

function Array.findLast(list: { any }, value: any, fromIndex: number?): number?
	local n = #list
	local start = if fromIndex == nil then n else math.min(n, resolveIndex(n, fromIndex))
	for i = start, 1, -1 do
		if list[i] == value then
			return i
		end
	end
	return nil
end

function Array.findWhere(list: { any }, predicate: (any, number) -> boolean, fromIndex: number?): (number?, any)
	local n = #list
	local start = if fromIndex == nil then 1 else math.max(1, resolveIndex(n, fromIndex))
	for i = start, n do
		local v = list[i]
		if predicate(v, i) then
			return i, v
		end
	end
	return nil, nil
end

function Array.findWhereLast(list: { any }, predicate: (any, number) -> boolean, fromIndex: number?): (number?, any)
	local n = #list
	local start = if fromIndex == nil then n else math.min(n, resolveIndex(n, fromIndex))
	for i = start, 1, -1 do
		local v = list[i]
		if predicate(v, i) then
			return i, v
		end
	end
	return nil, nil
end

function Array.includes(list: { any }, value: any): boolean
	return table.find(list, value) ~= nil
end

local function flattenInto(list: { any }, depth: number, out: { any }, pos: number): number
	for i = 1, #list do
		local v = list[i]
		if type(v) == "table" and depth > 0 then
			pos = flattenInto(v, depth - 1, out, pos)
		elseif v ~= None then
			pos += 1
			out[pos] = v
		end
	end
	return pos
end

function Array.flatten(list: { any }, depth: number?): { any }
	local d = if depth == nil then math.huge else depth
	local n = #list
	if n == 0 then
		return {}
	end
	if d <= 0 then
		return table.clone(list)
	end
	local out = table.create(n)
	flattenInto(list, d, out, 0)
	return out
end

function Array.flatMap(list: { any }, mapper: (any, number) -> any): { any }
	local n = #list
	if n == 0 then
		return {}
	end
	local out = table.create(n)
	local pos = 0
	for i = 1, n do
		local mapped = mapper(list[i], i)
		if type(mapped) == "table" then
			local m = #mapped
			for j = 1, m do
				local item = mapped[j]
				if item ~= None then
					pos += 1
					out[pos] = item
				end
			end
		elseif mapped ~= nil and mapped ~= None then
			pos += 1
			out[pos] = mapped
		end
	end
	return out
end

function Array.reverse(list: { any }): { any }
	local n = #list
	if n == 0 then
		return {}
	end
	local out = table.create(n)
	for i = 1, n do
		out[n - i + 1] = list[i]
	end
	return out
end

function Array.sort(list: { any }, comparator: ((any, any) -> boolean)?): { any }
	local out = table.clone(list)
	table.sort(out, comparator)
	return out
end

function Array.shuffle(list: { any }, rng: any?): { any }
	local n = #list
	if n <= 1 then
		return table.clone(list)
	end
	local out = table.clone(list)
	if rng ~= nil then
		for i = n, 2, -1 do
			local j = rng:NextInteger(1, i)
			out[i], out[j] = out[j], out[i]
		end
	else
		for i = n, 2, -1 do
			local j = math.random(1, i)
			out[i], out[j] = out[j], out[i]
		end
	end
	return out
end

function Array.deduplicate(list: { any }): { any }
	local n = #list
	if n <= 1 then
		return table.clone(list)
	end
	local seen: { [any]: boolean } = {}
	local out = table.create(n)
	local pos = 0
	for i = 1, n do
		local v = list[i]
		if not seen[v] then
			-- NaN cannot be a key, and equals nothing, so each one stays.
			if v == v then
				seen[v] = true
			end
			pos += 1
			out[pos] = v
		end
	end
	return out
end

function Array.range(start: number, stop: number?, step: number?): { number }
	local from: number
	local to: number
	local delta: number
	if stop == nil then
		from = 1
		to = start
		delta = 1
	else
		from = start
		to = stop
		delta = if step == nil then (if from <= to then 1 else -1) else step
	end
	if delta == 0 then
		error("Servare.Array.range: step cannot be 0", 2)
	end
	if (delta > 0 and from > to) or (delta < 0 and from < to) then
		return {}
	end
	if delta ~= delta or delta == math.huge or delta == -math.huge then
		error("Servare.Array.range: step must be finite", 2)
	end
	local count = math.floor((to - from) / delta) + 1
	if count ~= count or count == math.huge then
		error("Servare.Array.range: range is not finite", 2)
	end
	local out = table.create(count)
	for i = 1, count do
		out[i] = from + (i - 1) * delta
	end
	return out
end

function Array.toSet(list: { any }): { [any]: boolean }
	local out: { [any]: boolean } = {}
	for i = 1, #list do
		out[list[i]] = true
	end
	return out
end

function Array.zip(...: { any }): { { any } }
	local argc = select("#", ...)
	if argc == 0 then
		return {}
	end
	local minLen = math.huge
	for i = 1, argc do
		local arr = select(i, ...)
		local len = #arr
		if len < minLen then
			minLen = len
		end
	end
	if minLen == 0 or minLen == math.huge then
		return {}
	end
	local out = table.create(minLen)
	for row = 1, minLen do
		local tuple = table.create(argc)
		for col = 1, argc do
			tuple[col] = select(col, ...)[row]
		end
		out[row] = tuple
	end
	return out
end

function Array.groupBy(list: { any }, keySelector: (any, number) -> any): { [any]: { any } }
	local out: { [any]: { any } } = {}
	for i = 1, #list do
		local item = list[i]
		local key = keySelector(item, i)
		if key ~= nil and key ~= None then
			local bucket = out[key]
			if bucket == nil then
				out[key] = { item }
			else
				bucket[#bucket + 1] = item
			end
		end
	end
	return out
end

function Array.partition(list: { any }, predicate: (any, number) -> boolean): ({ any }, { any })
	local yes = {}
	local no = {}
	local yi = 0
	local ni = 0
	for i = 1, #list do
		local v = list[i]
		if predicate(v, i) then
			yi += 1
			yes[yi] = v
		else
			ni += 1
			no[ni] = v
		end
	end
	return yes, no
end

function Array.chunk(list: { any }, size: number): { { any } }
	if size < 1 or size ~= math.floor(size) then
		error("Servare.Array.chunk: size must be a positive integer", 2)
	end
	local n = #list
	if n == 0 then
		return {}
	end
	local numChunks = math.ceil(n / size)
	local out = table.create(numChunks)
	local c = 0
	for start = 1, n, size do
		local finish = math.min(start + size - 1, n)
		local len = finish - start + 1
		local slice = table.create(len)
		table.move(list, start, finish, 1, slice)
		c += 1
		out[c] = slice
	end
	return out
end

-- ============================================================================
-- Dictionary
-- ============================================================================

local Dictionary = {}

Dictionary.copy = copyShallow
Dictionary.copyDeep = copyDeep
Dictionary.freeze = freezeShallow
Dictionary.freezeDeep = freezeDeep
Dictionary.equals = equalsShallow
Dictionary.equalsDeep = equalsDeep

function Dictionary.has(dict: { [any]: any }, key: any): boolean
	return dict[key] ~= nil
end

function Dictionary.includes(dict: { [any]: any }, value: any): boolean
	for _, v in dict do
		if v == value then
			return true
		end
	end
	return false
end

function Dictionary.count(dict: { [any]: any }, predicate: ((any, any) -> boolean)?): number
	local total = 0
	if predicate == nil then
		for _ in dict do
			total += 1
		end
	else
		for k, v in dict do
			if predicate(v, k) then
				total += 1
			end
		end
	end
	return total
end

function Dictionary.keys(dict: { [any]: any }): { any }
	local out = {}
	local pos = 0
	for k in dict do
		pos += 1
		out[pos] = k
	end
	return out
end

function Dictionary.values(dict: { [any]: any }): { any }
	local out = {}
	local pos = 0
	for _, v in dict do
		pos += 1
		out[pos] = v
	end
	return out
end

function Dictionary.entries(dict: { [any]: any }): { { any } }
	local out = {}
	local pos = 0
	for k, v in dict do
		pos += 1
		out[pos] = { k, v }
	end
	return out
end

function Dictionary.fromEntries(entries: { { any } }): { [any]: any }
	local out: { [any]: any } = {}
	for i = 1, #entries do
		local pair = entries[i]
		local k = pair[1]
		local v = pair[2]
		if k ~= nil and v ~= nil and v ~= None then
			out[k] = v
		end
	end
	return out
end

function Dictionary.fromArrays(keys: { any }, values: { any }): { [any]: any }
	local out: { [any]: any } = {}
	for i = 1, #keys do
		local v = values[i]
		if v ~= nil and v ~= None then
			out[keys[i]] = v
		end
	end
	return out
end

function Dictionary.flip(dict: { [any]: any }): { [any]: any }
	local out: { [any]: any } = {}
	for k, v in dict do
		out[v] = k
	end
	return out
end

function Dictionary.merge(...: any): { [any]: any }
	local argc = select("#", ...)
	local out: { [any]: any }? = nil
	for i = 1, argc do
		local dict = select(i, ...)
		if type(dict) == "table" then
			if out == nil then
				out = table.clone(dict)
				for k, v in out :: any do
					if v == None then
						(out :: any)[k] = nil
					end
				end
			else
				for k, v in dict do
					if v == None then
						(out :: any)[k] = nil
					else
						(out :: any)[k] = v
					end
				end
			end
		end
	end
	return out or {}
end

Dictionary.join = Dictionary.merge

local function copyDeepStripNone(t: any, seen: { [any]: any }?): any
	if seen ~= nil then
		local cached = seen[t]
		if cached ~= nil then
			return cached
		end
	end
	local clone = table.clone(t)
	local map = seen
	if map ~= nil then
		map[t] = clone
	end
	for k, v in clone do
		if v == None then
			clone[k] = nil
		elseif type(v) == "table" then
			if map == nil then
				map = { [t] = clone }
			end
			clone[k] = copyDeepStripNone(v, map)
		end
	end
	return clone
end

local function mergeDeepInto(target: { [any]: any }, patch: { [any]: any }, owned: { [any]: boolean })
	for k, v in patch do
		if v == None then
			target[k] = nil
		elseif type(v) == "table" then
			local existing = target[k]
			if type(existing) == "table" then
				if not owned[existing] then
					existing = table.clone(existing)
					owned[existing] = true
					target[k] = existing
				end
				mergeDeepInto(existing, v, owned)
			else
				local cloned = copyDeepStripNone(v, nil)
				owned[cloned] = true
				target[k] = cloned
			end
		else
			target[k] = v
		end
	end
end

-- Only copy paths containing deletion markers. Walk backwards from those
-- markers so shared children and cycles all point at the same cleaned copy.
local cleanFrozenBases = setmetatable({}, { __mode = "k" })

-- Whether any table reachable from `base` holds a deletion marker, or `base` itself,
-- which a copy has to redirect. Most bases need neither, and finding that out takes no
-- record of parents or copies.
local function needsCleaning(base: any): boolean
	local cacheable = true
	local seen = { [base] = true }
	local nodes = { base }
	local count, i = 1, 1
	while i <= count do
		local node = nodes[i]
		if not table.isfrozen(node) or getmetatable(node) ~= nil then
			cacheable = false
		end
		for _, value in node do
			if value == None then
				return true
			elseif type(value) == "table" then
				if not seen[value] then
					seen[value] = true
					count += 1
					nodes[count] = value
				elseif rawequal(value, base) then
					return true
				end
			end
		end
		i += 1
	end
	if cacheable then
		cleanFrozenBases[base] = true
	end
	return false
end

local function cleanBase(base: any): any
	if cleanFrozenBases[base] or not needsCleaning(base) then
		return table.clone(base)
	end
	local cacheable = true
	local parents = { [base] = {} }
	local nodes = { base }
	local copies = { [base] = table.clone(base) }
	local dirty = { base }
	local i = 1
	while i <= #nodes do
		local node = nodes[i]
		if not table.isfrozen(node) or getmetatable(node) ~= nil then
			cacheable = false
		end
		for _, value in node do
			if value == None then
				cacheable = false
				if not copies[node] then
					copies[node] = table.clone(node)
					table.insert(dirty, node)
				end
			elseif type(value) == "table" then
				if not parents[value] then
					parents[value] = {}
					table.insert(nodes, value)
				end
				table.insert(parents[value], node)
			end
		end
		i += 1
	end
	-- A base that something points back to has to be redirected on every call.
	if cacheable and #parents[base] == 0 then
		cleanFrozenBases[base] = true
	end
	i = 1
	while i <= #dirty do
		local node = dirty[i]
		for _, parent in parents[node] do
			if not copies[parent] then
				copies[parent] = table.clone(parent)
				table.insert(dirty, parent)
			end
		end
		i += 1
	end
	for node, copy in copies do
		for key, value in node do
			if value == None then
				copy[key] = nil
			elseif type(value) == "table" and copies[value] then
				copy[key] = copies[value]
			end
		end
	end
	return copies[base]
end

function Dictionary.mergeDeep(...: any): { [any]: any }
	local argc = select("#", ...)
	local out: { [any]: any }? = nil
	local owned: { [any]: boolean }? = nil
	for i = 1, argc do
		local dict = select(i, ...)
		if type(dict) == "table" then
			if out == nil then
				out = cleanBase(dict)
				owned = { [out] = true }
			else
				mergeDeepInto(out :: any, dict, owned :: any)
			end
		end
	end
	return out or {}
end

Dictionary.joinDeep = Dictionary.mergeDeep

function Dictionary.set(dict: { [any]: any }, key: any, value: any): { [any]: any }
	if value == None or value == nil then
		if dict[key] == nil then
			return dict
		end
		local out = table.clone(dict)
		out[key] = nil
		return out
	end
	if dict[key] == value then
		return dict
	end
	local out = table.clone(dict)
	out[key] = value
	return out
end

function Dictionary.update(
	dict: { [any]: any },
	key: any,
	updater: (any, any) -> any,
	fallback: ((any) -> any)?
): { [any]: any }
	local existing = dict[key]
	local nextValue: any
	if existing ~= nil then
		nextValue = updater(existing, key)
	elseif fallback ~= nil then
		nextValue = fallback(key)
	else
		nextValue = updater(nil, key)
	end
	if nextValue == None or nextValue == nil then
		if existing == nil then
			return dict
		end
		local out = table.clone(dict)
		out[key] = nil
		return out
	end
	if existing == nextValue then
		return dict
	end
	local out = table.clone(dict)
	out[key] = nextValue
	return out
end

function Dictionary.removeKey(dict: { [any]: any }, key: any): { [any]: any }
	if dict[key] == nil then
		return dict
	end
	local out = table.clone(dict)
	out[key] = nil
	return out
end

function Dictionary.removeKeys(dict: { [any]: any }, ...: any): { [any]: any }
	local argc = select("#", ...)
	if argc == 0 then
		return dict
	end
	if argc == 1 then
		return Dictionary.removeKey(dict, select(1, ...))
	end
	local out: { [any]: any }? = nil
	for i = 1, argc do
		local k = select(i, ...)
		if k ~= nil and dict[k] ~= nil then
			if out == nil then
				out = table.clone(dict)
			end
			(out :: any)[k] = nil
		end
	end
	return out or dict
end

Dictionary.omit = Dictionary.removeKeys

function Dictionary.pick(dict: { [any]: any }, ...: any): { [any]: any }
	local argc = select("#", ...)
	local out: { [any]: any } = {}
	for i = 1, argc do
		local k = select(i, ...)
		if k ~= nil then
			local v = dict[k]
			if v ~= nil then
				out[k] = v
			end
		end
	end
	return out
end

Dictionary.withKeys = Dictionary.pick

function Dictionary.removeValue(dict: { [any]: any }, value: any): { [any]: any }
	local out: { [any]: any }? = nil
	for k, v in dict do
		if v == value then
			if out == nil then
				out = table.clone(dict)
			end
			(out :: any)[k] = nil
		end
	end
	return out or dict
end

function Dictionary.removeValues(dict: { [any]: any }, ...: any): { [any]: any }
	local argc = select("#", ...)
	if argc == 0 then
		return dict
	end
	if argc == 1 then
		return Dictionary.removeValue(dict, select(1, ...))
	end
	local drop: { [any]: boolean } = {}
	for i = 1, argc do
		local v = select(i, ...)
		-- NaN equals nothing, so there is nothing for it to remove, and it cannot be a key.
		if v ~= nil and v == v then
			drop[v] = true
		end
	end
	local out: { [any]: any }? = nil
	for k, v in dict do
		if drop[v] then
			if out == nil then
				out = table.clone(dict)
			end
			(out :: any)[k] = nil
		end
	end
	return out or dict
end

function Dictionary.map(dict: { [any]: any }, mapper: (any, any) -> (any, any?)): { [any]: any }
	local out: { [any]: any } = {}
	for k, v in dict do
		local newV, newK = mapper(v, k)
		if newV ~= nil and newV ~= None then
			out[if newK ~= nil then newK else k] = newV
		end
	end
	return out
end

function Dictionary.filter(dict: { [any]: any }, predicate: (any, any) -> boolean): { [any]: any }
	local out: { [any]: any } = {}
	for k, v in dict do
		if predicate(v, k) then
			out[k] = v
		end
	end
	return out
end

function Dictionary.every(dict: { [any]: any }, predicate: (any, any) -> boolean): boolean
	for k, v in dict do
		if not predicate(v, k) then
			return false
		end
	end
	return true
end

function Dictionary.some(dict: { [any]: any }, predicate: (any, any) -> boolean): boolean
	for k, v in dict do
		if predicate(v, k) then
			return true
		end
	end
	return false
end

local function flattenDictInto(dict: { [any]: any }, depth: number, out: { [any]: any })
	for k, v in dict do
		if type(v) == "table" and depth > 0 then
			flattenDictInto(v, depth - 1, out)
		elseif v ~= None then
			out[k] = v
		end
	end
end

function Dictionary.flatten(dict: { [any]: any }, depth: number?): { [any]: any }
	local d = if depth == nil then math.huge else depth
	if d <= 0 then
		return table.clone(dict)
	end
	local out: { [any]: any } = {}
	flattenDictInto(dict, d, out)
	return out
end

-- Deep path operations with copy-on-write structural sharing.
function Dictionary.getIn(dict: { [any]: any }, path: { any }, defaultValue: any?): any
	local cur: any = dict
	for i = 1, #path do
		if type(cur) ~= "table" then
			return defaultValue
		end
		cur = cur[path[i]]
		if cur == nil then
			return defaultValue
		end
	end
	return cur
end

function Dictionary.hasIn(dict: { [any]: any }, path: { any }): boolean
	local cur: any = dict
	for i = 1, #path do
		if type(cur) ~= "table" then
			return false
		end
		cur = cur[path[i]]
		if cur == nil then
			return false
		end
	end
	return true
end

local function setInRec(node: any, path: { any }, depth: number, pathLen: number, value: any): any
	local key = path[depth]
	local isTable = type(node) == "table"
	local existing = if isTable then node[key] else nil
	if depth == pathLen then
		if value == None or value == nil then
			if not isTable or existing == nil then
				return node
			end
			local out = table.clone(node)
			out[key] = nil
			return out
		end
		if isTable and existing == value then
			return node
		end
		local out = if isTable then table.clone(node) else {}
		out[key] = value
		return out
	end
	if (value == None or value == nil) and not isTable then
		return node
	end
	local nextChild = setInRec(existing, path, depth + 1, pathLen, value)
	if isTable and nextChild == existing then
		return node
	end
	local out = if isTable then table.clone(node) else {}
	out[key] = nextChild
	return out
end

function Dictionary.setIn(dict: { [any]: any }, path: { any }, value: any): { [any]: any }
	local n = #path
	if n == 0 then
		return dict
	end
	return setInRec(dict, path, 1, n, value)
end

local function updateInRec(
	node: any,
	path: { any },
	depth: number,
	pathLen: number,
	updater: (any) -> any,
	fallback: (() -> any)?
): any
	local key = path[depth]
	local isTable = type(node) == "table"
	local existing = if isTable then node[key] else nil
	if depth == pathLen then
		local nextValue: any
		if existing ~= nil then
			nextValue = updater(existing)
		elseif fallback ~= nil then
			nextValue = fallback()
		else
			nextValue = updater(nil)
		end
		if nextValue == None or nextValue == nil then
			if not isTable or existing == nil then
				return node
			end
			local out = table.clone(node)
			out[key] = nil
			return out
		end
		if isTable and existing == nextValue then
			return node
		end
		local out = if isTable then table.clone(node) else {}
		out[key] = nextValue
		return out
	end
	local nextChild = updateInRec(existing, path, depth + 1, pathLen, updater, fallback)
	if isTable and nextChild == existing then
		return node
	end
	local out = if isTable then table.clone(node) else {}
	out[key] = nextChild
	return out
end

function Dictionary.updateIn(
	dict: { [any]: any },
	path: { any },
	updater: (any) -> any,
	fallback: (() -> any)?
): { [any]: any }
	local n = #path
	if n == 0 then
		return dict
	end
	return updateInRec(dict, path, 1, n, updater, fallback)
end

function Dictionary.deleteIn(dict: { [any]: any }, path: { any }): { [any]: any }
	local n = #path
	if n == 0 then
		return dict
	end
	return setInRec(dict, path, 1, n, None)
end

-- ============================================================================
-- Set
-- ============================================================================

local Set = {}

Set.copy = copyShallow
Set.freeze = freezeShallow

function Set.has(set: { [any]: boolean }, value: any): boolean
	return set[value] == true
end

function Set.count(set: { [any]: boolean }, predicate: ((any) -> boolean)?): number
	local total = 0
	if predicate == nil then
		for _ in set do
			total += 1
		end
	else
		for k in set do
			if predicate(k) then
				total += 1
			end
		end
	end
	return total
end

function Set.add(set: { [any]: boolean }, ...: any): { [any]: boolean }
	local argc = select("#", ...)
	if argc == 0 then
		return set
	end
	local out: { [any]: boolean }? = nil
	for i = 1, argc do
		local v = select(i, ...)
		if v ~= nil and v ~= None and not set[v] then
			if out == nil then
				out = table.clone(set)
			end
			(out :: any)[v] = true
		end
	end
	return out or set
end

function Set.delete(set: { [any]: boolean }, ...: any): { [any]: boolean }
	local argc = select("#", ...)
	if argc == 0 then
		return set
	end
	local out: { [any]: boolean }? = nil
	for i = 1, argc do
		local v = select(i, ...)
		if v ~= nil and set[v] then
			if out == nil then
				out = table.clone(set)
			end
			(out :: any)[v] = nil
		end
	end
	return out or set
end

function Set.merge(...: { [any]: boolean }): { [any]: boolean }
	local argc = select("#", ...)
	local out: { [any]: boolean }? = nil
	for i = 1, argc do
		local s = select(i, ...)
		if type(s) == "table" then
			if out == nil then
				out = table.clone(s)
			else
				for k in s do
					(out :: any)[k] = true
				end
			end
		end
	end
	return out or {}
end

Set.union = Set.merge

function Set.intersection(...: { [any]: boolean }): { [any]: boolean }
	local argc = select("#", ...)
	if argc == 0 then
		return {}
	end
	if argc == 1 then
		local first = select(1, ...)
		return if type(first) == "table" then table.clone(first) else {}
	end
	if argc == 2 then
		local a, b = select(1, ...), select(2, ...)
		if type(a) ~= "table" or type(b) ~= "table" then
			return {}
		end
		-- Step both sets in lockstep to find the smaller one in O(min(|a|, |b|)).
		local ka = next(a)
		local kb = next(b)
		while ka ~= nil and kb ~= nil do
			ka = next(a, ka)
			kb = next(b, kb)
		end
		local small, big
		if ka == nil then
			small, big = a, b
		else
			small, big = b, a
		end
		local out: { [any]: boolean } = {}
		for k in small do
			if big[k] then
				out[k] = true
			end
		end
		return out
	end
	-- Pick the smallest set to drive iteration: O(min(|S_i|)) instead of O(|S_1|).
	local sets = { ... }
	local smallest: { [any]: boolean }? = nil
	local smallestCount = math.huge
	local smallestIdx = 0
	for i = 1, argc do
		local s: any = sets[i]
		if type(s) ~= "table" then
			return {}
		end
		local c = 0
		for _ in s do
			c += 1
			if c >= smallestCount then
				break
			end
		end
		if c == 0 then
			return {}
		end
		if c < smallestCount then
			smallestCount = c
			smallest = s
			smallestIdx = i
		end
	end
	local out: { [any]: boolean } = {}
	for k in smallest :: any do
		local present = true
		for i = 1, argc do
			if i ~= smallestIdx and not sets[i][k] then
				present = false
				break
			end
		end
		if present then
			out[k] = true
		end
	end
	return out
end

function Set.difference(set: { [any]: boolean }, ...: { [any]: boolean }): { [any]: boolean }
	local argc = select("#", ...)
	if argc == 0 then
		return table.clone(set)
	end
	local out = table.clone(set)
	for i = 1, argc do
		local other = select(i, ...)
		if type(other) == "table" then
			for k in other do
				out[k] = nil
			end
		end
	end
	return out
end

function Set.differenceSymmetric(a: { [any]: boolean }, b: { [any]: boolean }): { [any]: boolean }
	local out: { [any]: boolean } = {}
	for k in a do
		if not b[k] then
			out[k] = true
		end
	end
	for k in b do
		if not a[k] then
			out[k] = true
		end
	end
	return out
end

function Set.equals(a: { [any]: boolean }, b: { [any]: boolean }): boolean
	if a == b then
		return true
	end
	if type(a) ~= "table" or type(b) ~= "table" then
		return false
	end
	local plain = getmetatable(a :: any) == nil and getmetatable(b :: any) == nil
	local extra = 0
	for k, present in a do
		if not b[k] or (plain and not present) then
			return false
		end
		extra -= 1
	end
	if plain then
		-- `b` holds every key of `a`, so any other key makes it larger.
		for _ in b do
			extra += 1
		end
		return extra == 0
	end
	for k in b do
		if not a[k] then
			return false
		end
	end
	return true
end

function Set.isSubset(sub: { [any]: boolean }, super: { [any]: boolean }): boolean
	if sub == super then
		return true
	end
	for k in sub do
		if not super[k] then
			return false
		end
	end
	return true
end

function Set.isSuperset(super: { [any]: boolean }, sub: { [any]: boolean }): boolean
	return Set.isSubset(sub, super)
end

function Set.isDisjoint(a: { [any]: boolean }, b: { [any]: boolean }): boolean
	if a == b then
		return next(a) == nil
	end
	-- Interleave stepping through both sets so we finish in O(min(|a|, |b|))
	-- without pre-counting either set.
	local ka = next(a)
	local kb = next(b)
	while ka ~= nil and kb ~= nil do
		if b[ka] or a[kb] then
			return false
		end
		ka = next(a, ka)
		kb = next(b, kb)
	end
	return true
end

function Set.filter(set: { [any]: boolean }, predicate: (any) -> boolean): { [any]: boolean }
	local out: { [any]: boolean } = {}
	for k in set do
		if predicate(k) then
			out[k] = true
		end
	end
	return out
end

function Set.map(set: { [any]: boolean }, mapper: (any) -> any): { [any]: boolean }
	local out: { [any]: boolean } = {}
	for k in set do
		local mapped = mapper(k)
		if mapped ~= nil and mapped ~= None then
			out[mapped] = true
		end
	end
	return out
end

function Set.every(set: { [any]: boolean }, predicate: (any) -> boolean): boolean
	for k in set do
		if not predicate(k) then
			return false
		end
	end
	return true
end

function Set.some(set: { [any]: boolean }, predicate: (any) -> boolean): boolean
	for k in set do
		if predicate(k) then
			return true
		end
	end
	return false
end

function Set.fromArray(list: { any }): { [any]: boolean }
	local out: { [any]: boolean } = {}
	for i = 1, #list do
		out[list[i]] = true
	end
	return out
end

Set.fromList = Set.fromArray

function Set.toArray(set: { [any]: boolean }): { any }
	local out = {}
	local pos = 0
	for k in set do
		pos += 1
		out[pos] = k
	end
	return out
end

Set.toList = Set.toArray

-- ============================================================================
-- Exported Public Types & Frozen Module
-- ============================================================================

export type None = typeof(None)
export type Array<T> = { T }
export type List<T> = { T }
export type Dictionary<K, V> = { [K]: V }
export type Set<T> = { [T]: boolean }

export type ArrayModule = {
	at: <T>(list: { T }, index: number) -> T?,
	get: <T>(list: { T }, index: number) -> T?,
	first: <T>(list: { T }) -> T?,
	last: <T>(list: { T }) -> T?,
	create: <T>(count: number, value: T) -> { T },
	copy: <T>(list: { T }) -> { T },
	copyDeep: <T>(list: { T }) -> { T },
	freeze: <T>(list: { T }) -> { T },
	freezeDeep: <T>(list: { T }) -> { T },
	equals: <T>(a: { T }, b: { T }) -> boolean,
	equalsDeep: (a: { any }, b: { any }) -> boolean,
	count: <T>(list: { T }, predicate: ((T, number) -> boolean)?) -> number,
	concat: (...any) -> { any },
	join: (...any) -> { any },
	push: <T>(list: { T }, ...T) -> { T },
	unshift: <T>(list: { T }, ...T) -> { T },
	pop: <T>(list: { T }, count: number?) -> { T },
	shift: <T>(list: { T }, count: number?) -> { T },
	slice: <T>(list: { T }, fromIndex: number?, toIndex: number?) -> { T },
	insert: <T>(list: { T }, index: number, ...T) -> { T },
	splice: <T>(list: { T }, startIndex: number, deleteCount: number?, ...T) -> { T },
	set: <T>(list: { T }, index: number, value: T) -> { T },
	update: <T>(list: { T }, index: number, updater: (T, number) -> T, fallback: ((number) -> T)?) -> { T },
	removeIndex: <T>(list: { T }, index: number) -> { T },
	removeIndices: <T>(list: { T }, ...number) -> { T },
	removeValue: <T>(list: { T }, value: T) -> { T },
	removeValues: <T>(list: { T }, ...T) -> { T },
	map: <T, U>(list: { T }, mapper: (T, number) -> U?) -> { U },
	filter: <T>(list: { T }, predicate: (T, number) -> boolean) -> { T },
	reduce: <T, U>(list: { T }, reducer: (U, T, number) -> U, initial: U?) -> U,
	reduceRight: <T, U>(list: { T }, reducer: (U, T, number) -> U, initial: U?) -> U,
	every: <T>(list: { T }, predicate: (T, number) -> boolean) -> boolean,
	some: <T>(list: { T }, predicate: (T, number) -> boolean) -> boolean,
	find: <T>(list: { T }, value: T, fromIndex: number?) -> number?,
	findLast: <T>(list: { T }, value: T, fromIndex: number?) -> number?,
	findWhere: <T>(list: { T }, predicate: (T, number) -> boolean, fromIndex: number?) -> (number?, T?),
	findWhereLast: <T>(list: { T }, predicate: (T, number) -> boolean, fromIndex: number?) -> (number?, T?),
	includes: <T>(list: { T }, value: T) -> boolean,
	flatten: (list: { any }, depth: number?) -> { any },
	flatMap: <T, U>(list: { T }, mapper: (T, number) -> ({ U } | U)?) -> { U },
	reverse: <T>(list: { T }) -> { T },
	sort: <T>(list: { T }, comparator: ((T, T) -> boolean)?) -> { T },
	shuffle: <T>(list: { T }, rng: Random?) -> { T },
	deduplicate: <T>(list: { T }) -> { T },
	range: (start: number, stop: number?, step: number?) -> { number },
	toSet: <T>(list: { T }) -> { [T]: boolean },
	zip: (...{ any }) -> { { any } },
	groupBy: <T, K>(list: { T }, keySelector: (T, number) -> K?) -> { [K]: { T } },
	partition: <T>(list: { T }, predicate: (T, number) -> boolean) -> ({ T }, { T }),
	chunk: <T>(list: { T }, size: number) -> { { T } },
}

export type DictionaryModule = {
	copy: <T>(dict: T) -> T,
	copyDeep: <T>(dict: T) -> T,
	freeze: <T>(dict: T) -> T,
	freezeDeep: <T>(dict: T) -> T,
	equals: (a: { [any]: any }, b: { [any]: any }) -> boolean,
	equalsDeep: (a: { [any]: any }, b: { [any]: any }) -> boolean,
	has: <K, V>(dict: { [K]: V }, key: K) -> boolean,
	includes: <K, V>(dict: { [K]: V }, value: V) -> boolean,
	count: <K, V>(dict: { [K]: V }, predicate: ((V, K) -> boolean)?) -> number,
	keys: <K, V>(dict: { [K]: V }) -> { K },
	values: <K, V>(dict: { [K]: V }) -> { V },
	entries: <K, V>(dict: { [K]: V }) -> { { any } },
	fromEntries: (entries: { { any } }) -> { [any]: any },
	fromArrays: <K, V>(keys: { K }, values: { V }) -> { [K]: V },
	flip: <K, V>(dict: { [K]: V }) -> { [V]: K },
	merge: (...any) -> { [any]: any },
	join: (...any) -> { [any]: any },
	mergeDeep: (...any) -> { [any]: any },
	joinDeep: (...any) -> { [any]: any },
	set: <K, V>(dict: { [K]: V }, key: K, value: any) -> { [K]: V },
	update: <K, V>(dict: { [K]: V }, key: K, updater: (V, K) -> any, fallback: ((K) -> any)?) -> { [K]: V },
	removeKey: <K, V>(dict: { [K]: V }, key: K) -> { [K]: V },
	removeKeys: <K, V>(dict: { [K]: V }, ...K) -> { [K]: V },
	omit: <K, V>(dict: { [K]: V }, ...K) -> { [K]: V },
	pick: <K, V>(dict: { [K]: V }, ...K) -> { [K]: V },
	withKeys: <K, V>(dict: { [K]: V }, ...K) -> { [K]: V },
	removeValue: <K, V>(dict: { [K]: V }, value: V) -> { [K]: V },
	removeValues: <K, V>(dict: { [K]: V }, ...V) -> { [K]: V },
	map: <K, V, U>(dict: { [K]: V }, mapper: (V, K) -> (U?, any?)) -> { [any]: U },
	filter: <K, V>(dict: { [K]: V }, predicate: (V, K) -> boolean) -> { [K]: V },
	every: <K, V>(dict: { [K]: V }, predicate: (V, K) -> boolean) -> boolean,
	some: <K, V>(dict: { [K]: V }, predicate: (V, K) -> boolean) -> boolean,
	flatten: (dict: { [any]: any }, depth: number?) -> { [any]: any },
	getIn: (dict: { [any]: any }, path: { any }, defaultValue: any?) -> any,
	hasIn: (dict: { [any]: any }, path: { any }) -> boolean,
	setIn: <T>(dict: T, path: { any }, value: any) -> T,
	updateIn: <T>(dict: T, path: { any }, updater: (any) -> any, fallback: (() -> any)?) -> T,
	deleteIn: <T>(dict: T, path: { any }) -> T,
}

export type SetModule = {
	copy: <T>(set: { [T]: boolean }) -> { [T]: boolean },
	freeze: <T>(set: { [T]: boolean }) -> { [T]: boolean },
	has: <T>(set: { [T]: boolean }, value: T) -> boolean,
	count: <T>(set: { [T]: boolean }, predicate: ((T) -> boolean)?) -> number,
	add: <T>(set: { [T]: boolean }, ...T) -> { [T]: boolean },
	delete: <T>(set: { [T]: boolean }, ...T) -> { [T]: boolean },
	merge: <T>(...{ [T]: boolean }) -> { [T]: boolean },
	union: <T>(...{ [T]: boolean }) -> { [T]: boolean },
	intersection: <T>(...{ [T]: boolean }) -> { [T]: boolean },
	difference: <T>(set: { [T]: boolean }, ...{ [T]: boolean }) -> { [T]: boolean },
	differenceSymmetric: <T>(a: { [T]: boolean }, b: { [T]: boolean }) -> { [T]: boolean },
	equals: <T>(a: { [T]: boolean }, b: { [T]: boolean }) -> boolean,
	isSubset: <T>(sub: { [T]: boolean }, super: { [T]: boolean }) -> boolean,
	isSuperset: <T>(super: { [T]: boolean }, sub: { [T]: boolean }) -> boolean,
	isDisjoint: <T>(a: { [T]: boolean }, b: { [T]: boolean }) -> boolean,
	filter: <T>(set: { [T]: boolean }, predicate: (T) -> boolean) -> { [T]: boolean },
	map: <T, U>(set: { [T]: boolean }, mapper: (T) -> U?) -> { [U]: boolean },
	every: <T>(set: { [T]: boolean }, predicate: (T) -> boolean) -> boolean,
	some: <T>(set: { [T]: boolean }, predicate: (T) -> boolean) -> boolean,
	fromArray: <T>(list: { T }) -> { [T]: boolean },
	fromList: <T>(list: { T }) -> { [T]: boolean },
	toArray: <T>(set: { [T]: boolean }) -> { T },
	toList: <T>(set: { [T]: boolean }) -> { T },
}

export type ServareModule = {
	VERSION: string,
	None: None,
	isNone: (value: unknown) -> boolean,
	isEmpty: (t: { [any]: any }) -> boolean,
	copy: <T>(t: T) -> T,
	copyDeep: <T>(t: T) -> T,
	freeze: <T>(t: T) -> T,
	freezeDeep: <T>(t: T) -> T,
	equals: (a: unknown, b: unknown) -> boolean,
	equalsDeep: (a: unknown, b: unknown) -> boolean,
	Array: ArrayModule,
	List: ArrayModule,
	Dictionary: DictionaryModule,
	Dict: DictionaryModule,
	Set: SetModule,
}

table.freeze(Array)
table.freeze(Dictionary)
table.freeze(Set)

local Servare = table.freeze({
	VERSION = "0.1.2",
	None = None,
	isNone = isNone,
	isEmpty = isEmpty,
	copy = copyShallow,
	copyDeep = copyDeep,
	freeze = freezeShallow,
	freezeDeep = freezeDeep,
	equals = equalsShallow,
	equalsDeep = equalsDeep,
	Array = Array,
	List = Array,
	Dictionary = Dictionary,
	Dict = Dictionary,
	Set = Set,
})

return (Servare :: any) :: ServareModule
