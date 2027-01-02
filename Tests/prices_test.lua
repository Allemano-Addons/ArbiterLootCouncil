-- Auction house prices: the scan one item at a time, the cost worked out from the cheapest up.
local passed, failed = 0, 0
local function check(ok, what)
    if ok then passed = passed + 1 else failed = failed + 1 print("FAIL " .. what) end
end

unpack = unpack or table.unpack
sort, tremove, min = table.sort, table.remove, math.min
time = function() return 1000 end
GetRealmName = function() return "Testrealm" end
local timers = {}
C_Timer = { NewTimer = function(_, fn)
    local t = { fn = fn }
    function t:Cancel() self.cancelled = true end
    timers[#timers + 1] = t
    return t
end }
Enum = { AuctionHouseSortOrder = { Price = 0 } }

local events, said = {}, {}
local ART = { db = {}, errors = {} }
function ART:RegisterEvent(e, fn) events[e] = fn end
function ART:AddSlashCommand() end
function ART:Call(_, fn, ...) fn(...) end
function ART:Print(s) said[#said + 1] = s end
function ART:RecordError(_, e) error(e) end
ART.ConsumeList = { Items = function() return { { id = 1, want = 15 }, { id = 2, want = 2 }, { id = 3, want = 1 } } end }

local ready, searched = true, {}
local commodities = { [1] = { { unitPrice = 500, quantity = 100 }, { unitPrice = 100, quantity = 3 } } }
local singles = { [2] = { { buyoutAmount = 9000, quantity = 1 }, { quantity = 1 } } }
C_AuctionHouse = {
    IsThrottledMessageSystemReady = function() return ready end,
    MakeItemKey = function(id) return { itemID = id } end,
    SendSearchQuery = function(key) searched[#searched + 1] = key.itemID end,
    GetNumCommoditySearchResults = function(id) return #(commodities[id] or {}) end,
    GetCommoditySearchResultInfo = function(id, i) return commodities[id][i] end,
    GetNumItemSearchResults = function(key) return #(singles[key.itemID] or {}) end,
    GetItemSearchResultInfo = function(key, i) return singles[key.itemID][i] end,
}

assert(loadfile("Raid/Prices.lua"))("Arbiter", ART)
local P = ART.Prices

check(P.Scan({ 1 }) == false, "not without the auction house")
events.AUCTION_HOUSE_SHOW()
ready = false
P.ScanList()
check(P.IsScanning() and #searched == 0, "waits for the throttle")
ready = true
events.AUCTION_HOUSE_THROTTLED_SYSTEM_READY()
check(searched[1] == 1, "searches the first item")
events.COMMODITY_SEARCH_RESULTS_UPDATED("e", 99) -- somebody else's search
check(searched[2] == nil, "another item's answer is not ours")
events.COMMODITY_SEARCH_RESULTS_UPDATED("e", 1)
check(searched[2] == 2, "then the next")
events.ITEM_SEARCH_RESULTS_UPDATED("e", { itemID = 2 })
check(searched[3] == 3, "a single item is answered too")
timers[#timers].fn() -- no answer for the third
check(not P.IsScanning(), "done, also without an answer")
check(said[#said] == "Prices: 2 of 3 items found at the auction house.", "says what it found: " .. tostring(said[#said]))

-- the events pass the event name first in this harness, as ART's handlers get them
check(P.Unit(1) == 100, "cheapest price first")
local sum, got = P.Cost(1, 15)
check(sum == 3 * 100 + 12 * 500 and got == 15, "cost goes up the tiers: " .. tostring(sum))
sum, got = P.Cost(2, 2)
check(sum == 9000 and got == 1, "fewer for sale than wanted")
check(P.Cost(3, 1) == nil, "never answered: nothing known")
check(P.Cost(1, 0) == 0, "nothing to buy costs nothing")
check(P.Money(123456) == "12|cffffd100g|r 34|cffc7c7cfs|r", "gold and silver")
check(P.Money(205) == "2|cffc7c7cfs|r 5|cffeda55fc|r", "silver and copper")
_G.Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function() return 250 end } } }
local unit, own = P.Unit(3)
check(unit == 250 and own == false, "Auctionator's price when we have none")
_G.Auctionator = nil

P.ScanList()
events.AUCTION_HOUSE_CLOSED()
check(not P.IsScanning(), "closing the auction house stops the scan")

print(("prices: %d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
