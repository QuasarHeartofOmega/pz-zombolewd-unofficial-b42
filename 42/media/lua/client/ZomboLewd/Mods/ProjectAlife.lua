-- ZomboLewd <-> Project A-Life NPCs compatibility.
--
-- ProjectALife takes ownership of some zombies/shells and, when it does, resets
-- their persistent outfit id (setPersistentOutfitID(0, true)), disables random
-- dressing and clears the human visual (ALifeAnimationClient.lua:361-365,
-- ALifeProfileHydrator.lua:1769-1774).
--
-- GetZombieID() is derived from getPersistentOutfitID(), which becomes unstable
-- for owned zombies. Give owned zombies a stable id stored in their modData so
-- any caller of GetZombieID() gets a consistent value.
if getActivatedMods():contains("ProjectALifeNPCs") and type(GetZombieID) == "function" then
    local baseGetZombieID = GetZombieID
    local fallbackCounter = 0

    local function getStableZomboLewdId(zombie, modData)
        local uid = modData.zomboLewdUid
        if uid == nil then
            uid = modData.ProjectALifeUID
            if uid == nil then
                fallbackCounter = fallbackCounter + 1
                uid = string.format("zl_%s_%s_%d",
                    tostring(zombie:getOnlineID()), tostring(getTimestampMs()), fallbackCounter)
            end
            modData.zomboLewdUid = uid
        end
        return uid
    end

    function GetZombieID(zombie)
        if zombie == nil or type(zombie.getModData) ~= "function" then
            return baseGetZombieID(zombie)
        end
        local modData = zombie:getModData()
        if modData ~= nil and (modData.ProjectALifeOwned == true or modData.ProjectALifeUID ~= nil) then
            return getStableZomboLewdId(zombie, modData)
        end
        return baseGetZombieID(zombie)
    end
end

--------------------------------------------------------------------------------
-- Animation takeover
--------------------------------------------------------------------------------
-- Project A-Life drives every owned shell (an IsoZombie with modData
-- ProjectALifeOwned/ProjectALifeUID) through ProjectALife.Animations + AIFence,
-- which reapply the shell's bump animation on most ticks. That overwrites
-- ZomboLewd's sex bump, so a scene ends up "running only on the player".
--
-- The one gate A-Life offers is the drag lease: while
-- modData.ProjectALifeDragUntilMs is in the future, Animations.apply/clear
-- refuse to touch that shell (1.5.6: dragLocked :611-615, clear :1869, apply :1927). We use
-- it as a time-boxed hold that we refresh every tick while a ZomboLewd scene
-- runs, then release when the scene ends.

local Compat = ZomboLewdProjectAlife or {}
ZomboLewdProjectAlife = Compat

Compat.HOLD_MS     = 4000
Compat.MAX_HOLD_MS = 300000
Compat._held       = Compat._held or {}

local function nowMs()
    if type(getTimestampMs) == "function" then return getTimestampMs() end
    return math.floor((os.time() or 0) * 1000)
end

--- Whether the shell is currently tied/subdued. Checks both the synced variable
--- and the persistent modData, because A-Life (or a save round-trip) may expose
--- only one of them.
local function isTiedNow(zombie)
    if zombie == nil then return false end
    if type(zombie.getVariableBoolean) == "function" then
        local ok, v = pcall(zombie.getVariableBoolean, zombie, "isSubdued")
        if ok and v == true then return true end
    end
    if type(zombie.getModData) == "function" then
        local ok, md = pcall(zombie.getModData, zombie)
        if ok and type(md) == "table" and md.isSubdued == true then return true end
    end
    return false
end

--- Apply every A-Life "freeze" lease at once:
--  * ProjectALifeDragUntilMs          -> Animations.apply/clear refuse (no re-pose)
--  * ProjectALifeGroundRecoveryUntilMs -> blocksLocomotion() true (Sim.drive cancels
--                                          the path and leaves the shell put)
--  * ProjectALifeDownedUntilMs        -> Fence.heldDown() true (native watchdog will
--                                          not force the shell to stand up)
local function applyLease(md, untilMs)
    md.ProjectALifeDragUntilMs = untilMs
    md.ProjectALifeGroundRecoveryUntilMs = untilMs
    md.ProjectALifeDownedUntilMs = untilMs
