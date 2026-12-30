# u7 Handoff — мост между частями

Ветка `u7`, базис `ff5a699` (u6). Итог всех частей — единый релиз **v4.0.0-u7** (делает часть 3).
Порядок: 1–3 (часть 1) → 11 → 4 (часть 2) → 5–8 → 9–10 → релиз (часть 3).
Части 2–3: дописывайте свои разделы ниже, не переписывайте чужие.

---

## Часть 1 (проблемы 1–3) — выполнена кодом, живьём НЕ проверялась

Пути: `CL=42/media/lua/client/ZomboLewd`, `SH=42/media/lua/shared/ZomboLewd`.
Изменённые файлы: `CL/Mods/ProjectAlife.lua`, `CL/Animation/ZomboLewdAnimationHandler.lua`,
`CL/ContextMenu/ZomboLewdContextMenu.lua`, `.github/workflows/tests.yml`,
новые `tests/u7_test.lua`, `docs/u7_handoff.md`.
`SH/ZLCompat.lua` НЕ менялся (pickNear/claim/reach/mayFeed/mayDrain нетронуты).

### Проблема 1 — строка «предложить секс» (КРИТ, регрессия u4) — ИСПРАВЛЕНО (код)

`CL/Mods/ProjectAlife.lua`:
- `Compat.registerTalkIntent()` (547–606): `pcall(intents.addChoice, {...})` теперь
  **безусловный** (595–601), с живым `show = showForOppositeSex` (600). Дедуп по id:
  addChoice ЗАМЕНЯЕТ same-id строку (семантика A-Life 1.5.6, на которую ссылался u4);
  повторный вызов не дублирует. u4-страж `if not hookRegistered then` удалён — именно
  он оставлял строку невидимой (премисса u4 о дубле ложна).
- `TalkRowHook.register` сохранён (576–588): UI2-инъекция + `gate=offerSexGate`,
  `handler=offerSexHandler`, stances friendly/neutral/careful.
- DebugLog (требование b): наличие API — 559–564; `hookRegistered`/`addChoiceOk` — 603–604.
- Отложенный повтор (требование c, доп. причина подтверждена кодом: ранний `return false`
  без повтора при отсутствии `ProjectALife.TalkIntents` на OnGameStart):
  `retryRegisterTalkIntent` (528–545), очередь `Events.OnTick.Add` (558), одноразовое
  снятие `Events.OnTick.Remove` после успеха (537) либо по бюджету 3000 тиков (540–543,
  защита от вечного спина при отсутствии A-Life). Вызовы регистрации: load 609,
  OnGameStart 611.
- Consent-путь: `offerSexHandler` (careful-отказ u4; accept → `Compat.startLocalScene` u3)
  и `offerSexGate` НЕ менялись. Со строкой careful-отказ и «consensual без эскалации» (u6)
  снова достижимы — **подтверждено только кодом** (строка регистрируется, handler/gate
  прежние); живьём не проверялось, проверить в A/B части 3.
- Тесты: 4 substring-ассерта (страж удалён, live show, OnTick Add/Remove).

### Проблема 2 — джиттер/тряска камеры (КРИТ, регрессия u3) — ИСПРАВЛЕНО (код)

`CL/Animation/ZomboLewdAnimationHandler.lua`:
- **2a** дефолтный offset-разнос: `DEFAULT_SPREAD = 0.4` (112), `facingUnit(dir)` (116–130,
  константы `IsoDirections`, фолбэк (0,1)); в Play (238–244): если `assignedPos.offset`
  не задан конфигом, offset = симметричный разнос вдоль facing:
  `t = (idx - (#actors + 1) / 2) * DEFAULT_SPREAD` → для пары ±0.2 (0.4 тайла между
  актёрами, партнёр спереди по facing), solo t=0 (поведение соло не меняется).
  Конфигный offset honored как раньше. `holdPos` (261) = origin + offset.
