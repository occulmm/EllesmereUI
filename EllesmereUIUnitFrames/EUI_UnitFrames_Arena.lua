if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_UnitFrames_Arena.lua
--
--  Arena enemy frames (arena1-3), opt-in (db.profile.arena.enabled). Built from
--  the boss frame styling and the frame engine. Kept out of ns.frames, so the
--  reload passes for the other unit frames never touch them.
-------------------------------------------------------------------------------
local _, ns = ...

local I = ns._internals
local db
I.dbSetters[#I.dbSetters + 1] = function(v) db = v end

local arenaFrames = {}

local function Position()
    local first = arenaFrames[1]
    if not first then return end
    if InCombatLockdown() then
        ns.CombatQueue.Defer("ArenaFramesPosition", Position)
        return
    end
    local s = db.profile.arena
    first:ClearAllPoints()
    first:SetPoint("CENTER", UIParent, "CENTER", s.posX, s.posY)
    for i = 2, #arenaFrames do
        arenaFrames[i]:ClearAllPoints()
        arenaFrames[i]:SetPoint("TOPLEFT", arenaFrames[i - 1], "TOPLEFT", 0, -s.stackSpacing)
    end
end
ns.UF_PositionArenaFrames = Position

function ns.UF_SpawnArenaFrames(setupMenu)
    if not db.profile.arena.enabled or arenaFrames[1] then return end
    for i = 1, 3 do
        local unit = "arena" .. i
        local frame = ns.Engine.SpawnUnitFrame(unit, "EllesmereUIUnitFrames_Arena" .. i)
        I.StyleBossFrame(frame, unit)
        ns.UF_AttachEngineFrame(frame, unit)
        frame:SetFrameStrata(db.profile.frameStrata or "MEDIUM")
        setupMenu(frame, unit)
        arenaFrames[i] = frame
    end
    Position()
    if CompactArenaFrame then ns.UF_HideBlizzardFrame(CompactArenaFrame) end

    local watcher = CreateFrame("Frame")
    watcher:RegisterEvent("ARENA_OPPONENT_UPDATE")
    watcher:SetScript("OnEvent", function()
        for i = 1, #arenaFrames do
            local frame = arenaFrames[i]
            if frame:IsShown() then ns.Engine.RepaintAll(frame, "UnitChanged") end
        end
    end)
end