end

function Compat.isActive()
    if type(getActivatedMods) ~= "function" then return false end
    local ok, mods = pcall(getActivatedMods)
    if not ok or mods == nil then return false end
    local ok2, has = pcall(function() return mods:contains("ProjectALifeNPCs") end)
    return ok2 and has == true
end

local ACTIVE = Compat.isActive()

--- Dead/corpse-like A-Life body check.
--- A-Life keeps ProjectALifeUID on a dead body (Sim.markCorpse also sets
--- ProjectALifeCorpseOf and clears ProjectALifeOwned). Such a body is still an
--- IsoZombie, but it must never be treated as a living shell or tied/used for a
--- scene. isFakeDead / isReanimatedForGrappleOnly are also corpse states.
--- Only A-Life bodies are affected: ZomboLewd sets force-fake-dead on its own
--- subdued zombies on purpose, and those stay usable.
-- u7 (problem 11, duplicate a): ONE implementation. The predicate body moved to
-- ZLCompat.isDeadShell (pure, unit-tested) with engine flags collected by
-- ZLCore; the server-side copy (old livingAlifeShell in ZomboLewdServerCommands
-- that lacked the Speech.alive check) is deleted, so client/SP/dedicated now
-- compute the same truth. The ACTIVE gate stays here: without the A-Life mod
-- there are no shells at all, and every guard behaves as before.
local okZLCore, ZLCoreMod = pcall(require, "ZomboLewd/ZLCore")
function Compat.isCorpse(zombie)
    if not ACTIVE or zombie == nil then return false end
    local core = (okZLCore and ZLCoreMod ~= nil) and ZLCoreMod or _G.ZLCore
    if core == nil or type(core.isDeadShell) ~= "function" then return false end
    return core.isDeadShell(zombie) == true
end

function Compat.isShell(zombie)
    if not ACTIVE or zombie == nil or type(zombie.getModData) ~= "function" then return false end
    if Compat.isCorpse(zombie) then return false end
    local ok, md = pcall(zombie.getModData, zombie)
    if not ok or type(md) ~= "table" then return false end
    return md.ProjectALifeOwned == true or type(md.ProjectALifeUID) == "string"
end

--- u8 (problem 7): stance живого shell через публичный API A-Life.
-- Аксессор реестра сверен по docs/audit_alife_u4.md §1: ActorRegistry.read(uid).
-- Записи реестра серверные: на MP-клиенте read может вернуть nil — тогда
-- stanceOf=nil и гейт принуждения деградирует до проверки верёвки.
function Compat.stanceOf(shell)
    local root = _G.ProjectALife
    if type(root) ~= "table" or shell == nil then return nil end
    local ok, md = pcall(shell.getModData, shell)
    if not ok or type(md) ~= "table" or md.ProjectALifeUID == nil then return nil end
    local talk = root.Talk
    if type(talk) ~= "table" or type(talk.stance) ~= "function" then return nil end
    local record = nil
    local reg = root.ActorRegistry or root.Registry
    if type(reg) == "table" then
        local getter = reg.read or reg.get or reg.byUid or reg.recordOf
        if type(getter) == "function" then
            local okR, r = pcall(getter, md.ProjectALifeUID)
            if okR then record = r end
        end
    end
    if record == nil then return nil end
    local okS, s = pcall(talk.stance, record, getPlayer())
    if okS then return s end
    return nil
end

local function alifeAnimations()
    local root = _G.ProjectALife
    if type(root) ~= "table" then return nil end
    local anims = root.Animations
    if type(anims) == "table" then return anims end
    return nil
end

