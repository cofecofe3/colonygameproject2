# Архитектура «Меридиан-7»

Коротко: Godot 4.8 + GDScript со статической типизацией; правила — в чистых скриптах, сцены — тонкие адаптеры, тексты — по ключам локализации.

## Стек и внешние зависимости

- **Godot 4.8** (проверено на 4.8.stable), рендер GL Compatibility, окно 1280×720.
- **GDScript**, статическая типизация; без C# и тяжёлых фреймворков.
- **Dialogic 2** — единственный обязательный плагин; зафиксирована версия **2.0-alpha-20** (MIT, файлы в `addons/dialogic/`, лицензия `addons/dialogic/LICENSE`; проверено на Godot 4.8). Таймлайны — в `res://dialogs/`.
- **Локализация:** встроенный `TranslationServer` Godot + тонкий `Loc` (T-004); исходный язык `ru`, другие языки в срез не входят.
- **Боевой слой — свой компактный.** Популярные шаблоны не импортируются целиком (Pop Tactics платный, `godot-tactical-rpg` — 3D); идеи берутся, код пишется под наши правила.
- **TileMapLayer** (изометрия, тайл 32×16) + Y-sort; путь — `AStarGrid2D` в изометрическом режиме.
- Сторонние ассеты/библиотеки — только с совместимой лицензией (MIT/CC0/CC-BY) и зафиксированной версией. `legacy/` — архив старого TS-каркаса (`.gdignore`), не зависимость.

## Структура

