# ⛔ DISCONTINUED — патч-слой закрыт

> # ➡️ **[Let's have some fun (LHSF)](https://github.com/QuasarHeartofOmega/pz-lhsf)**
> ### Активная ветка: **[v0.1-alpha](https://github.com/QuasarHeartofOmega/pz-lhsf/tree/v0.1-alpha)**

---

## 1. Статус и дата

| | |
| --- | --- |
| **Статус** | Разработка прекращена, репозиторий **архивирован (read-only)** |
| **Дата закрытия** | **2026-12-31** |
| **Последняя ревизия** | **u10** (WIP; живой MP-прогон не подтверждён) |
| **Объём заморозки** | Патч-слой целиком, ветки u1–u10 |
| **Что дальше здесь** | Ничего. Правки, релизы, issues и PR не принимаются |

---

## 2. Преемник

**[Let's have some fun (LHSF)](https://github.com/QuasarHeartofOmega/pz-lhsf)** —
самостоятельный мод (mod id `LHSF`), вся логика написана с нуля, сервер является
**единственным владельцем сцены**. Ассеты оригинала сохранены со 100 % указанием авторов.

- Репозиторий: **https://github.com/QuasarHeartofOmega/pz-lhsf**
- Активная ветка развития: **https://github.com/QuasarHeartofOmega/pz-lhsf/tree/v0.1-alpha**

> # ➡️ Все обновления — только там: **[Let's have some fun (LHSF)](https://github.com/QuasarHeartofOmega/pz-lhsf)**

⚠️ **Несовместимость.** LHSF и **ZomboLewdFramework нельзя включать одновременно**: они
перекрывают одни и те же текстуры, `fileGuidTable.xml` и имена анимаций. При установке LHSF
отключите/удалите ZomboLewdFramework (и наоборот) — иначе поведение непредсказуемо, вплоть
до падения игры.

---

## 3. Причины закрытия

Дело не в отдельных багах, а в **архитектуре**. У сцены нет единого владельца: `client`,
`server` и `shared` независимо реконструируют её состояние, и каждая правка добавляет ещё один
источник истины. Следствия, накопленные за u1–u10:

- **7 механизмов удержания тела** одновременно;
- **232 `pcall`** — подавление вместо устранения ошибок;
- **49 проверок `isClient`/`isServer`** — ветвление вместо модели владения;
- **фиксы по кругу**: гейт дистанции правился 7 раз, геометрия сцены ходила
  u1 → u3 → u7 → откат в u8.

Пока владелец сцены не становится единственным, патч-слой может только перемещать дефекты.
Патчами это не лечится — требуется переписывание, что и сделано в LHSF.

u10 был применён корректно, но живой прогон показал, что ключевые сценарии не работают (см. § 4).

---

## 4. Полное известное состояние u10

Подтверждено живым прогоном:

1. **Coop: предложение игроку не срабатывает.** После сообщения `replacing dead player`
   `getOnlineID()` возвращает **-1**; `isRemotePlayer` отсекает живого удалённого игрока, и
   входной гейт его не пропускает.
2. **MP: некро теряет тело.** Клиентский `reanimate` создаёт тело с **id = -1**, движок вычищает
   его как протухшее (`removing stale zombie id=-1`) — труп исчезает у инициатора.
3. **SP: анимация сбрасывается через ~35 мс**, очередь одевания затирается — действие не
   доживает до воспроизведения.
4. **Серверный краш** `ZomboLewdTraits.lua:18`: `PZAPI.ModOptions = null` на сервере
   (объект существует только на клиенте).
5. **Два дефекта самого u10:**
   - `pendingSceneAt or getTimestampMs()` — при Lua-truthy нуле (`0` истинно в Lua) ветвление
     ведёт себя иначе, чем задумано;
   - индекс слота берётся из остатка `available`, а не из исходного списка.

---

## 5. Что здесь НЕ исправляется

- ничего из § 4 — включая падения выделенного сервера и потерю тела в MP;
- новые версии/ревизии (`u11`, релизы, горячие фиксы) не выпускаются;
- issues и PR не разбираются (репозиторий read-only);
- совместимость с будущими билдами Project Zomboid B42 не обеспечивается.

Если нужен рабочий вариант — переходите на **LHSF**; если нужен именно исторический код u10 —
он доступен здесь без изменений.

---

## 6. Куда идти за обновлениями

| Нужно | Идти |
| --- | --- |
| Развитие, фиксы, новые версии | **[LHSF](https://github.com/QuasarHeartofOmega/pz-lhsf)** · [v0.1-alpha](https://github.com/QuasarHeartofOmega/pz-lhsf/tree/v0.1-alpha) |
| История патч-слоя (u1–u10, теги, релизы) | этот репозиторий, **без изменений** |
| Оригинальный мод B41 | https://github.com/G-Vodan/LLZomboLewd · wiki: https://github.com/G-Vodan/LLZomboLewd/wiki |
| Русская версия B42 (базис 4.0.0) | **slava-1a** — [playground.ru](https://www.playground.ru/project_zomboid/file/project_zomboid_zombolewd_seks_s_zombi_i_nps_na_russkom_dlya_versii_b42-1793288) |
| Вопросы по правам / takedown | **LHSF** (порядок перенесён туда, см. `NOTICE.md` § 8) |

### Инвентаризация сохранённой истории (на момент закрытия)

- **Ветки:** `main`, `u1`, `u2`, `u3`, `u4`, `u6`, `u7`, `u8`, `u9`, `u10` (9 патч-веток;
  отдельной ветки `u5` в репозитории нет — u5 существовал как тег/релиз).
- **Теги:** `v4.0.0-base`, `v4.0.0-u1` … `v4.0.0-u8` (9 тегов; тегов `u9`/`u10` не выпускалось).
- **Релизы:** 8 (`v4.0.0-u1` … `v4.0.0-u8`), все помечены Pre-release; в каждый добавлена плашка
  о закрытии, названия, prerelease-флаг и Latest не менялись.
- Ветки, теги, релизы и коммиты **не удалялись**, история не переписывалась, force-push не
  выполнялся.

---

## 7. ⚠️ Ручное удаление трёх файлов при установке старых версий патча

Кто ставит **старые ревизии** этого патча (u1–u8 и ранее выпущенные архивы), обязан сделать то,
что архив сам сделать не умеет (он только заменяет файлы, но не удаляет):

1. `42/media/lua/client/ZomboLewdDebug.lua`
2. `42/media/lua/server/ZomboLewd/ZomboLewdServerModOptions.lua`
3. `42/media/AnimSets/player/actions/__AnimSetTemplate.xml`

**Без удаления второго файла выделенный (dedicated) сервер падает при старте.**
Памятка также лежит в архиве: `42/REMOVE_AFTER_INSTALL.md`.

Порядок установки остаётся прежним: сначала **оригинал**, затем файлы патча **с заменой**
(установка только патча даёт битые текстуры и пустой постер; вторая папка мода с тем же id
`ZomboLewdFramework` недопустима).

---

## 8. English summary

**Status: discontinued 2026-12-31, repository archived (read-only). Last revision: u10 (WIP,
live MP run not verified).**

Successor: **[Let's have some fun (LHSF)](https://github.com/QuasarHeartofOmega/pz-lhsf)** —
standalone mod (id `LHSF`), logic rewritten from scratch, the server is the single owner of the
scene. Active branch: **[v0.1-alpha](https://github.com/QuasarHeartofOmega/pz-lhsf/tree/v0.1-alpha)**.

Why: the architecture — not individual bugs — has no single scene owner; `client`, `server` and
`shared` reconstruct scene state independently (7 body-hold mechanisms, 232 `pcall`, 49
`isClient`/`isServer` checks, circular fixes: distance gate edited 7 times, scene geometry
u1 → u3 → u7 → reverted in u8). Patches cannot cure this.

Known broken in u10 and **not** fixed here: coop offer never fires (`getOnlineID()` = -1 after
"replacing dead player", `isRemotePlayer` drops the live remote player); MP necro body is stripped
with `id = -1` ("removing stale zombie id=-1"); SP animation resets after ~35 ms and the dressing
queue is overwritten; dedicated-server crash at `ZomboLewdTraits.lua:18` (`PZAPI.ModOptions` is
null server-side); plus two defects in u10 itself.

⚠️ Do **not** enable LHSF and ZomboLewdFramework at the same time — overlapping textures,
`fileGuidTable.xml` and animation names.

If installing an old patch revision, **manually delete** `ZomboLewdDebug.lua`,
`ZomboLewdServerModOptions.lua` and `__AnimSetTemplate.xml` — otherwise the dedicated server
crashes at startup.

Original B41 mod: https://github.com/G-Vodan/LLZomboLewd (wiki:
https://github.com/G-Vodan/LLZomboLewd/wiki) · Russian B42 port (basis 4.0.0): **slava-1a** on
[playground.ru](https://www.playground.ru/project_zomboid/file/project_zomboid_zombolewd_seks_s_zombi_i_nps_na_russkom_dlya_versii_b42-1793288).

History preserved: branches, tags and releases are untouched and readable.