--- Stop A-Life's animation for this shell and reserve it for ZomboLewd.
function Compat.hold(zombie)
    if not Compat.isShell(zombie) then return false end
    Compat.installFenceHooks()
    local ok, md = pcall(zombie.getModData, zombie)
    if not ok or type(md) ~= "table" then return false end
    -- clear() is refused while locked, so stop A-Life first, then lock
    local anims = alifeAnimations()
    if anims and type(anims.clear) == "function" then pcall(anims.clear, zombie) end
    md.ProjectALifeHeldBump, md.ProjectALifeHeldAct = nil, nil
    applyLease(md, nowMs() + Compat.HOLD_MS)
    pcall(zombie.setUseless, zombie, true)
    -- Remember whether it was tied BEFORE the scene subdued it for us: only such
    -- shells must stay tied after the scene; a free NPC has to go back to A-Life.
    Compat._held[zombie] = {
        untilMs = nowMs() + Compat.MAX_HOLD_MS,
        wasTied = isTiedNow(zombie),
        scene = true,
        uid = md.ProjectALifeUID,
        gen = md.ProjectALifeGeneration,
        onlineId = zombie.getOnlineID and zombie:getOnlineID() or nil,
    }
    return true
end

--- Whether the shell was already tied when the current scene reserved it.
--- Cleanup paths use this to decide "keep it tied" vs "give it back to A-Life".
function Compat.wasTied(zombie)
    local entry = zombie ~= nil and Compat._held[zombie] or nil
    if entry == nil then return isTiedNow(zombie) end
    return entry.wasTied == true
end

--- u4: whether this zombie object currently holds a ZomboLewd lease (scene or
-- persistent downed hold). Used by the A-Life dehydrate refusal in Tie.lua.
function Compat.isHeld(zombie)
    return zombie ~= nil and Compat._held[zombie] ~= nil
end

--- Mark the ZomboLewd scene as finished for this shell. Must be called by every
--- cleanup path before re-subduing/releasing, so keepDown() may turn a shell
--- into a persistent (permanently downed) hold again.
function Compat.endScene(zombie)
    local entry = zombie ~= nil and Compat._held[zombie] or nil
    if entry ~= nil then entry.scene = nil end
end

--- Keep a TIED (isSubdued) shell frozen until it is untied or dies.
--
-- A-Life's watchdog stands a knocked-down shell back up as soon as it controls
-- it again, so handing a subdued NPC back with release() made it get up and
-- stand motionless while ZomboLewd kept re-subduing it. Use a persistent lease
-- instead: refresh() runs it every tick, and release() (untie / death) ends it.
function Compat.keepDown(zombie)
    if not Compat.isShell(zombie) then return false end
    Compat.installFenceHooks()
    local ok, md = pcall(zombie.getModData, zombie)
    if not ok or type(md) ~= "table" then return false end
    applyLease(md, nowMs() + Compat.HOLD_MS)
    pcall(zombie.setUseless, zombie, true)
    local entry = Compat._held[zombie]
    if entry == nil then
        entry = {
            uid = md.ProjectALifeUID,
            gen = md.ProjectALifeGeneration,
            onlineId = zombie.getOnlineID and zombie:getOnlineID() or nil,
        }
        Compat._held[zombie] = entry
    end
    if entry.scene then
        -- Subdue during scene setup: keep the shell reserved for the scene, but
        -- do NOT make it a persistent downed hold (that would fight the scene).
        entry.untilMs = nowMs() + Compat.MAX_HOLD_MS
        return true
    end
    entry.persistent = true
    entry.bump = nil -- do not re-assert a sex pose; Subdue already set "onback"
    entry.untilMs = nowMs() + Compat.MAX_HOLD_MS
    return true
end