```text
project.godot
scenes/                 main.tscn; позже character_creation/, world/, combat/, ui/
scripts/
  core/                 чистые правила: skill_check.gd, character_rules.gd, dialogue_rules.gd, combat_rules.gd, loc_core.gd…
  autoload/             game.gd (RNG, состояние забега, Game.check, награды), loc.gd (Loc.t), dialog_bridge.gd (мост Dialogic)
  combat/               узлы боя: доска, юниты, контроллер хода
  world/                исследование, карты, триггеры
  ui/                   HUD, создание персонажа, меню (без формул)
dialogs/                таймлайны (.dtl), персонажи (.dch), награды сцен (.json) + README
loc/                    файлы локализации: ru.json (исходник)
data/                   JSON: персонажи/пресеты, перки, позже оружие, враги, предметы, бои, сцены
addons/dialogic/        Dialogic 2.0-alpha-20 (MIT, закреплённая версия)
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
| `scripts/autoload/dialog_bridge.gd` | Тонкий мост Dialogic → `Game.check`/`Game.apply_reward`, теги и тексты через `Loc` | Формулы проверок, прямое изменение состояния |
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

**Создание персонажа (T-006).** Чистые helper-функции в `CharacterRules` (UI только отображает состояние и вызывает их):
- `attribute_points_left(attributes) -> int` — `18 − сумма` (сколько очков осталось распределить; снижение ниже 2 возвращает очко). `can_adjust_attribute(attributes, attribute, delta) -> bool` и `adjust_attribute(...) -> Dictionary` — шаг только `±1`, диапазон 1–6, нельзя превысить пул; при отказе возвращается копия без изменений.
- `perk_points_summary(build, presets, perks) -> { budget, spent, left, negatives }` — бюджет из `preset.perk_points`, `spent` суммирует `cost` из данных (негативный даёт отрицательную цену), `left = budget − spent`. `toggle_perk(build, perk_id, presets, perks) -> Dictionary` — добавляет/снимает перк, только если новый результат валиден по `validate_build` (перебор, второй негативный, `lucky`/`unlucky`, `strong`/`weak`, снятие негативного, ломающее бюджет, отклоняются); неизвестный перк игнорируется.
- `preset_skills(preset_id, presets) -> Dictionary` — нормализованные целые навыки пресета (только `SKILLS`); `make_actor(preset_id, attributes, perks, presets) -> { preset, attributes, skills, perks }`; `validate_actor(actor, presets, perks) -> Array[String]` — `validate_attributes`, `validate_build` и проверка навыков пресета (`skills_missing`, `skills_mismatch`, `attributes_missing`).
- **Экран:** `scripts/ui/character_creation.gd` + `scenes/character_creation/character_creation.tscn` (сигнал `confirmed(actor)`, публичные `select_preset`/`adjust_attribute`/`toggle_perk`/`confirm`/`reset`). Смена пресета сбрасывает выбранные перки; кнопки перков, дающие невалидный результат, отключаются; кнопка подтверждения блокируется, пока `validate_actor` возвращает ошибки. Тексты — ключи `ui.creation.*`, `ui.main.result_*`.
- **Старт (`scripts/main.gd`):** при подтверждении — `Game.start_run(Game.DEFAULT_SEED)` (сбрасывает состояние) → `Game.set_actor(actor)` → экран результата с кнопками демо-диалога T-005 и «Создать заново» (снова `start_run` + `reset` экрана создания).

## Детерминизм и RNG

- Один поток случайности на забег: `Game.rng` (`RandomNumberGenerator`), seed задаётся `Game.start_run(seed_value)`. До вызова `start_run` используется `DEFAULT_SEED`.
- Чистые правила не вызывают глобальный RNG; тесты передают явные значения d20 и фиксированный seed.
- Порядок вызовов RNG фиксирован: проверка → разброс гранаты (при провале) → прочее. Если случай не нужен, RNG не трогается.
- Сортировки и очередь детерминированы: игрок первым, враги по возрастанию `id`; соседи — С, В, Ю, З (без диагоналей).

## Бой (T-007…T-014)

**Изометрическая доска (T-007, реализовано).**
- `scripts/core/grid_rules.gd` (`GridRules`, чистые статические функции): `WIDTH = HEIGHT = 12`, `TILE_WIDTH = 32`, `TILE_HEIGHT = 16`, `INVALID_CELL = (-1, -1)`, `in_bounds(cell)`, `cell_to_local(cell) -> Vector2` и обратная `local_to_cell(local_pos) -> Vector2i`. Формулы совпадают с `TileMapLayer` (`TILE_SHAPE_ISOMETRIC`, `TILE_LAYOUT_DIAMOND_DOWN`).
- `scenes/combat/board.tscn` + `scripts/combat/board.gd` (адаптер, без правил): `Ground` — `TileMapLayer` 12×12 вне Y-sort; `Entities` (`y_sort_enabled = true`) содержит `Objects` (`TileMapLayer` с плейсхолдерами препятствий, `y_sort_enabled = true`) и маркеры юнитов; `Highlight`/`Selected` — ромбы 32×16 под entities; `Camera2D` в позиции `(16, 96)` с зумом 3×. Плейсхолдер-TileSet (2 тайла земли + объект) генерируется в коде, внешние ассеты не нужны.
- API: `cell_center(cell)`, `cell_at_world_position(world_pos)`, `cell_at_screen_position(screen_pos)`, `screen_position_of_cell(cell)`, `hover_at_screen_position(screen_pos)`, `click_at_screen_position(screen_pos) -> Vector2i` (обновляет `selected_cell`, шлёт `cell_clicked(cell)`; вне доски — `INVALID_CELL` без сигнала), `get_unit_markers()`, `get_obstacle_cells()`, `set_units(units, active_unit_id = "")`, `set_active(active)` (видимость, камера, ввод). Сигналы: `cell_clicked(cell)`, `cell_hovered(cell)`. В дереве сцены экранные координаты идут через `Viewport.get_canvas_transform()`; вне дерева (headless-тесты) — тождественная проекция.
- Сцена запускается отдельно: `godot --path . res://scenes/combat/board.tscn`; в T-008 доска встроена в `scenes/combat/battle.tscn`.

