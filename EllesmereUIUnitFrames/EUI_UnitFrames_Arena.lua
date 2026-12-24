if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_UnitFrames_Arena.lua
--
--  Arena enemy frames (arena1-3), opt-in (db.profile.arena.enabled). They are
--  boss frames on other units: same styling and settings, listed in ns.frames
--  so reloads cover them. Position, spacing, trinket, spec icon, aura counts and
--  the purge glow are their own.
--
--  Trinket cooldowns, enemy specs and diminishing returns are secret to
--  addons. The trinket and the DR tray are Blizzard's own frames
--  (CompactArenaFrame's CcRemoverFrame and SpellDiminishStatusTray) moved onto
--  ours; spec and role are written by Blizzard's UnitFrameUtil helper. The CC
--  icon is an AuraKit container (Blizzard's DebuffFrame cannot move: it calls
--  into its parent).
--
--  Each slot also has a placeholder under its unit frame, laid out like it: it
--  shows the opponent before the gates open, and again while the unit is out
--  of sight.
-------------------------------------------------------------------------------
local _, ns = ...

local I = ns._internals
local frames = I.frames
local db
I.dbSetters[#I.dbSetters + 1] = function(v) db = v end

local COUNT = 3
local spawned = false
-- Per Blizzard trinket frame: our anchor state (never written onto the frame).
local trinkets = setmetatable({}, { __mode = "k" })
local hiddenHolder
-- Per Blizzard DR tray, like trinkets. ccIcons: our containers by slot.
local trays = setmetatable({}, { __mode = "k" })
local ccIcons, previewCC, previewDR = {}, {}, {}
-- Our border and corners on Blizzard's pooled DR icons.
local drLooks = setmetatable({}, { __mode = "k" })
-- Per slot: spec/role on the unit frame, the preview trinket, the placeholder.
local decor, previewTrinkets, placeholders = {}, {}, {}
-- Name texts hidden by the Hide Name option.
local hiddenNames = setmetatable({}, { __mode = "k" })

local PREVIEW_TRINKET = "Interface\\Icons\\INV_Jewelry_TrinketPVP_01"
local PREVIEW_CC = "Interface\\Icons\\Spell_Nature_Polymorph"
local PREVIEW_DR = { "Interface\\Icons\\Spell_Frost_FrostNova", "Interface\\Icons\\Ability_CheapShot" }
local CC_STYLE = "ufArenaCC"
local ROLE_MEDIA = "Interface\\AddOns\\EllesmereUI\\media\\icons\\roles\\"
-- The Raid Frames role icon sets (that module may be disabled, so no sharing).
local ROLE_STYLES = {
    modern = { TANK = ROLE_MEDIA .. "tank-modern.png", HEALER = ROLE_MEDIA .. "healer-modern.png", DAMAGER = ROLE_MEDIA .. "dps-modern.png" },
    blizzLight = { TANK = ROLE_MEDIA .. "tank.png", HEALER = ROLE_MEDIA .. "healer.png", DAMAGER = ROLE_MEDIA .. "dps.png" },
    pixels = { TANK = ROLE_MEDIA .. "pixels-tank.tga", HEALER = ROLE_MEDIA .. "pixels-healer.tga", DAMAGER = ROLE_MEDIA .. "pixels-dps.tga" },
    modernCircle = { TANK = "UI-LFG-RoleIcon-Tank", HEALER = "UI-LFG-RoleIcon-Healer", DAMAGER = "UI-LFG-RoleIcon-DPS" },
    styled = { TANK = "UI-LFG-RoleIcon-Tank-Background", HEALER = "UI-LFG-RoleIcon-Healer-Background", DAMAGER = "UI-LFG-RoleIcon-DPS-Background" },
    classicCircle = { TANK = "UI-LFG-RoleIcon-Tank-Micro-GroupFinder", HEALER = "UI-LFG-RoleIcon-Healer-Micro-GroupFinder", DAMAGER = "UI-LFG-RoleIcon-DPS-Micro-GroupFinder" },
    classic = { TANK = "roleicon-tiny-tank", HEALER = "roleicon-tiny-healer", DAMAGER = "roleicon-tiny-dps" },
    blizzDefault = { TANK = "GM-icon-role-tank", HEALER = "GM-icon-role-healer", DAMAGER = "GM-icon-role-dps" },
}

-- The made-up opponents of the options preview.
ns.UF_ArenaPreview = {
    { name = "Anduin", class = "PRIEST", className = "Priest", spec = "Holy", role = "HEALER", icon = "Interface\\Icons\\Spell_Holy_GuardianSpirit" },
    { name = "Jaina", class = "MAGE", className = "Mage", spec = "Frost", role = "DAMAGER", icon = "Interface\\Icons\\Spell_Frost_FrostBolt02" },
    { name = "Varian", class = "WARRIOR", className = "Warrior", spec = "Protection", role = "TANK", icon = "Interface\\Icons\\Ability_Warrior_DefensiveStance" },
}

local function InPreview()
    return ns._bossPreviewActive and ns._previewKind == "arena"
end

-- The number of opponents whose spec the game knows, 0 outside arena.
local function OpponentCount()
    if not (C_PvP.IsMatchConsideredArena() and (C_PvP.IsMatchActive() or C_PvP.IsMatchComplete())) then
        return 0
    end
    return GetNumArenaOpponentSpecs() or 0
end

local function Position()
    local first = frames.arena1
    if not first then return end
    if InCombatLockdown() then
        ns.CombatQueue.Defer("ArenaFramesPosition", Position)
        return
    end
    local anchored = EllesmereUI.IsUnlockAnchored and EllesmereUI.IsUnlockAnchored("arena")
    local pos = db.profile.positions.arena
    if pos and not (anchored and first:GetLeft()) then
        first:ClearAllPoints()
        first:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, ns.UF_ScaledOffsets(first, pos.x, pos.y))
    end
    local spacing = db.profile.arena.stackSpacing
    for i = 2, COUNT do
        local frame = frames["arena" .. i]
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", frames["arena" .. (i - 1)], "TOPLEFT", 0, -spacing)
    end
end
ns.UF_PositionArenaFrames = Position

-------------------------------------------------------------------------------
--  Icons (trinket and spec): their own size and place, the debuffs' look.
-------------------------------------------------------------------------------
local function AnchorIcon(icon, owner, anchor, x, y)
    icon:ClearAllPoints()
    if anchor == "left" then
        icon:SetPoint("RIGHT", owner, "LEFT", x - 2, y)
    elseif anchor == "top" then
        icon:SetPoint("BOTTOM", owner, "TOP", x, y + 2)
    elseif anchor == "bottom" then
        icon:SetPoint("TOP", owner, "BOTTOM", x, y - 2)
    elseif anchor == "center" then
        icon:SetPoint("CENTER", owner, "CENTER", x, y)
    else
        icon:SetPoint("LEFT", owner, "RIGHT", x + 2, y)
    end
end

-- look = { border = frame above the art, round = corner state }
local function NewLook(icon)
    local border = CreateFrame("Frame", nil, icon)
    border:SetAllPoints(icon)
    border:SetFrameLevel(icon:GetFrameLevel() + 3)
    return { border = border, round = {} }
end

-- Crop, zoom, border and corner radius as the debuffs have them.
local function StyleIcon(icon, tex, cooldown, look, size, bordered)
    local s = db.profile.boss
    local cropped = s.debuffCropIcons == true
    local h = ns.GetAuraCropHeight(cropped, size, s.debuffCropPercent)
    local stock = ns.UF_Blizz and ns.UF_Blizz()
    icon:SetSize(size, h)
    local tc = ns.UF_CropCoords(cropped, size, h, stock and 0 or s.debuffIconZoom)
    tex:SetTexCoord(tc[1], tc[2], tc[3], tc[4])

    local borderSize = s.auraBorderSize or 1
    local texture = s.auraBorderTexture or "solid"
    bordered = bordered and not stock and borderSize > 0
    look.border:SetShown(bordered)
    if bordered then
        EllesmereUI.ApplyBorderStyle(look.border, borderSize,
            s.auraBorderR or 0, s.auraBorderG or 0, s.auraBorderB or 0, s.auraBorderA or 1,
            texture, s.auraBorderTextureOffset, s.auraBorderTextureOffsetY,
            s.auraBorderTextureShiftX, s.auraBorderTextureShiftY, "unitframes", borderSize, nil,
            EllesmereUI.BorderPx(s.auraBorderSizePx, borderSize, texture))
    end
    local radius = bordered and s.auraBorderCornerRadius or 0
    if radius > 0 and texture ~= "" and not EllesmereUI.RoundedStyleOK(texture) then radius = 0 end
    if radius > 0 or (look.round.auraRound and look.round.auraRound.on) then
        EllesmereUI.RoundAuraCorners(icon, look.round, tex, cooldown, look.border, radius, size, h, texture)
    end
end

-- A plain icon of our own (spec icon, preview trinket).
local function NewIcon(parent)
    local icon = CreateFrame("Frame", nil, parent)
    icon.tex = icon:CreateTexture(nil, "ARTWORK")
    icon.tex:SetAllPoints(icon)
    icon.look = NewLook(icon)
    return icon
end

-- Spec icon, role icon and spec text over a unit frame or a placeholder.
local function NewDecor(host)
    local d = { spec = NewIcon(host) }
    local over = CreateFrame("Frame", nil, host)
    over:SetAllPoints(host)
    d.over = over
    d.role = over:CreateTexture(nil, "OVERLAY")
    d.specText = over:CreateFontString(nil, "OVERLAY")
    return d
end

local FRAME_POINTS = {
    topleft = "TOPLEFT", top = "TOP", topright = "TOPRIGHT",
    left = "LEFT", center = "CENTER", right = "RIGHT",
    bottomleft = "BOTTOMLEFT", bottom = "BOTTOM", bottomright = "BOTTOMRIGHT",
}

-- The frame's name text, wherever the boss settings put it.
local function NameText(frame)
    local s = db.profile.boss
    if (s.leftTextContent or "name") == "name" then return frame.LeftText end
    if (s.rightTextContent or "perhp") == "name" then return frame.RightText end
    if s.centerTextContent == "name" then return frame.CenterText end
end

-- One string for spec, class or both, so it centers as a whole.
local function LayoutSpecText(d, host)
    local s = db.profile.arena
    local fs = d.specText
    local point = FRAME_POINTS[s.specTextAnchor] or "CENTER"
    local inset = point:find("LEFT") and 4 or point:find("RIGHT") and -4 or 0
    fs:SetFont(EllesmereUI.GetFontPath("unitFrames") or "Fonts\\FRIZQT__.TTF", s.specTextSize, "OUTLINE")
    fs:ClearAllPoints()
    fs:SetPoint(point, host, point, s.specTextX + inset, s.specTextY)
    fs:SetShown(s.specText ~= "none")
end

-- The values are secret in arena: they go straight into the font string.
local function WriteSpecText(fs, mode, spec, class)
    if mode == "spec" then
        fs:SetText(spec)
    elseif mode == "class" then
        fs:SetText(class)
    elseif mode == "specclass" then
        fs:SetFormattedText("%s %s", spec, class)
    end
end

-- The role icon art per role; 0 (no texture) for a role the user leaves out.
local function RoleArt()
    local s = db.profile.arena
    local style = ROLE_STYLES[s.roleStyle] or ROLE_STYLES.modern
    return {
        TANK = s.roleShowTank ~= false and style.TANK or 0,
        HEALER = s.roleShowHealer ~= false and style.HEALER or 0,
        DAMAGER = s.roleShowDPS ~= false and style.DAMAGER or 0,
    }
end

-- Draws a slot's spec, role and spec text. In arena the values are secret and
-- Blizzard's helper writes them; the preview writes made-up ones.
local function Dress(d, host, i, preview, extra)
    local s = db.profile.arena
    local showSpec, showRole = s.showSpec ~= false, s.showRole ~= false
    local level = host:GetFrameLevel()
    d.spec:SetFrameLevel(level + 25)
    d.over:SetFrameLevel(level + 27)

    d.spec:SetShown(showSpec)
    if showSpec then
        StyleIcon(d.spec, d.spec.tex, nil, d.spec.look, s.specSize, true)
        AnchorIcon(d.spec, host, s.specAnchor, s.specX, s.specY)
    end

    local roles = RoleArt()
    d.role:ClearAllPoints()
    d.role:SetPoint("CENTER", host, FRAME_POINTS[s.roleAnchor] or "TOPLEFT", s.roleX, s.roleY)
    d.role:SetSize(s.roleSize, s.roleSize)
    if not showRole then d.role:Hide() end

    LayoutSpecText(d, host)

    if preview then
        local fake = ns.UF_ArenaPreview[i]
        d.spec.tex:SetTexture(fake.icon)
        local art = roles[fake.role]
        if showRole and art ~= 0 then
            if art:find("\\") then
                d.role:SetTexture(art)
                d.role:SetTexCoord(0, 1, 0, 1)
            else
                d.role:SetAtlas(art)
            end
            d.role:Show()
        else
            d.role:Hide()
        end
        WriteSpecText(d.specText, s.specText, fake.spec, fake.className)
        return
    end
    local paint = UnitFrameUtil and UnitFrameUtil.UpdateArenaOpponentSpecDisplay
    if not paint then return end
    paint({
        specPortrait = d.spec.tex,
        roleIcon = showRole and d.role or nil,
        specNameText = extra and extra.name,
        barTexture = extra and extra.bar,
    }, i, roles)
    -- The helper sets its own icon size.
    d.role:SetSize(s.roleSize, s.roleSize)

    local info = UnitFrameUtil.GetArenaOpponentSpecDisplayInfo
    if s.specText ~= "none" and info then
        local v = info(i)
        WriteSpecText(d.specText, s.specText, v.specName, v.className)
    end
end

local function UpdateDecor(i)
    local s = db.profile.arena
    local owner = frames["arena" .. i]
    local preview = InPreview()
    local live = preview or i <= OpponentCount()
    local d = decor[i]
    if not d then
        if not live then return end
        d = NewDecor(owner)
        decor[i] = d
    end
    d.spec:SetShown(live)
    d.over:SetShown(live)
    if live then Dress(d, owner, i, preview) end

    local hide = live and s.hideName == true
    local name = NameText(owner)
    if name and hide then
        hiddenNames[name] = true
        name:SetAlpha(0)
    elseif name and hiddenNames[name] then
        hiddenNames[name] = nil
        name:SetAlpha(1)
    end
end

-------------------------------------------------------------------------------
--  Trinket
-------------------------------------------------------------------------------
local function LayoutTrinket(icon, owner, tex, cooldown, look)
    local s = db.profile.arena
    icon:SetFrameLevel(owner:GetFrameLevel() + 25)
    StyleIcon(icon, tex, cooldown, look, s.trinketSize, s.trinketBorder ~= false)
    AnchorIcon(icon, owner, s.trinketAnchor, s.trinketX, s.trinketY)
end

-------------------------------------------------------------------------------
--  Placeholders: the unit frame's layout, read from its (hidden) pieces.
-------------------------------------------------------------------------------
local function NewPlaceholder(i)
    local owner = frames["arena" .. i]
    local p = CreateFrame("Frame", nil, UIParent)
    p:SetFrameStrata(owner:GetFrameStrata())
    p:SetFrameLevel(owner:GetFrameLevel())
    p:SetAllPoints(owner)
    p:Hide()
    local bg = p:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(owner.Health)
    bg:SetColorTexture(0.05, 0.05, 0.05, 0.85)
    p.bar = p:CreateTexture(nil, "BORDER")
    p.bar:SetAllPoints(owner.Health)
    p.power = p:CreateTexture(nil, "BORDER")
    p.power:SetColorTexture(0.15, 0.15, 0.15, 0.9)
    p.portrait = p:CreateTexture(nil, "BORDER")
    p.border = CreateFrame("Frame", nil, p)
    p.border:SetAllPoints(p)
    p.border:SetFrameLevel(p:GetFrameLevel() + 10)
    local text = CreateFrame("Frame", nil, p)
    text:SetAllPoints(p)
    text:SetFrameLevel(p:GetFrameLevel() + 14)
    p.name = text:CreateFontString(nil, "OVERLAY")
    p.health = text:CreateFontString(nil, "OVERLAY")
    p.trinket = NewIcon(p)
    p.trinket.tex:SetTexture(PREVIEW_TRINKET)
    p.decor = NewDecor(p)
    -- The unit frame covers the slot whenever the game shows it.
    owner:HookScript("OnShow", function() p:Hide() end)
    owner:HookScript("OnHide", function() p:SetShown(i <= OpponentCount()) end)
    placeholders[i] = p
    return p
end

-- Puts a placeholder text where the unit frame's text of the same job sits.
local function MirrorText(fs, source)
    fs:SetShown(source ~= nil)
    if not source then return end
    local font, size, flags = source:GetFont()
    fs:SetFont(font or "Fonts\\FRIZQT__.TTF", size or 12, flags or "")
    local point = source:GetJustifyH()
    fs:ClearAllPoints()
    fs:SetPoint(point, source, point)
end

local function HealthText(frame)
    local s = db.profile.boss
    if (s.rightTextContent or "perhp") == "perhp" then return frame.RightText end
    if s.leftTextContent == "perhp" then return frame.LeftText end
    if s.centerTextContent == "perhp" then return frame.CenterText end
    if s.extraTextContent == "perhp" then return frame.ExtraText end
end

local function LayoutPlaceholder(p, owner)
    local s = db.profile.boss
    local fill = owner.Health:GetStatusBarTexture()
    p.bar:SetTexture(fill and fill:GetTexture() or "Interface\\Buttons\\WHITE8x8")

    local power = owner.Power
    -- From the setting: the engine may hide the bar while there is no unit.
    p.power:SetShown(power ~= nil and ns.UF_PowerPos(s) ~= "none")
    if power then p.power:SetAllPoints(power) end

    local portrait = owner.Portrait and owner.Portrait.backdrop
    p.portrait:SetShown(portrait ~= nil and portrait:IsShown())
    if portrait then p.portrait:SetAllPoints(portrait) end

    local source = ns.UF_BossBorderSettings()
    local size = s.borderSizeOverride or source.borderSize or 1
    local color = source.borderColor or { r = 0, g = 0, b = 0 }
    local texture = source.borderTexture or "solid"
    local x, y = ns.UF_BorderOffsets("boss", s, source)
    p.border:SetShown(size > 0)
    if owner.unifiedBorder then p.border:SetFrameLevel(owner.unifiedBorder:GetFrameLevel()) end
    EllesmereUI.ApplyBorderStyle(p.border, size, color.r, color.g, color.b, source.borderAlpha or 1,
        texture, x, y, source.borderTextureShiftX, source.borderTextureShiftY, "unitframes", size, nil,
        EllesmereUI.BorderPx(source.borderSizePx, size, texture))
    if source.borderGradientEnabled then
        ns.UF_ApplyBorderGradient(p.border, source, owner.unit or "boss1", p)
    end
end

local function UpdatePlaceholder(i)
    local owner = frames["arena" .. i]
    local p = placeholders[i] or NewPlaceholder(i)
    p:SetShown(i <= OpponentCount() and not owner:IsShown())
    if i > OpponentCount() then return end
    local s = db.profile.arena
    -- Faded once the match runs: the opponent is out of sight, not waiting.
    -- Health and trinket are unknown by then, so only prep shows them.
    local waiting = C_PvP.GetActiveMatchState() ~= Enum.PvPMatchState.Engaged
    p:SetAlpha(waiting and 1 or 0.55)
    LayoutPlaceholder(p, owner)

    -- Without a spec text, the spec stands where the player's name will be.
    local nameSource = s.specText == "none" and s.hideName ~= true and NameText(owner) or nil
    MirrorText(p.name, nameSource)
    local healthSource = waiting and HealthText(owner) or nil
    MirrorText(p.health, healthSource)
    if healthSource then p.health:SetText("100%") end

    p.trinket:SetShown(waiting and s.showTrinket ~= false)
    LayoutTrinket(p.trinket, p, p.trinket.tex, nil, p.trinket.look)

    Dress(p.decor, p, i, false, { name = nameSource and p.name, bar = p.bar })
    local paint = UnitFrameUtil and UnitFrameUtil.UpdateArenaOpponentSpecDisplay
    if paint and p.portrait:IsShown() then paint({ specPortrait = p.portrait }, i) end
end

local function UpdateSpecs()
    for i = 1, COUNT do
        UpdateDecor(i)
        UpdatePlaceholder(i)
    end
end

-- Blizzard's trinket frame on ours.
local function PlaceTrinket(icon)
    local t = trinkets[icon]
    if not t or t.placing then return end
    t.placing = true
    if db.profile.arena.showTrinket == false then
        icon:SetParent(hiddenHolder)
    else
        icon:SetParent(t.owner)
        LayoutTrinket(icon, t.owner, icon.Icon, icon.Cooldown, t.look)
    end
    t.placing = false
end

-- The game has no trinket to show outside arena, so the preview draws its own.
local function UpdatePreviewTrinkets()
    local show = InPreview() and db.profile.arena.showTrinket ~= false
    for i = 1, COUNT do
        local owner = frames["arena" .. i]
        local icon = previewTrinkets[i]
        if not icon and show then
            icon = NewIcon(owner)
            icon.tex:SetTexture(PREVIEW_TRINKET)
            previewTrinkets[i] = icon
        end
        if icon then
            LayoutTrinket(icon, owner, icon.tex, nil, icon.look)
            icon:SetShown(show)
        end
    end
end

-------------------------------------------------------------------------------
--  CC icon and DR tracker
-------------------------------------------------------------------------------
local function AnchorCC(region, owner)
    local s = db.profile.arena
    AnchorIcon(region, owner, s.ccAnchor, s.ccX, s.ccY)
end

-- The longest crowd control on the opponent, drawn by the game's aura engine.
-- Built the first time the option is on.
local function UpdateCC()
    local s = db.profile.arena
    local AK = EllesmereUI.AuraKit
    if not (s.showCC or ccIcons[1]) then return end
    local owner = frames.arena1
    AK.styles[CC_STYLE] = ns.UF_ArenaCCStyle("arena1", owner, s.ccSize)
    for i = 1, COUNT do
        owner = frames["arena" .. i]
        local c = ccIcons[i]
        if not c then
            c = AK.CreateContainerShell(owner, {
                point = { "CENTER", owner, "CENTER" },
                layout = { anchorPoint = "CENTER" },
            })
            c:SetFrameLevel(owner:GetFrameLevel() + 30)
            AK.AddGroupToContainer(c, {
                key = "cc", filter = { "HARMFUL", "CROWD_CONTROL" },
                maxFrameCount = 1, style = CC_STYLE,
            })
            AK.FinishContainer(c, "arena" .. i)
            ccIcons[i] = c
        end
        AnchorCC(c, owner)
        c:SetShown(s.showCC == true)
    end
    AK.RestyleSoon(CC_STYLE)
end

-- The DR icons take the other icons' look; run after the tray adds or moves one.
local function StyleDR(tray)
    local s = db.profile.arena
    if s.showDR ~= true then return end
    for _, item in pairs(tray.activeItemForCategory) do
        local look = drLooks[item]
        if not look then
            look = NewLook(item)
            drLooks[item] = look
        end
        StyleIcon(item, item.Icon, item.Cooldown, look, s.drSize, true)
        item.ImmunityIndicator:SetFrameLevel(look.border:GetFrameLevel() + 1)
    end
end

local function PlaceDR(tray)
    local t = trays[tray]
    if not t or t.placing then return end
    t.placing = true
    local s = db.profile.arena
    if s.showDR ~= true then
        tray:SetParent(hiddenHolder)
    else
        tray:SetParent(t.owner)
        tray:SetFrameLevel(t.owner:GetFrameLevel() + 25)
        AnchorIcon(tray, t.owner, s.drAnchor, s.drX, s.drY)
        StyleDR(tray)
    end
    t.placing = false
end

-- Outside arena there is no crowd control to show, so the preview draws its own.
local function UpdatePreviewCC()
    local s = db.profile.arena
    for i = 1, COUNT do
        local owner = frames["arena" .. i]
        local cc = previewCC[i]
        local show = InPreview() and s.showCC == true
        if not cc and show then
            cc = NewIcon(owner)
            cc.tex:SetTexture(PREVIEW_CC)
            previewCC[i] = cc
        end
        if cc then
            cc:SetFrameLevel(owner:GetFrameLevel() + 30)
            StyleIcon(cc, cc.tex, nil, cc.look, s.ccSize, true)
            AnchorCC(cc, owner)
            cc:SetShown(show)
        end

        local dr = previewDR[i]
        show = InPreview() and s.showDR == true
        if not dr and show then
            dr = CreateFrame("Frame", nil, owner)
            for n = 1, #PREVIEW_DR do
                dr[n] = NewIcon(dr)
                dr[n].tex:SetTexture(PREVIEW_DR[n])
            end
            previewDR[i] = dr
        end
        if dr then
            dr:SetFrameLevel(owner:GetFrameLevel() + 25)
            local width, height = 0, 0
            for n = 1, #PREVIEW_DR do
                local icon = dr[n]
                StyleIcon(icon, icon.tex, nil, icon.look, s.drSize, true)
                icon:ClearAllPoints()
                icon:SetPoint("LEFT", dr, "LEFT", width, 0)
                width = width + s.drSize + 2
                height = icon:GetHeight()
            end
            dr:SetSize(width - 2, height)
            AnchorIcon(dr, owner, s.drAnchor, s.drX, s.drY)
            dr:SetShown(show)
        end
    end
end

-------------------------------------------------------------------------------
--  Blizzard's arena frames
-------------------------------------------------------------------------------
-- Hidden by parent only: its events must stay, they feed the trinkets. The
-- game parents it back when it lays its frames out, hence the hook below.
local function KeepHidden()
    local blizz = CompactArenaFrame
    if blizz:GetParent() == hiddenHolder then return end
    if InCombatLockdown() then
        ns.CombatQueue.Defer("ArenaFramesHide", KeepHidden)
        return
    end
    blizz:SetParent(hiddenHolder)
end

local blizzHooked
local function AdoptBlizzard()
    local blizz = CompactArenaFrame
    local members = blizz and blizz.memberUnitFrames
    if not members then return end
    if InCombatLockdown() then
        ns.CombatQueue.Defer("ArenaFramesTrinket", AdoptBlizzard)
        return
    end
    if not blizzHooked then
        blizzHooked = true
        hooksecurefunc(blizz, "SetParent", KeepHidden)
    end
    KeepHidden()
    for i = 1, COUNT do
        local icon = members[i] and members[i].CcRemoverFrame
        if icon and not trinkets[icon] then
            trinkets[icon] = { owner = frames["arena" .. i], look = NewLook(icon) }
            -- Blizzard's layout pass re-anchors it to its own frame.
            hooksecurefunc(icon, "SetPoint", PlaceTrinket)
        end
        if icon then PlaceTrinket(icon) end

        -- Left on Blizzard's (hidden) frame until the option is first on.
        local tray = members[i] and members[i].SpellDiminishStatusTray
        if tray and not trays[tray] then
            trays[tray] = { owner = frames["arena" .. i] }
            hooksecurefunc(tray, "SetPoint", PlaceDR)
            hooksecurefunc(tray, "UpdateTrayItemAnchoring", StyleDR)
        end
        if tray and db.profile.arena.showDR then PlaceDR(tray) end
    end
end

-------------------------------------------------------------------------------
--  Updates
-------------------------------------------------------------------------------
-- Options setters, the preview toggle and nothing else.
function ns.UF_ApplyArenaSettings()
    if not spawned then return end
    Position()
    for icon in pairs(trinkets) do PlaceTrinket(icon) end
    for tray in pairs(trays) do PlaceDR(tray) end
    UpdateCC()
    UpdatePreviewTrinkets()
    UpdatePreviewCC()
    UpdateSpecs()
end

local function OnEvent(_, event)
    if event == "ARENA_OPPONENT_UPDATE" then
        for i = 1, COUNT do
            local unit = "arena" .. i
            local frame = frames[unit]
            if frame:IsShown() then
                ns.Engine.RepaintAll(frame, "UnitChanged")
                if ns.UF_RefreshAuraUnit then ns.UF_RefreshAuraUnit(unit) end
                if ccIcons[i] then ccIcons[i]:UpdateAllAuras() end
            end
        end
        ns.UpdateBossTargetBorders()
    end
    UpdateSpecs()
end

function ns.UF_SpawnArenaFrames(setupMenu)
    if spawned or not db.profile.arena.enabled then return end
    spawned = true
    for i = 1, COUNT do
        local unit = "arena" .. i
        local frame = ns.Engine.SpawnUnitFrame(unit, "EllesmereUIUnitFrames_Arena" .. i)
        I.StyleBossFrame(frame, unit)
        ns.UF_AttachEngineFrame(frame, unit)
        frames[unit] = frame
        setupMenu(frame, unit)
    end
    Position()
    UpdateCC()

    hiddenHolder = CreateFrame("Frame")
    hiddenHolder:Hide()
    if CompactArenaFrame then
        AdoptBlizzard()
    elseif CompactArenaFrame_Generate then
        hooksecurefunc("CompactArenaFrame_Generate", function()
            C_Timer.After(0, AdoptBlizzard)
        end)
    end

    local watcher = CreateFrame("Frame")
    watcher:RegisterEvent("ARENA_OPPONENT_UPDATE")
    watcher:RegisterEvent("ARENA_PREP_OPPONENT_SPECIALIZATIONS")
    watcher:RegisterEvent("PVP_MATCH_STATE_CHANGED")
    watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
    watcher:SetScript("OnEvent", OnEvent)
    UpdateSpecs()
end
