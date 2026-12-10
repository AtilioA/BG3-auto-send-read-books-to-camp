EHandlers = {}

---@class ASRBTCMCMSettingSavedPayload
---@field modUUID string?
---@field settingId string?
---@field value any

---@type table?
FMBRVars = nil

---@param character GUIDSTRING
function EHandlers.OnTeleportedToCamp(character)
    local host = Osi.GetHostCharacter()
    if host ~= nil and Osi.IsInPartyWith(character, host) == 1 then BookHandler.ProcessInventoryBooks(character) end
end

--- Process a book when its interface is closed, if instant processing is on.
---@param item GUIDSTRING
---@param character GUIDSTRING
function EHandlers.OnGameBookInterfaceClosed(item, character)
    ASRBTCPrint(2, "GameBookInterfaceClosed event triggered: " .. item .. " by " .. character)

    -- Sync MBAR read rarity to any stacked siblings regardless of instant processing.
    EHandlers.SyncMBARReadRarity(item)

    if not MCM.Get("process_instantly") then return end

    ---@type boolean
    local inPartyInventory = VCHelpers.Inventory:IsItemInPartyInventory(item)
    if not inPartyInventory then
        ASRBTCPrint(2, "Item is not in party inventory. Not processing.")
        return
    end

    if BookHandler.IsBookItemRetainlisted(item) then
        ASRBTCPrint(2, "Item is retainlisted. Not processing.")
        return
    end

    BookHandler.ProcessPotentialMarkAsWare(character, item)
end

--- Fallen's MBAR compatibility

---@param timer string
function EHandlers.OnTimerFinished(timer)
    if timer == "FMBR_LoadTimer" then EHandlers.TryToLoadFallenVars() end
end

--- Check whether a live book entity still needs MBAR read-rarity sync.
---@param entity any
---@param mbar any
---@return boolean
local function needsMBARRaritySync(entity, mbar)
    if entity == nil or (entity.IsAlive ~= nil and not entity:IsAlive()) then return false end
    if entity.Value == nil then return false end
    if type(mbar.GetMCM) == "function" then
        if mbar.GetMCM("UPDATE_RARITY") == false then return false end
        local targetRarity = mbar.GetMCM("RARITY")
        if targetRarity ~= nil then return entity.Value.Rarity ~= targetRarity or entity.Health == nil end
    end
    return entity.Value.Rarity == 0
end

--- Re-apply MBAR read rarity to a book (and any stacked siblings) only if MBAR did not already update them.
---@param item GUIDSTRING
function EHandlers.SyncMBARReadRarity(item)
    if not FMBRVars or not FMBRVars.readBooks then return end
    ---@type any
    local mbar = Mods.Fallen_Mark_As_Read
    if mbar == nil or type(mbar.MarkBookAsRead) ~= "function" then return end

    local bookID = Osi.GetBookID(item)
    if bookID == nil or not FMBRVars.readBooks[bookID] then return end

    local elements = VCHelpers.Inventory:GetStackElements(item)
    if #elements == 0 then
        local entity = VCHelpers.Object:GetItem(item)
        if needsMBARRaritySync(entity, mbar) then mbar.MarkBookAsRead(item) end
        return
    end

    for _, member in ipairs(elements) do
        if needsMBARRaritySync(member, mbar) and member.Uuid ~= nil and member.Uuid.EntityUuid ~= nil then
            mbar.MarkBookAsRead(member.Uuid.EntityUuid)
        end
    end
end

--- Handle items entering an inventory: complete pending camp splits and sync MBAR read rarity on split books.
---@param object GUIDSTRING
---@param inventoryHolder GUIDSTRING
---@param _addType string
function EHandlers.OnAddedTo(object, inventoryHolder, _addType)
    BookHandler.OnItemAddedToInventory(object, inventoryHolder)
    EHandlers.SyncMBARReadRarity(object)
end

function EHandlers.TryToLoadFallenVars()
    BookHandler.ClearPendingCampTransfers()
    if Ext.Mod.IsModLoaded(deps.FallensMBARModuleUUID) then
        FMBRVars = Ext.Vars.GetModVariables(deps.FallensMBARModuleUUID)
        ASRBTCPrint(2, "MarkBookAsRead has been loaded successfully.")
    else
        ASRBTCWarn(0, "MarkBookAsRead mod is not loaded, mayhem will ensue.")
        -- Probably unnecessary, but just in case
        -- Osi.TimerLaunch("FMBR_LoadTimer", 10000)
    end
end

function EHandlers.OnLevelGameplayStarted()
    EHandlers.TryToLoadFallenVars()
end

--- Process all inventory books when the MCM "process now" setting is saved.
---@param payload ASRBTCMCMSettingSavedPayload
function EHandlers.OnMCMSettingSaved(payload)
    if payload.modUUID == ModuleUUID and payload.settingId == "process_now" then
        local host = Osi.GetHostCharacter()
        if host ~= nil then
            ---@cast host GUIDSTRING
            BookHandler.ProcessInventoryBooks(host)
        end
    end
end

return EHandlers
