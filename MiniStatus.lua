local ADDON_NAME = "MiniStatus"

local mainPanel = nil
local orderedWidgets = {}

local backpackNumControl = nil
local lockpickNumControl = nil
local soulgemNumControl  = nil
local soulgemIconControl = nil
local armorNumControl    = nil

local main1ContainerControl    = nil
local main1NumControl          = nil
local main1IconControl         = nil

local main2ContainerControl    = nil
local main2NumControl          = nil
local main2IconControl         = nil

local offHand1ContainerControl = nil
local offHand1NumControl       = nil
local offHand1IconControl      = nil

local offHand2ContainerControl = nil
local offHand2NumControl       = nil
local offHand2IconControl      = nil

-- Cache API existence checks once at load time instead of per-iteration
local _DoesItemHaveDurability  = DoesItemHaveDurability
local _GetItemCondition        = GetItemCondition
local _GetItemMaxCondition     = GetItemMaxCondition
local _GetChargeInfoForItem    = GetChargeInfoForItem

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

--- Returns a 6-char hex color string based on low/mid thresholds (red / yellow / green).
local function GetThresholdColorHex(value, lowThreshold, midThreshold)
    if value <= lowThreshold then
        return "FF0000"   -- Red
    elseif value <= midThreshold then
        return "FFFF00"   -- Yellow
    else
        return "00FF00"   -- Green
    end
end

--- Sets a control's color based on low/mid thresholds (red / yellow / green).
local function SetColorByValue(control, value, lowThreshold, midThreshold)
    local hex = GetThresholdColorHex(value, lowThreshold, midThreshold)
    if hex == "FF0000" then
        control:SetColor(1, 0, 0, 1)
    elseif hex == "FFFF00" then
        control:SetColor(1, 1, 0, 1)
    else
        control:SetColor(0, 1, 0, 1)
    end
end

--- Normalizes a condition value: if > 1 it is already in 0-100 range, otherwise
--- it is a 0-1 fraction that needs scaling.
local function NormalizeCondition(value)
    if value == nil then return nil end
    if value > 1 then return value end
    return value * 100
end

-- ---------------------------------------------------------------------------
-- Stat collectors
-- ---------------------------------------------------------------------------

local function GetBackpackStats()
    local bagId      = BAG_BACKPACK
    local totalSlots = GetBagSize(bagId)
    local usedSlots  = 0

    for slotIndex = 0, totalSlots - 1 do
        if GetItemInstanceId(bagId, slotIndex) ~= nil then
            usedSlots = usedSlots + 1
        end
    end

    return totalSlots - usedSlots, totalSlots
end

--- Uses GetSoulGemInfo — the same high-level API used by LUI Extended.
--- Automatically excludes Potent Black Soul Gems and handles level filtering.
local function GetSoulgemStats()
    local playerLevel = GetUnitEffectiveLevel("player")
    local _, emptyIcon, emptyCount  = GetSoulGemInfo(SOUL_GEM_TYPE_EMPTY,  playerLevel, true)
    local _, fullIcon,  filledCount = GetSoulGemInfo(SOUL_GEM_TYPE_FILLED, playerLevel, true)

    local icon = nil
    if filledCount and filledCount > 0 and fullIcon and fullIcon ~= "" and fullIcon ~= "/esoui/art/icons/icon_missing.dds" then
        icon = fullIcon
    elseif emptyIcon and emptyIcon ~= "" and emptyIcon ~= "/esoui/art/icons/icon_missing.dds" then
        icon = emptyIcon
    elseif fullIcon and fullIcon ~= "" and fullIcon ~= "/esoui/art/icons/icon_missing.dds" then
        icon = fullIcon
    else
        icon = "/esoui/art/icons/soulgem_001_empty.dds"
    end

    return filledCount or 0, emptyCount or 0, icon
end

--- Counts all lockpicks in BAG_BACKPACK (normal and stolen combined).
local function GetLockpickStats()
    local totalLockpicks = 0
    if ITEMTYPE_LOCKPICK == nil then return totalLockpicks end

    local bagId   = BAG_BACKPACK
    local bagSize = GetBagSize(bagId)

    for slotIndex = 0, bagSize - 1 do
        if GetItemType(bagId, slotIndex) == ITEMTYPE_LOCKPICK then
            local stackSize = 0
            if GetSlotStackSize ~= nil then
                local status, result = pcall(GetSlotStackSize, bagId, slotIndex)
                if status and result then stackSize = result end
            elseif GetItemInfo ~= nil then
                local status, _, stackCount = pcall(GetItemInfo, bagId, slotIndex)
                if status and stackCount then stackSize = stackCount end
            end
            totalLockpicks = totalLockpicks + stackSize
        end
    end

    return totalLockpicks
