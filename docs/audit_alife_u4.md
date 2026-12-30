### RE-CHECK u7 (2026-12-31) - u4 verdicts that u7 had to revise
*(only what was verified against the code; no live-game evidence yet — see docs/RELEASING.md)*
- **A5 (F6 resolveContext)** — u4 verdict SUPERSEDED by u7 part 1. The 0.5 pickNear radius was the
  u4 fix for "wrong zombie in a crowd", but a prone body is longer than 0.5 tiles: clicking its feet
  missed the target entirely and the menu vanished. u7 restores the clicked square as the PRIMARY
  source (no radius gate) and keeps `pickNear` only as a crowd/near-miss fallback at 1.5 tiles
  (`CL/ContextMenu/ZomboLewdContextMenu.lua:183-281`, deterministic id tie-break unchanged,
  `SH/ZLCompat.lua:81-98`). Also: u4's `facingSquareCenter` called `IsoDirections.getDirectionVector`,
  which does not exist in the B42 javadoc — replaced with `dx()/dy()`.
- **A7 (F8 origin audit)** — "consistent" CONFIRMED, "no change" REVISED by u7 part 1. Consistent:
  both actors share one origin, so the relative geometry of the pair does not depend on corner vs.
  center. No change was wrong: with a corner origin the initial snap placed an actor up to
  `sqrt(2)+0.2 ~= 1.61` tiles from `originalPos`, past `MAX_RESTORE = 1.0` (`SH/ZLCompat.lua:11`),
  so `complete()` (`CL/Animation/ZomboLewdAnimationHandler.lua:477-483`) silently skipped the
  position restore. u7 uses the tile center (`+0.5`, Play 203-208, holdPos 261), bounding placement
  to `sqrt(0.5)+0.2 ~= 0.91 < 1.0`; a symmetric 0.4-tile spread along the facing was added and the
  realign deadzone widened 0.05 -> 0.2 (u3 jitter cause). The old claim "collisions are suppressed
  during a scene" was never true (input only) and was never the jitter fix.