function Compat.refresh(zombie)
    local entry = Compat._held[zombie]
    if entry == nil then return end
    local ok, md = pcall(zombie.getModData, zombie)
    if not ok or type(md) ~= "table" then
        Compat.release(zombie)
        return
    end
    applyLease(md, nowMs() + Compat.HOLD_MS)
    -- keep the shell passive so A-Life behaviours do not grab it mid-scene
    pcall(zombie.setUseless, zombie, true)
    -- While a sex scene is playing we must NOT force the "onback" pose: the scene
    -- owns the bump. Subdue->keepDown also runs during scene setup, so gate the
    -- permanent-down enforcement on the scene marker.
    local inScene = false
    if type(zombie.getVariableBoolean) == "function" then
        local okScene, v = pcall(zombie.getVariableBoolean, zombie, "AnimInProgress")
        inScene = okScene and v == true
    end
    if entry.persistent and not inScene then
        -- A tied shell must stay lying down. A-Life / the native watchdog can
        -- occasionally stand it up (window edge, shell recovery, a missed lease
        -- tick), and the engine then leaves it standing motionless. Re-assert
        -- the whole downed pose every tick; "onback" is a static pose, so this
        -- cannot restart a one-shot scene animation.
        pcall(zombie.setAlwaysKnockedDown, zombie, true)
        pcall(zombie.setKnockedDown, zombie, true)
        if type(zombie.getBumpType) == "function" then
            local okBump, current = pcall(zombie.getBumpType, zombie)
            if okBump and current ~= "onback" then
                pcall(zombie.setBumpType, zombie, "onback")
                if type(zombie.resetModelNextFrame) == "function" then
                    pcall(zombie.resetModelNextFrame, zombie)
                end
            end
        end
    elseif entry.bump ~= nil and type(zombie.getBumpType) == "function" then
        -- A-Life may still clear the bump through a path we cannot lock. Restore
        -- it ONLY when it is genuinely gone: re-setting a running per-scene bump
        -- would restart the one-shot sex animation from frame 0 every tick.
        local okBump, current = pcall(zombie.getBumpType, zombie)
        if okBump and (current == nil or current == "") then
            pcall(zombie.setBumpType, zombie, entry.bump)
        end
    end
end

--- Remember which bump pose the current ZomboLewd scene wants on this shell,
-- so refresh() can restore it if A-Life resets it.
function Compat.setSceneBump(zombie, bump)
    local entry = Compat._held[zombie]
    if entry ~= nil and type(bump) == "string" and bump ~= "" then
        entry.bump = bump
    end
end

--- Give the shell back to A-Life.
function Compat.release(zombie)
    if zombie == nil then return end
    Compat._held[zombie] = nil
    local ok, md = pcall(zombie.getModData, zombie)
    if ok and type(md) == "table" then
        md.ProjectALifeDragUntilMs = nil
        md.ProjectALifeGroundRecoveryUntilMs = nil
        md.ProjectALifeDownedUntilMs = nil
        md.ProjectALifeHeldBump, md.ProjectALifeHeldAct = nil, nil
    end
    local anims = alifeAnimations()
    if anims and type(anims.clear) == "function" then pcall(anims.clear, zombie) end
end

--- Skip A-Life's per-frame Fence.apply() for shells we are holding.
--
-- The drag lease stops Animations.apply/clear, but Fence.apply() still runs
-- every tick and, for a STANDING shell whose bump is not named "ALife*",
-- Fence.cutsReaction() treats our sex bump as a stale bump reaction and calls
-- Fence.exitStandingReaction() -> setBumpDone(true), which kills the scene one
-- tick after it starts (the "twitch"). apply() is the top of that pipeline
-- (it also runs nativeWatchdog), so gating it here removes the whole pass.
local hooksInstalled = false
function Compat.installFenceHooks()
    if hooksInstalled then return end
    local root = _G.ProjectALife
    local fence = type(root) == "table" and root.AIFence or nil
    if type(fence) ~= "table" or type(fence.apply) ~= "function" then return end
    local originalApply = fence.apply
    -- u4: Fence.apply(shell, suppliedData) - forward the pre-read modData marks,
    -- dropping them forced a second getModData per shell per frame (perf5_body_memo).
    fence.apply = function(shell, suppliedData)
        if shell ~= nil and Compat._held[shell] ~= nil then return true end
        return originalApply(shell, suppliedData)
    end
    hooksInstalled = true
end

