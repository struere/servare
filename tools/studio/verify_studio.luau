--!strict
-- Roblox Studio smoke check for Servare.
-- Paste into a Script or the Studio Command Bar with Servare in ReplicatedStorage.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Servare = require(ReplicatedStorage:WaitForChild("Servare"))

local list = table.freeze({ 1, 2, 3 })
local nextList = Servare.Array.push(list, 4, 5)
assert(#nextList == 5 and #list == 3)

local state = Servare.freezeDeep({
	ui = { open = false, count = 0 },
	world = { seed = 42 },
})
local nextState = Servare.Dictionary.setIn(state, { "ui", "open" }, true)
assert(nextState.ui.open == true and state.ui.open == false)
assert(nextState.world == state.world, "untouched subtree must stay shared")

local a = Servare.Set.fromArray({ "a", "b", "c" })
local b = Servare.Set.fromArray({ "b", "c", "d" })
local inter = Servare.Set.intersection(a, b)
assert(Servare.Set.equals(inter, { b = true, c = true }))

print(`Servare {Servare.VERSION} Studio smoke check passed`)
