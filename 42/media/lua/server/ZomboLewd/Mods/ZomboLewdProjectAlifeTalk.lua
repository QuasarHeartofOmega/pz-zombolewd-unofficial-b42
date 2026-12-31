---@diagnostic disable: undefined-global
--- Project A-Life dialogue hook (server side).
--
-- Registers the "Offer to have sex" talk choice on the server so that
-- ProjectALife.Talk.choose accepts it (it validates ids against
-- TalkIntents.choices), and starts a ZomboLewd scene when the player picks it.
--
-- Multiplayer: the server only tells the requesting client to run its own half
-- (StartSceneWith); the scene is then mirrored through the normal ZomboLewd
-- SceneStart relay. Single-player: everything runs in one Lua state, so we call
-- the client half directly.

local OFFER_SEX_ID = "ZLW_OFFER_SEX"

local function isDeadShell(shell)
    if shell == nil then return true end
    if type(shell.isDead) == "function" then
        local ok, dead = pcall(shell.isDead, shell)
        if ok and dead == true then return true end
    end
    if type(shell.isFakeDead) == "function" then
        local ok, fake = pcall(shell.isFakeDead, shell)
        if ok and fake == true then return true end
    end
    if type(shell.isReanimatedForGrappleOnly) == "function" then
        local ok, grapple = pcall(shell.isReanimatedForGrappleOnly, shell)
        if ok and grapple == true then return true end
    end
    if type(shell.getModData) == "function" then
        local ok, md = pcall(shell.getModData, shell)
        if ok and type(md) == "table" and md.ProjectALifeCorpseOf ~= nil then return true end
    end
    local speech = ProjectALife.Speech
    if type(speech) == "table" and type(speech.alive) == "function" then
        local ok, alive = pcall(speech.alive, shell)
        if ok and alive == false then return true end
    end
    return false
end

local function offerSexHandler(def, record, shell, player)
    if shell == nil or player == nil or isDeadShell(shell) then return nil end

    -- u4: authoritative consent gate (server). hostile -> silent; careful -> refusal line.
    local Talk = ProjectALife.Talk
    local stance = nil
    if type(Talk) == "table" and type(Talk.stance) == "function" and type(record) == "table" then
        local okS, s = pcall(Talk.stance, record, player)
        if okS then stance = s end
    end
    if stance == "hostile" then return nil end
    if stance == "careful" then
        local refuse = getText("IGUI_Phrase_npc_careful_sex") or "Not now, sorry."
        ProjectALife.Speech.say(shell, refuse, { face = player })
        return refuse, "answered"
    end

    -- Male/male is refused with the same-sex line (F/F is allowed, slow sex only).
    if type(player.isFemale) == "function" and type(shell.isFemale) == "function"
            and not player:isFemale() and not shell:isFemale() then
        local refuse = getText("IGUI_Phrase_npc_same_sex") or "Not that way inclined, sorry."
        ProjectALife.Speech.say(shell, refuse, { face = player })
        return refuse, "answered"
    end

    local line = getText("IGUI_Phrase_npc_accept_sex") or "Alright."
    ProjectALife.Speech.say(shell, line, { face = player })

    if isServer() then
        sendServerCommand(player, ZomboLewdConfig.CommandName, "StartSceneWith",
            { id = shell:getOnlineID() })
    else
        -- single-player: same Lua state, start the client half directly
        local Compat = _G.ZomboLewdProjectAlife
        -- u3: startLocalScene IS playWithZombie; no second run of a refused call.
        if Compat and type(Compat.startLocalScene) == "function" then
            pcall(Compat.startLocalScene, player, shell)
        end
    end
    return line, "answered"
end

local function offerSexGate(ctx, def)
    if type(ctx) ~= "table" or ctx.shell == nil or ctx.player == nil then return false, "none" end
    if isDeadShell(ctx.shell) then return false, "dead" end
    -- u4: hostile factions never see the row (mirror of the client gate).
    local talk = type(ProjectALife) == "table" and ProjectALife.Talk or nil
    if type(talk) == "table" and type(talk.stance) == "function" and type(ctx.record) == "table" then
        local okS, stance = pcall(talk.stance, ctx.record, ctx.player)
        if okS and stance == "hostile" then return false, "stance" end
    end
    -- u8 (problem 8): строка скрыта для M/M (зеркало клиентского show-предиката).
    local player, shell = ctx.player, ctx.shell
    if type(player.isFemale) == "function" and type(shell.isFemale) == "function" then
        if not player:isFemale() and not shell:isFemale() then return false, "same_sex" end
    end
    return true
end

--- Legacy signature adapter (record, shell, player, context, now, text, asked).
local function legacyOfferSexHandler(record, shell, player, context, now, text, asked)
    return offerSexHandler(nil, record, shell, player)
end

--- u8 (problem 12): returns true once the row is registered (hook or intent);
-- false while A-Life Talk is not ready yet, so the caller can retry on tick.
local function register()
    if type(getActivatedMods) ~= "function" then return false end
    if not getActivatedMods():contains("ProjectALifeNPCs") then return false end

    local root = ProjectALife
    if type(root) ~= "table" then return false end
    local Talk = root.Talk
    if type(Talk) ~= "table" or type(Talk.choiceHandlers) ~= "table" then return false end

    local text = getText("ContextMenu_AskForSex")
    if type(text) ~= "string" or text == "" then text = "Ask for sex" end
    local impact = getText("IGUI_Phrase_npc_accept_sex")
    if type(impact) ~= "string" or impact == "" then impact = "Accepts" end

    local hookRegistered = false
    local hook = root.TalkRowHook
    if type(hook) == "table" and type(hook.register) == "function" then
        local ok, registered = pcall(hook.register, {
            id       = OFFER_SEX_ID,
            text     = text,
            impact   = impact,
            tab      = "Personal",
            priority = 40,
            stances  = { friendly = true, neutral = true, careful = true },
            gate     = offerSexGate,
            handler  = offerSexHandler,
        })
        hookRegistered = ok and registered == true
        if hookRegistered and type(hook.enabled) == "function" then
            local okEnabled, enabled = pcall(hook.enabled, hook.rows and hook.rows[OFFER_SEX_ID] or nil)
            if not okEnabled or enabled ~= true then
                -- Hook API present but disabled: use the classic direct path.
                Talk.choiceHandlers[OFFER_SEX_ID] = legacyOfferSexHandler
            end
        end
    end

    local intentsAdded = false
    local intents = root.TalkIntents
    if not hookRegistered and type(intents) == "table" and type(intents.addChoice) == "function" then
        local okAdd = pcall(intents.addChoice, {
            id    = OFFER_SEX_ID,
            text  = text,
            words = "want to have sex",
            topic = "Personal",
        })
        Talk.choiceHandlers[OFFER_SEX_ID] = legacyOfferSexHandler
        intentsAdded = okAdd == true
    end
    return hookRegistered or intentsAdded
end

-- u8 (problem 12): A-Life Talk may not be ready on OnGameStart (mod load order).
-- Retry on tick until registration lands; without this the row was lost forever.
local function tryRegister()
    if register() then Events.OnTick.Remove(tryRegister) end
end
Events.OnGameStart.Add(function() Events.OnTick.Add(tryRegister) end)
