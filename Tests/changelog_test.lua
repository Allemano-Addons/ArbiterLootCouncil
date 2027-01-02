-- The changelog shown in the game is made from CHANGELOG.md: they must not drift apart.
local function read(path)
    local f = assert(io.open(path, "rb"))
    local s = f:read("*a"):gsub("\r\n", "\n")
    f:close()
    return s
end

local build = assert(loadfile("Tools/gen_changelog.lua"))
assert(read("Raid/UI/ChangelogData.lua") == build("build"),
    "Raid/UI/ChangelogData.lua is old: run lua Tools/gen_changelog.lua")

local ART = {}
assert(loadfile("Raid/UI/ChangelogData.lua"))("Arbiter", ART)
local version = read("Arbiter.toc"):match("## Version: (%S+)")
assert(ART.ChangelogData[1].version == version, "the changelog's newest release is not the TOC's " .. version)
for _, release in ipairs(ART.ChangelogData) do
    assert(release.text ~= "", release.version .. " says nothing")
end
print("changelog: ALL OK (" .. #ART.ChangelogData .. " releases)")