- **2b** зона риалайна: `realignActor` (371) deadzone 0.05 → **0.2**, snap 0.35 без
  изменений. Мелкое расталкивание физикой теперь внутри deadzone → осцилляция не
  поддерживается.
- **2c** подавление расталкивания — НЕ сделано, и в changelog НЕ заявлять.
  Проверено по официальной B42 javadoc (projectzomboid.com/modding): есть
  `IsoMovingObject.setCollidable(boolean)/setSolid(boolean)` и
  `separate()/isPushableForSeparate()/isSolidForSeparate()`, но влияние этих флагов на
  separate() НЕ документировано; парного (character-vs-character) API нет. Глобальное
  отключение коллизий — слепой патч: проход сквозь стены + нетривиальный restore
  (зомби-экшен не вызывает собственные complete/stop — выход зомби обрабатывает
  партнёр). Джиттер устранён по причине (2a+2b), а не глушением коллизий.
- **2d / перепроверка A7 (u4) «consistent, no change»**: origin — ЦЕНТР тайла
  (208, `+0.5` включён; угловой вариант удалён).
  - «consistent» ПОДТВЕРЖДЕНО: при симметричном разносе оба актёра делят один origin,
    относительная геометрия пары не зависит от выбора corner/center.
  - «no change» ПЕРЕСМОТРЕНО с доказательством: угловой origin давал стартовый снап
    до sqrt(2)+0.2 ≈ 1.61 тайла от `originalPos` > `MAX_RESTORE = 1.0`
    (`SH/ZLCompat.lua:11`) → `complete()` (477–483) молча пропускал возврат позиции.
    Центр ограничивает placement sqrt(0.5)+0.2 ≈ 0.91 < 1.0.
    Доказательство: Play 203–208 + 261 (placement), complete 477–483 (restore-гейт).
- `selfDisable` (35–42) без функциональных изменений (только ввод). Ложный комментарий
  «collision suppression» в `start()` исправлен (564–567) — claim u3 был ложен.
- Тесты: 2a — 4 ассерта, 2b/2d — 2 ассерта.

### Проблема 3 — меню только при клике в точку тела (регрессия u4) — ИСПРАВЛЕНО (код)

`CL/ContextMenu/ZomboLewdContextMenu.lua`, `resolveContext` (183–281):
- Прямой клик по зомби/игроку — как раньше (187–196).
- **Основной источник** — зомби на клик-нутом квадрате `squares[1]` (226–230,
  `zombiesOnSquare` фильтрует мертвых/корпсов): ранжирование по расстоянию до клика
  БЕЗ радиус-гейта (235, `pickNear(primary, ..., math.huge)`); при отсутствии
  click-point — детерминированный lowest online id (239–245). Лежачее тело выбирается
  кликом в любую точку его квадрата.
- **pickNear — только фолбэк** (толпа/промах мимо квадрата): расширенные зоны,
  радиус **1.5** (247–257), только когда на клик-нутом квадрате зомби нет.
  Детерминированный тай-брейк по id сохранён (`ZLCompat.pickNear` не менялся,
  `SH/ZLCompat.lua:81–98`).
- Попутно в цепочке проблемы 3: `facingSquareCenter` (167–177) — u4 вызывал
  НЕСУЩЕСТВУЮЩИЙ `IsoDirections.getDirectionVector` (в B42 javadoc его нет; фолбэк
  всегда падал на квадрат игрока). Заменено на документированные `dx()/dy()`.
- Диспетчеризация меню по `isSubdued` (404) НЕ менялась.
- Тесты: 3 substring-ассерта + 4 функциональных ассерта pickNear (тай-брейк, радиусы).

### НЕ ЛОМАТЬ — подтверждение (код не тронут)

- `mayFeed`/`mayDrain` (`SH/ZLCompat.lua:47,65`) — без изменений.
- reach-гейт (Play 183–197) — без изменений: отказ + HaloText, без телепорта;
  стартовый снап идёт ПОСЛЕ гейта (при центре placement игрока ≤ 0.91 тайла;
  снап зомби ограничен reach 1.5 + геометрией тайла — природа u3 не изменена).
