--!strict
-- Negative type-check fixture: every marked line must report an error from
-- luau-lsp, and no other line may report one.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Servare = require(ReplicatedStorage.Servare)

local nums: { number } = { 1, 2, 3 }
local scores: { [string]: number } = { a = 1 }
local tags: { [string]: boolean } = { x = true }

local _a: number = Servare.VERSION -- error: VERSION is string
local _b: string = Servare.isNone(1) -- error: isNone returns boolean
local _c: boolean = Servare.isEmpty(123) -- error: isEmpty expects table

-- Array type safety
local _d = Servare.Array.push(nums, "bad") -- error: element type mismatch
local _e = Servare.Array.slice(nums, "bad") -- error: fromIndex must be number
local _f = Servare.Array.chunk(nums, "bad") -- error: size must be number
local _g: { number } = Servare.Array.map(nums, function(n: number): string return tostring(n) end) -- error: map returns { string }, not { number }
local _h = Servare.Array.find(nums, "bad") -- error: value type mismatch
local _i = Servare.Array.range("bad") -- error: start must be number

-- Dictionary type safety
local _j = Servare.Dictionary.has(scores, 123) -- error: key type mismatch
local _k = Servare.Dictionary.includes(scores, "bad") -- error: value type mismatch
local _l: { number } = Servare.Dictionary.keys(scores) -- error: keys returns { string }
local _m: { string } = Servare.Dictionary.values(scores) -- error: values returns { number }
local _n = Servare.Dictionary.pick(scores, 123) -- error: key type mismatch

-- Set type safety
local _o = Servare.Set.add(tags, 123) -- error: value type mismatch
local _p = Servare.Set.has(tags, 123) -- error: value type mismatch
local _q: { number } = Servare.Set.toArray(tags) -- error: toArray returns { string }
