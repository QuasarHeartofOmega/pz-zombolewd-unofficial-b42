# Аудит API Project A-Life под u4 (2026-12-30)

Источник: файлы A-Life, присланные мейнтейнером (Talk, TalkIntents, TalkMenu, Relations,
Reputation, FactionShare, CustomFactions, Catalog, CatalogParser, Animations,
AnimationClient, ProfileHydrator, Brain, Executor, Movement, Speech, StatusStore,
CustomFactionClient, Watchdog). Версия A-Life не зафиксирована (mod.info не прислан).
Код ZomboLewd не менялся; это заметка к плану u4.

**Обновление 2026-12-30 (вторая партия файлов, досланы):** Server — `ALifeShellAdapter`,
`ALifeReputation`; Shared — `ALifeSpeech`, `ALifeShellSimulation`; Client — `ALifeDebugSpawner`.
Эти файлы закрывают вопрос «кто пишет `ProjectALifeOwned`» (§4, п.2) и дают новые
поверхности для u4 (§5). Версия по-прежнему не зафиксирована: `42/mod.info` — это ZomboLewd,
`mod.info` Project A-Life (`ProjectALifeNPCs`) не пришёл.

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
  кто ставит `ProjectALifeCorpseOf` при смерти — всё ещё не прислано, дослать DeathInventory.)
- Приоритеты stance: hostileOverride → hostileToPlayerKeys → дефолт фракции → репутация →
  carefulPlayerKeys (настороженность ~5 мин) → tolerateUntil.
- `Reputation.statusFor(player, shell)` принимает шелл напрямую (modData.ProjectALifeFactionId
  или реестр по UID). Обновление: FactionId/Owned пишет `ALifeShellAdapter` (§4/§5.1);
  кто ставит `ProjectALifeCorpseOf` — всё ещё не прислано (дослать DeathInventory/Sim-смерть).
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

- mod.info A-Life (`ProjectALifeNPCs`) — зафиксировать версию аудита; по-прежнему не прислан.
- **ЗАКРЫТО (вторая партия):** кто пишет `ProjectALifeOwned`/`ProjectALifeFactionId` — это
  `ALifeShellAdapter` (см. §5.1). `ShellAdapter.createShell` пишет `ProjectALifeOwned=true`
  (`ALifeShellAdapter.lua:104`) + `ProjectALifeUID/Generation/SpawnedAtMs/Conduct/Flashlight`
  (:105–113) и переменные шелла `ALife/ALifeActor/ALifeUID/ALifeGeneration` (:99–102).
  `ShellAdapter.hydrateShell` пишет `ProjectALifeFactionId` (`:138`) + `ProfileId/Activity/Intent`
  (:137–140) и admin-поля (`:143–150`). Вызывается серверным спавн-пайплайном (SpawnService/Sim,
  файл не прислан). Т.о. `ProjectALifeFactionId` берётся из записи актёра (`actor.factionId`),
  а не вычисляется на шелле.
- **OPEN:** `ProjectALifeOwned` пишется только на живой шелл. Кто ставит `ProjectALifeCorpseOf`
  и снимает `ProjectALifeOwned` при переходе в труп — в присланных файлах НЕТ. `ShellAdapter`
  требует `ALifeDeathInventory` (`:6`) и зовёт `ProjectALife.DeathInventory.clear(shell)` в
  `scrubShell` (`:194`), а в §1 (ProjectAlife.lua) коммент ZomboLewd говорит про
  «Sim.markCorpse sets ProjectALifeCorpseOf» → **дослать `ALifeDeathInventory.lua`** (и/или
  Sim-обработчик смерти) для corpse-гейтов ZomboLewd.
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
  удержанный шелл проходит через `track`. Файл не прислан → **дослать `ALifeNativeBrainGuard.lua`**
  (проверить, защищает ли track удержанное состояние и снимает ли его scrubShell/untrack).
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

## 6. Обновлённый список «дослать» (приоритет для u4)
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