end

local function GetArmorStats()
    local totalCurrentDurability = 0
    local totalMaxDurability     = 0

    local bagId   = BAG_WORN
    local bagSize = GetBagSize(bagId)

    for slotIndex = 0, bagSize - 1 do
        local itemInstanceId = GetItemInstanceId(bagId, slotIndex)
        if itemInstanceId ~= nil and itemInstanceId > 0 then
            local hasDurability = true
            if _DoesItemHaveDurability ~= nil then
                local status, result = pcall(_DoesItemHaveDurability, bagId, slotIndex)
                if status then hasDurability = result end
            end

            if hasDurability then
                local itemType = GetItemType(bagId, slotIndex)
                if itemType == ITEMTYPE_ARMOR or itemType == ITEMTYPE_SHIELD then
                    local rawCond = nil
                    if _GetItemCondition ~= nil then
                        local status, result = pcall(_GetItemCondition, bagId, slotIndex)
                        if status then rawCond = result end
                    end

                    local currentCondition = NormalizeCondition(rawCond)
                    if currentCondition ~= nil and currentCondition >= 0 then
                        totalCurrentDurability = totalCurrentDurability + currentCondition

                        local maxCondition = 100
                        if _GetItemMaxCondition ~= nil then
                            local status, rawMaxCondition = pcall(_GetItemMaxCondition, bagId, slotIndex)
                            if status then
                                local normalizedMax = NormalizeCondition(rawMaxCondition)
                                if normalizedMax ~= nil and normalizedMax > 0 then
                                    maxCondition = normalizedMax
                                end
                            end
                        end

                        totalMaxDurability = totalMaxDurability + maxCondition
                    end
                end
            end
        end
    end

    if totalMaxDurability <= 0 then return 0 end

    -- Returns an integer already; no need for callers to floor it again.
    return math.floor((totalCurrentDurability / totalMaxDurability) * 100 + 0.5)
end

local function GetSlotWeaponCharge(bagId, slotIndex)
    if slotIndex == nil or GetItemInstanceId == nil or GetItemInstanceId(bagId, slotIndex) == nil then
        return nil
    end

    if _GetChargeInfoForItem ~= nil then
        local status, charges, maxCharges = pcall(_GetChargeInfoForItem, bagId, slotIndex)
        if status and maxCharges ~= nil and maxCharges > 0 then
            return math.floor((100 * (charges or 0) / maxCharges) + 0.5)
        end
    end

    return nil
end

-- ---------------------------------------------------------------------------
-- Display update
-- ---------------------------------------------------------------------------

--- Dynamically re-anchors visible widgets left-to-right without gaps,
--- and resizes the status panel and its background to fit.
local function RearrangePanel()
    if mainPanel == nil then return end

    local lastAnchor = nil
    local currentX = 5

    for _, container in ipairs(orderedWidgets) do
        if container and not container:IsHidden() then
            local w = container:GetWidth()
            if w == nil or w <= 0 then
                w = 65
            end
            container:ClearAnchors()
            if lastAnchor == nil then
                container:SetAnchor(LEFT, mainPanel, LEFT, 5, 0)
                currentX = 5 + w
            else
                container:SetAnchor(LEFT, lastAnchor, RIGHT, 15, 0)
                currentX = currentX + 15 + w
            end
            lastAnchor = container
        end
    end

    mainPanel:SetDimensions(currentX + 20, 30)
end

--- Updates a single weapon-charge control (text + colour) and its icon.
--- If the slot is empty or charges are N/A, the container is hidden.
local function UpdateWeaponControl(container, control, iconControl, slot, defaultIcon)
    local pct = GetSlotWeaponCharge(BAG_WORN, slot)
    if pct ~= nil then
        if iconControl then
            local icon = nil
            if GetItemInfo ~= nil then
                local itemIcon = GetItemInfo(BAG_WORN, slot)
                if itemIcon ~= nil and itemIcon ~= "" and itemIcon ~= "/esoui/art/icons/icon_missing.dds" then
                    icon = itemIcon
                end
            end
            if icon == nil then
                icon = defaultIcon or "/esoui/art/characterwindow/gearslot_mainhand.dds"
            end
            iconControl:SetTexture(icon)
        end
        control:SetText(string.format("%d%%", pct))
        SetColorByValue(control, pct, 10, 20)
        if container then
            container:SetHidden(false)
        end
    else
        if container then
            container:SetHidden(true)
        end
    end
