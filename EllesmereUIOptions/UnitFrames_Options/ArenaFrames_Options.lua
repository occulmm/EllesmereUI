if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  UnitFrames_Options\ArenaFrames_Options.lua
--  Unit Frames options: the ARENA FRAMES section of the Arena Frames page and
--  the page's sync with the boss frames. The sections below it are the Boss
--  Frames page's (ns.UFO_BuildBossOptions), each covered while it is synced.
--  Runtime: EUI_UnitFrames_Arena.lua.
-------------------------------------------------------------------------------
local ns = EllesmereUI._ModuleNS["EllesmereUIUnitFrames"]
if not ns then return end  -- module disabled: no options page

-- Page reuse: see MiniFrames_Options.lua.
local CreateFrame = EllesmereUI._Pool.CreateFrame

local PAGE_ARENA = "Arena Frames"

-- section key -> the overlay over it on the page last built
local overlays = {}
local searching = false
local RefreshDropdown

local function UpdateOverlays()
    for key, ov in pairs(overlays) do
        ov:SetShown(not searching and ns.UF_ArenaSynced(key))
    end
end

-- After a section's sync state changed (undo and redo included).
local function SyncChanged()
    ns.UF_SyncArenaSettings()
    ns._UFO_OptEnv.ReloadAndUpdate()
    UpdateOverlays()
    if RefreshDropdown then RefreshDropdown() end
end

local function SetSynced(section, on)
    local arena = ns._UFO_OptEnv.db.profile.arena
    arena.bossSync = arena.bossSync or {}
    arena.bossSync[section] = on and true or false
    SyncChanged()
end

-- Covers every synced section; a click takes that section out of sync.
-- marks = { title, y } per section header, endY = the end of the last section.
function ns.UFO_ArenaSyncOverlays(parent, marks, endY)
    -- None in the search pre-build: the overlays index nothing.
    if EllesmereUI._prebuilding then return end
    overlays, searching = {}, false
    local CPAD = EllesmereUI.CONTENT_PAD or 10
    local font = EllesmereUI.GetFontPath("unitFrames") or "Fonts\\FRIZQT__.TTF"
    local byHeader = {}
    for _, section in ipairs(ns.UF_ARENA_SECTIONS) do byHeader[section.header] = section end
    for i = 1, #marks do
        local section = byHeader[marks[i].title]
        if section then
            local top = marks[i].y - 40  -- below the section header
            local bottom = marks[i + 1] and marks[i + 1].y or endY
            local ov = CreateFrame("Frame", nil, parent)
            ov._searchIgnore = true  -- inline search must not re-anchor it
            ov:SetPoint("TOPLEFT", parent, "TOPLEFT", CPAD, top)
            ov:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -CPAD, top)
            ov:SetHeight(math.max(top - bottom, 1))
            ov:SetFrameLevel(parent:GetFrameLevel() + 50)
            ov:EnableMouse(true)
            local bg = ov:CreateTexture(nil, "OVERLAY")
            bg:SetAllPoints()
            bg:SetColorTexture(17/255, 15/255, 12/255, 0.98)
            local label = ov:CreateFontString(nil, "OVERLAY")
            label:SetFont(font, 13, "")
            label:SetPoint("CENTER", ov, "CENTER", 0, 0)
            label:SetTextColor(1, 1, 1, 0.56)
            label:SetText(EllesmereUI.L("Synced with Boss Settings"))
            ov:SetScript("OnEnter", function()
                local eg = EllesmereUI.ELLESMERE_GREEN
                label:SetTextColor(eg.r, eg.g, eg.b, 1)
            end)
            ov:SetScript("OnLeave", function() label:SetTextColor(1, 1, 1, 0.56) end)
            ov:SetScript("OnMouseUp", function(self, button)
                if button ~= "LeftButton" then return end
                EllesmereUI._UndoDo(self, section.label, false, true, SyncChanged, function()
                    SetSynced(section.key, false)
                end)
            end)
            overlays[section.key] = ov
        end
    end
    UpdateOverlays()
    EllesmereUI.RegisterWidgetRefresh(UpdateOverlays)
