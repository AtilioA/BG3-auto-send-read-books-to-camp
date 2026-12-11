-- Dev-only E2E tests; DribbleSpec is not shipped with the mod.
if Mods.Dribbles then
    D = Mods.Dribbles.RegisterTestGlobals({
        commandAlias = "asrbtc_d",
        ownerModuleUUID = ModuleUUID,
    })

    Ext.Require("Server/DribbleSpec/BookProcessing.test.lua")
end
