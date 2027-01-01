-- ForeverAuras check: the question, the answer and what is chosen, against made-up auras.
local now = 100
function GetTime() return now end
C_Timer = { After = function(_, fn) fn() end }
function IsInGroup() return true end
strlower = string.lower

ForeverAurasSaved = { displays = {
	["Raid pack"] = { uid = "u1", semver = "2.0.0" },
	["Inside the pack"] = { uid = "u2", parent = "Raid pack" },
	["My own"] = { uid = "u3" },
	["Old pack"] = { uid = "u4", version = 7 },
} }

local sent, handlers = {}, {}
local ART = {
	db = {},
	Comm = { Register = function(k, fn) handlers[k] = fn end, Send = function(k, p) sent[#sent + 1] = { k = k, p = p } end },
	Compat = { NameKey = string.lower },
	Call = function(_, _, fn, ...) return fn(...) end,
}
assert(loadfile("Raid/AuraCheck.lua"))("Arbiter", ART)
local Check = ART.AuraCheck

local passed, failed = 0, 0
local function check(name, ok, extra)
	if ok then passed = passed + 1 else failed = failed + 1 print("FAIL: " .. name .. " " .. tostring(extra or "")) end
end

local mine = Check.Mine()
check("only what is at the top level is listed, by name", #mine == 3 and mine[1].name == "My own" and mine[3].name == "Raid pack", #mine)
check("asking needs a choice", Check.Ask() == false and #sent == 0)
Check.Choose("u1", true)
Check.Choose("u3", true)
check("and then the group is asked", Check.Ask() == true and sent[1].k == "FQ" and sent[1].p == "u3\tMy own\nu1\tRaid pack", sent[1] and sent[1].p)
check("not twice in a row", Check.Ask() == false)

-- somebody else asks us: same uid, found by name, and one we do not have
sent = {}
handlers.FQ("Other Moo", "u1\tRenamed\nzz\tOld pack\nyy\tNothing\nu3\tMy own")
check("we answer by uid, then by name", sent[1].p == "u1\t2.0.0\nzz\t7\nyy\t-\nu3\t=", sent[1] and sent[1].p)
handlers.FQ("Third Moo", "u1\tRenamed\nzz\tOld pack\nyy\tNothing\nu3\tMy own")
check("the same question is answered once", #sent == 1)

handlers.FA("Other Moo", "u1\t1.9.0\nu3\t-")
local a = Check.Answer("Other Moo")
check("an answer is kept", a and a.u1 == "1.9.0" and a.u3 == "-")
handlers.FA("Third Moo", "!")
check("no ForeverAuras is said", Check.Answer("Third Moo").off == true)

ForeverAurasSaved = nil
now, sent = now + 60, {}
handlers.FQ("Other Moo", "u1\tRaid pack")
check("without ForeverAuras we say so", sent[1].p == "!" and not Check.Available() and #Check.Mine() == 0)

print(string.format("auracheck: %d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