--- Start a ZomboLewd scene with a shell on THIS client. Used by the talk
-- dialogue server handler (single-player) and by the StartSceneWith command
-- (multiplayer client).
function Compat.startLocalScene(player, zombie, consensual)
    if player == nil or zombie == nil then return false end
    if Compat.isCorpse(zombie) then return false end
    local ok, ZLSexPlay = pcall(require, "ZomboLewd/ZLSexPlay")
    if not ok or ZLSexPlay == nil then return false end
    return ZLSexPlay.playWithZombie(player, zombie, nil, nil, consensual)
end

-- u4: the stored Lua object can leave the world while the shell lives on:
-- server ALifeShellAdapter.scrubShell wipes every modData key with the
-- "ProjectALife" prefix, and recoverShell replaces the object itself. A held
-- object that is gone is rebound to the live one by online id, but ONLY when
-- the uid+generation identity matches (nil==nil covers plain zombies).
local function heldStillInWorld(zombie)
    if zombie == nil then return false end
    local ok, inWorld = pcall(function()
        if type(zombie.isExistInTheWorld) ~= "function" then return true end
        return zombie:isExistInTheWorld() == true
    end)
    if not ok then return true end -- cannot tell; keep the old behaviour
    return inWorld == true
end

local function rebindHeld(zombie, entry)
    if entry.onlineId == nil then return nil end
    local okZH, handler = pcall(require, "ZomboLewd/ZomboLewdZombieHandler")
    if not okZH or type(handler) ~= "table" or type(handler.FindByOnlineId) ~= "function" then return nil end
    local okF, newZombie = pcall(handler.FindByOnlineId, entry.onlineId)
    if not okF or newZombie == nil or newZombie == zombie then return nil end
    local okMd, newMd = pcall(newZombie.getModData, newZombie)
    if not okMd or type(newMd) ~= "table" then return nil end
    local compat = _G.ZLCompat
    if type(compat) ~= "table" or type(compat.sameIdentity) ~= "function" then
        local okReq, mod = pcall(require, "ZomboLewd/ZLCompat")
        if okReq then compat = mod end
    end
    if type(compat) ~= "table" or type(compat.sameIdentity) ~= "function" then return nil end
    if compat.sameIdentity(entry.uid, entry.gen, newMd.ProjectALifeUID, newMd.ProjectALifeGeneration) ~= true then
        return nil
    end
    return newZombie, newMd
end

-- Keep the lease refreshed for every shell that is currently in a scene, and for
-- tied shells until they are untied or die.
local function onTick()
    local rebinds = nil
    for zombie, entry in pairs(Compat._held) do
        if not heldStillInWorld(zombie) then
            -- u4: an expired lease is released, never rebound.
            if not entry.persistent and nowMs() >= (entry.untilMs or 0) then
                Compat.release(zombie)
            else
                -- u4: ONE rebind attempt; no identity match -> release the lease.
                local newZombie, newMd = rebindHeld(zombie, entry)
                if newZombie ~= nil then
                    if rebinds == nil then rebinds = {} end
                    table.insert(rebinds, { old = zombie, new = newZombie, entry = entry, md = newMd })
                else
                    Compat.release(zombie)
                end
            end
        elseif entry.persistent then
            local okDead, dead = pcall(zombie.isDead, zombie)
            local okSub, subdued = pcall(zombie.getVariableBoolean, zombie, "isSubdued")
            if (okDead and dead == true) or Compat.isCorpse(zombie)
                    or (okSub and subdued ~= true) then
                Compat.release(zombie)
            else
                Compat.refresh(zombie)
            end
        elseif nowMs() >= entry.untilMs then
            Compat.release(zombie)
        else
            Compat.refresh(zombie)
        end
    end
    -- u4: rebinds are applied after the traversal (adding keys while iterating
    -- with pairs is undefined in Lua).
    if rebinds ~= nil then
        for _, r in ipairs(rebinds) do
            Compat._held[r.old] = nil
            Compat._held[r.new] = r.entry
            r.entry.untilMs = nowMs() + Compat.MAX_HOLD_MS
            applyLease(r.md, nowMs() + Compat.HOLD_MS)
            pcall(r.new.setUseless, r.new, true)
        end
    end
end
if ACTIVE then Events.OnTick.Add(onTick) end