end

local function UpdateDisplay()
    if backpackNumControl == nil or lockpickNumControl == nil
    or soulgemNumControl  == nil or armorNumControl    == nil
    or main1NumControl    == nil or main2NumControl    == nil
    or offHand1NumControl == nil or offHand2NumControl == nil then
        return
    end

    -- 1. Backpack: colored free count + white total capacity ("free/total")
    local okBag, freeSlots, totalSlots = pcall(GetBackpackStats)
    if okBag and freeSlots ~= nil then
        local colorHex = GetThresholdColorHex(freeSlots, 10, 20)
        backpackNumControl:SetText(string.format(
            "|c%s%d|r/|cFFFFFF%d|r", colorHex, freeSlots, totalSlots or 0
        ))
        backpackNumControl:SetColor(1, 1, 1, 1)
    end

    -- 2. Soulgem: colored filled count + white empty count ("filled/empty")
    local okGem, filledSoulgems, emptySoulgems, gemIcon = pcall(GetSoulgemStats)
    if okGem and filledSoulgems ~= nil then
        local colorHex = GetThresholdColorHex(filledSoulgems, 10, 20)
        soulgemNumControl:SetText(string.format(
            "|c%s%d|r/|cFFFFFF%d|r", colorHex, filledSoulgems, emptySoulgems or 0
        ))
        soulgemNumControl:SetColor(1, 1, 1, 1)
        if soulgemIconControl and gemIcon then
            soulgemIconControl:SetTexture(gemIcon)
        end
    end

    -- 2b. Lockpicks: total count (normal + stolen combined)
    local okLockpick, lockpickCount = pcall(GetLockpickStats)
    if okLockpick and lockpickCount ~= nil then
        lockpickNumControl:SetText(string.format("%d", lockpickCount))
        SetColorByValue(lockpickNumControl, lockpickCount, 10, 20)
    end

    -- 3. Armor (GetArmorStats already returns an integer — no extra floor needed)
    local okArmor, armorCondition = pcall(GetArmorStats)
    if okArmor and armorCondition ~= nil then
        armorNumControl:SetText(string.format("%d%%", armorCondition))
        SetColorByValue(armorNumControl, armorCondition, 10, 20)
    end

    -- 4. Primary Weapon 1 (Primary Bar Main Hand)
    UpdateWeaponControl(main1ContainerControl, main1NumControl, main1IconControl, EQUIP_SLOT_MAIN_HAND or 4, "/esoui/art/characterwindow/gearslot_mainhand.dds")

    -- 5. Primary Weapon 2 (Primary Bar Off Hand)
    UpdateWeaponControl(offHand1ContainerControl, offHand1NumControl, offHand1IconControl, EQUIP_SLOT_OFF_HAND or 5, "/esoui/art/characterwindow/gearslot_offhand.dds")

    -- 6. Backup Weapon 1 (Backup Bar Main Hand)
    UpdateWeaponControl(main2ContainerControl, main2NumControl, main2IconControl, EQUIP_SLOT_BACKUP_MAIN or 20, "/esoui/art/characterwindow/gearslot_mainhand.dds")

    -- 7. Backup Weapon 2 (Backup Bar Off Hand)
    UpdateWeaponControl(offHand2ContainerControl, offHand2NumControl, offHand2IconControl, EQUIP_SLOT_BACKUP_OFF or 21, "/esoui/art/characterwindow/gearslot_offhand.dds")

    -- 8. Rearrange visible widgets without gaps and resize panel
    RearrangePanel()
end

-- ---------------------------------------------------------------------------
-- UI construction
-- ---------------------------------------------------------------------------