**Ход, AP и движение (T-008, реализовано).**
- `scripts/core/combat_rules.gd` (`CombatState`, чистые статические функции, без Node/UI/RNG): константы `MAX_AP = 2`, `MOVE_COST = 1`, `MOVE_RANGE = 4`, `HALF_COVER_BONUS = 2`, команды `TEAM_PLAYER = "player"`/`TEAM_ENEMY = "enemy"`, статусы `STATUS_ONGOING`/`STATUS_VICTORY`/`STATUS_DEFEAT`, укрытия `COVER_NONE`/`COVER_HALF`/`COVER_FULL`, порядок соседей `NEIGHBOR_OFFSETS` (С, В, Ю, З).
- Состояние: `{ units, obstacles, active_unit_id, round, status, log }`. Юнит: `{ id, team, cell, hp, max_hp, ap, attributes, skills, perks, weapon_id, jammed, jammed_until_end }`; препятствие: `{ cell, cover }` (`Vector2i` нормализуется в `full`). Все изменяющие функции (`move_unit`, `end_turn`, `refresh_status`) возвращают новое состояние, вход не мутируют; недопустимое действие возвращает равную копию без изменений. `log` — массив `{ type: "move", unit_id, from, to }` / `{ type: "end_turn", from_unit_id, to_unit_id }` без текстов.
- API: `create_state(units, obstacles = [])` — нормализует, отбрасывает некорректные/дублирующиеся id и клетки вне сетки, ставит первого по очереди активным с 2 AP; `normalize_unit`/`normalize_obstacle`/`normalize_obstacles`; `turn_order(state)` — живые: игрок первым, враги по возрастанию `id`; `active_unit_id(state)`/`active_unit(state)`/`get_unit(state, id)`/`unit_at(state, cell)`/`obstacle_at(state, cell)`; `is_cell_blocked(state, cell, ignore_unit_id = "")` — вне сетки, препятствие или живой юнит; `navigation_grid(state, ignore_unit_id = "") -> AStarGrid2D` — изометрическая сетка 12×12 (`CELL_SHAPE_ISOMETRIC_DOWN`, `cell_size = (32, 16)`, `DIAGONAL_MODE_NEVER`, эвристика Манхэттена), препятствия и живые юниты (кроме `ignore_unit_id`) — solid; `reachable_cells(state, unit_id)` и `movement_path(state, unit_id, target_cell)` — достижимость и кратчайший путь через `AStarGrid2D` до 4 ортогональных шагов (без диагоналей, сквозь препятствия и юнитов нельзя; порядок достижимых клеток — BFS С, В, Ю, З; клетка старта не входит в достижимые/путь, цель входит последней); `can_move_to`; `move_unit(state, unit_id, target_cell)` — только активный юнит с AP ≥ 1, переносит на цель и списывает 1 AP (дистанция 1–4); `end_turn(state)` — сбрасывает AP текущего в 0, передаёт ход следующему живому, в начале хода AP = 2, после последнего врага раунд +1; в терминальном статусе — no-op; `refresh_status(state)` — поражение при HP игрока ≤ 0 (приоритет при обоих погибших), победа при всех мёртвых врагах, иначе `ongoing`; при смене/отсутствии активного назначает первого живого с 2 AP.
- **Укрытия, LOS и пути (T-009, реализовано).**
  - `has_los(state, from_cell, to_cell) -> bool`: false вне сетки; `from == to` → true; линия — целочисленное суперпокрытие (DDA; при проходе ровно через угол добавляются обе смежные клетки); если любая промежуточная клетка (не концы линии) занята `full`-препятствием (стена = `full`, `Vector2i` нормализуется в `full`) — false; `half`, `none` и юниты LOS не блокируют.
  - `cover_bonus(state, attacker_cell, target_cell) -> int`: `HALF_COVER_BONUS = 2`, если на той же линии строго между концами есть `half`-клетка и LOS не заблокирована; несколько `half` не складываются; `none`/`full` бонуса не дают; обход с фланга/тыла (укрытие не лежит на линии между атакующим и целью) → 0; вне сетки/совпадение клеток → 0; концы линии не проверяются. Бонус геометрический и предназначен для дальних атак `firearms` (DC `10 + cover_bonus`, T-010); в ближнем бою укрытие не учитывается (T-011).
  - Порядок достижимых клеток детерминирован (BFS С, В, Ю, З по множеству, полученному из `AStarGrid2D`); `navigation_grid` детерминирована (без RNG).
- `scenes/combat/battle.tscn` + `scripts/combat/battle.gd` (адаптер): встраивает `board.tscn`, читает `data/battles/battle_demo.json` (`player_base_hp = 14`, `player_cell = [4, 5]`, враги `enemy_1` 6 HP `[7,5]`, `enemy_2` 8 HP `[3,8]`), строит состояние через `CombatState.create_state`, объекты доски (`board.get_obstacle_cells()`) — `full`-препятствия (LOS и `cover_bonus` считаются в `CombatState`, T-009), HP игрока — `CharacterRules.max_hp(14, Game.state.actor, перки из data/perks)` (+3 за `tough`). Публичные `start_battle()`, `get_state()`, `get_board()`, `click_cell(cell)`, `end_turn()`; клик по доске (`cell_clicked`) → `CombatState.can_move_to`/`move_unit`, кнопка «Конец хода» → `CombatState.end_turn`, «Начать заново» → `start_battle`; после каждого изменения `board.set_units(units, active_unit_id)`. HUD: `ui.battle.*` (статус хода/AP/раунда, победа/поражение, подсказка, кнопки), кнопка конца хода блокируется в терминальном статусе. Сцена не считает правила/шансы сама. Запуск отдельно: `godot --path . res://scenes/combat/battle.tscn`.
- `scripts/combat/board.gd` (T-008): `get_obstacle_cells() -> Array[Vector2i]` — клетки `OBJECT_CELLS` в границах; `set_units(units, active_unit_id = "")` — заменяет плейсхолдер-маркеры живыми юнитами (`hp > 0`, клетка в границах), ставит meta `id/team/active` и увеличивает активный маркер; мёртвые/некорректные пропускаются.

