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

    if not MCM.Get("process_instantly") then return end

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

function EHandlers.TryToLoadFallenVars()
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