- Kill-логика complete/stop (447–549) — без изменений (килл только Complete+mayDrain,
  никогда на abort; инвентарь/верёвка через Kill, не becomeCorpse).
- Меню по `isSubdued` (ContextMenu 404) — без изменений.
- `ZLCompat.claim` (54) — без изменений (ваншот-латч complete/stop).

### Что покрыто тестами

`tests/u7_test.lua` — 17 проверок (harness как u3: чтение файлов строками +
substring-ассерты; плюс функциональные проверки чистого pickNear).
Подключение: `.github/workflows/tests.yml:25–26`, ОДНА запись `u7 unit tests`.
Части 2–3: свои тесты добавляйте отдельными записями, эту не дублировать.
НЕ покрыто (строковые ассерты этого не доказывают): видимость строки в UI2/классике
в рантайме, поведение OnTick-ретрая, отсутствие джиттера в игре, facingUnit на живом
IsoDirections. Всё это — живая проверка A/B (часть 3).

### Готовые проверенные формулировки для CHANGELOG u7 (секция Fixed)

Только проверенное кодом/тестом; живьём часть 1 не проверялась — не добавлять «verified in-game».

- "Fixed: the 'Ask for sex' talk row is registered unconditionally with a live show
  predicate (same-id rows are replaced by Intents.addChoice, so no duplicates); when
  Project A-Life's talk API is not yet available at OnGameStart, registration retries
  on OnTick instead of silently disabling the row. The careful-refusal and
  consensual-without-escalation paths are reachable again (code-verified)."
- "Fixed: scene jitter — actors without a configured offset are spread 0.4 tiles apart
  along the facing instead of snapping to a single point, and the scene realign
  deadzone is widened from 0.05 to 0.2 (snap threshold 0.35 unchanged)."
- "Fixed: scene origin uses the tile center, keeping the initial placement within
  MAX_RESTORE so the end-of-scene position restore is no longer skipped."
- "Fixed: context-menu targeting — the clicked square is the primary zombie source
  again (prone bodies are selectable by clicking anywhere on their square); pickNear
  is now a crowd/near-miss fallback with a 1.5-tile radius and the deterministic
  id tie-break."

НЕ писать: «коллизии глушатся» / «collision suppression» (2c не сделано),
«проверено в игре» (не проверялось).

### Наблюдения для частей 2–3

- **Consent-путь (часть 2, 11→4):** эскалация живёт в `offerSexHandler` →
  `Compat.startLocalScene` (SP) и серверном Talk; handler/gate частью 1 не менялись.
  При правках не сломайте безусловный addChoice и OnTick-ретрай (тесты u7 их охраняют).
- **Reach-гейт:** не тронут; снап после гейта. Центр origin уменьшил стартовый
  снап игрока (≤0.91 против ≤1.61 у угла) — это в пользу «нет телепорта».
- **Busy (часть 3):** синхронный busy-latch удобно вешать на complete/stop —
  `ZLCompat.claim` уже ломает взаимную forceComplete/forceStop рекурсию;
  зомби-экшен не проходит через собственные complete/stop (выход зомби делает
  партнёр в complete 456–470 / stop 505–527) — учитывайте при latch.
- **A7/origin:** результат перепроверки выше (центр включён, с доказательством).
- **B42 API (по официальной javadoc):** `IsoDirections.getDirectionVector` НЕ
  существует (реально: `dx()/dy()/ToVector()`); `setCollidable/setSolid` есть, но
  их влияние на `separate()` не документировано — не использовать вслепую.
- **Версия:** `ZLCompat.PATCH` и `42/PATCH_VERSION.txt` остались `4.0.0-u6`
  (тесты их сравнивают, u3 marker). Бамп до u7 — часть 3 (релиз).
- **u4-тесты:** могут ассертить старые строки (радиус 0.5 / страж hookRegistered).
  Если CI красный по u4_test — это ожидаемый конфликт с исправлением регрессий
  u4; часть 1 разруливает это до пуша.