- Сетка 12×12, клетки `Vector2i`, тайл 32×16; земля — `TileMapLayer` вне Y-sort, стены/объекты и юниты — под общим `Node2D` с `y_sort_enabled = true`.
- Все правила боя — функции над состоянием/данными в `scripts/core/combat_rules.gd`, возвращающие новое состояние или результат; сцены только показывают и вызывают.
- **Толчок и ближний бой:** `is_engaged(state, unit)` — есть враг на ортогонально соседней клетке; `can_shoot` требует `!is_engaged`; `resolve_push(state, unit_id, target_id)` — 1 AP, сдвиг цели на 1 клетку прямо от толкающего, если клетка свободна и проходима, иначе действие недоступно. Правило применяется и к врагам.
- **Укрытия и прицельный выстрел:** `cover_bonus(state, attacker_cell, target_cell)` возвращает 0 или +2 — бонус только от клетки-укрытия между атакующим и целью (обход с фланга/тыла снимает +2). `resolve_shot(state, attacker, target, aimed := false)`: обычный выстрел — 1 AP; прицельный — 2 AP, модификатор −2 к `firearms`, урон +2, крит `(урон + 2) × 2`; проверка только через `Game.check`, порог/клин — по GDD §6.
- **Подсветка боя (данные для UI):** ядро отдаёт для выбранной цели/клетки LOS, клетки укрытий, радиус гранаты и возможные клетки разброса; `scripts/ui/*` только рисует эти данные (T-014), без собственных расчётов.
- **Атаки/клин/гранаты:** проверки только через `Game.check` (в чистых тестах — через `SkillCheck.resolve` с явными бросками); урон и эффекты — в `combat_rules.gd`, дублировать формулы в UI/AI запрещено.
- `scripts/combat/*` — адаптеры: `TileMapLayer`-доска, спрайты/токены, ввод, анимации; `scripts/ui/*` — HUD, панель действий, прогноз, журнал.
- `scripts/core/content_db.gd` (T-010+) читает JSON из `data/`; тесты проверяют ссылки (`weapon_id`, `preset`, `perk`, id сцен) и инварианты.

## Диалоги, проверки и награды (T-005, T-016)

