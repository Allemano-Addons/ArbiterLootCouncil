-- In a large raid the changes for the council are gathered into one message to the group.
return function(check, H)
H.reload("fresh")

local Comm = ALC.Comm
local AceSerializer = LibStub("AceSerializer-3.0")
local ME = ALC:PlayerName()

H.inRaid = true
GetNumGroupMembers = function() return 40 end
local names = { ME, "Veyra Moo", "Kaelis Moo" }
for i = 1, 37 do names[#names + 1] = "Raider" .. i .. " Moo" end
Comm.GetGroupNames = function() return names end
Comm:InvalidateRoster()
ALC.Council.GetReachableCouncil = function() return { ME, "Veyra Moo", "Kaelis Moo" } end
ALC.Council.IsLootMaster = function(_, name) return ALC:SameName(name, ME) end
local sid = "sidBatch"
ALC.Sessions.GetActiveSid = function() return sid end
ALC.Sessions.GetItemCount = function() return 8 end
local ANSWERS = { BIS = true, UPGRADE = true, PASS = true }
ALC.Protocol.knownResponse = function(id) return ANSWERS[id] == true end

local seen = {}
local listener = {}
ALC.Events.Register(listener, "ALC_COMM_CANDIDATE_UPDATE", function(_, _, _, p) seen[#seen + 1] = p end)
local votes = {}
ALC.Events.Register(listener, "ALC_COMM_VOTE_UPDATE", function(_, _, _, p) votes[#votes + 1] = p end)

H.deferTimers = true
H.sent = {}
for i = 1, 30 do
	local pass = i % 3 ~= 0
	Comm:CouncilUpdate("CANDIDATE_UPDATE", sid, "1|raider" .. i, {
		item = 1, name = "Raider" .. i .. " Moo", class = "WARRIOR", response = pass and "PASS" or "BIS",
		gear = { "item:151" }, rank = "Raider", rankIndex = 3,
	})
end
-- A new answer replaces the one that has not left yet.
Comm:CouncilUpdate("CANDIDATE_UPDATE", sid, "1|raider3", { item = 1, name = "Raider3 Moo", class = "WARRIOR", response = "UPGRADE", gear = {} })
Comm:CouncilUpdate("VOTE_UPDATE", sid, "1|raider3", { item = 1, candidate = "Raider3 Moo", votes = 1, voters = { "Veyra Moo" } })
check("we see every change at once", #seen == 31 and #votes == 1)
check("nothing is sent before the changes are gathered", #H.sent == 0)

local function runTimer()
	local fn = table.remove(H.timers, 1)
	if fn then fn() end
end
runTimer()
check("one message, to the group", #H.sent == 1 and H.sent[1].dist == "RAID" and H.sent[1].target == nil)
check("never ahead of other long messages", H.sent[1] and H.sent[1].prio == "NORMAL")
local _, env = AceSerializer:Deserialize(H.sent[1].text)
check("it is a batch", env and env.t == "COUNCIL_BATCH")
check("at most 25 answers", env and #env.p.answers == ALC.Constants.MAX_BATCH)
check("those who want the item go first", env and env.p.answers[1][3] ~= "PASS")
check("the vote count is in it", env and #env.p.votes == 1)
check("it is valid", ALC.Protocol.specs.COUNCIL_BATCH.validate(env.p, ME) == true)

-- The next one waits for the first to leave (here: until we give up waiting).
runTimer()
runTimer()
check("then the rest", #H.sent == 2)
local _, second = AceSerializer:Deserialize(H.sent[2].text)
check("no count while answers are still waiting to be sent", env and env.p.counts == nil)
check("the last message says how many have answered", second and type(second.p.counts) == "table" and #second.p.counts == 8)
check("every answer was sent once", second and #env.p.answers + #second.p.answers == 30)
check("much smaller than a whisper each", #H.sent[1].text + #H.sent[2].text < 30 * 2 * 150)

-- Later, everything is sent once more, in case a message was lost on the way.
local answersBefore = #env.p.answers + #second.p.answers
local again = 0
for _ = 1, 6 do runTimer() end
for i = 3, #H.sent do
	local _, e = AceSerializer:Deserialize(H.sent[i].text)
	if e and e.t == "COUNCIL_BATCH" then again = again + #e.p.answers end
end
check("every answer is sent again after a quiet moment", again >= answersBefore, tostring(again))

-- On a council member's side: the batch comes apart into the same changes.
seen, votes = {}, {}
local entry = ALC.Protocol.batchEntry(env.p, env.p.answers[1])
ALC.Events:Fire("ALC_COMM_COUNCIL_BATCH", "Ashvane Moo", sid, env.p, 5, "RAID")
check("all answers arrive", #seen == 25 and #votes == 1)
check("with name, class and answer", seen[1].name == entry.name and seen[1].class == "WARRIOR" and seen[1].response == entry.response)
local passGear = true
for _, c in ipairs(seen) do if c.response == "PASS" and #c.gear > 0 then passGear = false end end
check("no gear for those who passed", passGear)

-- The recent awards at the start of a session: once to the group too, not once per council member.
H.deferTimers = false
H.sent = {}
check("recent awards sent", Comm:SendCouncil({ ME, "Veyra Moo", "Kaelis Moo" }, "RECENT", sid, { days = 14, full = true, players = {} }) == true)
check("as one message to the group", #H.sent == 1 and H.sent[1].dist == "RAID")
GetNumGroupMembers = function() return 5 end
H.sent = {}
Comm:SendCouncil({ ME, "Veyra Moo", "Kaelis Moo" }, "RECENT", sid, { days = 14, full = true, players = {} })
check("a small group still whispers", #H.sent == 2 and H.sent[1].dist == "WHISPER")

-- A council member with fewer answers than counted asks for them.
local Candidates = ALC.Candidates
local session = { sid = sid, isCouncil = true }
ALC.Sessions.GetSession = function() return session end
ALC.Sessions.IsItemOpen = function() return true end
ALC.Council.IsCouncil = function() return true end
local function requests()
	local out = {}
	for _, m in ipairs(H.sent) do
		local _, e = AceSerializer:Deserialize(m.text)
		if e and e.t == "COUNCIL_REQUEST" then out[#out + 1] = { e = e, m = m } end
	end
	return out
end
local have = #Candidates:GetList(8)
H.deferTimers, H.timers, H.sent = true, {}, {}
ALC.Events:Fire("ALC_COMM_COUNCIL_BATCH", "Ashvane Moo", sid, { counts = { 0, 0, 0, 0, 0, 0, 0, have + 2 }, answers = {}, votes = {}, players = {} }, 9, "RAID")
check("it waits for messages still on their way", #requests() == 0)
while #H.timers > 0 do runTimer() end
local asked = requests()
check("then asks the loot master for the item", #asked == 1 and asked[1].m.dist == "WHISPER" and asked[1].e.p.items[1] == 8 and #asked[1].e.p.items == 1)

-- The loot master answers with that item's answers, one by one, to the one who asked.
ALC.Events:Fire("ALC_COMM_CANDIDATE_UPDATE", "Ashvane Moo", sid, { item = 8, name = "Raider1 Moo", class = "WARRIOR", response = "BIS", gear = {} })
session.isLM = true
H.sent = {}
ALC.Events:Fire("ALC_COMM_COUNCIL_REQUEST", "Veyra Moo", sid, { items = { 8 } })
local _, reply = AceSerializer:Deserialize(H.sent[1] and H.sent[1].text or "")
check("each answer is whispered to them", #H.sent == #Candidates:GetList(8) and reply and reply.t == "CANDIDATE_UPDATE" and H.sent[1].dist == "WHISPER")
H.sent = {}
ALC.Events:Fire("ALC_COMM_COUNCIL_REQUEST", "Veyra Moo", sid, { items = { 8 } })
check("but not again straight away", #H.sent == 0)

H.deferTimers = false
end