- **A9 (F11 reputation/MP)** — u4 verdict INCOMPLETE, closed by u7 part 2. Escalation lived only in
  the server-command branch, so in single-player (`isServer()` is true there, client commands never
  run) a forced tie of a living shell provoked nothing. The gate is now one shared predicate
  (`ZLCompat.mayEscalate` + `ZLCompat.isLivingShell`) applied by `ZLCore.escalate`, reached from both
  SP and the MP server; maintenance re-binds (`maintain`) never provoke. `Speech.alive` is part of the
  shared living/dead-shell predicate (u4's client copy consulted it, the server copy did not).

### RE-CHECK 1.5.6 (u4) - PRE-COMPUTED AUDIT RESULTS
*(v1.0.0 banner superseded; v1.0.0 verdicts kept for history)*
- **A1 (markCorpse caller)**: `ALifeShellSimulation.lua` `Sim.markCorpse` (:27-41) sets `ProjectALifeCorpseOf=uid`, clears `Owned`/`Actor`. Called via `pcall` in `ALifeLifecycle.lua` during death transition.
- **A2 (Cache pattern)**: `ALifeAnimationClient.lua` uses weak tables, `uid+generation` key, `getCurrentSquare()`/`isExistInTheWorld()` validation, `getZombieList()` rescan (~1000ms), reset on generation.
- **A3 (F4 Tie.lua)**: Dehydrate refusal updated to include `Compat.isHeld(shell)` alongside `isSubdued`/`AnimInProgress` to protect scene-leased shells.
- **A4 (F5 FindByOnlineId)**: :394 scan wrapped with TTL=1000ms cache, validating `uid+generation` and `isExistInTheWorld()` before returning.
- **A5 (F6 resolveContext)**: :137-200 updated. Prioritizes clicked zombie, fallback to `ZLCompat.pickNear` (maxDist 0.5) to fix neighbor-pick defect.
- **A6 (F7 stat deltas)**: Per-tick stat block updated to inject `dt` (clamped 250ms) via `ZLCompat.frameDelta`.
- **A7 (F8 origin audit)**: Origin audit: consistent, no change. Normalized at `holdPos` to tile center (`floor(v)+0.5`). No config edits needed.
- **A8 (F9/F10 merge)**: F10 `ZLRapeZombie` merged into F9 `ZLSexPlay.playCustomWithZombie`. F10 retained as thin adapter for external references.
- **A9 (F11 reputation/MP)**: F11 `Subdue`/`StartSceneWith` now call `ProjectALife.Reputation.onPlayerProvoked` for living shells. MP drain/kill guarded by `serverHealthScale`.

# Аудит API Project A-Life под u4 (2026-12-30)

> ⚠️ **ВЕРСИЯ ПОД ВОПРОСОМ — выводы по v1.0.0 НЕ финальны.** Присланные для этого аудита файлы
> имели `modversion=1.0.0` (старая/сырая сборка). **Актуальная цель — Project A-Life 1.5.6.**
> Всё, что ниже заявлено как «живо/мертво в v1.0.0» (§0 и §7: `ProjectALifeDragUntilMs` мёртв,
> `AIFence` отсутствует, `Talk.choose`/`stance` живы, `ProjectALifeCorpseOf` никем не пишется,
> `serverHealthScale=0.06` и т.п.), — требует **повторной верификации на 1.5.6** и может измениться.
> Методология и анализ совместимости со стороны ZomboLewd (`ProjectAlife.lua`/Talk/Tie) остаются
> в силе; под угрозой только конкретные утверждения о поведении A-Life. Ре-аудит по 1.5.6: в работе.

Источник: файлы A-Life, присланные мейнтейнером (Talk, TalkIntents, TalkMenu, Relations,
Reputation, FactionShare, CustomFactions, Catalog, CatalogParser, Animations,
AnimationClient, ProfileHydrator, Brain, Executor, Movement, Speech, StatusStore,
CustomFactionClient, Watchdog). Версия A-Life на момент этой записи не зафиксирована
(mod.info не прислан) → зафиксирована позже, 3-й партией: **ProjectALifeNPCs v1.0.0** (см. шапку).
Код ZomboLewd не менялся; это заметка к плану u4.

**Обновление 2026-12-30 (вторая партия файлов, досланы):** Server — `ALifeShellAdapter`,
`ALifeReputation`; Shared — `ALifeSpeech`, `ALifeShellSimulation`; Client — `ALifeDebugSpawner`.
Эти файлы закрывают вопрос «кто пишет `ProjectALifeOwned`» (§4, п.2) и дают новые
поверхности для u4 (§5). Версия по-прежнему не зафиксирована: `42/mod.info` — это ZomboLewd,
`mod.info` Project A-Life (`ProjectALifeNPCs`) не пришёл. *(Закрыто 3-й партией: v1.0.0 — см. ниже.)*

**Обновление 2026-12-30 (третья партия, дослана):** Server — `ALifeSpawnService`, `ALifeTalk`,
`ALifeRelations`; Shared — `ALifeDeathInventory`, `ALifeNativeBrainGuard`, `ALifeAnimations`,
`ALifeTalkIntents`. **Версия зафиксирована:** `ProjectALifeNPCs`, author **Vice**,
**modversion 1.0.0**, `versionMin 42.20.0`. Партия закрывает почти все открытые вопросы §0/§6:
карта точек расширения пересобрана по факту (§7), `ProjectALifeActor` нашёл автора (§5.1),
`DeathInventory` снят с подозрения как источник трупа (§7.6). Единственный остаётся открытым —
кто ставит `ProjectALifeCorpseOf` (не прислан; это Sim/Lifecycle-обработчик смерти, §8).

## 0. Главное: версия A-Life отличается от той, под которую писался compat u3
- `TalkRowHook`, `TalkIntents.addChoice`, `Talk.choiceHandlers` ОТСУТСТВУЮТ →
  `Compat.registerTalkIntent()` и серверный `register()` тихо no-op: строка «предложить
  секс» в диалоге не появляется. Ссылки u3 на строки ALifeAnimations не совпадают.
- `ProjectALifeDragUntilMs` не читается НИГДЕ. `AIFence` отсутствует → наш Fence-хук no-op.
- `ProjectALifeDownedUntilMs`: читается Executor (~460, отчёт downMs в зеркало) и Movement
  (~121, условие локомоции). `ProjectALifeGroundRecoveryUntilMs`: только
  `Animations.blocksLocomotion` (~809) → блокирует cancelForCombat/cancelForLocomotion.
- `Animations.apply` безусловно делает recoverPosture → setBumpType("") и затрёт sex-bump
  (`ownsAnimation` защищает только префикс "ALife"). Brain вызывает apply напрямую
  (sit_ground/sit_up/follow/stop/salute) без lease-гейта.
- ВЫВОД: аренда u3 защищает лишь от locomotion/combat-сброса. u4: обернуть
  `Animations.apply/clear` для шеллов в `Compat._held` (паттерн нашего хука) либо получить
  официальный reserve-API у автора A-Life. Lease-поля оставить (совместимость со старыми версиями).
  ОПАСНОСТЬ: u3-ре-арм по BumpDone будет пинг-понговать с A-Life, если apply не заблокирован.

## 1. Consent/фракции — готовый серверный API
- Гейт: `ProjectALife.Talk.stance(record, player)` (pcall-обёртка `Relations.playerStance`)
  → friendly|neutral|careful|hostile. record = `ActorRegistry.read(uid)`,
  uid = shell modData.ProjectALifeUID / переменная ALifeUID. Это НЕ IsoZombie.
  (Обновление: `ProjectALifeFactionId` пишет `ALifeShellAdapter.hydrateShell` — см. §4/§5.1;
  кто ставит `ProjectALifeCorpseOf` при смерти — `DeathInventory` получен и ИСКЛЮЧЁН (§7.6),
  нужен не-присланный Sim/Lifecycle-обработчик смерти — см. §8.)
- Приоритеты stance: hostileOverride → hostileToPlayerKeys → дефолт фракции → репутация →
  carefulPlayerKeys (настороженность ~5 мин) → tolerateUntil.
- `Reputation.statusFor(player, shell)` принимает шелл напрямую (modData.ProjectALifeFactionId
  или реестр по UID). Обновление: FactionId/Owned пишет `ALifeShellAdapter` (§4/§5.1); `DeathInventory`
  получен и не пишет `CorpseOf` (§7.6) — источник трупа остаётся в не-присланном Sim/Lifecycle (§8).
- Дефолт фракции: relations.player (suspicious→careful, allied→friendly), иначе spawn.friendly.
  Кастомные фракции по умолчанию hostile.
- MP: записи только серверные (authoritative); клиент получает reputationSync → StatusStore
  (`StatusStore.reputation`, subscribe/request) и фракции через Catalog.network.
  Consent-гейт u4 — серверный, по схеме Drain/AcceptSex: клиент предлагает → сервер решает.
- Порог: hostile — отказ (Talk.choose уже отсекает); careful — только явное YES (pending-механизм
  Talk); neutral/friendly — разрешить (ориентир: JOIN_REQUEST требует friendly).
- Принудительная сцена с живым НПС: эскалация `Reputation.onPlayerProvoked` (careful→hostile 24ч)
  / `onPlayerDamagedActor` (neutral/friendly→hostile) + настороженность свидетелей группы.
  `Relations.provoke` — только между записями реестра (игрока там нет).
  Нюанс: `hostileToPlayer` ложно-negative во время robbery-перемирия — гейтить по playerStance.

## 2. Talk-интеграция u4 (замена мёртвых точек расширения)
- Клиентское меню (ALifeTalkMenu) рендерит строки прямо из `ProjectALife.TalkIntents.choices`
  (фильтры: hidden, topic == активная вкладка, answer при pending; friendly-строки disabled
  при stance ~= friendly). Шлёт `talkChoose {uid, choice}`.
- План: (а) shared-файл ZomboLewd вставляет строку {id="ZLW_OFFER_SEX", topic="Personal", ...}
  в Intents.choices (таблица общая клиент/сервер); (б) серверная обёртка `Talk.choose`:
  наш id → consent-проверка → существующий StartSceneWith → ответ через Talk.choiceReply;
  чужие id → оригинал. Гейты choose уже дают: ≤6 тайлов, LOS, не в бою, stance≠hostile,
  rate-limit 800 мс. Ответ клиенту: talkResult {uid, ok, reason, text, pending, stance}.

## 3. Кэш FindByOnlineId (отложенная задача u4) — референс
- ALifeAnimationClient: weak-таблицы onlineShell/identityShell, ключ uid+generation,
  валидация getCurrentSquare()/isExistInTheWorld(), перескан getZombieList() раз в 1000 мс,
  сброс при смене generation (Animations.tick делает так же).
- Наш кэш: onlineID → {shell, uid, generation}; валидация на хите; сброс по OnZombieDead и
  смене uid/generation. AnimationClient одевает трупы из presentation при пустом worn —
  смоук u4: труп A-Life после некро-сцены.

## 4. Открытые вопросы / дослать

- **ЗАКРЫТО (3-я партия):** mod.info A-Life получен — `ProjectALifeNPCs`, author **Vice**,
  `modversion 1.0.0`, `versionMin 42.20.0`, `description` «Persistent, armed NPC factions for
  Build 42.20». Версия аудита зафиксирована: **v1.0.0**.
- **ЗАКРЫТО (вторая партия):** кто пишет `ProjectALifeOwned`/`ProjectALifeFactionId` — это
  `ALifeShellAdapter` (см. §5.1). `ShellAdapter.createShell` пишет `ProjectALifeOwned=true`
  (`ALifeShellAdapter.lua:104`) + `ProjectALifeUID/Generation/SpawnedAtMs/Conduct/Flashlight`
  (:105–113) и переменные шелла `ALife/ALifeActor/ALifeUID/ALifeGeneration` (:99–102).
  `ShellAdapter.hydrateShell` пишет `ProjectALifeFactionId` (`:138`) + `ProfileId/Activity/Intent`
  (:137–140) и admin-поля (`:143–150`). Вызывается серверным спавн-пайплайном (SpawnService/Sim,
  файл не прислан). Т.о. `ProjectALifeFactionId` берётся из записи актёра (`actor.factionId`),
  а не вычисляется на шелле.
- **OPEN (уточнён, 3-я партия):** `ProjectALifeOwned` пишется только на живой шелл
  (`ShellAdapter.createShell:104` + `NativeBrainGuard.markOwned:324`). `ALifeDeathInventory.lua`
  **получен и ИСКЛЮЧЁН** как источник трупа: он лишь хранит предметы для дропа при смерти
  (`pending`/`add`/`restore`/`put`) и `clear(shell)`, **не** трогает `ProjectALifeCorpseOf` и
  **не** снимает `ProjectALifeOwned`. `ProjectALifeCorpseOf` не пишется НИ в одном из 12 присланных
  файлов (grep = NONE). Значит «Sim.markCorpse» из комментария ZomboLewd живёт в **не присланном
  Sim/Lifecycle-обработчике смерти** → дослать его (§8, п.1).
- ALifeSpeech.authoritative подтверждён (server/SP true, чистый клиент false,
  `ALifeSpeech.lua:66`); клиентский stance в меню берётся из status-пейлоада (StatusStore),
  а не из живого `Reputation`-стора (тот серверный) — сверить при реализации.

## 5. Выводы по второй партии файлов (u4)

### 5.1 ALifeShellAdapter (Server)
- Конвейер создания шелла: `createZombieShell` (через `ShellAdapter.adapters.createZombie`
  или глоб. `createZombie`) → `scrubShell` → `NativeBrainGuard.untrack` → инициализация
  (useless/canWalk/false-dead/reanimate off, `setTarget(nil)`) → запись modData/переменных
  (`:99–113`) → `NativeBrainGuard.track` (:120). Если track упал — шелл удаляется из мира.
  **u4-релевантно:** `NativeBrainGuard` = то, что не даёт нативному мозгу двигать шелл; наш
  удержанный шелл проходит через `track`. **Закрыто (3-я партия):** `track` (`:1362`) ставит
  `Guard.owned[shell]=true` и зовёт `markOwned` (`:321`), которая пишет `ProjectALifeOwned`
  **и** `ProjectALifeActor` (`:324–325`) + переменные `ALife/ALifeActor`. Т.е. `ProjectALifeActor`
  (который читает `Reputation.owned`) пишет именно **NativeBrainGuard**, а не ShellAdapter.
  `track` отказывает на grappled-corpse (`Sim.grappledCorpse`, `:1365`); `Guard.apply` (`:481`)
  крутится пер-кадр и форсит флаги (useless/NoTeeth/…) — это и есть «нативный watchdog» (§7.2).
- `scrubShell` (`:164`) **стирает ВСЕ modData-ключи с префиксом `ProjectALife`** (`:201`,
  `sub(key,1,12)=="ProjectALife"`) и фикс. список `ALife*` переменных (`:210–213`). Наши
  lease-поля `ProjectALifeDragUntilMs/ProjectALifeGroundRecoveryUntilMs/ProjectALifeDownedUntilMs`
  попадают под этот префикс → **scrubShell silently рвёт u3-аренду**. scrubShell зовётся в
  `cleanupShell` (retire/ reclaim) и в `createShell` на новом шелле; `recoverShell`
  пересоздаёт шелл (объект меняется, наш `Compat._held` по старому объекту уже не сработает).
  **u4:** после любого scrub/recover заново навешивать lease на актуальный шелл (ключить не по
  объекту, а по uid/generation) ИЛИ не давать A-Life reclaim держать шелл (глосс `SpawnService.dehydrate`,
  см. Tie.lua).
- `carriesLight` (`:16`): flashlight = memory.flashlight, иначе ночное зрение off, иначе
  хэш `groupId|uid %100 < 50` → ~50% NPC «носят свет». Влияет только на spotting, не на consent.
- `shellAlive` (`:233`): в MP — по `square:getMovingObjects():contains(shell)`; в SP —
  `isExistInTheWorld()` + `getCurrentSquare()`. `shellIdentity` (`:251`) читает
  `ProjectALifeUID/Generation` из modData, фолбэк — переменные. Совпадает с нашим кэшем §3.

### 5.2 ALifeReputation (Server, authoritative) — модель согласия для u4-гейта
- Словарь статусов нормализован (`normalized`): `friendly|neutral|careful|hostile`;
  алиасы `suspicious→careful`, `allied→friendly`. Хранилище — ModData-тег
  `ProjectALife.Reputation.v1` (schema 1) по ключу игрока → фракция → {status,cause,atHours}.
- **Гейт авторитетности** (`authoritative`, `:31`): чистый клиент → всё пишет отказом
  `server_authority_required` (`sync/setHostile/escalate/onPlayerDied`, :230/237/300/322).
  Т.е. репутация серверная; клиент получает `reputationSync` → StatusStore (§1). Полностью
  соответствует u4-схеме «клиент предлагает → сервер решает».
- **Матрица эскалации** (`escalation`, `:286`) по baseline фракции:
  `allied:{}` · `friendly:{attack=wound, kill=kill}` · `neutral:{attack,kill}` ·
  `careful:{attack,kill,provoked}` · `hostile:{}`. `setHostile` пишет override только если
  baseline был НЕ hostile (иначе `unchanged`, :241). Нюанс: `escalationBaseline` сохраняет
  `allied` как есть, а `defaultStatus` мапит allied→friendly → **нападение на allied-фракцию
  НЕ эскалирует репутацию** (пустая строка), хотя stance покажет friendly. Учесть в u4-гейте.
- `provokedForgetHours = 24` (`:145`): override `cause=provoked` забывается через 24 игровых
  часа; attack/kill — персистентные. `onPlayerDied` (`:321`) снимает kill/wound override'ы
  только для фракций с baseline `friendly` (месть «прощается»).
- `playerKey` (`:96`): через `instanceof(player,"IsoPlayer")`;owned-шелл даёт nil → **репутацию
  нельзя записать на NPC как на игрока** — только на реальных игроков. Хорошо для u4.

### 5.3 ALifeShellSimulation (Shared) — локомоция/HP шелла
- `Sim.drive` (`:178`) исполняется ТОЛЬКО на владельце шелла (`isOwner` = клиент && не remote,
  `:96`). Паркует шелл, когда `ProjectALife.Animations.blocksLocomotion(shell)` (== `:184`):
  cancel path, setMoving(false), bPathfind/bMoving off, `ProjectALifePathActive=nil`.
  **Подтверждает §0:** lease `ProjectALifeGroundRecoveryUntilMs` работает через Animations →
  Sim.drive, а не напрямую. Но (см. 5.1) scrubShell стирает этот ключ.
- HP: в MP `serverHealthScale = 0.06` (`:23`) → `standardHealth ≈ 50*0.06 = 3 HP` (`:40`).
  **u4-риск:** MP-A-Life NPC крайне хрупкий — урон в некро/drain-сцене может случайно убить
  NPC. Синк здоровья идёт через `ProjectALifeHealthCeiling/Revision/Ack` и executor-релей
  (`applyExecutorHealth`, `:273`) с полями `ProjectALifeDownedUntilMs/BleedOutAtMs/HitRunUntilMs/
  WoundLeg/Wounds` — тоже под `ProjectALife`-префиксом (см. 5.1 wipe).
- `Sim.grappledCorpse` = `isReanimatedForGrappleOnly` (`:15`) — ровно трупное состояние,
  которое смотрит `Compat.isCorpse`. `Sim.retire` (server) шлёт `retireShell`; клиентский
  `removeRetired` делает untrack(NativeBrainGuard)+forget(Animations)+release(Executor)+remove
  из мира. **При streaming/world_save A-Life рвёт тело даже при удержании** → corpse-гейт +
  дегадация Tie.lua должны покрывать и retirement, не только dehydrate.

### 5.4 ALifeSpeech (Shared)
- **`ProjectALife.Speech.alive` в этой сборной версии ОТСУТСТВУЕТ** (нет определения в
  присланном `ALifeSpeech.lua`). ZomboLewd зовёт его в трёх местах, обёрнутых в pcall
  (`ProjectAlife.lua` isCorpse; `ZomboLewdProjectAlifeTalk.lua` isDeadShell + offerSexHandler) —
  pcall тихо падает, ветка `alive==false` не выполняется. Итог: речевая ветка детекта трупа
  **inert (no-op), не крашится**. Детект трупа держится только на
  isDead/isFakeDead/isReanimatedForGrappleOnly/`ProjectALifeCorpseOf`. **u4: не полагаться на
  `Speech.alive`** (как и на TalkRowHook из §0 — ещё одна мёртвая точка расширения).
- `Speech.say` (`:350`): server-ветка шлёт caption `speech` игрокам в `earshot=40` (квадрат
  дистанции, `:368–374`); клиент/SP — `addLineChatElement`. uid берётся `Speech.variable(shell,
  "ALifeUID")` = modData `Project`+name = `ProjectALifeUID` (`:35`) либо переменная. Совпадает
  с §1 (uid = modData.ProjectALifeUID / ALifeUID).
- `Speech.face` гейтится `ShellSimulation.isOwner(shell)` и юзает `NativeBrainGuard.faceAimPoint`
  если есть → в MP NPC реально доворачивается только на клиенте-владельце; рефьюз/акцепт строка
  всё равно broadcast-ится. Мелочь для presentation.

### 5.5 ALifeDebugSpawner (Client)
- Админ-консоль подтверждает форму `admin.*`, которую читает `hydrateShell`: persistent,
  invulnerable, stationary, leash(x/y/z/radius), conducts, health, damageReduction/output
  (`buildArguments`). Это же объясняет, почему `SpawnService.dehydrate` уже отказывает
  admin-persistent актёрам (Tie.lua) — `ProjectALifeAdminPersistent` (`ShellAdapter:144`).
  Для u4: удержанные ZomboLewd шеллы = не-admin, поэтому защита Tie.lua (isSubdued/AnimInProgress)
  обязательна; админ-спавн инвулнерабл ломает некро/убийство (health-гейт сцены).

## 6. Обновлённый список «дослать» (приоритет для u4) — СТАТУСЫ по 3-й партии
> После третьей партии закрыты: **1-частично** (DeathInventory получен, но источник трупа НЕ он →
> всё ещё нужен Sim), **2 ✓**, **3 ✓**, **5 ✓** (SpawnService.dehydrate найден), **6 ✓** (v1.0.0),
> **7 ✓** (Talk/TalkIntents/Relations получены). Детали — §7/§8. Ниже — исторический список.
1. `ALifeDeathInventory.lua` (+ Sim-обработчик смерти/markCorpse) — источник `ProjectALifeCorpseOf`,
   снимает ли `ProjectALifeOwned`, где живёт corpse. ( corpse-гейты ZomboLewd, §3/§4.)
2. `ALifeNativeBrainGuard.lua` — что защищает `track` на удержанном шелле; снимает ли scrubShell.
3. `ALifeAnimations.lua` (текущей версии) — подтвердить `apply/clear`+`blocksLocomotion`+
   `ownsAnimation`+recoverPosture→`setBumpType("")` (§0/§5.1) и читает ли в этой сборке
   `ProjectALifeDragUntilMs` (главный вывод §0).
4. `ALifeBrain.lua` + `ALifeExecutor.lua` — прямые вызовы `Animations.apply` без lease-гейта (§0).
5. Серверная часть спавна: `SpawnService.dehydrate` / Sim / `debugSpawn`-хендлер — пайплайн,
   зовущий `ShellAdapter.createShell/hydrateShell`; где деактивируется шелл в save/streaming.
6. `ProjectALifeNPCs/mod.info` — зафиксировать версию аудита.
7. Гейт-модули диалога для u4-интеграции (§2): `ALifeTalk`, `ALifeTalkIntents`, `ALifeRelations`,
   `ALifeTalkMenu`(клиент) — подтвердить, что `stance/playerStance/choose/choiceReply` живы в
   этой сборке (в §0 TalkRowHook/`TalkIntents.addChoice`/`Talk.choiceHandlers` объявлены мёртвыми).

## 7. Карта точек расширения Project A-Life v1.0.0 (по факту, 3-я партия)

Это сводка «что реально живёт / что мертво» — заменяет предположения §0. Строки — из присланных файлов.

### 7.1 Аренда (lease) — что читается в v1.0.0
| ключ (modData) | кто читает | эффект | статус для u4 |
|---|---|---|---|
| `ProjectALifeDragUntilMs` | **НИКТО** (grep по всем 12 файлам = NONE) | — | **мёртв**. Комментарий ZomboLewd в `ProjectAlife.lua` («apply/clear refuse while DragUntilMs, ALifeAnimations.lua:572-576/1653/1698») для v1.0.0 **ЛОЖЬ**. |
| `ProjectALifeGroundRecoveryUntilMs` | `Animations.blocksLocomotion` (`:809`), конфликтует с `NativeBrainGuard.beginGetUp` (`:453`) | park шелла; снимает cancelForCombat/Locomotion | **жив, но хрупок**: `beginGetUp` перезаписывает его коротким `now+groundGetUpMs(1100мс)` (`:43/:453`) при попытке встать → длинный ZL-lease усекается; `scrubShell` стирает (§5.1). |
| `ProjectALifeDownedUntilMs` | `NativeBrainGuard.heldDown` (`:166`) (+ Executor/Movement из §0) | не даёт нативному watchdog поставить шелл | **жив**, но тоже под `ProjectALife`-wipe. |
- Единственный по-настоящему работающий в v1.0.0 «hold» = GroundRecovery+Downed, и **оба**
  затираются `ShellAdapter.scrubShell` (:201) и усекаются собственным кодом A-Life. → выводов
  §0 не меняем, но теперь с точными строками: **оборачивать `Animations.apply/clear` и
  `NativeBrainGuard.apply` напрямую** (см. §8).

### 7.2 Animations (Shared) — как затирается sex-bump
- `ownsAnimation` (`:788`): истинно только если есть `Animations.current/active[shell]` или
  переменная `ALifeGesture` или bump с префиксом `ALife` (`:792`). Чужой bump (ZL) → false.
- `recoverPosture` (`:822`) безусловно `setBumpType("")` (`:825`).
- `Animations.apply` (`:1074`) **всегда** дерёт `recoverPosture` (`:1097`/`:1100`) и затем
  `setBumpType(preset.bumpType)` (`:1104`) — чужой bump перезаписывается.
- `Animations.clear` (`:1051`) всегда `recoverPosture` (`:1062`) + `setBumpDone(true)` (`:1063`).
- `Animations.cancelForCombat` (`:1184`)/`cancelForLocomotion` (`:1198`) **возвращают false, если
  `blocksLocomotion(shell)`** (`:1185/:1200`) → вот где park-lease реально защищает от сброса.
- ВЫВОД: без собственной обёртки `apply/clear/NativeBrainGuard.apply` сцена ZomboLewd на живом
  NPC в v1.0.0 **гарантированно сбрасывается**; re-арм по `BumpDone` (u3) — пинг-понг (§0).

### 7.3 NativeBrainGuard (Shared) = настоящий «Fence»
- Модуля `ProjectALife.AIFence` **НЕТ** (grep = NO AIFence module). Fence-логика живёт здесь:
  `exitStandingReaction` (`:110`), `cutsReaction` (`:126`), `bumpOrphaned` (`:139`), `heldDown`
  (`:164`), `faceAimPoint` (`:187`), `apply` (`:481`), `track/untrack/isTracked` (`:1362/1375/1397`).
- **u4-фикс (конкретика к §0):** `Compat.installFenceHooks` в ZomboLewd хукаит `root.AIFence.apply`
  → это **no-op** (такого поля нет). Правильная цель — `ProjectALife.NativeBrainGuard.apply`:
  пропускать пер-кадр `Guard.apply` для шеллов в `Compat._held` (тот же паттерн). Плюс снять
  `heldDown`-помеху: он читает `ProjectALifeDownedUntilMs` — для «не вставать» держим Downed-lease.
- `track` (`:1362`) ставит owned/actor и делает `Guard.apply`; `untrack` (`:1375`) чистит
  `ShellSimulation.applied`, Campfires-защиту и кучу пер-шелл таблиц, **bump не восстанавливает**.

### 7.4 Talk (Server) — consent-гейт ЖИВОЙ, регистрация мёртвая
- **Живое:** `Talk.stance(record, player)` (`:109`, pcall `Relations.playerStance`, allied→friendly,
  дефолт neutral); `Talk.choose` (`:702`); `Talk.choiceReply` (`:684`); `Talk.lineOfSight` (`:692`);
  `Talk.handleClientCommand` (`:763`) роутит `talkChoose`→`Talk.choose`. Это **подтверждает §2-план
  (б)**: обёртка `Talk.choose` — рабочая точка; `Talk.choiceHandlers`/`TalkRowHook` для ZL-ид не нужны.
- **Гейты `choose` (по коду, = §2 «≤6 тайлов, LOS, не в бою, stance≠hostile, rate-limit 800мс»):**
  `Speech.authoritative()`; `listeners(player,6)` (`:707`, mateRadius 6); `lineOfSight` (`:722`);
  `inCombat`→"busy" (`:724`); `stance=="hostile"`→"hostile" (`:725`); `choice.friendly and
  stance~=friendly`→"not_friendly" (`:726`); `choice.answer and pending==nil`→"no_question" (`:728`);
  rate-limit `commandIntervalMs.talkChoose=800` (`:681`, гейт `:770`). Ответ `talkResult
  {uid,ok,reason,text,pending,stance}` (`:733/:686`) — форма из §2 подтверждена дословно.
- **Мёртвое (подтверждено §0):** в `ALifeTalk.lua` нет `TalkRowHook` и нет таблицы
  `Talk.choiceHandlers`; `Intents.addChoice` нет (см. 7.5). → оба серверных `register()` и клиентский
  `Compat.registerTalkIntent()` в v1.0.0 **no-op**; сцена не стартует, строка не появляется.
- `Talk.choose` для чужого id уходит в общий `Talk.respond` → **у ZL нет своего хендлера**; сцену
  обязан запускать наш wrapper `Talk.choose` до вызова оригинала (ветка id==ZLW_OFFER_SEX).

### 7.5 TalkIntents (Shared)
- `Intents.choices` — **статический** литерал (`:~130+`), функции `addChoice` **нет**. → §2-план (а)
  «shared-файл ZomboLewd вставляет строку в `Intents.choices`» — **единственный** способ добавить
  ряд (таблица общая клиент/сервер). Флаги ряда, которые уважает `choose`: `id`, `words`, `topic`,
  `friendly`, `answer`, `hidden`. `JOIN_REQUEST.friendly=true` (`~`) → эталон friendly-гейта (§1).
- pending-механизм (§1 «careful — только явное YES»): NPC ждёт ответ, если его реплика заканчивается
  на «?» (`Talk.awaitAnswer:313` ставит `pending="GENERIC"`), дальше работают `answer`-ряды YES/NO
  (`Intents.choices` id YES/NO, `Talk.choose:728` без pending → "no_question").

### 7.6 Relations / SpawnService / DeathInventory (Server, Shared)
- `Relations.playerStance` (`:~175`) приоритеты = §1 дословно: hostileOverride(true)→hostileToPlayerKeys
  →spawnStance/дефолт фракции→`Reputation.statusFor`→carefulPlayerKeys(`wariness=300000`≈5мин)
  →tolerateUntil; финальный hostileOverride(true). `hostileToPlayer` даёт **ложное false во время
  robbery-перемирия** (`memory.robberyTruce[key]`) → гейт консента держать на `playerStance`/`stance`
  (§1-нюанс подтверждён). `Relations.provoke` (`:~215`) — только registry-записи (игрока нет) → §1 верен.
- `SpawnService` (`Server`): **`SpawnService.dehydrate(uid,reason)` существует** → хук Tie.lua легален.
  `dehydrate` отказывает admin-persistent (`actor_persistent`, `:~adminPersistent`) если reason не
  forced (`admin_purge`/`scene_atomic_rollback`). `request()` вызывает `adapters.createShell`+
  `hydrateShell` (=ShellAdapter) → **это и есть серверный вызывающий спавн-пайплайн** (§4/§5.1 закрыт).
  `dehydrate`→`cleanupShell`→`scrubShell` (§5.1): при уходе игрока живой шелл сносится; для tied/in-scene
  обязателен отказ через Tie.lua (`isSubdued`/`AnimInProgress`). `forcedDehydrate` обходит защиту →
  u4 должен ретаращить lease/перепривязку после `scene_atomic_rollback`.
- `DeathInventory` (`Shared`): только `pending`-инвентарь для дропа при смерти (weak `__mode="k"`,
  uid+generation валидация в `add/restore`), спец-логика `Food:updateAge(false)` на сервере.
  **Не** пишет `ProjectALifeCorpseOf`. → corpse-источник остался в не-присланном Sim/Lifecycle.

## 8. Финальные u4-действия (v1.0.0) и что ещё дослать
**Что сделать в ZomboLewd (evidence-backed):**
1. **Consent/меню:** shared-файл добавляет ряд `{id="ZLW_OFFER_SEX", topic=..., words=..., friendly?}`
   прямо в `ProjectALife.TalkIntents.choices` (addChoice/TalkRowHook нет). Сервер: обернуть
   `ProjectALife.Talk.choose` — для нашего id: `Talk.stance` (hostile → отказать; careful →
   pending YES/NO) → `StartSceneWith` → `Talk.choiceReply{uid,ok,reason,text,pending,stance}`;
   чужие id → оригинал. Не полагаться на `Talk.choiceHandlers`/`TalkRowHook`/`Speech.alive`/`AIFence`.
2. **Удержание живого NPC:** обернуть `Animations.apply`+`Animations.clear` **и**
   `NativeBrainGuard.apply` для шеллов из `Compat._held` (паттерн текущего Fence-хука, но по
   правильному имени). Держать `ProjectALifeGroundRecoveryUntilMs`(park)+`ProjectALifeDownedUntilMs`
   (не вставать) и **переустанавливать их после `scrubShell`/`beginGetUp`** (оба их затирают/секут);
   ключ привязки — uid+generation, не Lua-объект шелла (`recoverShell` меняет объект).
3. **MP-безопасность:** `serverHealthScale=0.06` (~3HP) → в некро/drain сцене на MP не наносить
   урон NPC (или гейтить по `Sim.maximumFor`); учесть, что `SpawnService.retire`/`dehydrate` могут
   снести тело даже в сцене → corpse-гейт (`ProjectALifeCorpseOf`/grapple) + Tie.lua-отказ.
4. **Репутация принуждения:** серверный `Reputation.onPlayerProvoked/onPlayerDamagedActor`
   (`careful`→hostile на 24ч; `friendly/neutral`→hostile). Allied-фракция НЕ эскалирует (§5.2).

**Что всё ещё дослать (единственный незакрытый факт):**
- **Sim/Lifecycle-обработчик смерти NPC** (то, что ZL-коммент зовёт «Sim.markCorpse») — кто ставит
  `ProjectALifeCorpseOf` и снимает `ProjectALifeOwned`/`ProjectALifeActor`. Нужны точные условия,
  чтобы u4-детект «мёртвое/ожившее тело» совпадал с A-Life (сейчас держится только на
  isDead/isFakeDead/isReanimatedForGrappleOnly/CorpseOf-чтениях). Вероятные имена: `ALifeSim.lua`,
  `ALifeLifecycle.lua`, `ALifeDeath*.lua`. Это последний §8-пункт; остальной аудит закрыт на v1.0.0.

**Итог:** аудит API под u4 завершён по всем 13 присланным модулям + `mod.info` (v1.0.0). Главный
пересмотр: в v1.0.0 из трёх «аренд» u3 живёт только park/downed (и то затирается), а drag-аренда и
все talk-точки расширения (`TalkRowHook`/`addChoice`/`choiceHandlers`) **мертвы** — рабочая схема u4
= прямая вставка ряда в `Intents.choices` + обёртки `Talk.choose`/`Animations.apply/clear`/
`NativeBrainGuard.apply`.