- **Dialogic 2.0-alpha-20** (MIT) закреплён в `addons/dialogic/` (тег `2.0-alpha-20`; `plugin.cfg` → `2.0-Alpha-20 (Godot 4.5+)`; лицензия `addons/dialogic/LICENSE`); проверен на Godot 4.8. Автозагрузки: `Dialogic` (`addons/dialogic/Core/DialogicGameHandler.gd`) и `DialogBridge` (`scripts/autoload/dialog_bridge.gd`). Плагин включён в `[editor_plugins]`, добавлен input action `dialogic_default_action`, каталоги `dialogic/directories/{dch,dtl}_directory` указывают на `res://dialogs/`. В срезе используется fallback-стиль Dialogic (VN), кастомных layout/style пока нет. Из `addons/dialogic/Example Assets/` удалены примеры с несовместимыми лицензиями (Roboto — Apache-2.0, звуки Tim Krief — CC BY-SA 4.0, портреты/фоны), а в `vn_choice_layer.gd/.tscn` и `vn_textbox_layer.gd` отключены ссылки на удалённые звуки; оставлен только `next-indicator/next-indicator.png` в составе Dialogic (MIT).
- **Синтаксис `.dtl` (проверено):** реплики `char_id: {Loc.t("dlg.key")}` (персонаж — `dialogs/characters/<id>.dch` с `display_name = "{Loc.t(\"dlg.character.<id>\")}"`), варианты `- {DialogBridge.check_choice("dlg.key", "mechanics", 12)}`, вызов `do DialogBridge.check("mechanics", 12)`, вызов награды `do Game.apply_reward("dlg_check_demo", "skill_success")`, условия `if DialogBridge.last_success:` / `if DialogBridge.last_outcome == "critical_failure":` (последнее реально используется в демо) с отступами табами. Вставка `{Autoload.method()}` вычисляется Dialogic через `Expression` с доступом к автозагрузкам. Встроенный CSV-перевод Dialogic (авто-генерируемые id `#id:N`) не используется: все тексты идут через `Loc.t` и ключи `dlg.*` в `loc/ru.json`.
- **`DialogBridge`** (автозагрузка, без собственных формул):
  - `check(primary, difficulty, secondary = &"", extra_modifier = 0) -> Dictionary` берёт `Game.state.actor`, вызывает `Game.check(...)` (бросок из `Game.rng`, перки через `CharacterRules`) и возвращает `{ success, outcome, total, die, difficulty }`, где `outcome` — строка `critical_failure|failure|success|critical_success`; дублирует результат в `last_result`, `last_success`, `last_outcome`, `last_total`, `last_die`, `last_difficulty`.
  - `check_tag(primary, difficulty) -> String` — тег `[Показатель значение|сложность]` через ключ `check.tag` и ключи `ui.skill.<id>` (навык) / `ui.attribute.<id>.short` (характеристика: `ИНТ/ЛВК/СИЛ/ХАР/УДАЧ`); для неизвестного показателя — нейтральный `check.unknown` (`?`), значение — `CharacterRules.actor_value` из `Game.state.actor`.
  - `check_choice(text_key, primary, difficulty) -> String` — `Loc.t(text_key, [check_tag(...)])` для текста варианта.
  - `scene_path(scene_id) -> String` — `res://dialogs/<scene_id>.dtl` для валидного идентификатора, иначе `""`. `start_scene(scene_id) -> Node` — `reset()`, проверка id/файла, `Dialogic.timeline_exists`, предварительная загрузка и разбор через `Dialogic.preload_timeline(path)` (чтобы ошибка `.dtl` не оставила пустой layout), затем `Dialogic.start(timeline)`; возвращает узел layout или `null` (ошибка пишется в лог). `reset()` очищает поля `last_*`.
- **`DialogueRules`** (`scripts/core/dialogue_rules.gd`, чистое ядро): `outcome_name(outcome)`, `check_result(result)`, `check_label_key(primary)`, `default_state()`, `apply_effects(state, effects) -> Dictionary` (копия состояния; поддерживает `flag`/`flags`, `item`/`items`, `xp` с клампом ≥0, `attitude` с прибавлением дельт; некорректные поля игнорируются), `reward_from_scene_data(data, reward_id)` (читает `{ "rewards": { id: {...} } }`, возвращает копию или `{}`).
- **Состояние и награды:** `Game.state` — JSON-словарь `{ actor: { preset, attributes, skills, perks }, flags: {}, items: [], xp: 0, attitude: {} }`. `Game.start_run(seed)` сбрасывает RNG и состояние (сигнал `state_changed`), `Game.set_actor(actor)` записывает актора. `Game.apply_reward(scene_id, reward_id) -> bool` читает `res://dialogs/<scene_id>.json` (отсутствие или битый JSON — `push_warning` в лог и `false`), применяет эффекты через `DialogueRules.apply_effects`, обновляет `Game.state`, шлёт `state_changed` и `reward_granted(scene_id, reward_id)`; неизвестная награда, некорректный id, отсутствие/порча файла или награда, не изменившая состояние (например, повторный флаг) → `false` без сигналов. `Game.has_flag(flag)` и `Game.attitude(faction)` — для условий в таймлайнах. Таймлайн не меняет `Game.state` напрямую — только `Game.apply_reward` по id из данных сцены.
- **Демо T-005:** `dialogs/dlg_check_demo.dtl` — дозорный у шкафа: выбор с `[Механика 3|12]` (навык, DC 12) и `[ХАР 4|12]` (характеристика, DC 12), у каждой проверки ветки success/failure, в провале навыка — ветка `if DialogBridge.last_outcome == "critical_failure":` (`skill_critical_failure`), награды из `dialogs/dlg_check_demo.json` (`flag`, `xp`, `attitude`). `scripts/main.gd` на временной стартовой сцене создаёт механика (`Game.start_run(DEFAULT_SEED)`, `Game.set_actor`; навыки читаются из `data/characters/presets.json`), запускает демо кнопкой, прячет кнопку по `Dialogic.timeline_started` и показывает XP/отношение паствы. Демо проходится вручную в Godot 1280×720; ветки success/failure/critical_failure проверены headless-прогонами с разными seed.
- **Тексты и тесты:** все реплики, варианты и имена персонажей — ключи `dlg.*` в `loc/ru.json`; `tests/test_loc.gd` сканирует также `dialogs/**/*.{dtl,dch,json}` на ключи (`Loc.t`, `check_choice`) и отсутствие кириллицы. Мост и чистое ядро покрыты `tests/test_dialog_bridge.gd` и `tests/test_dialogue_rules.gd` (фиксированные seed, все 4 исхода, теги и неизвестный показатель, валидация id сцены, награды/повторная выдача без изменений, состояние, ошибки).