--- Factory: creates a labelled value control group anchored to `anchorTarget`.
--- Returns (container, numLabel, iconControl).
local function CreateStatusWidget(name, parent, anchorTarget, containerWidth, labelWidth, labelText, numWidth, initialText, icon)
    local container = WINDOW_MANAGER:CreateControl(name .. "Container", parent, CT_CONTROL)
    container:SetAnchor(LEFT, anchorTarget, RIGHT, 15, 0)
    container:SetDimensions(containerWidth, 20)

    local prevAnchor = container
    local iconCtrl = nil

    if icon then
        iconCtrl = WINDOW_MANAGER:CreateControl(name .. "Icon", container, CT_TEXTURE)
        iconCtrl:SetAnchor(LEFT, container, LEFT, 0, 0)
        iconCtrl:SetDimensions(16, 16)
        iconCtrl:SetTexture(icon)
        prevAnchor = iconCtrl
    end

    local label = nil
    if labelWidth and labelWidth > 0 then
        label = WINDOW_MANAGER:CreateControl(name .. "Label", container, CT_LABEL)
        if iconCtrl then
            label:SetAnchor(LEFT, iconCtrl, RIGHT, 2, 0)
        else
            label:SetAnchor(LEFT, container, LEFT, 0, 0)
        end
        label:SetDimensions(labelWidth, 20)
        label:SetHorizontalAlignment(TEXT_ALIGN_LEFT)
        label:SetVerticalAlignment(TEXT_ALIGN_CENTER)
        label:SetFont("ZoFontGame")
        label:SetColor(1, 1, 1, 1)
        label:SetText(labelText)
        prevAnchor = label
    end

    local numLbl = WINDOW_MANAGER:CreateControl(name .. "Num", container, CT_LABEL)
    if prevAnchor == container then
        numLbl:SetAnchor(LEFT, container, LEFT, 0, 0)
    else
        numLbl:SetAnchor(LEFT, prevAnchor, RIGHT, 2, 0)
    end
    numLbl:SetDimensions(numWidth, 20)
    numLbl:SetHorizontalAlignment(TEXT_ALIGN_LEFT)
    numLbl:SetVerticalAlignment(TEXT_ALIGN_CENTER)
    numLbl:SetFont("ZoFontGame")
    numLbl:SetColor(1, 1, 1, 1)
    numLbl:SetText(initialText)

    return container, numLbl, iconCtrl
end