### НЕ сделано: 4–11, релиз

Проблемы 4–11 не трогались (эскалация/SP-ветки без изменений, локальных SP-заплаток
нет). Мерж в main, тег и релиз v4.0.0-u7 — НЕ делались (часть 3).

---

## Часть 2 (проблемы 11, 4) — выполнена кодом, живьём НЕ проверялась

Изменённые файлы: новые `SH/ZLCore.lua`; `SH/ZLCompat.lua`,
`SH/ZomboLewdZombieHandler.lua`, `SV/ZomboLewdServerCommands.lua`,
`SV/Mods/ZomboLewdProjectAlifeTie.lua`, `SV/ZomboLewdSubduedPersistence.lua`,
`CL/ZLSexPlay.lua`, `CL/Mods/ProjectAlife.lua`,
`CL/Animation/Effects/ApplyBasicTraits.lua`, `tests/u7_test.lua` (расширен),
новый `tests/u7_parity_test.lua`, `.github/workflows/tests.yml`.
Проблемы 5–8 этим разделом НЕ сделаны (по порядку работ — часть 3).

### Проблема 11 — архитектура SP/MP (correction of authority divergence)

Реализованы A + B + C. **D (loopback notifyScene→ServerCommands.X) НЕ применена** —
A осуществима в объёме четырёх путей.

- **A — ядро `SH/ZLCore.lua`** (новый файл, `_G.ZLCore`). Транспорт решает только ГДЕ:
  SP вызывает ядро напрямую, MP-клиент шлёт команду, MP-сервер (`ServerCommands`)
  вызывает ТО ЖЕ ядро и добавляет лишь сеть (broadcast/relay).
- **B — чистые предикаты в `SH/ZLCompat.lua`**: `inReach(ax,ay,az,bx,by,bz,radius)`
  (тот же гейт, что старый серверный inReach: same-z + Chebyshev≤3, nil-fail-closed),
  `inReachSum(ax,ay,bx,by,maxSum)` (гейт AskSex, Manhattan-12, семантика один-в-один),
  `mayEscalate(consensual, isShell)`, `isLivingShell(md, flags)`,
  `isDeadShell(md, flags)` (объединённая «правда» старого серверного
  `livingAlifeShell` и клиентского `Compat.isCorpse`), `sceneLeaseHeld(md)`,
  `drainSpent(md)`, `COMMAND_REACH = 3`. `flags = {dead, fakeDead, grappleOnly,
  speechAlive}` — tri-state, nil=«неизвестно» никогда не дисквалифицирует
  (сохраняет pcall-фолбэки обеих старых реализаций).
  Расхождение `Speech.alive`: ДОБАВЛЕНО в общий серверный предикат (обоснование —
  комментарием в `ZLCompat.isLivingShell`); при недоступном Speech флаг nil →
  поведение старое серверное.
- **C — флаги для dedicated в modData** (обобщение приёма u6): `zomboLewdDrained`
  и `zomboLewdSceneLease` пишет/снимает только ядро; `ServerCommands` больше не
  владеет маркером drained; `ZLCore` не читает клиентский глобал
  `_G.ZomboLewdProjectAlife` (он остаётся клиентским held-кэшем — оптимизацией).
- Удалённые дублистины из `SV/ZomboLewdServerCommands.lua`: локальные
  `livingAlifeShell`, `escalateProvoked`, `inReach`, `argsInRange` — теперь только
  определения в SH/ZLCompat (apply — в SH/ZLCore). Инлайн-гейты в
  UpdateSubdued/RestoreState/SceneStart/Drain/NecroStart/AcceptSex/AskSex/
  RestoreCorpse переведены на общие предикаты один-в-один (семантика не менялась).
- Единая реализация isCorpse: `Compat.isCorpse` (CL/Mods/ProjectAlife.lua) и
  гейт `ForceSubdue` (SH) теперь делегируют `ZLCore.isDeadShell` → одна
  реализация на клиента, SP и dedicated (раньше на dedicated guard не работал
  вовсе — глобал клиентский).