## Локализация (T-004)

- Исходный язык `ru`; другие языки в срез не входят, но структура готова к ним: файл `loc/<locale>.json` — плоский словарь `{ "key": "text" }`, подключается без правки кода.
- `scripts/autoload/loc.gd` (автозагрузка `Loc`): `Loc.t(key: StringName, args: Array = []) -> String`. При первом обращении лениво читает все `loc/*.json`, создаёт `Translation` для локали (имя файла), добавляет в `TranslationServer` и включает `ru`; перевод берётся из `TranslationServer.translate`, при отсутствии возвращается ключ; аргументы `%s/%d` подставляются только у найденного перевода. Проектная настройка `internationalization/locale/fallback="ru"`.
- В коде, сценах и данных для игрока — только ключи (`ui.*`, `check.*`, `dlg.*`, `item.*`, `loc.*`); нельзя собирать фразы конкатенацией и зашивать русский текст в скрипты. Идентификаторы — на английском; поля данных `*_key` (например `name_key`, `description_key`) — ключи локализации.
- `tests/test_loc.gd` проверяет: перевод/форматирование/фолбэк, наличие всех ключей из `Loc.t("...")` и `check_choice("...")` в коде и диалогах, полей `*_key` в `data/*.json` в `loc/ru.json`, отсутствие кириллицы в строках скриптов/сцен/данных и в файлах диалогов `.dtl/.dch/.json` (комментарии в скриптах не считаются), только локаль `ru` в `loc/`.
- Dialogic-текст подключается к `Loc.t` через `{Loc.t("dlg.key")}` в `.dtl`/`.dch`; русские тексты-исходники допускаются только в `loc/ru.json` и тестовых фикстурах.

## Сохранения (T-018)

- Файлы в `user://saves/slot1.json` (и `auto.json`), формат `{ formatVersion, savedAt, state }`, текущая версия — `SAVE_FORMAT_VERSION = 1`.
- Сохранение только вне боя, при живом игроке и без открытого блокирующего диалога; в бою и на концовке запрещено.
- Несовместимое изменение формы состояния → увеличить версию, написать миграцию и тест на фикстуре `tests/fixtures/saves/`; битые и более новые файлы не загружаются, текущая игра не теряется.

## Тесты и проверки

- Мини-раннер `tests/run_tests.gd` (extends SceneTree) сам находит `tests/test_*.gd`, вызывает `test_*`, печатает итог. База — `tests/test_case.gd` (`eq`, `expect`). Внешние тест-фреймворки не нужны.
- Тесты ядра работают без сцены и автозагрузок: `preload("res://scripts/core/...")`, явные броски/seed, без UI/сети/файлов вне `user://`.
- Перед коммитом: `--import` при новых классах/ресурсах, тесты, для UI — ручной запуск `godot --path .`; крупные вехи (T-005, T-012, T-018, T-021) — короткое ревью отдельной сессией.

## Допущения и открытые вопросы

