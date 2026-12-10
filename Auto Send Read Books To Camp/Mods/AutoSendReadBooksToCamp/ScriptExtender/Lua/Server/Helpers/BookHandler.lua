BookHandler = {}

---@type table<string, boolean>
local pendingCampTemplates = {}
---@type table<string, string[]>
local pendingSplitWares = {}

--- Clear all in-flight camp transfer and split-ware state.
function BookHandler.ClearPendingCampTransfers()
    pendingCampTemplates = {}
    pendingSplitWares = {}
end

--- Check whether an inventory holder GUID matches the active camp chest.
---@param inventoryHolder GUIDSTRING
---@return boolean
local function isCampChestHolder(inventoryHolder)
    local chestGuid = VCHelpers.Camp:GetChestTemplateUUID()
    if chestGuid == nil then return false end
    local holderUuid = VCHelpers.Format:Guid(inventoryHolder)
    local chestUuid = VCHelpers.Format:Guid(chestGuid)
    if holderUuid ~= nil and chestUuid ~= nil then return holderUuid == chestUuid end
    return inventoryHolder == chestGuid
end

--- Complete any pending camp transfer or stack-split ware marking when an item arrives in the camp chest.
---@param item GUIDSTRING
---@param inventoryHolder GUIDSTRING
function BookHandler.OnItemAddedToInventory(item, inventoryHolder)
    if next(pendingCampTemplates) == nil and next(pendingSplitWares) == nil then return end
    if not isCampChestHolder(inventoryHolder) then return end

    local templateKey = VCHelpers.Format:GetTemplateName(item)
    pendingCampTemplates[templateKey] = nil

    local candidateGuids = pendingSplitWares[templateKey]
    if candidateGuids == nil then return end
    pendingSplitWares[templateKey] = nil

    local arrivedUuid = VCHelpers.Format:Guid(item)
    for _, candidateGuid in ipairs(candidateGuids) do
        local candidateUuid = VCHelpers.Format:Guid(candidateGuid)
        local isArrivedItem = arrivedUuid ~= nil and candidateUuid == arrivedUuid
        if not isArrivedItem and VCHelpers.Inventory:IsItemInPartyInventory(candidateGuid) then
            VCHelpers.Ware:MarkAsWare(candidateGuid)
        end
    end
end

-- add user-defined retainlist?

-- Check if item is in retainlist according to settings
---@param bookItem string
---@return boolean
function BookHandler.IsBookItemRetainlisted(bookItem)
    if bookItem == nil then
        ASRBTCWarn(1, "[ERROR] Couldn't verify if item is retainlisted. bookItemGuid is nil.")
        return false
    end

    ASRBTCDebug(
        2,
        "Checking if item is a quest/story item: "
            .. bookItem
            .. " ("
            .. type(bookItem)
            .. ")"
            .. " - "
            .. Osi.IsStoryItem(bookItem)
    )
    local isQuestItem = VCHelpers.Inventory:IsProbablyQuestItem(bookItem)
    local isMarkedAsWare = VCHelpers.Ware:IsWare(bookItem)

    if MCM.Get("ignore_quest") and isQuestItem then
        ASRBTCPrint(2, "Item is a quest/story item. Not trying to send to chest.")
        return true
    elseif MCM.Get("ignore_wares") and isMarkedAsWare then
        ASRBTCPrint(2, "Item is marked as ware. Not trying to send to chest.")
        return true
    else
        ASRBTCPrint(2, "Item is not a quest/story item. May try to send to chest.")
    end

    return false
end

--- Check if the item (book) has been read.
---@param object any The item to check
---@return boolean
function BookHandler.HasBeenRead(object)
    local bookID = Osi.GetBookID(object)

    if FMBRVars then
        if FMBRVars.readBooks[bookID] then
            ASRBTCPrint(1, "Book " .. object .. " has been read and ready for processing.")
            return true
        else
            ASRBTCPrint(2, "Book " .. object .. " has not been read, should not be processed.")
            return false
        end
    else
        ASRBTCWarn(0, "'MarkBookAsRead' mod is not loaded. Not processing book. Mayhem will ensue.")
        return false
    end
end

--- Check if the item (book) should be processed: not retainlisted and has been read.
---@param item any The item to check
---@return boolean
function BookHandler.ShouldBeProcessed(item)
    if BookHandler.IsBookItemRetainlisted(item) then
        ASRBTCPrint(2, "Item is retainlisted. Not processing.")
        return false
    elseif not BookHandler.HasBeenRead(item) then
        ASRBTCPrint(2, "Item has not been read. Not processing.")
        return false
    end

    return true
end

