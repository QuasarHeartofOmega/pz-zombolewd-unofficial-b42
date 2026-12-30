-- Keep ZomboLewd-tied / in-scene Project A-Life shells from being cleaned up by
-- A-Life's population manager.
--
-- When the player walks away (or the shell reaches the streaming window edge),
-- ProjectALife.Population calls SpawnService.dehydrate(uid, reason) which turns
-- the actor dormant and removes the live shell. For a tied NPC that loses the
-- body and the tie; on return a fresh, untied shell is spawned in its place.
--
-- SpawnService.dehydrate() already refuses admin-persistent actors; we extend
-- that to ZomboLewd-tied shells (isSubdued) and to a shell mid-scene (the target
-- of a sex scene is not always marked isSubdued, e.g. the context-menu flows).
--
-- world_save is treated specially: A-Life parks every live shell for saving and
-- immediately rehydrates a NEW shell from the actor record. The tie (isSubdued)
-- is not part of that record, so the rehydrated shell is untied. Before allowing
-- the save-park we therefore refresh the position marker (ZlPutRope) so
-- ZomboLewdSubduedPersistence can re-tie the fresh shell from the save store.

local FORCED_REASONS = {
    admin_purge = true,
    scene_atomic_rollback = true,
}

local loggedRefusal = {}

local okZH, ZombieHandler = pcall(require, "ZomboLewd/ZomboLewdZombieHandler")
-- u7 (problem 11): the scene-lease marker is read through the shared pure
-- predicate (SH/ZLCompat.sceneLeaseHeld) and WRITTEN by the shared core
-- (ZLCore.startScene/endScene), so the flag exists in modData in every world
-- — MP server, dedicated, and SP — not only behind the client-only global.
local okZLC, ZLCompat = pcall(require, "ZomboLewd/ZLCompat")

--- Whether this shell must not be unloaded. Both the synced variable and the
--- persistent modData are checked, because depending on the state (A-Life
--- reclaim, save round-trip) only one of them may be visible.
local function shellIsProtected(shell)
    if shell == nil then return false end
    if type(shell.getVariableBoolean) == "function" then
        local okSub, subdued = pcall(shell.getVariableBoolean, shell, "isSubdued")
        if okSub and subdued == true then return true end
        local okScene, inScene = pcall(shell.getVariableBoolean, shell, "AnimInProgress")
        if okScene and inScene == true then return true end
    end
    if type(shell.getModData) == "function" then
        local ok, md = pcall(shell.getModData, shell)
        if ok and type(md) == "table" then
            if md.isSubdued == true then return true end
            -- u6: server-side scene lease marker. _G.ZomboLewdProjectAlife is
            -- client-only, so on a dedicated server this is the isHeld guard.
            -- u7: same predicate shared with ZLCore (SH/ZLCompat.sceneLeaseHeld),
            -- the modData flag is written via the core in every world.
            if okZLC and ZLCompat and ZLCompat.sceneLeaseHeld(md) then return true end
        end
    end
    -- u4: a shell leased by a running ZomboLewd scene must not be dehydrated
    -- either - the lease lives on the object (Compat._held), not on isSubdued.
    local Compat = _G.ZomboLewdProjectAlife
    if type(Compat) == "table" and type(Compat.isHeld) == "function" then
        local okHeld, held = pcall(Compat.isHeld, shell)
        if okHeld and held == true then return true end
    end
    return false
end

local function bindingShell(uid)
    local root = _G.ProjectALife
    local watchdog = root and root.Watchdog
    local binding = watchdog and watchdog.bindings and watchdog.bindings[uid]
    return binding and binding.shell or nil
end

local function install()
    local root = _G.ProjectALife
    local service = root and root.SpawnService
    if type(service) ~= "table" or type(service.dehydrate) ~= "function" then return false end
    if service.zomboLewdTieHooked then return true end
    local original = service.dehydrate
    service.dehydrate = function(uid, reason)
        local shell = bindingShell(uid)
        if shellIsProtected(shell) then
            if reason == "world_save" then
                -- Refresh the tie marker at the exact square that A-Life will
                -- store/rehydrate, so the post-save restore pass finds it.
                if okZH and ZombieHandler
                        and type(ZombieHandler.ZlPutRope) == "function" then
                    pcall(ZombieHandler.ZlPutRope, shell)
                end
            elseif not FORCED_REASONS[reason] then
                if not loggedRefusal[uid] then
                    loggedRefusal[uid] = true
                    DebugLog.log(string.format(
                        "[Zombolewd] A-Life dehydrate refused for tied/in-scene shell %s (%s)",
                        tostring(uid), tostring(reason)))
                end
                return false, "zombolewd_tied"
            end
        end
        return original(uid, reason)
    end
    service.zomboLewdTieHooked = true
    DebugLog.log("[Zombolewd] A-Life tie protection installed")
    return true
end

if type(getActivatedMods) == "function" and getActivatedMods():contains("ProjectALifeNPCs") then
    install()
    Events.OnGameStart.Add(install)
    Events.OnInitGlobalModData.Add(function() install() end)
    -- Retry until A-Life's SpawnService exists (load order is not guaranteed).
    local function retry()
        if install() then Events.OnTick.Remove(retry) end
    end
    Events.OnTick.Add(retry)
end