- **T-005, награды:** `Game.apply_reward` не идемпотентен для аддитивных эффектов (`xp`, `attitude`, `items`) — повторный вызов начисляет их снова; награды только с флагами, не меняющие состояние, возвращают `false`. Защита от повторной выдачи при повторных заходах в сюжетные сцены — контракт T-016 (флаги/условия сцены).
- **T-005, актор:** `Game.set_actor` проверяет только типы контейнеров (`attributes`/`skills`/`perks`), но не значения и не пресет; строгая валидация через `CharacterRules` — на экране создания персонажа T-006.
- **T-006, актор:** `Game.set_actor` намеренно остаётся мягким (демо-диалог, `DialogBridge` и тесты используют в том числе `{}`); строгая проверка `CharacterRules.validate_actor` выполняется на границе экрана создания до вызова `set_actor`. После подтверждения порядок фиксирован: `Game.start_run(seed)` → `Game.set_actor(actor)`, потому что `start_run` сбрасывает `Game.state`.
- **T-006, перки:** `toggle_perk` сохраняет инвариант валидности на каждом шаге — нельзя снять негативный перк, если оставшиеся перки превышают бюджет пресета (например, `mechanic` с `lucky`+`weak`). Неиспользованные очки перков допустимы и сгорают при подтверждении.
- **T-006, снаряжение:** пресет задаёт `equipment` в `presets.json`, но в `Game.state.actor` и инвентарь оно пока не переносится — контракт инвентаря и выдачи стартового снаряжения относится к T-017.
- **T-007, доска:** `scenes/combat/board.tscn` — самостоятельная сцена-полигон; в T-008 встроена в `scenes/combat/battle.tscn` (`battle.gd` заменяет плейсхолдер-маркеры реальными юнитами через `set_units`). В `scenes/main.tscn` пока не встроена. Плейсхолдер-TileSet генерируется в `board.gd` во время выполнения (ассетов ещё нет, замена/лицензии — T-020). Точка привязки маркеров — центр клетки (`cell_center`), слой объектов и маркеры юнитов делят `Entities` с Y-sort.
- **T-008, `CombatState`:** функции изменения возвращают новое состояние (копия), исходный словарь не мутируется; недопустимое действие (не тот ход, нет AP, цель вне радиуса/непроходима/занята, терминальный статус) возвращает копию без изменений и без записи в `log`. `refresh_status` не вызывается автоматически из `move_unit`/`end_turn` (урона в T-008 нет); атакующие правила T-010 должны вызывать его после изменения HP. `log` хранит только структурированные события без локализованных строк — журнал боя T-014 отображает их по ключам.
- **T-008, бой-демо:** `scenes/combat/battle.tscn` — отдельная сцена-полигон (в `main.tscn` пока не встроена; связка экранов/полный бой — T-014+). `battle.gd` читает `data/battles/battle_demo.json` и перки напрямую через `FileAccess`; `content_db.gd` не создавался (появится с оружием/врагами в T-010/T-019). ИИ врагов ещё нет (T-013), поэтому в демо ход активного врага тоже передаётся вручную: клик двигает активного юнита, «Конец хода» передаёт ход. Объекты доски — `full`-препятствия; LOS и `cover_bonus` для них считает `CombatState` (T-009), подсветка — T-014. HP игрока: база 14 из GDD §6 + `CharacterRules.max_hp` с перками (например, `tough` → 17).
- **T-009, укрытия и LOS:** «стена» в состоянии боя — клетка-препятствие с `cover = "full"` (отдельного типа нет); `none`-препятствие непроходимо, но не блокирует LOS и не даёт укрытия; юниты LOS не блокируют. `half` даёт +2, если его клетка лежит на линии строго между атакующим и целью (не только вплотную к цели — формулировка плана/бэклога «между атакующим и целью»), бонус не складывается. Линия — суперпокрытие: при проходе ровно через угол клетки `full`/`half` учитываются, сквозь диагональную щель у стены целиться/укрываться нельзя. `cover_bonus` не зависит от типа атаки; применение к DC `firearms` и запрет в ближнем бою — контракт T-010/T-011. На доске все объекты пока `full` (half-тайл и подсветка — T-014/T-019).
- **T-005, данные наград:** при отсутствии или порче `res://dialogs/<scene_id>.json` `Game.apply_reward` пишет `push_warning` и возвращает `false` без изменения состояния и сигналов.
- **Лор:** патруль — три разведчика нашей экспедиции (не отдельная фракция и не культ); зафиксировано в GDD §1.

## Экономия токенов и процесс

- `docs/GDD.md`, `docs/architecture.md`, `docs/plan.md` — единственный источник правил; `legacy/` не читать без необходимости.
- Одна сессия — одна задача T-0xx: прочитать AGENTS, свою задачу, нужные разделы GDD/архитектуры; не перечитывать весь репозиторий.
- Минимальный дифф; не переписывать чужие файлы; обновлять в плане только статус своей задачи.
- Комментарии в коде — коротко по-русски, только «почему» и контракты.
