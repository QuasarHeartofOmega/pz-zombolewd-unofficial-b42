# Аудит API Project A-Life под u4 (2026-12-30)

Источник: файлы A-Life, присланные мейнтейнером (Talk, TalkIntents, TalkMenu, Relations,
Reputation, FactionShare, CustomFactions, Catalog, CatalogParser, Animations,
AnimationClient, ProfileHydrator, Brain, Executor, Movement, Speech, StatusStore,
CustomFactionClient, Watchdog). Версия A-Life не зафиксирована (mod.info не прислан).
Код ZomboLewd не менялся; это заметка к плану u4.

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
- Приоритеты stance: hostileOverride → hostileToPlayerKeys → дефолт фракции → репутация →
  carefulPlayerKeys (настороженность ~5 мин) → tolerateUntil.
- `Reputation.statusFor(player, shell)` принимает шелл напрямую (modData.ProjectALifeFactionId
  или реестр по UID). Кто пишет ProjectALifeFactionId/CorpseOf — в присланных файлах не найдено
  (вероятно Sim/Spawner; дослать при необходимости).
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
- mod.info A-Life (зафиксировать версию аудита).
- Кто пишет ProjectALifeFactionId / ProjectALifeCorpseOf / ProjectALifeOwned на сервере
  (Sim/Spawner/Watchdog-bindings) — для инвалидации кэша и corpse-гейтов.
- ALifeSpeech.authoritative подтверждён (server-only); клиентский stance в меню берётся из
  status-пейлоада — сверить при реализации.
