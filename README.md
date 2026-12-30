# Меридиан-7

Небольшая изометрическая пошаговая CRPG на 1–2 часа: Криос-IV, аванпост «Меридиан-7», добыча люминита и пропавший патруль. В Шлаковых полях игрок выходит на потомков тайной миссии «Ковчег» — «паству Света», кочевой культ, почитающий люминит. Диалоги с проверками навыков и характеристик (в духе Colony Ship и Fallout 2/3), тактический бой на сетке с AP, укрытиями, линией видимости, толчком в ближнем бою, гранатами и клинами оружия.

## Стек

- **Godot 4.8** (проверено на 4.8.stable), GDScript, рендер GL Compatibility, 1280×720.
- **TileMapLayer** в изометрическом режиме (тайл 32×16), **Y-sort** для глубины, `AStarGrid2D` для путей.
- **Dialogic 2.0-alpha-20** (MIT; файлы в `addons/dialogic/`, лицензия в `addons/dialogic/LICENSE`; проверено на Godot 4.8) — диалоги; таймлайны в `/dialogs`. Несовместимые по лицензии примеры из `Example Assets` (шрифты Roboto — Apache-2.0, звуки — CC BY-SA 4.0 и др.) удалены, встроенные звуки/шрифты VN-слоя отключены; оставлен только `next-indicator.png` в составе Dialogic (MIT).
- **Локализация:** исходный язык `ru`, все тексты игрока — по ключам; другие языки в срез не входят (каркас — T-004).
- Свой компактный боевой слой; сторонние шаблоны целиком не импортируются (Pop Tactics платный, `godot-tactical-rpg` — 3D).
- Тесты — собственный headless-раннер `tests/run_tests.gd`, без внешних зависимостей.

## Требования

- Godot 4.8 (standard, не .NET). Бинарник может лежать где угодно; в командах ниже используется переменная `GODOT_BIN`.

```powershell
$env:GODOT_BIN = "C:\путь\к\Godot_v4.8-stable_win64.exe"
```

## Быстрый старт

```powershell
# импорт ресурсов и кэша классов (после новых class_name/ресурсов)
& $env:GODOT_BIN --headless --path . --import

# тесты ядра
& $env:GODOT_BIN --headless --path . -s tests/run_tests.gd

# запуск игры (в стартовой сцене — кнопка демо-диалога T-005)
& $env:GODOT_BIN --path .
```

## Демо-диалог T-005

После запуска нажмите «Демо-диалог: дозорный у шкафа». Демо-персонаж — механик из пресета `preset_mechanic`; в диалоге две проверки через `DialogBridge` → `Game.check`:

- навык `mechanics` (DC 12) — вариант `[Механика 3|12]`;
- характеристика `charisma` (DC 12) — вариант `[ХАР 4|12]`.

У каждой проверки есть ветки успеха и провала, а в провале проверки навыка — отдельная ветка для `critical_failure` (ветвление по `DialogBridge.last_outcome`); награды (`flag`/`xp`/`attitude`) выдаёт `Game.apply_reward` по данным `dialogs/dlg_check_demo.json`, а под стартовой сценой видны XP и отношение паствы. Все тексты диалога — ключи `dlg.*` из `loc/ru.json`.

## Статус

Готовы задачи T-001…T-005:

- Godot 4.8, временная стартовая сцена; старый TS-каркас в `legacy/` (`.gdignore`);
- единая система проверок: `SkillCheck`, `CharacterRules` (5 характеристик, 8 навыков, 3 пресета, 7 перков), `Game.check`;
- локализация `Loc` + `loc/ru.json`, исходный язык `ru`;
- Dialogic 2.0-alpha-20 (`addons/dialogic/`), автозагрузки `Dialogic` и `DialogBridge`, мост проверок и наград (`scripts/autoload/dialog_bridge.gd`, `scripts/core/dialogue_rules.gd`), таймлайны и данные сцен в `dialogs/`;
- **44 теста** зелёные (`tests/run_tests.gd`).

Дальше по плану: **T-006** — экран создания персонажа.

## Структура

```text
project.godot, icon.svg
scenes/          main.tscn (позже character_creation/, world/, combat/, ui/)
scripts/
  core/          чистые правила: skill_check.gd, character_rules.gd, dialogue_rules.gd, …
  autoload/      game.gd (RNG, состояние забега, Game.check, награды); loc.gd; dialog_bridge.gd (мост Dialogic)
dialogs/         таймлайны Dialogic (.dtl), персонажи (.dch), награды сцен (.json) + README
loc/             файлы локализации (ru.json)
data/            JSON-контент (пресеты, перки)
addons/dialogic/ Dialogic 2.0-alpha-20 (MIT, закреплённая версия; примеры с иными лицензиями удалены)
tests/           run_tests.gd, test_case.gd, test_*.gd (44 теста)
docs/            GDD.md, architecture.md, plan.md, prompts/start-session.md
legacy/          архив старого TS-проекта (не трогать)
```

## Документация

- [AGENTS.md](AGENTS.md) — контракт для разработчиков и ИИ-агентов: команды, слои, проверки, персонаж/перки, бой, диалоги, локализация, Definition of Done.
- [docs/GDD.md](docs/GDD.md) — сюжет и локации, персонаж (характеристики, пресеты, перки, XP), бой (AP, укрытия, LOS, толчок, гранаты, клины), единые проверки, диалоги и локализация.
- [docs/architecture.md](docs/architecture.md) — слои, контракты ядра, RNG, Dialogic, локализация, сохранения, тесты.
- [docs/plan.md](docs/plan.md) — план задач T-001…T-021.
- [docs/backlog.md](docs/backlog.md) — бэклог идей и предложений по доработке (не ТЗ; берём только по согласованию).
- [docs/prompts/start-session.md](docs/prompts/start-session.md) — шаблон стартового промпта для новой сессии.

## Принципы

- Вся игровая логика — в чистых скриптах `scripts/core`, без дерева сцен; сцены, UI и диалоги — тонкие адаптеры.
- Единая формула проверок для навыков **и характеристик**: `d20 + модификатор + основной + floor(вторичный / 2)` против сложности; натуральная 20 — крит. успех, порог крит. провала зависит от перков.
- Детерминизм: один поток `RandomNumberGenerator` на забег (`Game.rng`), в тестах — фиксированные броски/seed.
- Тексты для игрока — только по ключам локализации; исходный язык `ru`.
- Одна сессия — одна задача; после зелёных тестов — коммит с ID задачи.
