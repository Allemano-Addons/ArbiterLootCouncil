-- Auction house prices for your consume list. With the auction house open, each item of the list is searched
-- for (not the whole auction house), and the cheapest auctions are kept, so that the cost of any number can be
-- worked out later. Prices are saved for each realm, with the time.
local _, ART = ...

local Prices = {}
ART.Prices = Prices

local WAIT = 8        -- seconds for an answer before an item is given up
local KEEP_TIERS = 30 -- cheapest auctions kept of each item ...
local KEEP_UNITS = 400 -- ... or until this many are covered

local open = false
local queue, current, found, total = {}, nil, 0, 0
local timer
local listeners = {}

function Prices.OnChange(fn) listeners[#listeners + 1] = fn end
local function changed()
    for _, fn in ipairs(listeners) do ART:Call("price listener", fn) end
end

local function store()
    local realm = (GetRealmName and GetRealmName()) or "?"
    ART.db.prices = ART.db.prices or {}
    ART.db.prices[realm] = ART.db.prices[realm] or {}
    return ART.db.prices[realm]
end

function Prices.IsOpen() return open end
function Prices.IsScanning() return current ~= nil end
-- How far the running scan has come: done, of.
function Prices.Progress() return total - #queue - (current and 1 or 0), total end

-- What is known of an item: { tiers = { { price, quantity }, ... } (cheapest first), t = time() }, or nil.
-- No tiers: searched for, and none were for sale.
function Prices.Get(id) return ART.db and store()[id] or nil end

-- Price of one, and whether it is our own scan. Auctionator's last price is used when we have none.
function Prices.Unit(id)
    local entry = Prices.Get(id)
    if entry then
        local first = entry.tiers[1]
        return first and first[1] or nil, true
    end
    local api = _G.Auctionator and _G.Auctionator.API and _G.Auctionator.API.v1
    if api and api.GetAuctionPriceByItemID then
        local ok, price = pcall(api.GetAuctionPriceByItemID, "Arbiter", id)
        if ok and type(price) == "number" then return price, false end
    end
end

-- What `n` of an item cost, bought from the cheapest up. Returns the sum (nil when nothing is known) and how
-- many of the n that covers (fewer when there are not enough for sale).
function Prices.Cost(id, n)
    if n <= 0 then return 0, 0 end
    local entry = Prices.Get(id)
    if not entry then
        local unit = Prices.Unit(id)
        if unit then return unit * n, n end
        return nil, 0
    end
    local sum, got = 0, 0
    for _, tier in ipairs(entry.tiers) do
        local take = min(tier[2], n - got)
        sum, got = sum + take * tier[1], got + take
        if got >= n then break end
    end
    if got == 0 then return nil, 0 end
    return sum, got
end

-- 123456 copper -> "12g 34s"; small sums keep the copper.
function Prices.Money(copper)
    copper = math.floor((copper or 0) + 0.5)
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local out = {}
    if g > 0 then out[#out + 1] = g .. "|cffffd100g|r" end
    if s > 0 then out[#out + 1] = s .. "|cffc7c7cfs|r" end
    if g == 0 and (c > 0 or s == 0) then out[#out + 1] = c .. "|cffeda55fc|r" end
    return table.concat(out, " ")
end

-- ---------------------------------------------------------------------------
-- Scanning
-- ---------------------------------------------------------------------------

local function stopTimer()
    if timer then timer:Cancel() end
    timer = nil
end

local nextItem

local function finish()
    current = nil
    stopTimer()
    if total > 0 then ART:Print(("Prices: %d of %d items found at the auction house."):format(found, total)) end
    changed()
end

local function send()
    if not (open and current) or current.sent then return end
    local ah = C_AuctionHouse
    if ah.IsThrottledMessageSystemReady and not ah.IsThrottledMessageSystemReady() then return end -- the event comes
    current.key = ah.MakeItemKey(current.id)
    current.sent = true
    local order = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price
    local sorts = order and { { sortOrder = order, reverseSort = false } } or {}
    local ok, err = pcall(ah.SendSearchQuery, current.key, sorts, false)
    if not ok then
        ART:RecordError("price search", err)
        nextItem()
    end
end

function nextItem()
    stopTimer()
    local id = tremove(queue, 1)
    if not id then return finish() end
    current = { id = id }
    local mine = current
    -- no answer (or the throttle never opened): on with the next
    timer = C_Timer.NewTimer(WAIT, function()
        if current == mine then ART:Call("price scan", nextItem) end
    end)
    send()
    changed()
end

-- Searches the items, one after another. False and why when it cannot.
function Prices.Scan(ids)
    if not open then return false, "Open the auction house first." end
    if not (C_AuctionHouse and C_AuctionHouse.SendSearchQuery and C_AuctionHouse.MakeItemKey) then
        return false, "The auction house cannot be searched by addons here."
    end
    if current then return false, "A scan is already running." end
    if #ids == 0 then return false, "Your consume list is empty." end
    queue = {}
    for _, id in ipairs(ids) do queue[#queue + 1] = id end
    found, total = 0, #queue
    nextItem()
    return true
end

-- The list's items.
function Prices.ScanList()
    local ids = {}
    for _, item in ipairs(ART.ConsumeList.Items()) do ids[#ids + 1] = item.id end
    local ok, why = Prices.Scan(ids)
    if not ok then ART:Print(why) end
end

local function record(rows)
    sort(rows, function(a, b) return a[1] < b[1] end)
    local tiers, units = {}, 0
    for _, row in ipairs(rows) do
        tiers[#tiers + 1] = row
        units = units + row[2]
        if #tiers >= KEEP_TIERS or units >= KEEP_UNITS then break end
    end
    store()[current.id] = { tiers = tiers, t = time() }
    if #tiers > 0 then found = found + 1 end
    nextItem()
end

-- Stackable things ("commodities") and single items are answered by different events.
local function commodity(_, id)
    if not (current and current.sent and id == current.id) then return end
    local ah, rows = C_AuctionHouse, {}
    for i = 1, ah.GetNumCommoditySearchResults(id) or 0 do
        local r = ah.GetCommoditySearchResultInfo(id, i)
        if r and r.unitPrice and r.quantity then rows[#rows + 1] = { r.unitPrice, r.quantity } end
    end
    record(rows)
end

local function single(_, key)
    if not (current and current.sent and type(key) == "table" and key.itemID == current.id) then return end
    local ah, rows = C_AuctionHouse, {}
    for i = 1, ah.GetNumItemSearchResults(key) or 0 do
        local r = ah.GetItemSearchResultInfo(key, i)
        local count = r and (r.quantity or 1)
        if r and r.buyoutAmount and count > 0 then rows[#rows + 1] = { r.buyoutAmount / count, count } end
    end
    record(rows)
end

ART:RegisterEvent("COMMODITY_SEARCH_RESULTS_UPDATED", commodity)
ART:RegisterEvent("ITEM_SEARCH_RESULTS_UPDATED", single)
ART:RegisterEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function() send() end)
ART:RegisterEvent("AUCTION_HOUSE_SHOW", function()
    open = true
    changed()
end)
ART:RegisterEvent("AUCTION_HOUSE_CLOSED", function()
    open = false
    if current then
        queue = {}
        finish()
    else
        changed()
    end
end)

ART:AddSlashCommand("prices", function() Prices.ScanList() end, "auction house prices for your consume list")