#### API для части 3 (фактические пути/сигнатуры)

`42/media/lua/shared/ZomboLewd/ZLCore.lua`:
- `ZLCore.subdue(player, zombie, consensual, opts{maintain}) -> bool`
- `ZLCore.release(player, zombie) -> bool`  ← **общий SP-путь для «Развязать» (проблема 8)**:
  `ZombieHandler.Release` не-клиентская ветка уже идёт через него (reach-гейт +
  ForceRelease, как ServerCommands.Release)
- `ZLCore.startScene(player, args{targetId, consensual, maintain}) -> bool` (false = отказ)
- `ZLCore.endScene(player, args) -> bool`
- `ZLCore.drain(player, target, opts{refuseLivingShell}) -> bool`
- помощники: `ZLCore.inReach(a, b, radius)`, `ZLCore.isLivingShell(zombie)`,
  `ZLCore.isDeadShell(zombie)`, `ZLCore.squareCoords(o)`, `ZLCore.modDataOf(zombie)`,
  `ZLCore.shellFlags(zombie)`
`42/media/lua/shared/ZomboLewd/ZLCompat.lua`:
- **`ZLCompat.inReach(...)` — общий reach-гейт для проблемы 6** (командный слой,
  Chebyshev≤3 + тот же z). Сценевый reach (`ZLCompat.reach`/`MAX_REACH=1.5`) —
  НЕ трогался, семантика живьём-подтверждённая.

Владельцы состояния (для 7): `busy` НЕ менялся — по-прежнему `CL/ZLSexPlay.lua`
(`activeSexScenes`, `markBusy/clearBusy`); `isBusy` u1-логику не трогали.

#### Гипотезы 11 — результат чтения кода

- **(a) ПОДТВЕРЖДЕНО.** `SH/ZomboLewdZombieHandler.lua:596` (до правки):
  `if isServer() then return end`, а в SP `isServer()==true` (премисса самого
  мода: `ZombieHandler.Subdue:554` — в SP идёт в else-ветку «сразу локально»;
  `offerSexHandler` в SP идёт в `isServer()`-ветку). Значит удержание связанных
  (`_ZLOnZombieUpdate`) в SP не работало вовсе. Исправлено: гейт
  `if isServer() and getPlayer() == nil then return end` (пропуск только
  dedicated — там нет локального игрока; MP-клиент не затронут), повторное
  удержание помечено `maintain` (см. ниже про репутацию).
- **(b) ОПРОВЕРГНУТО (частично).** Запись `md.zomboLewdDrained = true` в SP
  существовала: `CL/Animation/Effects/ApplyBasicTraits.lua:254` (else-ветка
  Complete-хендлера; предпосылка «в клиентском ApplyBasicTraits записи нет»
  ложна). Одноразовость в SP держалась и на маркере, и на «цель мертва».
  После u7 запись инкапсулирована в `ZLCore.drain` (один путь для SP и MP);
  inline-копия удалена. `zlCanFeed` читает тот же маркер — mayFeed НЕ сломан.

### Проблема 4 — эскалация репутации в SP

Чинится ТОЛЬКО через ядро 11, локальной SP-заплатки нет.
- Триггер эскалации — `ZLCore.escalate` → `ZLCompat.mayEscalate(consensual,
  isLivingShell)` → `ProjectALife.Reputation.onPlayerProvoked` (pcall, как раньше).
- SP-достижимость: «Связать верёвкой» (`subdueWithRope` → `ZombieHandler.Subdue`),
  принудительная сцена (`runZombieScene` → `Subdue(target, consensual)` и
  `notifyScene("SceneStart")` → в SP теперь `ZLCore.startScene`) — тот же гейт,
  тот же living-shell предикат, что в MP-сервере. Принуждение нейтрального NPC в
  SP меняет отношение; consensual (диалог) — нет. Килл-путь суккуба не тронут
  (репутация от килла — механика A-Life).
