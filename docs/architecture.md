# Архитектура «Меридиан-7»

Коротко: Godot 4.8 + GDScript со статической типизацией; правила — в чистых скриптах, сцены — тонкие адаптеры, тексты — по ключам локализации.

## Стек и внешние зависимости

- **Godot 4.8** (проверено на 4.8.stable), рендер GL Compatibility, окно 1280×720.
- **GDScript**, статическая типизация; без C# и тяжёлых фреймворков.
- **Dialogic 2** — единственный обязательный плагин; версия фиксируется при подключении (T-005), файлы кладутся в `addons/dialogic/`. Таймлайны — в `res://dialogs/`.
- **Локализация:** встроенный `TranslationServer` Godot + тонкий `Loc` (T-004); исходный язык `ru`, другие языки в срез не входят.
- **Боевой слой — свой компактный.** Популярные шаблоны не импортируются целиком (Pop Tactics платный, `godot-tactical-rpg` — 3D); идеи берутся, код пишется под наши правила.
- **TileMapLayer** (изометрия, тайл 32×16) + Y-sort; путь — `AStarGrid2D` в изометрическом режиме.
- Сторонние ассеты/библиотеки — только с совместимой лицензией (MIT/CC0/CC-BY) и зафиксированной версией. `legacy/` — архив старого TS-каркаса (`.gdignore`), не зависимость.

## Структура

```text
project.godot
scenes/                 main.tscn; позже character_creation/, world/, combat/, ui/
scripts/
  core/                 чистые правила: skill_check.gd, character_rules.gd, combat_rules.gd, loc_core.gd…
  autoload/             game.gd (RNG, состояние, Game.check), loc.gd (Loc.t)
  combat/               узлы боя: доска, юниты, контроллер хода
  world/                исследование, карты, триггеры
  ui/                   HUD, создание персонажа, меню (без формул)
dialogs/                таймлайны Dialogic (.dtl) + README
loc/                    файлы локализации: ru (исходник), позже другие языки
data/                   JSON: персонажи/пресеты, перки, оружие, враги, предметы, бои, сцены
assets/                 графика/звук (плейсхолдеры с лицензией)
tests/                  run_tests.gd, test_case.gd, test_*.gd, fixtures/
docs/                   GDD.md, architecture.md, plan.md, prompts/
legacy/                 архив старого TypeScript-каркаса (не трогать)
```

Пустые папки «на будущее» не создаются: структура появляется по задачам плана.

## Слои и запреты

| Слой | Можно | Нельзя |
|---|---|---|
| `scripts/core/*` | Чистые функции и данные, `preload`, переданный параметром `RandomNumberGenerator` | `Node`, `get_tree()`, UI, ввод, звук, файлы, `Game`, `randi()`, `randomize()`, `Time`/`Date` |
| `scripts/autoload/game.gd` | Композиция: RNG, состояние забега, `Game.check`, сигналы | Формулы правил (делегирует в `core`) |
| `scripts/autoload/loc.gd` | Обёртка над `TranslationServer`, форматирование аргументов | Хранение текстов в коде |
| `scripts/combat/*`, `scripts/world/*` | Узлы сцены, ввод, анимации, вызовы `core`/`Game` | Дублирование формул урона/шансов/проверок |
| `scripts/ui/*` | Отрисовка состояния, ввод, вызовы действий | Хранение правил, мутация состояния в обход контроллера |
| `dialogs/*` | Таймлайны Dialogic, мост проверок/локализации | Своя формула проверки, захардкоженные тексты в обход ключей |
| `data/*`, `loc/*` | Контент, ключи и тексты | Секреты, исполняемый код |

Состояние забега и сохранения — только JSON-сериализуемые данные (словари, массивы, числа, строки, bool).

## Проверки навыков и характеристик (T-002 + T-003)

`scripts/core/skill_check.gd` (`class_name SkillCheck`):

```gdscript
SkillCheck.roll_die(rng) -> int
SkillCheck.combined_value(primary, secondary = 0) -> int
SkillCheck.resolve(die, primary_value, secondary_value = 0, difficulty = 10,
                   modifier = 0, crit_fail_max = 1) -> Dictionary
```