--------------------------------------------------------------------------------
-- Dialogue: "Offer to have sex" choice
--------------------------------------------------------------------------------
-- Registered here (client) so the talk menu shows it, and again server-side so
-- Talk.choose accepts the id (it validates against TalkIntents.choices).
Compat.OFFER_SEX_ID = "ZLW_OFFER_SEX"

--- u8 (problem 8): строка видна только живым NPC и НЕ для M/M пары.
local function showForOppositeSex(view)
    local shell = type(view) == "table" and view.shell or nil
    if shell == nil or Compat.isCorpse(shell) then return false end
    local player = view.player
    if player and type(player.isFemale) == "function" and type(shell.isFemale) == "function" then
        if not player:isFemale() and not shell:isFemale() then return false end
    end
    return true
end

--- Shared handler for the hook API and the legacy direct handler.
local function offerSexHandler(def, record, shell, player)
    if shell == nil or player == nil then return nil end
    local dead = Compat.isCorpse(shell)
    if not dead and type(shell.isDead) == "function" then
        local ok, value = pcall(shell.isDead, shell)
        dead = ok and value == true
    end
    if not dead and type(shell.isFakeDead) == "function" then
        local ok, value = pcall(shell.isFakeDead, shell)
        dead = ok and value == true
    end
    if not dead then
        local root = _G.ProjectALife
        local speech = type(root) == "table" and root.Speech or nil
        if type(speech) == "table" and type(speech.alive) == "function" then
            local ok, alive = pcall(speech.alive, shell)
            if ok and alive == false then dead = true end
        end
    end
    if dead then return nil end

    local root = _G.ProjectALife
    local speech = type(root) == "table" and root.Speech or nil
    local function say(text)
        if type(speech) == "table" and type(speech.say) == "function" then
            pcall(speech.say, shell, text, { face = player })
        end
    end

    -- u4: consent by faction stance. hostile -> silent refuse; careful -> polite
    -- refusal line (explicit YES/NO pending flow is deferred, see CHANGELOG).
    -- neutral/friendly -> proceed. Server re-checks in ZomboLewdProjectAlifeTalk.
    do
        local root = _G.ProjectALife
        local talk = type(root) == "table" and root.Talk or nil
        local stance = nil
        if type(talk) == "table" and type(talk.stance) == "function" and type(record) == "table" then
            local okS, s = pcall(talk.stance, record, player)
            if okS then stance = s end
        end
        if stance == "hostile" then return nil end
        if stance == "careful" then
            local refuse = getText("IGUI_Phrase_npc_careful_sex") or "Not now, sorry."
            say(refuse)
            return refuse, "answered"
        end
    end

    -- Male/male is refused with the same-sex line (F/F is allowed, slow sex only).
    if type(player.isFemale) == "function" and type(shell.isFemale) == "function"
            and not player:isFemale() and not shell:isFemale() then
        local refuse = getText("IGUI_Phrase_npc_same_sex") or "Not that way inclined, sorry."
        say(refuse)
        return refuse, "answered"
    end

    local line = getText("IGUI_Phrase_npc_accept_sex") or "Alright."
    say(line)

    if type(isServer) == "function" and isServer() then
        if type(sendServerCommand) == "function" and ZomboLewdConfig ~= nil then
            sendServerCommand(player, ZomboLewdConfig.CommandName, "StartSceneWith",
                { id = shell:getOnlineID() })
        end
    else
        -- u3: startLocalScene IS playWithZombie; the old fallback re-ran the same
        -- refused call with side effects (hold/Subdue/knockdown) a second time.
        if type(Compat.startLocalScene) == "function" then
            pcall(Compat.startLocalScene, player, shell, true)
        end
    end
    return line, "answered"
end

local function offerSexGate(ctx, def)
    if type(ctx) ~= "table" or ctx.shell == nil or ctx.player == nil then return false, "none" end
    if Compat.isCorpse(ctx.shell) then return false, "dead" end
    -- u4: hostile factions never see the row (FT.gate also refuses, this is belt+braces).
    local root = _G.ProjectALife
    local talk = type(root) == "table" and root.Talk or nil
    if type(talk) == "table" and type(talk.stance) == "function" and type(ctx.record) == "table" then
        local okS, stance = pcall(talk.stance, ctx.record, ctx.player)
        if okS and stance == "hostile" then return false, "stance" end
    end
    return true