- **Намеренные изменения MP-поведения (обоснование):** (1) служебные перепривязки
  теперь НЕ провоцируют: hold-loop (`_ZLOnZombieUpdate`) и post-load persistence
  помечены `maintain` (раньше MP-команда Subdue от них эскалировала — расходилось
  с u6-сплитом consensual/forced); (2) повторная укладка в cleanup сцены получает
  `consensual` из сцены (`ZombieHandler.Subdue(zomb, consensual)`), после
  consensual-сцены больше не провоцирует. Принудительные перепривязки
  (ZLHandleZombie finishTarget) провоцируют, как раньше, в обоих режимах.
- **Принятая асимметрия (обоснована в коде):** `refuseLivingShell` в Drain —
  только MP-сервер (u4-рационал сетевой: health-scale убивает шелл у всех
  клиентов; в SP второй копии нет, живьём проверенный флоу «падает только от
  килла суккубом» сохраняется). Не «разъезд», а документированный policy-opt-in.

### Тесты части 2

- `tests/u7_test.lua` — расширен предикатами 11 (inReach/inReachSum/mayEscalate/
  isLivingShell/isDeadShell/sceneLeaseHeld/drainSpent, ~45 проверок).
- `tests/u7_parity_test.lua` — новый (harness u3: file-string ассерты): 1) у
  ServerCommands Subdue/Release/SceneStart/Drain/UpdateSubdued есть SP-достижимый
  эквивалент через ядро; 2) определения гейтов только в SH/ZLCompat, серверных
  локальных определений больше нет; 3) dedicated-флаги пишутся в modData ядром,
  ядро не читает клиентские глобалы; 4) нет двух реализаций одного предиката
  (isCorpse/living-shell/drained/lease). Оба файла подключены отдельными
  записями в `.github/workflows/tests.yml` (запись части 1 не дублирована).
- **Формулировка-обязательство: паритет обеспечен статически (тест читает файлы и
  чистые предикаты), живой MP не проверен.**

### Готовые проверенные формулировки для CHANGELOG u7 (часть 2)

Architecture:
- "New shared authority core (ZLCore/ZLCompat): the subdue, scene start/end,
  drain and release paths run the same gates (proximity, consensual/maintenance
  reputation escalation, once-per-target modData markers, scene lease) in
  single-player, on the MP client's behalf and on the dedicated server;
  ServerCommands is transport only. No loopback into server handlers."
Fixed:
- "Reputation escalation for forced ties and forced scenes now works in
  single-player as well as multiplayer (it used to live only in the MP server
  command handlers). Consensual dialog scenes still never provoke, and service
  re-binds (post-save restore, stand-up re-apply, end-of-consensual-scene
  re-tie) no longer re-provoke reputation in either mode."
- "A tied zombie that is stood back up is re-tied in single-player again:
  the hold loop used to return early whenever isServer() was true, which
  includes single-player."
- "The corpse/living-shell check now has one shared implementation, so the
  dedicated server (which never sees the client-only A-Life compat global)
  applies the same guard as clients."
Known limitations (обязательно указать в релизе, пока нет зелёного живого MP):
- "SP/MP authority parity is enforced statically (tests/u7_parity_test.lua);
  live multiplayer behaviour has not been verified yet."
- "RestoreState/RestoreCorpse, the necro lease and the player-player proposal
  flow remain server-command-only (outside the u7 four-path scope)."

### НЕ сломано (код-ревизия)

- mayFeed (`ZLCompat.mayFeed` не менялся; zlCanFeed читает тот же modData-маркер),
  килл только по Complete+mayDrain (гейт в ApplyBasicTraits не тронут, ядро
  исполняет ту же последовательность), reach-гейт сцены (AnimationHandler.Play),
  Kill-не-becomeCorpse, меню по isSubdued, фиксы части 1 (1–3) не трогались.

## Часть 3 (проблемы 9–10, релиз) — заполняет часть 3
