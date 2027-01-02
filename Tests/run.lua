-- Runs every test suite, from the addon folder: lua Tests/run.lua
local lua = arg[-1]
local failed = false
for _, file in ipairs({ "Tests/loot/run.lua", "Tests/raid_smoke_test.lua", "Tests/inspect_test.lua", "Tests/auracheck_test.lua", "Tests/changelog_test.lua", "Tests/prices_test.lua", "Tests/ttk_test.lua", "Tests/debuffs_test.lua",
	"Tests/softres/rules_test.lua", "Tests/softres/import_test.lua", "Tests/softres/session_test.lua",
	"Tests/softres/controller_test.lua", "Tests/softres/bridge_test.lua", "Tests/softres/history_test.lua",
	"Tests/softres/tooltip_test.lua", "Tests/softres/smoke_test.lua", "Tests/softres/loot_integration.lua" }) do
	local ok = os.execute('"' .. lua .. '" ' .. file)
	if ok ~= true and ok ~= 0 then failed = true print("FAILED: " .. file) end
end
os.exit(failed and 1 or 0)
