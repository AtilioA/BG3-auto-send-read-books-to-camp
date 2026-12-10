local luaRoot = "Auto Send Read Books To Camp/Mods/AutoSendReadBooksToCamp/ScriptExtender/Lua/"
---@type table<string, any>
local settings
local duplicate
local actions
local inParty
local inventoryBooks
local stackElementsByItem
local entityInParty
local stackAmount

Osi = {
    GetStackAmount = function() return stackAmount, stackAmount end,
    GetBookID = function() return nil end,
}

MCM = {}

---@param id string
---@return any
function MCM.Get(id) return settings[id] end

local function silent(...) end
ASRBTCPrint = silent
ASRBTCTest = silent
ASRBTCDebug = silent

-- Dependency fixtures cover routing only; no engine APIs are replaced.
VCHelpers = {
    Inventory = {
        IsItemInCampChest = function() return duplicate end,
        IsItemInPartyInventory = function(_, item)
            if entityInParty and entityInParty[item] ~= nil then return entityInParty[item] end
            return inParty
        end,
        GetStackRoot = function() return nil end,
        GetStackElements = function(_, item)
            if stackElementsByItem and stackElementsByItem[item] then return stackElementsByItem[item] end
            return {}
        end,
    },
    Object = {
        GetItem = function() return nil end,
    },
    Book = {
        GetBooksInInventory = function() return inventoryBooks end,
    },
    Ware = {
        MarkAsWare = function(_, item)
            local label = type(item) == "table" and item.id or tostring(item)
            actions[#actions + 1] = "ware:" .. label
        end,
    },
    Loca = {
        GetDisplayName = function(_, character) return character end,
    },
    Camp = {
        GetChestTemplateUUID = function() return "CAMP_CHEST_00000000-0000-0000-0000-000000000001" end,
    },
    Format = {
        GetTemplateName = function(_, item) return item:match("^(.*)_[^_]+$") or item end,
        Guid = function(_, item)
            if type(item) ~= "string" then return nil end
            return item:match("([^_]+)$")
        end,
    },
}

dofile(luaRoot .. "Server/Helpers/BookHandler.lua")
dofile(luaRoot .. "Server/EventHandlers.lua")

-- Engine-facing mod operations are outside this decision test.
BookHandler.IsBookItemRetainlisted = function() return false end
BookHandler.HasBeenRead = function() return true end
BookHandler.SendBookToChest = function(_, item)
    actions[#actions + 1] = "camp:" .. item
end
BookHandler.SendSingleBookToChest = function(_, item)
    actions[#actions + 1] = "camp1:" .. item
end

local function run(name, operation, expected)
    settings = {
        process_instantly = true,
        mark_as_ware_instead = true,
        mark_only_duplicates = true,
        ignore_nested = true,
    }
    duplicate = false
    inParty = true
    inventoryBooks = { "read-book" }
    stackElementsByItem = nil
    entityInParty = nil
    stackAmount = 1
    Osi.GetBookID = function() return nil end
    actions = {}
    BookHandler.ClearPendingCampTransfers()
    operation()
    local actual = table.concat(actions, ",")
    assert(actual == expected, name .. ": expected " .. expected .. ", got " .. actual)
    print("PASS " .. name)
end

run("camp inventory sends a unique read book", function()
    BookHandler.ProcessInventoryBooks("reader")
end, "camp:read-book")

local scenarios = {
    { wares = true, onlyDuplicates = true, duplicate = false, expected = "camp:read-book" },
    { wares = true, onlyDuplicates = true, duplicate = true, expected = "ware:read-book" },
    { wares = true, onlyDuplicates = false, duplicate = false, expected = "ware:read-book" },
    { wares = true, onlyDuplicates = false, duplicate = true, expected = "ware:read-book" },
    { wares = false, onlyDuplicates = true, duplicate = false, expected = "camp:read-book" },
    { wares = false, onlyDuplicates = true, duplicate = true, expected = "camp:read-book" },
    { wares = false, onlyDuplicates = false, duplicate = false, expected = "camp:read-book" },
    { wares = false, onlyDuplicates = false, duplicate = true, expected = "camp:read-book" },
}

for index, scenario in ipairs(scenarios) do
    local function configure()
        settings.mark_as_ware_instead = scenario.wares
        settings.mark_only_duplicates = scenario.onlyDuplicates
        duplicate = scenario.duplicate
    end
    run("camp inventory settings case " .. index, function()
        configure()
        BookHandler.ProcessInventoryBooks("reader")
    end, scenario.expected)
    run("book close settings case " .. index, function()
        configure()
        EHandlers.OnGameBookInterfaceClosed("read-book", "reader")
    end, scenario.expected)
end

run("book close leaves books alone when instant processing is disabled", function()
    settings.process_instantly = false
    EHandlers.OnGameBookInterfaceClosed("read-book", "reader")
end, "")

run("book close honors disabled wares with duplicate-only still enabled", function()
    settings.mark_as_ware_instead = false
    duplicate = true
    EHandlers.OnGameBookInterfaceClosed("read-book", "reader")
end, "camp:read-book")

run("book close ignores books outside party inventory (e.g. camp chest)", function()
    inParty = false
    duplicate = true
    EHandlers.OnGameBookInterfaceClosed("read-book", "reader")
end, "")

run("batch inventory sends first copy to camp and marks same-tick duplicate as ware", function()
    inventoryBooks = { "BOOK_Vampyr_1111", "BOOK_Vampyr_2222" }
    BookHandler.ProcessInventoryBooks("reader")
end, "camp:BOOK_Vampyr_1111,ware:BOOK_Vampyr_2222")

run("stacked pair sends one copy to camp and marks remaining party copy as ware on camp arrival", function()
    local copy1 = { Uuid = { EntityUuid = "copy1" } }
    local copy2 = { Uuid = { EntityUuid = "copy2" } }
    stackElementsByItem = { ["BOOK_Vampyr_1111"] = { copy1, copy2 } }
    stackAmount = 2
    -- Simulate copy1 moved to camp chest while copy2 remains in party inventory
    entityInParty = { copy1 = false, copy2 = true }
    EHandlers.OnGameBookInterfaceClosed("BOOK_Vampyr_1111", "reader")
    -- Ware marking waits for the camp-chest AddedTo event rather than a timer.
    EHandlers.OnAddedTo("BOOK_Vampyr_copy1", "CAMP_CHEST_00000000-0000-0000-0000-000000000001", "ToInventory")
end, "camp1:BOOK_Vampyr_1111,ware:copy2")

run("counted stack (single root element, GetStackAmount=2) splits one to camp and marks root on camp arrival", function()
    local root = { Uuid = { EntityUuid = "counted-root" } }
    stackElementsByItem = { ["BOOK_Vampyr_3333"] = { root } }
    entityInParty = { ["counted-root"] = true }
    stackAmount = 2
    EHandlers.OnGameBookInterfaceClosed("BOOK_Vampyr_3333", "reader")
    EHandlers.OnAddedTo("BOOK_Vampyr_newcopy", "CAMP_CHEST_00000000-0000-0000-0000-000000000001", "ToInventory")
end, "camp1:BOOK_Vampyr_3333,ware:counted-root")

run("MBAR post-condition sync repairs only mismatched stack members and skips already-synced ones", function()
    local member1 = { Uuid = { EntityUuid = "m1" }, Value = { Rarity = 3 }, Health = {} }
    local member2 = { Uuid = { EntityUuid = "m2" }, Value = { Rarity = 0 }, Health = nil }
    stackElementsByItem = { m1 = { member1, member2 } }
    FMBRVars = { readBooks = { BOOK_ID_1 = "handle" } }
    Osi.GetBookID = function() return "BOOK_ID_1" end
    Mods = {
        Fallen_Mark_As_Read = {
            GetMCM = function(key)
                if key == "UPDATE_RARITY" then return true end
                if key == "RARITY" then return 3 end
            end,
            MarkBookAsRead = function(guid)
                actions[#actions + 1] = "mbar:" .. guid
            end,
        },
    }
    EHandlers.SyncMBARReadRarity("m1")
    FMBRVars = nil
    Mods = nil
end, "mbar:m2")

run("MBAR post-condition sync does nothing when MBAR UPDATE_RARITY is disabled", function()
    local member1 = { Uuid = { EntityUuid = "m1" }, Value = { Rarity = 0 }, Health = nil }
    stackElementsByItem = { m1 = { member1 } }
    FMBRVars = { readBooks = { BOOK_ID_1 = "handle" } }
    Osi.GetBookID = function() return "BOOK_ID_1" end
    Mods = {
        Fallen_Mark_As_Read = {
            GetMCM = function(key)
                if key == "UPDATE_RARITY" then return false end
                if key == "RARITY" then return 3 end
            end,
            MarkBookAsRead = function(guid)
                actions[#actions + 1] = "mbar:" .. guid
            end,
        },
    }
    EHandlers.SyncMBARReadRarity("m1")
    FMBRVars = nil
    Mods = nil
end, "")