- `resolve` возвращает `{ die, total, difficulty, outcome, success, critical }`; `outcome` — `SkillCheck.Outcome` (`CRITICAL_FAILURE`, `FAILURE`, `SUCCESS`, `CRITICAL_SUCCESS`).
- Натуральная 20 — всегда крит. успех. Крит. провал — при `die <= crit_fail_max` (1 обычно, 0 у `lucky`, 2 у `unlucky`). При `crit_fail_max = 0` натуральная 1 разрешается по сумме.
- `combined_value(p, s) = p + floor(s / 2)`.

**Персонаж (T-003).** `scripts/core/character_rules.gd` (`class_name CharacterRules`) — чистые функции без файлового ввода; данные пресетов/перков передаются параметрами:

- Константы: `ATTRIBUTES = ["intellect", "agility", "strength", "charisma", "luck"]`, `SKILLS = [firearms, melee, throwing, explosives, mechanics, stealth, persuasion, perception]`, `PRESET_IDS`, `PERK_IDS`, `ATTRIBUTE_BASE = 2`, `ATTRIBUTE_POOL = 8`, `ATTRIBUTE_MIN = 1`, `ATTRIBUTE_MAX = 6`, `ATTRIBUTE_TOTAL = 18`.
- `starting_attributes() -> Dictionary` (2 во всех); `validate_attributes(attributes) -> Array[String]` — все 5 характеристик, целые 1–6, сумма 18, без лишних ключей. Коды ошибок: `attribute_missing:<id>`, `attribute_type:<id>`, `attribute_range:<id>`, `attribute_total:<n>`, `attribute_unknown:<id>`.
- `validate_build(build, presets, perks) -> Array[String]`: `build = { preset, perks }`; пресет существует, `perks` — массив; пул очков из `presets[preset].perk_points`; цены и `negative` из `perks[id]` (отрицательная цена даёт очко); сумма цен ≤ пула (неиспользованные очки сгорают); ≤1 негативного перка; дубликаты/неизвестные перки запрещены; пары `lucky`/`unlucky`, `strong`/`weak` взаимоисключающие. Коды: `preset_unknown:<id>`, `perks_missing`, `perk_unknown:<id>`, `perk_duplicate:<id>`, `perk_negative_limit`, `perk_exclusive:<a>/<b>`, `perk_points_exceeded:<spent>/<budget>`.
- `build_check_profile(actor, primary, secondary = &"", extra_modifier = 0, perk_defs = {}) -> { modifier, crit_fail_max }`: складывает `roll_modifier` (`lucky` +1, `unlucky` −1), `crit_fail_max` (`lucky` 0, `unlucky` 2), `check_modifiers` по показателю (если совпал основной или вторичный; один раз) и `extra_modifier`. `max_hp(base, actor, perk_defs)` (`tough` +3) и `melee_damage(base, actor, perk_defs)` (`strong` +1, `weak` −1, минимум 1). `actor_value(actor, key)` ищет показатель в `skills`, затем в `attributes`; неизвестный — 0.
- Данные: `data/characters/presets.json` (`preset_*` → `{ name_key, skills, equipment, perk_points }`), `data/perks/<id>.json` (`{ id, name_key, description_key, cost, negative, effects }`). Тексты для игрока — только ключи; эффекты и цены — данные, суммы и правила — код.
- `Game.check(actor, primary, difficulty, secondary = &"", extra_modifier = 0)`: `actor = { attributes, skills, perks }` (недостающие части пусты), бросок из `Game.rng`, значения через `CharacterRules.actor_value`, профиль перков (Game лениво читает `res://data/perks/<id>.json`), вызов `SkillCheck.resolve`. Результат — поля `resolve` + `primary`, `secondary`. Единственная точка входа для диалогов, боя и исследования. `Game.check_skill(skills, ...)` — совместимая обёртка над `Game.check({"skills": skills}, ...)`.

## Детерминизм и RNG