end

-- u7: Project A-Life may expose TalkIntents only after OnGameStart (mod load
-- order). Retry on OnTick until registration lands, then remove the listener
-- once; a tick budget keeps a missing A-Life from spinning forever.
local talkIntentRetryQueued = false
local talkIntentRetryTicks = 0
local TALK_INTENT_RETRY_MAX_TICKS = 3000
local function retryRegisterTalkIntent()
    talkIntentRetryTicks = talkIntentRetryTicks + 1
    if Compat.registerTalkIntent() then
        Events.OnTick.Remove(retryRegisterTalkIntent)
        talkIntentRetryQueued = false
        DebugLog.log("[ZomboLewd] talk intent registered via deferred OnTick retry")
    elseif talkIntentRetryTicks >= TALK_INTENT_RETRY_MAX_TICKS then
        Events.OnTick.Remove(retryRegisterTalkIntent)
        talkIntentRetryQueued = false
        DebugLog.log("[ZomboLewd] talk intent retry gave up: ProjectALife.TalkIntents never appeared")
    end
end

function Compat.registerTalkIntent()
    if not ACTIVE then return false end
    local root = _G.ProjectALife
    local intents = root and root.TalkIntents
    local hasIntents = type(intents) == "table" and type(intents.addChoice) == "function"
    local hook = root and root.TalkRowHook
    local hasHook = type(hook) == "table" and type(hook.register) == "function"
    if not hasIntents then
        if not talkIntentRetryQueued then
            talkIntentRetryQueued = true
            talkIntentRetryTicks = 0
            Events.OnTick.Add(retryRegisterTalkIntent)
            DebugLog.log("[ZomboLewd] registerTalkIntent: Intents.addChoice missing, OnTick retry queued"
                .. " (TalkRowHook=" .. tostring(hasHook) .. ")")
        end
        return false
    end
    DebugLog.log("[ZomboLewd] registerTalkIntent: Intents.addChoice=true TalkRowHook=" .. tostring(hasHook))

    local text = getText("ContextMenu_AskForSex")
    if type(text) ~= "string" or text == "" then text = "Ask for sex" end
    local impact = getText("IGUI_Phrase_npc_accept_sex")
    if type(impact) ~= "string" or impact == "" then impact = "Accepts" end

    -- New Project A-Life talk menu (UI2) filters the Personal tab through its
    -- faction pool, so a plain addChoice row disappears there. TalkRowHook is the
    -- official extension point that opens rows server-side and injects them into
    -- UI2 (and the classic menu when tasks are enabled).
    local hookRegistered = false
    if hasHook then
        local ok, registered = pcall(hook.register, {
            id       = Compat.OFFER_SEX_ID,
            text     = text,
            impact   = impact,
            tab      = "Personal",
            priority = 40,
            stances  = { friendly = true, neutral = true, careful = true },
            gate     = offerSexGate,
            handler  = offerSexHandler,
        })
        hookRegistered = ok and registered == true
    end

    -- u7: ALWAYS (re)add the intent with a live show predicate. addChoice
    -- REPLACES a same-id row (dedup by id), so this resurrects the row the hook
    -- inserted with show=Hook.never without duplicating it. The u4 guard that
    -- skipped addChoice when hookRegistered left the row invisible everywhere
    -- (its "duplicate row" premise was false).
    local ok = pcall(intents.addChoice, {
        id    = Compat.OFFER_SEX_ID,
        text  = text,
        words = "want to have sex",
        topic = "Personal",
        show  = showForOppositeSex,
    })
    Compat.lastOfferHandler = offerSexHandler
    DebugLog.log("[ZomboLewd] registerTalkIntent: hookRegistered=" .. tostring(hookRegistered)
        .. " addChoiceOk=" .. tostring(ok))
    return ok or hookRegistered
