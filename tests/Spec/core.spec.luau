--!strict
-- Core top-level helpers: None, isNone, isEmpty, copy, copyDeep, freeze,
-- freezeDeep, equals, equalsDeep (including cycles, DAGs, table keys, frozen).

local Loader = require("../Harness/Loader")
local Servare = Loader.new():require("src/init.luau")

local function test(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	assert(ok, `FAIL [{name}]: {err}`)
end

test("VERSION and frozen namespaces", function()
	assert(Servare.VERSION == "0.1.2")
	assert(table.isfrozen(Servare))
	assert(table.isfrozen(Servare.Array))
	assert(table.isfrozen(Servare.Dictionary))
	assert(table.isfrozen(Servare.Set))
	assert(Servare.List == Servare.Array)
	assert(Servare.Dict == Servare.Dictionary)
end)

test("None sentinel", function()
	assert(Servare.None ~= nil)
	assert(tostring(Servare.None) == "Servare.None")
	assert(Servare.isNone(Servare.None) == true)
	assert(Servare.isNone(nil) == false)
	assert(Servare.isNone(false) == false)
	assert(Servare.isNone({}) == false)
end)

test("isEmpty", function()
	assert(Servare.isEmpty({}) == true)
	assert(Servare.isEmpty({ 1 }) == false)
	assert(Servare.isEmpty({ a = false }) == false)
end)

test("copy shallow returns distinct mutable clone", function()
	local inner = { x = 1 }
	local orig = table.freeze({ a = 1, b = inner })
	local clone = Servare.copy(orig)
	assert(clone ~= orig)
	assert(not table.isfrozen(clone))
	assert(clone.a == 1 and clone.b == inner)
	clone.a = 2
	assert(orig.a == 1)
end)

test("copyDeep handles nested, frozen, shared DAG, cyclic, and table keys", function()
	-- Flat fast path
	local flat = { a = 1, b = "hi" }
	local flatCopy = Servare.copyDeep(flat)
	assert(flatCopy ~= flat and Servare.equals(flat, flatCopy))

	-- Nested + frozen
	local frozenChild = table.freeze({ 1, 2, 3 })
	local nested = { child = frozenChild, val = 10 }
	local nestedCopy = Servare.copyDeep(nested)
	assert(nestedCopy ~= nested and nestedCopy.child ~= frozenChild)
	assert(not table.isfrozen(nestedCopy.child))
	assert(Servare.equalsDeep(nested, nestedCopy))

	-- Shared DAG preserves identity within copy
	local shared = { n = 42 }
	local dag = { left = shared, right = shared }
	local dagCopy = Servare.copyDeep(dag)
	assert(dagCopy.left ~= shared and dagCopy.left == dagCopy.right)

	-- Cyclic graph does not stack overflow
	local cyclic: any = { name = "root" }
	cyclic.self = cyclic
	local cyclicCopy: any = Servare.copyDeep(cyclic)
	assert(cyclicCopy ~= cyclic and cyclicCopy.self == cyclicCopy and cyclicCopy.name == "root")

	-- Table keys are also deep-cloned
	local key = { id = 7 }
	local keyed: any = { [key] = { score = 99 } }
	local keyedCopy: any = Servare.copyDeep(keyed)
	assert(keyedCopy[key] == nil)
	local foundK, foundV = next(keyedCopy)
	assert(type(foundK) == "table" and foundK ~= key and foundK.id == 7)
	assert(type(foundV) == "table" and foundV ~= keyed[key] and foundV.score == 99)

	-- Primitives pass through unchanged
	assert(Servare.copyDeep(123) == 123)
end)

test("freeze and freezeDeep including cycles and already-frozen tables", function()
	local t = { a = 1 }
	assert(Servare.freeze(t) == t and table.isfrozen(t))
	-- Re-freezing an already frozen table is safe and idempotent
	assert(Servare.freeze(t) == t)

	local child = { v = 2 }
	local root: any = { child = child }
	root.loop = root
	local tk = { k = 1 }
	root[tk] = { nested = 3 }
	assert(Servare.freezeDeep(root) == root)
	assert(table.isfrozen(root))
	assert(table.isfrozen(child))
	assert(table.isfrozen(tk))
	assert(table.isfrozen(root[tk]))
	-- Already-frozen root with unfrozen child still freezes child
	local unfrozenChild = { x = 1 }
	local halfFrozen = table.freeze({ inner = unfrozenChild })
	Servare.freezeDeep(halfFrozen)
	assert(table.isfrozen(unfrozenChild))
end)

test("equals shallow", function()
	local shared = {}
	assert(Servare.equals(shared, shared) == true)
	assert(Servare.equals(1, 1) == true)
	assert(Servare.equals(1, 2) == false)
	assert(Servare.equals({ a = 1, b = 2 }, { b = 2, a = 1 }) == true)
	assert(Servare.equals({ a = 1 }, { a = 1, b = 2 }) == false)
	assert(Servare.equals({ a = 1, b = 2 }, { a = 1 }) == false)
	assert(Servare.equals({ a = {} }, { a = {} }) == false)
	assert(Servare.equals({ a = shared }, { a = shared }) == true)
end)

test("equalsDeep handles nested and cyclic structures", function()
	assert(Servare.equalsDeep({ a = { b = { 1, 2 } } }, { a = { b = { 1, 2 } } }) == true)
	assert(Servare.equalsDeep({ a = { b = { 1, 2 } } }, { a = { b = { 1, 3 } } }) == false)
	assert(Servare.equalsDeep({ a = { x = 1 } }, { a = { x = 1, y = 2 } }) == false)
	assert(Servare.equalsDeep({ a = 1 }, "not a table") == false)

	-- Cyclic equality
	local c1: any = { v = 1 }
	c1.next = c1
	local c2: any = { v = 1 }
	c2.next = c2
	assert(Servare.equalsDeep(c1, c2) == true)

	local c3: any = { v = 2 }
	c3.next = c3
	assert(Servare.equalsDeep(c1, c3) == false)
end)

print("core.spec.luau passed")