- Один поток случайности на забег: `Game.rng` (`RandomNumberGenerator`), seed задаётся `Game.start_run(seed_value)`. До вызова `start_run` используется `DEFAULT_SEED`.
- Чистые правила не вызывают глобальный RNG; тесты передают явные значения d20 и фиксированный seed.
- Порядок вызовов RNG фиксирован: проверка → разброс гранаты (при провале) → прочее. Если случай не нужен, RNG не трогается.
- Сортировки и очередь детерминированы: игрок первым, враги по возрастанию `id`; соседи — С, В, Ю, З (без диагоналей).

## Бой (T-007…T-014)

- Сетка 12×12, клетки `Vector2i`, тайл 32×16; земля — `TileMapLayer` вне Y-sort, стены/объекты и юниты — под общим `Node2D` с `y_sort_enabled = true`.
- Чистое ядро (`scripts/core/combat_rules.gd`, `CombatState`): юниты `{id, team, cell, hp, max_hp, ap, attributes, skills, perks, weapon_id, jammed, jammed_until_end}`, препятствия с `cover`, очередь, активный юнит, журнал. Все правила — функции над состоянием/данными, возвращающие новое состояние или результат; сцены только показывают и вызывают.
- **Толчок и ближний бой:** `is_engaged(state, unit)` — есть враг на ортогонально соседней клетке; `can_shoot` требует `!is_engaged`; `resolve_push(state, unit_id, target_id)` — 1 AP, сдвиг цели на 1 клетку прямо от толкающего, если клетка свободна и проходима, иначе действие недоступно. Правило применяется и к врагам.
- **Укрытия и прицельный выстрел:** `cover_bonus(state, attacker_cell, target_cell)` возвращает 0 или +2 — бонус только от клетки-укрытия между атакующим и целью (обход с фланга/тыла снимает +2). `resolve_shot(state, attacker, target, aimed := false)`: обычный выстрел — 1 AP; прицельный — 2 AP, модификатор −2 к `firearms`, урон +2, крит `(урон + 2) × 2`; проверка только через `Game.check`, порог/клин — по GDD §6.
- **Подсветка боя (данные для UI):** ядро отдаёт для выбранной цели/клетки LOS, клетки укрытий, радиус гранаты и возможные клетки разброса; `scripts/ui/*` только рисует эти данные (T-014), без собственных расчётов.
- **Атаки/клин/гранаты:** проверки только через `Game.check` (в чистых тестах — через `SkillCheck.resolve` с явными бросками); урон и эффекты — в `combat_rules.gd`, дублировать формулы в UI/AI запрещено.
- `scripts/combat/*` — адаптеры: `TileMapLayer`-доска, спрайты/токены, ввод, анимации; `scripts/ui/*` — HUD, панель действий, прогноз, журнал.
- `scripts/core/content_db.gd` (T-008+) читает JSON из `data/`; тесты проверяют ссылки (`weapon_id`, `preset`, `perk`, id сцен) и инварианты.

## Диалоги, проверки и награды (T-005, T-016)

- Таймлайны — `res://dialogs/*.dtl`. Актуальная версия Dialogic 2 — **2.0-alpha-20** (тег `2.0-alpha-20`, MIT; требует Godot 4.5+, рекомендуется 4.6+; совместимость с 4.8 проверяется в T-005; альфа ломает собственные сохранения между версиями, поэтому версия фиксируется). Установка: ZIP релиза → папка `addons/` в корень проекта → включить плагин Dialogic в Project Settings → Plugins → перезапуск.
- Синтаксис `.dtl`: реплики `Персонаж: текст`, варианты `- Текст | [if условие]`, условия `if ...:` с табами, вызов `do Autoload.method("arg")`, вставка результата метода автозагрузки в текст — `{Autoload.method()}`.
- Встроенный перевод Dialogic (Settings → Translation) работает только с CSV и авто-генерируемыми id (`#id:N`, ключи вида `Text/1/text`), поэтому под наши ключи `dlg.*` он не подходит. Решение для T-005: тексты в таймлайнах — через `{Loc.t("dlg.key")}` (вызов метода автозагрузки `Loc` прямо в текстовом событии), логика/эффекты/проверки — через `do`/условия с `Game` и контроллером состояния; если вызов `{Loc.t(...)}` не заработает — сгенерировать CSV Dialogic из `loc/ru.*` и включить его перевод. Проверить в T-005 до написания сюжетных таймлайнов.
- Тонкий мост Dialogic вызывает `Game.check(actor, primary, difficulty, secondary, extra_modifier)` и возвращает `{ success, outcome, total, die, difficulty }`; ветвление — по `success`/`outcome` (4 исхода), флагам и отношению паствы.
- Вариант с проверкой всегда доступен игроку и показывает тег `[Показатель значение|сложность]` (например `[Механика 3|12]`, `[ХАР 4|12]`); провал ведёт в худшую ветку, а не в тупик.
- Награды (предметы, информация/флаг, XP, отношение) выдаёт контроллер состояния по эффектам, указанным в сценах/данных, а не сам таймлайн напрямую.
- Все реплики и варианты — через ключи локализации (см. ниже); тесты проверяют наличие ключей.

