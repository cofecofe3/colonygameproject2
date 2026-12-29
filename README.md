# Меридиан-7

2D пошаговая тактическая RPG: исследование по узлам, бой на сетке 10×8, текстовые события с проверками. Холодный техно-нуар, первая колония человечества на Криос-IV, окраинная станция «Меридиан-7», дефицит ресурсов и патронов.

Проект разрабатывается короткими задачами по [docs/plan.md](docs/plan.md) (вертикальный срез T-001…T-025). Правила игры — в [docs/GDD.md](docs/GDD.md), архитектура — в [docs/architecture.md](docs/architecture.md), контракт для разработчиков и ИИ-агентов — в [AGENTS.md](AGENTS.md).

## Текущий статус

В репозитории подготовлены **документация и минимальный каркас**:

- правила вертикального среза и план из 25 задач;
- чистый `src/core` с детерминированным RNG (Mulberry32) и доменными типами;
- три JSON-схемы (2020-12) и примеры контента: оружие, предмет, враг;
- тесты RNG и валидации контента;
- демонстрационная заглушка `src/main.ts` (Vite + PixiJS: сетка 10×8).

Игровые модули (реестр контента, бой, события, сохранения, UI) ещё не реализованы — они добавляются по плану начиная с T-001.

## Стек

- TypeScript (strict, ESM), Vite
- PixiJS v8 (рендер боя), HTML/CSS для остального UI
- Vitest (тесты), Ajv 2020-12 (валидация JSON-контента, только в тестах)

Позже планируется упаковка в Tauri/Electron; в вертикальный срез она не входит.

## Требования

- Node.js ≥ 22.12 и npm (проверено на Node 26.15.1 / npm 11.21.3)

## Быстрый старт

```bash
npm install
npm run dev        # http://localhost:5173
npm test
npm run typecheck
```

### Команды

| Команда | Назначение |
|---|---|
| `npm install` | Установить зависимости |
| `npm run dev` | Дев-сервер Vite (http://localhost:5173) |
| `npm test` | Все тесты Vitest один раз (обязательно перед коммитом) |
| `npm run test:watch` | Vitest в watch-режиме во время разработки |
| `npm run typecheck` | `tsc --noEmit` (обязательно перед коммитом) |
| `npm run validate:content` | Проверка JSON-контента по схемам (входит в `npm test`) |
| `npm run build` | Типизация + production-сборка Vite (обязательно при изменении UI/конфигурации) |
| `npm run preview` | Локальный просмотр production-сборки |

> **Windows/PowerShell:** если запуск `npm` блокируется политикой выполнения (`npm.ps1`), используйте `npm.cmd` (например, `npm.cmd test`).

## Структура

```text
AGENTS.md, README.md, .gitignore
docs/                 GDD.md, architecture.md, plan.md, prompts/start-session.md
data/
  schemas/            JSON Schema 2020-12 для каждого типа контента
  weapons/ items/ enemies/ archetypes/ perks/ locations/
  events/ encounters/ merchants/ recipes/ endings/
src/
  main.ts, style.css  точка входа и стили
  core/               чистый TypeScript: rng.ts, types.ts, content/, game/, events/, combat/, save/
  app/                композиция, загрузка JSON в ContentRegistry, GameStore, localStorage-адаптер
  ui/                 HTML/CSS-экраны и контроллеры
  render/             PixiJS-рендер боя
tests/                Vitest: content, unit, integration, fixtures/
```

Сейчас в `data/` есть только `schemas/{weapon,item,enemy}.schema.json` и примеры `weapons/wpn_nail_sawedoff.json`, `items/item_ammo_nails.json`, `enemies/enemy_scavenger.json`. Папки появляются по мере выполнения задач — пустых папок «на будущее» нет.

## Документация

- [AGENTS.md](AGENTS.md) — правила работы, команды, границы слоёв, детерминизм, процесс «план → код → тесты → ревью → коммит», Definition of Done.
- [docs/GDD.md](docs/GDD.md) — концепция, кор-луп, бой, выживание, крафт, прогрессия, фракции, мир, UI, объём среза и что в него не входит.
- [docs/architecture.md](docs/architecture.md) — границы модулей, поток данных, RNG, формат сохранений, связь ядра с UI/рендером, стратегия тестов.
- [docs/plan.md](docs/plan.md) — этапы и 25 задач с критериями приёмки, зависимостями и типом модели.
- [docs/prompts/start-session.md](docs/prompts/start-session.md) — шаблон стартового промпта для новой сессии.

## Принципы разработки

- Вся игровая логика — чистый TypeScript в `src/core` (без DOM, PixiJS, Vite/Node API, `localStorage`).
- Контент — только JSON в `data/`; каждая запись проходит схему и проверку ссылочной целостности.
- Детерминизм: весь игровой случай идёт через `Rng` из `src/core/rng.ts` с фиксированным seed; `Math.random()` запрещён.
- `GameState` и сохранения — JSON-сериализуемые данные; формат сохранений версионируется (`SAVE_FORMAT_VERSION = 1`).
- Одна сессия — одна задача T-0xx; задача закрывается после зелёных тестов, ревью другой моделью и коммита.
