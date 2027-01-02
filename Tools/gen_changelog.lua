-- Writes Raid/UI/ChangelogData.lua from CHANGELOG.md, which the addon cannot read in the game.
-- Run from the addon folder after editing the changelog: lua Tools/gen_changelog.lua
-- Tests/changelog_test.lua fails when the two differ.

-- A line of markdown as the game shows it: bold in white, no backticks, links as their text.
local function clean(s)
    s = s:gsub("|", "||")
    s = s:gsub("%[([^%]]-)%]%([^%)]-%)", "%1")
    s = s:gsub("%*%*(.-)%*%*", "|cffffffff%1|r")
    s = s:gsub("`", "")
    return s
end

local function quote(s)
    return '"' .. s:gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\n", "\\n") .. '"'
end

local function build()
    local f = assert(io.open("CHANGELOG.md", "rb"))
    local source = f:read("*a"):gsub("\r\n", "\n")
    f:close()

    local releases, release, block = {}, nil, nil
    local function close()
        if release and block then release.blocks[#release.blocks + 1] = block end
        block = nil
    end
    for line in (source .. "\n"):gmatch("(.-)\n") do
        local version = line:match("^## (.+)$")
        local indent, item = line:match("^(%s*)[-*] (.+)$")
        if version then
            close()
            release = { version = version, blocks = {} }
            releases[#releases + 1] = release
        elseif not release or line:match("^%s*$") then
            close()
        elseif item then
            close()
            block = (indent == "" and "\226\128\162 " or "     - ") .. item
        elseif line:match("^###") then
            close()
            block = "**" .. line:gsub("^#+%s*", "") .. "**"
        elseif block then
            block = block .. " " .. line:match("^%s*(.-)%s*$")
        else
            block = line
        end
    end
    close()

    local out = {
        "-- Made from CHANGELOG.md by Tools/gen_changelog.lua. Do not edit.",
        "local _, ART = ...",
        "",
        "ART.ChangelogData = {",
    }
    for _, r in ipairs(releases) do
        local blocks = {}
        for i, b in ipairs(r.blocks) do blocks[i] = clean(b) end
        out[#out + 1] = "    { version = " .. quote(r.version) .. ", text = " .. quote(table.concat(blocks, "\n\n")) .. " },"
    end
    out[#out + 1] = "}"
    return table.concat(out, "\n") .. "\n"
end

if ... == "build" then return build() end
local f = assert(io.open("Raid/UI/ChangelogData.lua", "wb"))
f:write((build():gsub("\n", "\r\n")))
f:close()
print("wrote Raid/UI/ChangelogData.lua")