local function CreateInventoryWindow()
    local panel = WINDOW_MANAGER:CreateTopLevelWindow("InventoryStatusPanel")
    panel:SetDimensions(575, 30)
    panel:SetAnchor(BOTTOMLEFT, GuiRoot, BOTTOMLEFT, 10, -2)
    panel:SetClampedToScreen(true)
    panel:SetMovable(true)
    panel:SetMouseEnabled(true)

    local backdrop = WINDOW_MANAGER:CreateControl("InventoryStatusBackdrop", panel, CT_BACKDROP)
    backdrop:SetAnchorFill()
    backdrop:SetCenterColor(0, 0, 0, 0.65)
    backdrop:SetEdgeColor(1, 1, 1, 0.25)

    -- First widget anchors to the panel itself (left edge) with a small inset.
    local armorContainer = WINDOW_MANAGER:CreateControl("ArmorContainer", panel, CT_CONTROL)
    armorContainer:SetAnchor(LEFT, panel, LEFT, 5, 0)
    armorContainer:SetDimensions(65, 20)

    local armorIcon = WINDOW_MANAGER:CreateControl("ArmorIcon", armorContainer, CT_TEXTURE)
    armorIcon:SetAnchor(LEFT, armorContainer, LEFT, 0, 0)
    armorIcon:SetDimensions(16, 16)
    armorIcon:SetTexture("/esoui/art/progression/progression_indexicon_armor_up.dds")

    local armorNum = WINDOW_MANAGER:CreateControl("ArmorNum", armorContainer, CT_LABEL)
    armorNum:SetAnchor(LEFT, armorIcon, RIGHT, 2, 0)
    armorNum:SetDimensions(45, 20)
    armorNum:SetHorizontalAlignment(TEXT_ALIGN_LEFT)
    armorNum:SetVerticalAlignment(TEXT_ALIGN_CENTER)
    armorNum:SetFont("ZoFontGame")
    armorNum:SetColor(1, 1, 1, 1)
    armorNum:SetText("100%")

    -- Remaining widgets use the factory (each anchors to the previous container's RIGHT)
    -- Order: Armor -> Primary 1 -> Primary 2 -> Backup 1 -> Backup 2 -> Lockpicks -> Gems -> Bag
    local main1Container,   main1Num, main1Icon   = CreateStatusWidget("Main1",    panel, armorContainer,      65,  0, "",         45, "100%", "/esoui/art/characterwindow/gearslot_mainhand.dds")
    local offHand1Container, offHand1Num, off1Icon = CreateStatusWidget("OffHand1", panel, main1Container,      65,  0, "",         45, "100%", "/esoui/art/characterwindow/gearslot_offhand.dds")
    local main2Container,   main2Num, main2Icon   = CreateStatusWidget("Main2",    panel, offHand1Container,   65,  0, "",         45, "100%", "/esoui/art/characterwindow/gearslot_mainhand.dds")
    local offHand2Container, offHand2Num, off2Icon = CreateStatusWidget("OffHand2", panel, main2Container,      65,  0, "",         45, "100%", "/esoui/art/characterwindow/gearslot_offhand.dds")

    -- Lockpick, Soulgem, and Backpack have icons
    local lockpickContainer, lockpickNum             = CreateStatusWidget("Lockpick", panel, offHand2Container,   55,  0, "",         35, "0", "/esoui/art/icons/lockpick.dds")
    local soulgemContainer,  soulgemNum, soulgemIcon = CreateStatusWidget("Soulgem",  panel, lockpickContainer,   70,  0, "",         50, "0", "/esoui/art/icons/soulgem_001_empty.dds")
    local backpackContainer, backpackNum             = CreateStatusWidget("Backpack", panel, soulgemContainer,    75,  0, "",         55, "0", "/esoui/art/tooltips/icon_bag.dds")

    mainPanel = panel
    orderedWidgets = {
        armorContainer,
        main1Container,     -- Primary Weapon 1 (Primary Main Hand)
        offHand1Container,  -- Primary Weapon 2 (Primary Off Hand)
        main2Container,     -- Backup Weapon 1 (Backup Main Hand)
        offHand2Container,  -- Backup Weapon 2 (Backup Off Hand)
        lockpickContainer,
        soulgemContainer,
        backpackContainer,
    }

    backpackNumControl = backpackNum
    lockpickNumControl = lockpickNum
    soulgemNumControl  = soulgemNum
    soulgemIconControl = soulgemIcon
    armorNumControl    = armorNum

    main1ContainerControl    = main1Container
    main1NumControl          = main1Num
    main1IconControl         = main1Icon

    main2ContainerControl    = main2Container
    main2NumControl          = main2Num
    main2IconControl         = main2Icon

    offHand1ContainerControl = offHand1Container
    offHand1NumControl       = offHand1Num
    offHand1IconControl      = off1Icon

    offHand2ContainerControl = offHand2Container
    offHand2NumControl       = offHand2Num
    offHand2IconControl      = off2Icon

    return panel
end

-- ---------------------------------------------------------------------------
-- Addon init & event debouncing
-- ---------------------------------------------------------------------------

local UPDATE_EVENT_NAME = ADDON_NAME .. "_DebouncedUpdate"
local UPDATE_DELAY_MS   = 50
local isUpdatePending   = false

local function RunScheduledUpdate()
    EVENT_MANAGER:UnregisterForUpdate(UPDATE_EVENT_NAME)
    isUpdatePending = false
    UpdateDisplay()
end

local function ScheduleUpdate()
    if EVENT_MANAGER.RegisterForUpdate == nil then
        UpdateDisplay()
        return
    end
    if isUpdatePending then return end
    isUpdatePending = true
    EVENT_MANAGER:RegisterForUpdate(UPDATE_EVENT_NAME, UPDATE_DELAY_MS, RunScheduledUpdate)
end

local function OnInventorySingleSlotUpdate(eventCode, bagId)
    if bagId ~= BAG_BACKPACK and bagId ~= BAG_WORN then return end
    ScheduleUpdate()
end

local function OnAddOnLoaded(event, addonName)
    if addonName ~= ADDON_NAME then return end

    EVENT_MANAGER:UnregisterForEvent(ADDON_NAME, EVENT_ADD_ON_LOADED)

    CreateInventoryWindow()
    UpdateDisplay()

    if EVENT_MANAGER.AddFilterForEvent ~= nil and REGISTER_FILTER_BAG_ID ~= nil then
        EVENT_MANAGER:RegisterForEvent(ADDON_NAME .. "_Backpack", EVENT_INVENTORY_SINGLE_SLOT_UPDATE, ScheduleUpdate)
        EVENT_MANAGER:AddFilterForEvent(ADDON_NAME .. "_Backpack", EVENT_INVENTORY_SINGLE_SLOT_UPDATE, REGISTER_FILTER_BAG_ID, BAG_BACKPACK)

        EVENT_MANAGER:RegisterForEvent(ADDON_NAME .. "_Worn", EVENT_INVENTORY_SINGLE_SLOT_UPDATE, ScheduleUpdate)
        EVENT_MANAGER:AddFilterForEvent(ADDON_NAME .. "_Worn", EVENT_INVENTORY_SINGLE_SLOT_UPDATE, REGISTER_FILTER_BAG_ID, BAG_WORN)
    else
        EVENT_MANAGER:RegisterForEvent(ADDON_NAME, EVENT_INVENTORY_SINGLE_SLOT_UPDATE, OnInventorySingleSlotUpdate)
    end

    EVENT_MANAGER:RegisterForEvent(ADDON_NAME, EVENT_INVENTORY_FULL_UPDATE,            ScheduleUpdate)
    EVENT_MANAGER:RegisterForEvent(ADDON_NAME, EVENT_SOUL_GEM_ITEM_USED,               ScheduleUpdate)
    EVENT_MANAGER:RegisterForEvent(ADDON_NAME, EVENT_EQUIPMENT_DURABILITY_DAMAGE,      ScheduleUpdate)
    EVENT_MANAGER:RegisterForEvent(ADDON_NAME, EVENT_EQUIPPED_ITEM_DURABILITY_CHANGED, ScheduleUpdate)
    if EVENT_WEAPON_PAIR_CHANGED ~= nil then
        EVENT_MANAGER:RegisterForEvent(ADDON_NAME, EVENT_WEAPON_PAIR_CHANGED, ScheduleUpdate)
    end
    if EVENT_ITEM_CHARGE_CHANGED ~= nil then
        EVENT_MANAGER:RegisterForEvent(ADDON_NAME, EVENT_ITEM_CHARGE_CHANGED, ScheduleUpdate)
    end
end

EVENT_MANAGER:RegisterForEvent(ADDON_NAME, EVENT_ADD_ON_LOADED, OnAddOnLoaded)

-- ---------------------------------------------------------------------------
-- Debug slash command
-- ---------------------------------------------------------------------------

SLASH_COMMANDS["/ministatus"] = function()
    local slot1 = EQUIP_SLOT_MAIN_HAND   or 4
    local slot2 = EQUIP_SLOT_BACKUP_MAIN or 20
    local slot3 = EQUIP_SLOT_OFF_HAND    or 5
    local slot4 = EQUIP_SLOT_BACKUP_OFF  or 21

    local c1, m1, c2, m2, c3, m3, c4, m4
    if _GetChargeInfoForItem ~= nil then
        c1, m1 = _GetChargeInfoForItem(BAG_WORN, slot1)
        c2, m2 = _GetChargeInfoForItem(BAG_WORN, slot2)
        c3, m3 = _GetChargeInfoForItem(BAG_WORN, slot3)
        c4, m4 = _GetChargeInfoForItem(BAG_WORN, slot4)
    end

    d(string.format(
        "[MiniStatus] Main1 (%d): %s/%s | Main2 (%d): %s/%s | Off1 (%d): %s/%s | Off2 (%d): %s/%s",
        slot1, tostring(c1), tostring(m1),
        slot2, tostring(c2), tostring(m2),
        slot3, tostring(c3), tostring(m3),
        slot4, tostring(c4), tostring(m4)
    ))

    -- Soul gem diagnostics via the same API used for display
    local level = GetUnitEffectiveLevel("player")
    local _, filledIcon, filled = GetSoulGemInfo(SOUL_GEM_TYPE_FILLED, level, true)
    local _, emptyIcon,  empty  = GetSoulGemInfo(SOUL_GEM_TYPE_EMPTY,  level, true)
    d(string.format("[MiniStatus] Gems — filled: %s (%s)  empty: %s (%s)  (player level: %d)",
        tostring(filled), tostring(filledIcon), tostring(empty), tostring(emptyIcon), level))
end
