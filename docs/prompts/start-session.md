# Старт новой сессии

## Универсальный шаблон

```text
Ты — разработчик проекта «Меридиан-7» (изометрическая пошаговая CRPG, Godot 4.8, GDScript).
Прочитай AGENTS.md, затем возьми следующую невыполненную задачу из docs/plan.md (или задачу <T-0xx>, которую я укажу).
Прочитай только нужные разделы docs/GDD.md и docs/architecture.md и код рядом с местом правок.
Сделай одну задачу минимальным диффом: контракт → реализация → тесты → ручная проверка (если UI).
Прогони тесты: & $env:GODOT_BIN --headless --path . -s tests/run_tests.gd (при необходимости сначала --import).
Отметь задачу в docs/plan.md и сделай коммит с ID задачи. В отчёте: что сделано, файлы, результаты проверок, допущения, следующий шаг.
```

## Готовый промпт для T-003

```text
Работаем над «Меридиан-7» (Godot 4.8, GDScript). Прочитай AGENTS.md и docs/plan.md, возьми задачу T-003 — «Персонаж, характеристики и перки».
Прочитай только нужные разделы docs/GDD.md (§4 и §7) и docs/architecture.md (разделы «Проверки навыков и характеристик», «Слои и запреты», «Тесты и проверки»), а также scripts/core/skill_check.gd, scripts/autoload/game.gd и tests/test_skill_check.gd.
Сделай T-003 минимальным диффом:
1) scripts/core/character_rules.gd — 5 характеристик (intellect, agility, strength, charisma, luck; база 2, пул 8, диапазон 1–6, сумма 18), 8 навыков, 3 пресета (preset_admin, preset_mechanic, preset_soldier), 7 перков (lucky, unlucky, strong, weak, tough, observant, silver_tongue), validate_build (цены, ≤1 негативного перка, взаимоисключения lucky/unlucky и strong/weak, неиспользованные очки сгорают), build_check_profile (модификатор к броску и crit_fail_max);
2) data/characters/presets.json и data/perks/*.json — контент по GDD §4;
3) Game.check(actor, primary, difficulty, secondary = &"", extra_modifier = 0) — единая точка входа для проверок навыков и характеристик через Game.rng и SkillCheck.resolve; Game.check_skill перевести на неё (старые тесты не ослаблять);
4) тесты: все перки (включая lucky: +1 и crit_fail_max = 0; unlucky: −1 и crit_fail_max = 2; observant/silver_tongue/strong/weak/tough), пресеты, распределение характеристик, валидация сборки, Game.check с фиксированным seed.
Проверки: найди Godot 4.8 (см. AGENTS.md), выполни & $env:GODOT_BIN --headless --path . --import и & $env:GODOT_BIN --headless --path . -s tests/run_tests.gd — всё зелёное.
Отметь T-003 [x] в docs/plan.md, обнови docs/architecture.md при изменении контрактов (GDD не менять), сделай коммит feat(character): ... (T-003) и пуш по SSH. В отчёте: ID задачи, файлы, проверки, допущения, следующий шаг.
```
