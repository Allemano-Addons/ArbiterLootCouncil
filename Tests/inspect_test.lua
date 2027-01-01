-- Raid inspect: Raid/Inspect.lua against a small made-up raid, with a clock we turn by hand.
local now, timers = 100, {}
function GetTime() return now end
C_Timer = { After = function(s, fn) timers[#timers + 1] = { at = now + s, fn = fn } end }
local function run(seconds)
	local stop = now + seconds
	while true do
		local best
		for i, t in ipairs(timers) do
			if t.at <= stop and (not best or t.at < timers[best].at) then best = i end
		end
		if not best then break end
		local t = table.remove(timers, best)
		now = math.max(now, t.at)
		t.fn()
	end
	now = stop
end

local combat = false
function InCombatLockdown() return combat end
function IsInGroup() return true end

-- raid1 is us, raid2 has Arbiter, raid3 and raid4 are inspected, raid5 is out of reach.
local names = { raid1 = "Me Moo", raid2 = "Arb Moo", raid3 = "Bare Moo", raid4 = "Slow Moo", raid5 = "Far Moo" }
local gear = { [1] = "item:11:0", [5] = "item:12:1892", [16] = "item:13:0" }
function GetInventoryItemLink(unit, slot)
	local g = gear[slot]
	return g and ("|Hitem:" .. g:match("item:(.*)") .. ":0|h[x]|h") or nil
end
function GetInventoryItemID() return nil end
function GetItemInfoInstant(id) return id, "", "", id == 13 and "INVTYPE_2HWEAPON" or "INVTYPE_CHEST" end
function UnitGUID(unit) return "Player-" .. unit end
function UnitIsUnit(a, b) return a == b or (b == "player" and a == "raid1") end
function UnitIsVisible(unit) return unit ~= "raid5" end
function CanInspect() return true end
local inspected, answer = {}, true
local events = {}
function ClearInspectPlayer() end
function NotifyInspect(unit)
	inspected[#inspected + 1] = { unit = unit, at = now }
	if answer then C_Timer.After(0.2, function() events.INSPECT_READY(nil, "Player-" .. unit) end) end
end

local sent, handlers = {}, {}
local ART = {
	db = {},
	Comm = { Register = function(k, fn) handlers[k] = fn end, Send = function(k, p) sent[#sent + 1] = { k = k, p = p } end },
	Compat = {
		NameKey = string.lower,
		GroupMembers = function()
			local out = {}
			for i = 1, 5 do out[i] = { name = names["raid" .. i], unit = "raid" .. i, online = true } end
			return out
		end,
	},
	RegisterEvent = function(_, e, fn) events[e] = fn end,
	Call = function(_, _, fn, ...) return fn(...) end,
}
assert(loadfile("Raid/Inspect.lua"))("Arbiter", ART)
local Inspect = ART.Inspect

local passed, failed = 0, 0
local function check(name, ok, extra)
	if ok then passed = passed + 1 else failed = failed + 1 print("FAIL: " .. name .. " " .. tostring(extra or "")) end
end

run(60)
check("nothing happens while the page is closed", #inspected == 0 and #sent == 0)

Inspect.Watch(true)
check("opening the page asks the Arbiter users", sent[1] and sent[1].k == "GQ")
handlers.GA("Arb Moo", "1:11:1,5:12:1")
run(20)
check("the Arbiter user is not inspected", #inspected == 2 and inspected[1].unit == "raid3" and inspected[2].unit == "raid4", #inspected)
check("one at a time, not closer than 1.5 s", inspected[2].at - inspected[1].at >= 1.5)
local done, total = Inspect.Progress()
check("all but the one out of reach are read", done == 4 and total == 5 and Inspect.Unreachable("Far Moo"), done)

local bare = Inspect.Result("Bare Moo")
check("an enchanted item counts", Inspect.Check(bare, 5) == "yes")
check("one without is found", Inspect.Check(bare, 16) == "no" and Inspect.Check(bare, 1) == "no")
check("no off hand with a two-hander is fine", Inspect.Check(bare, 17) == nil)
check("an empty slot is said", Inspect.Check(bare, 7) == "empty")
check("head is not counted unless chosen", Inspect.Missing(bare) == 1, Inspect.Missing(bare))
Inspect.SetEnchanted(1, true)
check("and is when chosen", Inspect.Missing(bare) == 2)

-- combat: nothing is inspected
combat, inspected, sent = true, {}, {}
Inspect.Rescan()
run(60)
check("nothing is inspected or sent in combat", #inspected == 0 and #sent == 0, #inspected)
combat = false
run(30)
check("it goes on after the fight", #inspected >= 3, #inspected)

-- a player who never answers does not stop the queue
answer, inspected = false, {}
Inspect.Rescan()
run(20)
check("a silent one is left and the next is tried", #inspected >= 3 and inspected[2].unit ~= inspected[1].unit, #inspected)

Inspect.Watch(false)
inspected = {}
run(300)
check("closing the page stops everything", #inspected == 0 and #timers == 0)

-- our own gear is sent when somebody asks, once
sent = {}
handlers.GQ("Arb Moo")
handlers.GQ("Bare Moo")
run(10)
check("we answer with our gear, once", #sent == 1 and sent[1].k == "GA" and sent[1].p == "1:11:0,5:12:1,16:13:0", sent[1] and sent[1].p)

print(string.format("inspect: %d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
