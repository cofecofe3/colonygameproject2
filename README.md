# Меридиан-7

Небольшая изометрическая пошаговая CRPG на 1–2 часа: холодный техно-нуар, первая колония человечества на Криос-IV, окраинная станция «Меридиан-7». Исследование изометрических локаций, диалоги с проверками навыков и тактический бой на сетке (AP, укрытия, линия видимости, гранаты, клины оружия).

## Стек

- **Godot 4.8** (проверено на 4.8.stable), GDScript, рендер GL Compatibility, 1280×720.
- **TileMapLayer** в изометрическом режиме (тайл 32×16), **Y-sort** для глубины, `AStarGrid2D` для путей.
- **Dialogic 2** — диалоги; таймлайны лежат в `/dialogs` (подключается в T-003).
- Свой компактный боевой слой; сторонние шаблоны не импортируются целиком (Pop Tactics платный, `godot-tactical-rpg` — 3D).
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

# запуск игры
& $env:GODOT_BIN --path .
```

## Статус

Сейчас готов базовый каркас после смены стека (T-001, T-002):

- старый TypeScript/Vite/PixiJS-каркас перенесён в `legacy/` (Godot игнорирует папку благодаря `.gdignore`);
- проект Godot 4.8 с временной стартовой сценой;
- единая система проверок навыков `SkillCheck` + `Game.check_skill` и 7 тестов к ней;
- документация: GDD, архитектура, план из 17 задач.

Дальше по плану: T-003 — Dialogic 2 и папка `/dialogs`, затем изометрическая доска и боевой слой.

## Структура

```text
project.godot, icon.svg
scenes/          main.tscn (позже world/, combat/, ui/)
scripts/
  core/          чистые правила: skill_check.gd (далее combat_rules.gd и др.)
  autoload/      game.gd — RNG, Game.check_skill, состояние забега
  main.gd        временная стартовая сцена
dialogs/         таймлайны Dialogic (.dtl)
tests/           run_tests.gd, test_case.gd, test_*.gd
docs/            GDD.md, architecture.md, plan.md, prompts/start-session.md
legacy/          архив старого TS-проекта (не трогать)
```

## Документация

- [AGENTS.md](AGENTS.md) — контракт для разработчиков и ИИ-агентов: команды, слои, детерминизм, проверки навыков, Definition of Done.
- [docs/GDD.md](docs/GDD.md) — правила игры, бой, навыки и проверки (включая гранаты и клины), диалоги, объём среза.
- [docs/architecture.md](docs/architecture.md) — слои, контракты, RNG, Dialogic, сохранения, тесты.
- [docs/plan.md](docs/plan.md) — очередь задач T-001…T-017.
- [docs/prompts/start-session.md](docs/prompts/start-session.md) — шаблон стартового промпта для новой сессии.

## Принципы

- Вся игровая логика — в чистых скриптах `scripts/core`, без дерева сцен; сцены и UI — тонкие адаптеры.
- Единая формула проверок: `d20 + основной + floor(вторичный / 2) + модификатор` против сложности; натуральные 1 и 20 — крит. провал/успех. Одна и та же система для диалогов и боя.
- Детерминизм: один поток `RandomNumberGenerator` на забег (`Game.rng`), в тестах — фиксированные броски/seed.
- Одна сессия — одна задача; после зелёных тестов — коммит с ID задачи.