end

-- The page's inline search skips synced sections (their controls live on the
-- Boss Frames page) and hides their overlays while it runs.
local function SearchExclude(sectionName)
    for _, section in ipairs(ns.UF_ARENA_SECTIONS) do
        if section.header == sectionName then return ns.UF_ArenaSynced(section.key) end
    end
    return false
end
local function OnSearch(query)
    searching = query ~= nil and query ~= ""
    UpdateOverlays()
end
hooksecurefunc(EllesmereUI, "SelectPage", function(_, pageName)
    if pageName == PAGE_ARENA then
        EllesmereUI._searchExcludeSection, EllesmereUI._onInlineSearch = SearchExclude, OnSearch
        OnSearch("")
    elseif EllesmereUI._onInlineSearch == OnSearch then
        EllesmereUI._searchExcludeSection, EllesmereUI._onInlineSearch = nil, nil
    end
end)

-- "Use Boss Settings For": a checkbox per section, checked = synced.
local function BuildSyncDropdown(rgn, PP)
    if rgn._control then rgn._control:Hide() end
    local dropdown
    dropdown, RefreshDropdown = EllesmereUI.BuildVisOptsCBDropdown(
        rgn, 170, rgn:GetFrameLevel() + 2, ns.UF_ARENA_SECTIONS,
        ns.UF_ArenaSynced,
        function(key, on)
            if not (on and ns.UF_ArenaDiffers(key)) then
                SetSynced(key, on)
                return
            end
            -- Syncing again drops the section's own values: ask first.
            if dropdown._ddMenu then dropdown._ddMenu:Hide() end
            local label = key
            for _, section in ipairs(ns.UF_ARENA_SECTIONS) do
                if section.key == key then label = section.label end
            end
            EllesmereUI:ShowConfirmPopup({
                title = EllesmereUI.Lf("Re-sync %1$s?", label),
                message = "This will discard your custom arena settings for this section and use boss settings instead.",
                confirmText = "Sync",
                cancelText = "Cancel",
                undoOwnStep = true,
                onConfirm = function()
                    local u = EllesmereUI._UndoInputBegin(nil, dropdown, nil, SyncChanged, "diff", nil, true)
                    SetSynced(key, true)
                    if u then EllesmereUI._UndoInputEnd(u) end
                    -- Rows come and go with the values they depend on.
                    EllesmereUI:RefreshPage(true)
                end,
            })
        end, nil, nil, nil, nil, nil, { undo = true })
    PP.Point(dropdown, "RIGHT", rgn, "RIGHT", -20, 0)
    rgn._control = dropdown
    rgn._lastInline = nil
end

