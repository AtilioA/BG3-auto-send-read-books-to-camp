-- E2E tests for the 2.0.4 fixes: camp-arrival splits and the camp chest guard on book close.
-- Camp-arrival trigger: probe found none. The party was already in camp, and Osi.PROC_Camp_TeleportToCamp moved
-- Gale inside camp without raising TeleportedToCamp, so the tests call EHandlers.OnTeleportedToCamp directly.
-- Book-close trigger: Osi.OpenCustomBookUI opened no book widget and carries no item, so the tests call
-- EHandlers.OnGameBookInterfaceClosed directly.

-- BOOK_GEN_Planes_AdventuresMorrowAstral root template (norbsearch), book ID GEN_Planes_AdventuresMorrowAstral.
local BOOK_TEMPLATE = "f3e33547-67fc-4383-a115-f286df2613bb"
local BOOK_ID = "GEN_Planes_AdventuresMorrowAstral"
local GALE = "S_Player_Gale_ad9af97d-75da-406a-ae13-7071c563f604"
local SHADOWHEART = "S_Player_ShadowHeart_3ed74f06-3c60-42dc-83f6-f034cb47c679"
local WAIT = { timeoutTicks = 60 }

---@param a string?
---@param b string?
---@return boolean
local function sameGuid(a, b)
    return a ~= nil and b ~= nil and VCHelpers.Format:Guid(a) == VCHelpers.Format:Guid(b)
end

---@return string
local function campChest()
    return VCHelpers.Camp:GetChestTemplateUUID()
end

---@param holder string
---@return integer
local function countIn(holder)
    return Osi.TemplateIsInInventory(BOOK_TEMPLATE, holder) or 0
end

---@param holder string
---@return string?
local function bookIn(holder)
    return Osi.GetItemByTemplateInInventory(BOOK_TEMPLATE, holder)
end

---@param holder string
---@return string
local function mustBookIn(holder)
    return assert(bookIn(holder), "no test book in " .. holder)
end

--- Predicate for ctx.waitUntil: the test book in holder is a ware.
---@param holder string
---@return fun(): boolean
local function wareIn(holder)
    return function()
        local item = bookIn(holder)
        return item ~= nil and VCHelpers.Ware:IsWare(item)
    end
end

---@param holder string
---@return fun(object: string, inventoryHolder: string): boolean
local function bookAddedTo(holder)
    return function(object, inventoryHolder)
        return sameGuid(inventoryHolder, holder) and sameGuid(Osi.GetTemplate(object), BOOK_TEMPLATE)
    end
end

---@param item string
---@return integer
local function rarityOf(item)
    local entity = assert(Ext.Entity.Get(item), "no entity for " .. item)
    return assert(entity.Value, "no Value component on " .. item).Rarity
end

--- Skip unless MBAR, its read-book mod variables, and the camp chest are ready.
---@param ctx any
local function requirePreconditions(ctx)
    if not Ext.Mod.IsModLoaded(deps.FallensMBARModuleUUID) then ctx.skip("Mark Book As Read is not loaded") end
    -- `ModVariables == nil` raises in BG3SE, so test truthiness.
    if not FMBRVars or not FMBRVars.readBooks then ctx.skip("MBAR mod variables are not ready") end
    if campChest() == nil then ctx.skip("No active camp chest") end
    local host = Osi.GetHostCharacter()
    for _, character in ipairs({ GALE, SHADOWHEART }) do
        if host == nil or Osi.IsInPartyWith(character, host) ~= 1 then
            ctx.skip(character .. " is not in the host's party")
        end
    end
    -- Teardown removes every copy of the test book, so a save that already owns it is not usable.
    for _, holder in ipairs({ GALE, SHADOWHEART, campChest() }) do
        if countIn(holder) > 0 then ctx.skip("The save already has the test book in " .. holder) end
    end
end

--- Set MCM options and restore the old values after the test.
---@param ctx any
---@param values table<string, any>
local function setOptions(ctx, values)
    for id, value in pairs(values) do
        local old = MCM.Get(id)
        ctx.sandbox:TrackRestore(function()
            MCM.Set(id, old)
        end)
        MCM.Set(id, value)
    end
end

--- Mark the test book read in MBAR; reassign readBooks because nested writes do not persist.
---@param ctx any
local function markBookRead(ctx)
    local vars = assert(FMBRVars, "MBAR mod variables are not ready")
    local bookId = BOOK_ID
    local old = vars.readBooks[bookId]
    ctx.sandbox:TrackRestore(function()
        local readBooks = vars.readBooks
        readBooks[bookId] = old
        vars.readBooks = readBooks
    end)
    local template = Ext.Template.GetRootTemplate(BOOK_TEMPLATE) --[[@as ItemTemplate]]
    local readBooks = vars.readBooks
    readBooks[bookId] = template.DisplayName.Handle.Handle
    vars.readBooks = readBooks
end

