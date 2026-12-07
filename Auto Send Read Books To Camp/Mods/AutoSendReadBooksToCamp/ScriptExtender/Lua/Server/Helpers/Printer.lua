ASRBTCPrinter = VolitionCabinetPrinter:New({
    Prefix = "Auto Send Read Books To Camp",
    ApplyColor = true,
    DebugLevel = MCM.Get("debug_level"),
})

-- Update the Printer debug level when the setting is changed, since the value is only used during the object's creation
Ext.ModEvents.BG3MCM["MCM_Setting_Saved"]:Subscribe(function(payload)
    if not payload or payload.modUUID ~= ModuleUUID or not payload.settingId then return end

    if payload.settingId == "debug_level" then
        ASRBTCDebug(0, "Setting debug level to " .. payload.value)
        ASRBTCPrinter.DebugLevel = payload.value
    end
end)

--- Print a message when the debug level allows it.
---@param debugLevel integer
---@param ... any
function ASRBTCPrint(debugLevel, ...)
    ASRBTCPrinter:SetFontColor(0, 255, 255)
    ASRBTCPrinter:Print(debugLevel, ...)
end

--- Print a test message when the debug level allows it.
---@param debugLevel integer
---@param ... any
function ASRBTCTest(debugLevel, ...)
    ASRBTCPrinter:SetFontColor(100, 200, 150)
    ASRBTCPrinter:PrintTest(debugLevel, ...)
end

--- Print a debug message when the debug level allows it.
---@param debugLevel integer
---@param ... any
function ASRBTCDebug(debugLevel, ...)
    ASRBTCPrinter:SetFontColor(200, 200, 0)
    ASRBTCPrinter:PrintDebug(debugLevel, ...)
end

--- Print a warning message.
---@param debugLevel integer
---@param ... any
function ASRBTCWarn(debugLevel, ...)
    ASRBTCPrinter:SetFontColor(255, 100, 50)
    ASRBTCPrinter:PrintWarning(debugLevel, ...)
end

--- Dump a value.
---@param debugLevel integer
---@param ... any
function ASRBTCDump(debugLevel, ...)
    ASRBTCPrinter:SetFontColor(190, 150, 225)
    ASRBTCPrinter:Dump(debugLevel, ...)
end

--- Dump an array.
---@param ... any
function ASRBTCDumpArray(...)
    ASRBTCPrinter:DumpArray(...)
end