-- The ARENA FRAMES section: what only arena frames have. Returns the new y, and
-- true while the frames are off (nothing below applies then).
function ns.UFO_BuildArenaSection(parent, y)
    local env = ns._UFO_OptEnv
    local ReloadAndUpdate, PP = env.ReloadAndUpdate, env.PP
    local W = EllesmereUI.Widgets
    local arena = env.db.profile.arena
    local on = arena.enabled == true
    local _, row, h
    local function Apply()
        if ns.UF_ApplyArenaSettings then ns.UF_ApplyArenaSettings() end
    end
    local function Slider(label, key, min, max)
        return { type = "slider", label = label, min = min, max = max, step = 1,
            get = function() return arena[key] end,
            set = function(v) arena[key] = v; Apply() end }
    end
    local function Pick(label, key, values, order)
        return { type = "dropdown", label = label, values = values, order = order,
            get = function() return arena[key] end,
            set = function(v) arena[key] = v; Apply() end }
    end
    local sides = { left = "Left", right = "Right", top = "Top", bottom = "Bottom", center = "Center" }
    local sideOrder = { "left", "right", "top", "bottom", "center" }
    local spots = { topleft = "Top Left", top = "Top", topright = "Top Right", left = "Left",
        center = "Center", right = "Right", bottomleft = "Bottom Left", bottom = "Bottom",
        bottomright = "Bottom Right" }
    local spotOrder = { "topleft", "top", "topright", "left", "center", "right",
        "bottomleft", "bottom", "bottomright" }

    local function CCToggle()
        return { type="toggle", text="Show CC Icon",
            tooltip="A large icon for the crowd control on the opponent.",
            getValue=function() return arena.showCC == true end,
            setValue=function(v) arena.showCC = v and true or false; Apply() end }
    end
    local function CCCog(rgn)
        EllesmereUI.BuildInlineCog(rgn, { title = "CC Icon", rows = {
            Pick("Anchor", "ccAnchor", sides, sideOrder),
            Slider("Size", "ccSize", 16, 64),
            Slider("Offset X", "ccX", -200, 200),
            Slider("Offset Y", "ccY", -100, 100),
        } })
    end
    -- WoW Forever: no specs, and no trinket or DR data from the game.
    local forever = EllesmereUI.IS_FOREVER == true

    _, h = W:SectionHeader(parent, "ARENA FRAMES", y);  y = y - h
    row, h = W:DualRow(parent, y,
        { type="toggle", text="Enable Arena Frames", undoReload=true,
          tooltip="Arena enemy frames. They use the Boss Frames settings until you set your own.",
          getValue=function() return arena.enabled == true end,
          setValue=function(v)
              arena.enabled = v and true or false
              ns.UF_SyncArenaSettings()
              if not v and ns._bossPreviewActive and ns.SetBossPreview then ns.SetBossPreview(false) end
              EllesmereUI:RefreshPage(true)
              EllesmereUI:ShowConfirmPopup({
                  title       = "Reload Required",
                  message     = "Turning arena frames on or off requires a UI reload.",
                  confirmText = "Reload Now",
                  cancelText  = "Later",
                  reload      = true,
              })
          end },
        on and { type="dropdown", text="Use Boss Settings For",
          tooltip="Checked sections follow the Boss Frames page. Click a covered section below to give it its own settings.",
          values={ __placeholder = "..." }, order={ "__placeholder" },
          getValue=function() return "__placeholder" end,
          setValue=function() end } or EllesmereUI.BlankRowCfg()
    );  y = y - h
    if not on then return y, true end
    if not EllesmereUI._prebuilding then BuildSyncDropdown(row._rightRegion, PP) end

    row, h = W:DualRow(parent, y,
        { type="slider", text="Arena Spacing", min=30, max=200, step=1,
          getValue=function() return arena.stackSpacing end,
          setValue=function(v) arena.stackSpacing = v; Apply() end },
        forever and CCToggle() or { type="toggle", text="Show PvP Trinket",
          getValue=function() return arena.showTrinket ~= false end,
          setValue=function(v) arena.showTrinket = v and true or false; Apply() end }
    );  y = y - h
    if forever then
        CCCog(row._rightRegion)
    else
        EllesmereUI.BuildInlineCog(row._rightRegion, {
            title = "PvP Trinket",
            rows = {
                { type = "dropdown", label = "Trinket Anchor",
                  values = { left = "Left", right = "Right", top = "Top", bottom = "Bottom", center = "Center" },
                  order = { "left", "right", "top", "bottom", "center" },
                  get = function() return arena.trinketAnchor end,
                  set = function(v) arena.trinketAnchor = v; Apply() end },
                { type = "slider", label = "Size", min = 16, max = 64, step = 1,
                  get = function() return arena.trinketSize end,
                  set = function(v) arena.trinketSize = v; Apply() end },
                { type = "slider", label = "Text Size", min = 6, max = 32, step = 1,
                  get = function() return arena.trinketTextSize end,
                  set = function(v) arena.trinketTextSize = v; Apply() end },
                { type = "slider", label = "Offset X", min = -100, max = 100, step = 1,
                  get = function() return arena.trinketX end,
                  set = function(v) arena.trinketX = v; Apply() end },
                { type = "slider", label = "Offset Y", min = -100, max = 100, step = 1,
                  get = function() return arena.trinketY end,
                  set = function(v) arena.trinketY = v; Apply() end },
                { type = "toggle", label = "Border",
                  tooltip = "Crop, zoom, border and corners follow the debuffs.",
                  get = function() return arena.trinketBorder ~= false end,
                  set = function(v) arena.trinketBorder = v and true or false; Apply() end },
            },
        })
        row, h = W:DualRow(parent, y,
            { type="toggle", text="Show Spec Icon",
              getValue=function() return arena.showSpec ~= false end,
              setValue=function(v) arena.showSpec = v and true or false; Apply() end },
            { type="toggle", text="Show Role Icon",
              getValue=function() return arena.showRole ~= false end,
              setValue=function(v) arena.showRole = v and true or false; Apply() end }
        );  y = y - h
        EllesmereUI.BuildInlineCog(row._leftRegion, { title = "Spec Icon", rows = {
            Pick("Spec Anchor", "specAnchor", sides, sideOrder),
            Slider("Size", "specSize", 16, 64),
            Slider("Offset X", "specX", -100, 100),
            Slider("Offset Y", "specY", -100, 100),
        } })
        EllesmereUI.BuildInlineCog(row._rightRegion, { title = "Role Icon", rows = {
            Pick("Icon Style", "roleStyle",
                { modern = "Modern", blizzLight = "Modern Light", pixels = "Pixels",
                  modernCircle = "Modern Circle", styled = "Styled", classicCircle = "Classic Circle",
                  classic = "Classic", blizzDefault = "Blizz Default" },
                { "modern", "blizzLight", "pixels", "modernCircle", "styled", "classicCircle",
                  "classic", "blizzDefault" }),
            { type = "toggle", label = "Show on Healers",
              get = function() return arena.roleShowHealer ~= false end,
              set = function(v) arena.roleShowHealer = v and true or false; Apply() end },
            { type = "toggle", label = "Show on Tanks",
              get = function() return arena.roleShowTank ~= false end,
              set = function(v) arena.roleShowTank = v and true or false; Apply() end },
            { type = "toggle", label = "Show on DPS",
              get = function() return arena.roleShowDPS ~= false end,
              set = function(v) arena.roleShowDPS = v and true or false; Apply() end },
            Pick("Position", "roleAnchor", spots, spotOrder),
            Slider("Size", "roleSize", 8, 48),
            Slider("Offset X", "roleX", -100, 100),
            Slider("Offset Y", "roleY", -100, 100),
        } })
    end
    local function AurasChanged()
        ReloadAndUpdate()
        if ns.RefreshBossPreviewDebuffs then ns.RefreshBossPreviewDebuffs() end
    end
    row, h = W:DualRow(parent, y,
        { type="slider", text="Arena Max Buffs", min=1, max=16, step=1,
          getValue=function() return arena.maxBuffs end,
          setValue=function(v) arena.maxBuffs = v; AurasChanged() end },
        { type="slider", text="Arena Max Debuffs", min=1, max=16, step=1,
          getValue=function() return arena.maxDebuffs end,
          setValue=function(v) arena.maxDebuffs = v; AurasChanged() end }
    );  y = y - h
    -- Under Max Buffs: the purge glow and the dispel colors.
    local rows = EllesmereUI.GlowOptions.PopupRows(
        env.UF_PurgeGlowDesc(function() return arena end), "Purgeable Buff Glow")
    rows[1].tooltip = "Marks the enemy buffs you can purge or spellsteal."
    -- A fourth color: by dispel type. The color also borders the
    -- purgeable buffs.
    for _, r in ipairs(rows) do
        if r.type == "multiswatch" then
            r.label = "Glow and Border Color"
            r.swatches[#r.swatches + 1] = {
                tooltip = "By Type: the Dispel Colors set under Raid Frames",
                refreshAlpha = function() return arena.buffPurgeGlowColorMode == "bytype" and 1 or 0.3 end,
                onClick = function()
                    arena.buffPurgeGlowColorMode = "bytype"
                    ReloadAndUpdate(); EllesmereUI:RefreshPage()
                end,
                getValue = function()
                    local raid = EllesmereUI._ModuleNS.EllesmereUIRaidFrames
                    local c = raid and raid.db and raid.db.profile.dispelColorMagic
                    if c then return c.r, c.g, c.b, 1 end
                    return 0.354, 0.396, 0.74, 1
                end }
        end
    end
    EllesmereUI.BuildInlineCog(row._leftRegion, { title = "Arena Buffs", rows = rows })
    -- The last row, on both games.
    local function CarrierRow(top)
        local carrierRow, rowH = W:DualRow(parent, top,
            { type="toggle", text="Show Carrier Icon",
              tooltip="Battlegrounds: shows the flag or orb a carrier holds. The last preview frame shows it.",
              getValue=function() return arena.showCarrier ~= false end,
              setValue=function(v) arena.showCarrier = v and true or false; Apply() end },
            EllesmereUI.BlankRowCfg()
        )
        EllesmereUI.BuildInlineCog(carrierRow._leftRegion, { title = "Carrier Icon", rows = {
            Pick("Anchor", "carrierAnchor", sides, sideOrder),
            Slider("Size", "carrierSize", 12, 64),
            Slider("Offset X", "carrierX", -200, 200),
            Slider("Offset Y", "carrierY", -100, 100),
            { type = "toggle", label = "Team Color",
              tooltip = "A box behind the icon: green for your own team, red for the enemy.",
              get = function() return arena.carrierTeamColor == true end,
              set = function(v) arena.carrierTeamColor = v and true or false; Apply() end },
        } })
        return top - rowH
    end
    if forever then return CarrierRow(y) end

    row, h = W:DualRow(parent, y,
        { type="dropdown", text="Spec Text",
          values={ none="None", spec="Spec", class="Class", specclass="Spec and Class" },
          order={ "none", "spec", "class", "specclass" },
          getValue=function() return arena.specText end,
          setValue=function(v) arena.specText = v; Apply() end },
        CCToggle()
    );  y = y - h
    EllesmereUI.BuildInlineCog(row._leftRegion, { title = "Spec Text", rows = {
        Pick("Position", "specTextAnchor", spots, spotOrder),
        Slider("Size", "specTextSize", 8, 24),
        Slider("Offset X", "specTextX", -100, 100),
        Slider("Offset Y", "specTextY", -100, 100),
        { type = "toggle", label = "Hide Name",
          get = function() return arena.hideName == true end,
          set = function(v) arena.hideName = v and true or false; Apply() end },
    } })
    CCCog(row._rightRegion)
    row, h = W:DualRow(parent, y,
        { type="toggle", text="Show DR Tracker",
          tooltip="The game's diminishing returns icons. Turning this on also turns on the game's setting for them on enemies.",
          getValue=function() return arena.showDR == true end,
          setValue=function(v)
              arena.showDR = v and true or false
              if v then C_CVar.SetCVar("spellDiminishPVPEnemiesEnabled", "1") end
              Apply()
          end },
        { type="toggle", text="Healer Power Bar Only",
          tooltip="Shows the power bar on healers only. The health bar takes its place on everyone else.",
          getValue=function() return arena.healerPowerOnly == true end,
          setValue=function(v) arena.healerPowerOnly = v and true or false; ReloadAndUpdate(); Apply() end }
    );  y = y - h
    EllesmereUI.BuildInlineCog(row._leftRegion, { title = "DR Tracker", rows = {
        Pick("Anchor", "drAnchor", { left = "Left", right = "Right", top = "Top", bottom = "Bottom" },
            { "left", "right", "top", "bottom" }),
        { type = "toggle", label = "Stack Vertically",
          get = function() return arena.drStacked == true end,
          set = function(v) arena.drStacked = v and true or false; Apply() end },
        Slider("Size", "drSize", 14, 48),
        Slider("Offset X", "drX", -200, 200),
        Slider("Offset Y", "drY", -100, 100),
    } })
    return CarrierRow(y)
end
