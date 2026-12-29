import { Application, Graphics } from 'pixi.js';
import './style.css';
import { createRng } from './core/rng';
import weaponExample from '../data/weapons/wpn_nail_sawedoff.json';
import enemyExample from '../data/enemies/enemy_scavenger.json';
import itemExample from '../data/items/item_ammo_nails.json';

const GRID_COLUMNS = 10;
const GRID_ROWS = 8;
const CELL_SIZE = 40;

function drawGridPreview(): HTMLElement {
  const wrapper = document.createElement('div');
  wrapper.className = 'stage';
  wrapper.setAttribute('role', 'img');
  wrapper.setAttribute('aria-label', 'Заглушка поля боя 10 на 8 клеток');
  return wrapper;
}

async function drawGrid(canvasHost: HTMLElement): Promise<void> {
  const app = new Application();
  await app.init({
    background: '#0b1116',
    width: GRID_COLUMNS * CELL_SIZE + 1,
    height: GRID_ROWS * CELL_SIZE + 1,
    antialias: true,
  });
  canvasHost.appendChild(app.canvas);

  const grid = new Graphics();
  for (let y = 0; y < GRID_ROWS; y += 1) {
    for (let x = 0; x < GRID_COLUMNS; x += 1) {
      grid.rect(x * CELL_SIZE, y * CELL_SIZE, CELL_SIZE, CELL_SIZE);
    }
  }
  grid.stroke({ width: 1, color: 0x2a3b47 });
  app.stage.addChild(grid);
}

async function bootstrap(): Promise<void> {
  const screen = document.querySelector<HTMLElement>('#screen');
  if (!screen) throw new Error('Не найден контейнер #screen');

  const rng = createRng('meridian-7');
  const panel = document.createElement('section');
  panel.className = 'panel';

  const title = document.createElement('h2');
  title.textContent = 'Каркас проекта готов';
  panel.appendChild(title);

  const intro = document.createElement('p');
  intro.className = 'muted';
  intro.textContent =
    'Здесь появится стартовый экран vertical slice. Сейчас проверяется связка Vite + PixiJS + core.';
  panel.appendChild(intro);

  const facts = document.createElement('ul');
  facts.className = 'facts';
  for (const line of [
    `Демо-seed RNG: ${rng.seed} (первое число: ${rng.nextInt(1, 100)})`,
    `Пример оружия: ${weaponExample.name}`,
    `Пример врага: ${enemyExample.name}`,
    `Пример предмета: ${itemExample.name}`,
  ]) {
    const li = document.createElement('li');
    li.textContent = line;
    facts.appendChild(li);
  }
  panel.appendChild(facts);
  screen.appendChild(panel);

  const canvasHost = drawGridPreview();
  screen.appendChild(canvasHost);
  await drawGrid(canvasHost);
}

void bootstrap().catch((error: unknown) => {
  const screen = document.querySelector<HTMLElement>('#screen');
  if (screen) {
    const message = document.createElement('p');
    message.className = 'panel';
    message.textContent = `Ошибка запуска: ${String(error)}`;
    screen.appendChild(message);
  }
  console.error(error);
});