## Локализация (T-004)

- Исходный язык `ru`; другие языки в срез не входят, но структура готова к ним: файл `loc/<locale>.json` — плоский словарь `{ "key": "text" }`, подключается без правки кода.
- `scripts/autoload/loc.gd` (автозагрузка `Loc`): `Loc.t(key: StringName, args: Array = []) -> String`. При первом обращении лениво читает все `loc/*.json`, создаёт `Translation` для локали (имя файла), добавляет в `TranslationServer` и включает `ru`; перевод берётся из `TranslationServer.translate`, при отсутствии возвращается ключ; аргументы `%s/%d` подставляются только у найденного перевода. Проектная настройка `internationalization/locale/fallback="ru"`.
- В коде, сценах и данных для игрока — только ключи (`ui.*`, `check.*`, `dlg.*`, `item.*`, `loc.*`); нельзя собирать фразы конкатенацией и зашивать русский текст в скрипты. Идентификаторы — на английском; поля данных `*_key` (например `name_key`, `description_key`) — ключи локализации.
- `tests/test_loc.gd` проверяет: перевод/форматирование/фолбэк, наличие всех ключей из `Loc.t("...")` в коде и полей `*_key` в `data/*.json` в `loc/ru.json`, отсутствие кириллицы в строках скриптов/сцен/данных (комментарии не считаются), только локаль `ru` в `loc/`.
- Dialogic-текст подключается к `Loc.t` (конкретный способ — в T-005); русские тексты-исходники допускаются только в `loc/ru.*` и тестовых фикстурах.

## Сохранения (T-018)

- Файлы в `user://saves/slot1.json` (и `auto.json`), формат `{ formatVersion, savedAt, state }`, текущая версия — `SAVE_FORMAT_VERSION = 1`.
- Сохранение только вне боя, при живом игроке и без открытого блокирующего диалога; в бою и на концовке запрещено.
- Несовместимое изменение формы состояния → увеличить версию, написать миграцию и тест на фикстуре `tests/fixtures/saves/`; битые и более новые файлы не загружаются, текущая игра не теряется.

## Тесты и проверки

- Мини-раннер `tests/run_tests.gd` (extends SceneTree) сам находит `tests/test_*.gd`, вызывает `test_*`, печатает итог. База — `tests/test_case.gd` (`eq`, `expect`). Внешние тест-фреймворки не нужны.
- Тесты ядра работают без сцены и автозагрузок: `preload("res://scripts/core/...")`, явные броски/seed, без UI/сети/файлов вне `user://`.
- Перед коммитом: `--import` при новых классах/ресурсах, тесты, для UI — ручной запуск `godot --path .`; крупные вехи (T-005, T-012, T-018, T-021) — короткое ревью отдельной сессией.

## Экономия токенов и процесс

- `docs/GDD.md`, `docs/architecture.md`, `docs/plan.md` — единственный источник правил; `legacy/` не читать без необходимости.
- Одна сессия — одна задача T-0xx: прочитать AGENTS, свою задачу, нужные разделы GDD/архитектуры; не перечитывать весь репозиторий.
- Минимальный дифф; не переписывать чужие файлы; обновлять в плане только статус своей задачи.
- Комментарии в коде — коротко по-русски, только «почему» и контракты.