--- Send a book (or entire stack) to the camp chest.
---@param _character CHARACTER
---@param item GUIDSTRING
function BookHandler.SendBookToChest(_character, item)
    local host = Osi.GetHostCharacter()
    if host ~= nil then Osi.SendToCampChest(item, host) end
end

--- Send a single copy from a book stack to the camp chest.
---@param character CHARACTER
---@param item GUIDSTRING
function BookHandler.SendSingleBookToChest(character, item)
    local chestGuid = VCHelpers.Camp:GetChestTemplateUUID()
    if chestGuid ~= nil then
        Osi.ToInventory(item, chestGuid, 1, 0, 0)
    else
        BookHandler.SendBookToChest(character, item)
    end
end

---@param character CHARACTER
function BookHandler.ProcessInventoryBooks(character)
    local shallow = MCM.Get("ignore_nested")
    ---@type string[]?
    local books = VCHelpers.Book:GetBooksInInventory(character, shallow)

    if books ~= nil then
        for _, item in ipairs(books) do
            ASRBTCPrint(2, "Found book in " .. VCHelpers.Loca:GetDisplayName(character) .. "'s inventory: " .. item)
            BookHandler.ProcessBook(character, item)
        end
    end
end

---@param character CHARACTER
---@param item GUIDSTRING
function BookHandler.ProcessBook(character, item)
    ---@type boolean
    local inPartyInventory = VCHelpers.Inventory:IsItemInPartyInventory(item)
    if inPartyInventory and BookHandler.ShouldBeProcessed(item) then
        BookHandler.ProcessPotentialMarkAsWare(character, item)
    end
end

--- Return the total number of items in a book's stack (handles both counted and multi-entity stacks).
---@param item GUIDSTRING
---@param stackElements EntityHandle[]
---@return number
local function getStackTotal(item, stackElements)
    local _, total = Osi.GetStackAmount(item)
    if total ~= nil and total > 0 then return total end
    if #stackElements > 0 then return #stackElements end
    return 1
end

--- Collect UUID strings for all elements in a stack so deferred callbacks avoid stale EntityHandles.
---@param stackElements EntityHandle[]
---@param fallbackGuid GUIDSTRING
---@return string[]
local function collectCandidateGuids(stackElements, fallbackGuid)
    ---@type string[]
    local guids = {}
    for _, stackEntity in ipairs(stackElements) do
        if stackEntity.Uuid ~= nil and stackEntity.Uuid.EntityUuid ~= nil then
            guids[#guids + 1] = stackEntity.Uuid.EntityUuid
        end
    end
    if #guids == 0 then guids[1] = fallbackGuid end
    return guids
end

---@param character CHARACTER
---@param item GUIDSTRING
function BookHandler.ProcessPotentialMarkAsWare(character, item)
    local markAllAsWare = not MCM.Get("mark_only_duplicates")
    local templateKey = VCHelpers.Format:GetTemplateName(item)
    local isDuplicate = VCHelpers.Inventory:IsItemInCampChest(item) or pendingCampTemplates[templateKey] == true
    local markAsWareInstead = MCM.Get("mark_as_ware_instead")

    if markAsWareInstead and (markAllAsWare or isDuplicate) then
        VCHelpers.Ware:MarkAsWare(item)
        if markAllAsWare then
            ASRBTCTest(1, "Marking as ware without checking for duplicates.")
        elseif isDuplicate then
            ASRBTCTest(1, "Book is a duplicate. Marking as ware.")
        else
            ASRBTCTest(1, "Book is not a duplicate; marking it as ware instead of sending to chest.")
        end
    else
        pendingCampTemplates[templateKey] = true

        ---@type EntityHandle[]
        local stackElements = VCHelpers.Inventory:GetStackElements(item)
        local root = VCHelpers.Inventory:GetStackRoot(item)
        ---@type GUIDSTRING
        local transferGuid = item
        if root ~= nil and root.Uuid ~= nil and root.Uuid.EntityUuid ~= nil then transferGuid = root.Uuid.EntityUuid end

        local stackTotal = getStackTotal(transferGuid, stackElements)
        if markAsWareInstead and not markAllAsWare and stackTotal > 1 then
            ASRBTCPrint(2, "Book stack is not in camp; sending one copy to chest and marking the rest as wares.")
            pendingSplitWares[templateKey] = collectCandidateGuids(stackElements, transferGuid)
            BookHandler.SendSingleBookToChest(character, transferGuid)
        else
            ASRBTCPrint(2, "Book is not a duplicate; sending it to chest.")
            BookHandler.SendBookToChest(character, item)
        end
    end
end

return BookHandler