--- Add books and wait for AddedTo; every copy in the party and the camp chest is removed afterwards.
---@param ctx any
---@param holder string
---@param count integer
---@return string
local function addBooks(ctx, holder, count)
    ctx.sandbox:TrackRestore(function()
        for _, h in ipairs({ GALE, SHADOWHEART, campChest() }) do
            local n = countIn(h)
            if n > 0 then Osi.TemplateRemoveFrom(BOOK_TEMPLATE, h, n) end
        end
        ctx.waitUntil(function()
            return countIn(GALE) + countIn(SHADOWHEART) + countIn(campChest()) == 0
        end, WAIT)
    end)
    Ext.OnNextTick(function()
        Osi.TemplateAddTo(BOOK_TEMPLATE, holder, count, 0)
    end)
    local item = ctx.waitForEvent("AddedTo", {
        timeoutTicks = WAIT.timeoutTicks,
        match = bookAddedTo(holder),
    })
    return item
end

--- Wait until a copy of the book arrives in the camp chest.
---@param ctx any
---@param trigger fun()
local function waitForChestArrival(ctx, trigger)
    Ext.OnNextTick(trigger)
    ctx.waitForEvent("AddedTo", {
        timeoutTicks = WAIT.timeoutTicks,
        match = bookAddedTo(campChest()),
    })
end

--- Common setup: preconditions, pending-state cleanup, and duplicate-ware options.
---@param ctx any
---@param extra table<string, any>?
local function stage(ctx, extra)
    ctx.requireServer()
    requirePreconditions(ctx)
    ctx.sandbox:TrackRestore(function()
        BookHandler.ClearPendingCampTransfers()
    end)
    local options = { mod_enabled = true, mark_as_ware_instead = true, mark_only_duplicates = true }
    for id, value in pairs(extra or {}) do
        options[id] = value
    end
    setOptions(ctx, options)
    markBookRead(ctx)
end

--- Assert that a 3-book stack was split: 1 plain copy in the chest, 2 ware copies with Gale.
---@param ctx any
local function expectStackSplit(ctx)
    ctx.waitUntil(wareIn(GALE), WAIT)
    D.expect(countIn(campChest())).toBe(1)
    D.expect(countIn(GALE)).toBe(2)
    D.expect(VCHelpers.Ware:IsWare(mustBookIn(campChest()))).toBeFalsy()
end

D.describe("ASRBTC 2.0.4 camp arrival", { tags = { "e2e", "server", "destructive" } }, function()
    D.test("a stack of 3 read books sends 1 copy to the chest and marks 2 as wares", function(ctx)
        stage(ctx)
        addBooks(ctx, GALE, 3)
        waitForChestArrival(ctx, function()
            EHandlers.OnTeleportedToCamp(GALE)
        end)
        expectStackSplit(ctx)
    end)

    D.test("separate duplicate read books moved in one transfer mark the extra copy as a ware", function(ctx)
        stage(ctx)
        addBooks(ctx, GALE, 1)
        addBooks(ctx, SHADOWHEART, 1)
        waitForChestArrival(ctx, function()
            EHandlers.OnTeleportedToCamp(GALE)
            EHandlers.OnTeleportedToCamp(SHADOWHEART)
        end)
        ctx.waitUntil(wareIn(SHADOWHEART), WAIT)
        D.expect(countIn(campChest())).toBe(1)
        D.expect(countIn(SHADOWHEART)).toBe(1)
        D.expect(VCHelpers.Ware:IsWare(mustBookIn(campChest()))).toBeFalsy()
    end)

    D.test("split books keep their MBAR read rarity", function(ctx)
        stage(ctx)
        local mbar = Mods.Fallen_Mark_As_Read
        if mbar.GetMCM("UPDATE_RARITY") == false then ctx.skip("MBAR rarity updates are off") end
        local readRarity = mbar.GetMCM("RARITY")
        -- The book's stats rarity is Common (0); a read rarity of 0 would pass without any sync.
        if readRarity == 0 then ctx.skip("MBAR read rarity is Common, the book's base rarity") end
        addBooks(ctx, GALE, 3)
        waitForChestArrival(ctx, function()
            EHandlers.OnTeleportedToCamp(GALE)
        end)
        ctx.waitUntil(function()
            local chestCopy = bookIn(campChest())
            return chestCopy ~= nil and rarityOf(chestCopy) == readRarity
        end, WAIT)
        D.expect(countIn(GALE)).toBe(2)
        D.expect(rarityOf(mustBookIn(GALE))).toBe(readRarity)
    end)
end)

D.describe("ASRBTC 2.0.4 book close", { tags = { "e2e", "server", "destructive" } }, function()
    D.test("reading a stacked book in the party inventory splits it", function(ctx)
        stage(ctx, { process_instantly = true })
        local stack = addBooks(ctx, GALE, 3)
        waitForChestArrival(ctx, function()
            EHandlers.OnGameBookInterfaceClosed(stack, GALE)
        end)
        expectStackSplit(ctx)
    end)

    D.test("reading a book inside the camp chest does not mark it as a ware", function(ctx)
        stage(ctx, { process_instantly = true })
        local chestCopy = addBooks(ctx, campChest(), 1)
        -- The handler is synchronous, so its decision is final when it returns.
        EHandlers.OnGameBookInterfaceClosed(chestCopy, assert(Osi.GetHostCharacter(), "no host character"))
        D.expect(VCHelpers.Ware:IsWare(chestCopy)).toBeFalsy()
        D.expect(countIn(campChest())).toBe(1)
    end)
end)