end

--------------------------------------------------------------------------------
-- u8 (problem 9): captive-диалог — отдельное дерево A-Life (ALifeCaptiveTalk
-- регистрирует строки через TalkRowHook с captive=true). Добавляем свою строку
-- через тот же публичный API: для СВЯЗАННОГО пленника, принадлежащего игроку.
--------------------------------------------------------------------------------
Compat.CAP_OFFER_SEX_ID = "ZLW_CAP_OFFER_SEX"

local function captiveOfferGate(ctx)
    if type(ctx) ~= "table" or ctx.player == nil or ctx.shell == nil then return false, "none" end
    if Compat.isCorpse(ctx.shell) then return false, "dead" end
    local player = ctx.player
    if type(player.isFemale) == "function" and type(ctx.shell.isFemale) == "function" then
        if not player:isFemale() and not ctx.shell:isFemale() then return false, "same_sex" end
    end
    local root = _G.ProjectALife
    local C = root and root.Captives
    if type(C) ~= "table" or type(C.enabled) ~= "function" or not C.enabled() then return false, "off" end
    if type(C.entryOf) ~= "function" or type(C.ownedBy) ~= "function" then return false, "noapi" end
    local cap = C.entryOf(ctx.record)
    if cap == nil then return false, "not_captive" end
    if not C.ownedBy(cap, player) then return false, "not_mine" end
    local T = root.CaptiveTied
    local tied = type(T) == "table" and type(T.has) == "function" and T.has(ctx.shell) == true
    if not tied then return false, "not_tied" end
    return true
end

local function captiveOfferHandler(def, record, shell, player)
    if shell == nil or player == nil then return nil end
    if Compat.isCorpse(shell) then return nil end
    local line = getText("IGUI_Phrase_npc_accept_sex")
    if type(line) ~= "string" or line == "" then line = "Alright." end
    if type(Compat.startLocalScene) == "function" then
        pcall(Compat.startLocalScene, player, shell, true)
    end
    return line, "answered"
end

local captiveRetryQueued = false
local captiveRetryTicks = 0
local function retryRegisterCaptiveOffer()
    captiveRetryTicks = captiveRetryTicks + 1
    if Compat.registerCaptiveOffer() then
        Events.OnTick.Remove(retryRegisterCaptiveOffer)
        captiveRetryQueued = false
    elseif captiveRetryTicks >= TALK_INTENT_RETRY_MAX_TICKS then
        Events.OnTick.Remove(retryRegisterCaptiveOffer)
        captiveRetryQueued = false
        DebugLog.log("[ZomboLewd] captive offer retry gave up: ProjectALife.TalkRowHook never appeared")
    end
end

function Compat.registerCaptiveOffer()
    if not ACTIVE then return false end
    local root = _G.ProjectALife
    local hook = root and root.TalkRowHook
    if type(hook) ~= "table" or type(hook.register) ~= "function" then
        if not captiveRetryQueued then
            captiveRetryQueued = true
            captiveRetryTicks = 0
            Events.OnTick.Add(retryRegisterCaptiveOffer)
        end
        return false
    end
    local text = getText("ContextMenu_AskForSex")
    if type(text) ~= "string" or text == "" then text = "Ask for sex" end
    local impact = getText("IGUI_Phrase_npc_accept_sex")
    if type(impact) ~= "string" or impact == "" then impact = "Accepts" end
    local ok, registered = pcall(hook.register, {
        id       = Compat.CAP_OFFER_SEX_ID,
        text     = text,
        impact   = impact,
        tab      = "Personal",
        priority = 45,
        captive  = true,
        gate     = captiveOfferGate,
        handler  = captiveOfferHandler,
    })
    return ok and registered == true
end

Compat.installFenceHooks()
Compat.registerTalkIntent()
Compat.registerCaptiveOffer()
Events.OnGameStart.Add(Compat.installFenceHooks)
Events.OnGameStart.Add(Compat.registerTalkIntent)
Events.OnGameStart.Add(Compat.registerCaptiveOffer)
