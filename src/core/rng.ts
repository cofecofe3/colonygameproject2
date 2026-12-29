/**
 * Детерминированный ГПСЧ (Mulberry32) с сериализуемым состоянием.
 *
 * Правила:
 * - весь игровой случай в core идёт только через Rng;
 * - Math.random() в src/core и src/ui запрещён;
 * - состояние сохраняется в SaveEnvelope и восстанавливается через Rng.fromState().
 */

export interface RngState {
  /** Нормализованный seed (uint32). */
  readonly seed: number;
  /** Текущее состояние генератора (uint32). */
  readonly state: number;
  /** Сколько раз вызывался nextUint32(); нужно для диагностики. */
  readonly calls: number;
}

const UINT32_RANGE = 0x1_0000_0000;
const UINT32_MAX = 0xffff_ffff;

/** FNV-1a: превращает произвольную строку в uint32-seed. */
export function hashSeed(seed: string): number {
  let hash = 0x811c9dc5;
  for (let i = 0; i < seed.length; i += 1) {
    hash ^= seed.charCodeAt(i);
    hash = Math.imul(hash, 0x01000193);
  }
  return hash >>> 0;
}

/** Числовой seed нормализуется к uint32; дробная часть отбрасывается. */
export function normalizeSeed(seed: number | string): number {
  if (typeof seed === 'string') return hashSeed(seed);
  if (!Number.isFinite(seed)) {
    throw new RangeError('Rng seed must be a finite number or a string');
  }
  return Math.trunc(seed) >>> 0;
}

function assertUint32(value: number, name: string): void {
  if (!Number.isInteger(value) || value < 0 || value > UINT32_MAX) {
    throw new RangeError(`${name} must be an unsigned 32-bit integer`);
  }
}

export class Rng {
  readonly seed: number;
  private _state: number;
  private _calls: number;

  constructor(seed: number | string) {
    this.seed = normalizeSeed(seed);
    this._state = this.seed;
    this._calls = 0;
  }

  /** Восстанавливает генератор из сохранённого снимка. */
  static fromState(snapshot: RngState): Rng {
    assertUint32(snapshot.seed, 'RngState.seed');
    assertUint32(snapshot.state, 'RngState.state');
    if (!Number.isInteger(snapshot.calls) || snapshot.calls < 0) {
      throw new RangeError('RngState.calls must be a non-negative integer');
    }
    const rng = new Rng(snapshot.seed);
    rng._state = snapshot.state;
    rng._calls = snapshot.calls;
    return rng;
  }

  /** Сериализуемый снимок. Не зависит от ссылки на экземпляр. */
  snapshot(): RngState {
    return { seed: this.seed, state: this._state, calls: this._calls };
  }

  /** Следующее 32-битное беззнаковое целое. */
  nextUint32(): number {
    this._state = (this._state + 0x6d2b79f5) >>> 0;
    let t = this._state;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    this._calls += 1;
    return ((t ^ (t >>> 14)) >>> 0);
  }

  /** Равномерное число в [0, 1). */
  nextFloat(): number {
    return this.nextUint32() / UINT32_RANGE;
  }

  /**
   * Равномерное целое в [min, max] включительно.
   * Отбрасывание «хвоста» сохраняет равномерность без плавающей точки.
   */
  nextInt(min: number, max: number): number {
    if (!Number.isInteger(min) || !Number.isInteger(max)) {
      throw new RangeError('nextInt expects integer bounds');
    }
    if (min > max) {
      throw new RangeError(`nextInt: min (${min}) > max (${max})`);
    }
    const range = max - min + 1;
    if (range > UINT32_RANGE) {
      throw new RangeError('nextInt range is too large');
    }
    if (range === UINT32_RANGE) {
      return (min + this.nextUint32()) >>> 0;
    }
    const limit = Math.floor(UINT32_RANGE / range) * range;
    let value: number;
    do {
      value = this.nextUint32();
    } while (value >= limit);
    return min + (value % range);
  }

  /** Вероятность успеха: 0 — никогда, 1 — всегда, иначе nextFloat() < p. */
  chance(probability: number): boolean {
    if (!Number.isFinite(probability)) {
      throw new RangeError('chance expects a finite probability');
    }
    if (probability <= 0) return false;
    if (probability >= 1) return true;
    return this.nextFloat() < probability;
  }

  /** Случайный элемент непустого массива. */
  pick<T>(items: readonly T[]): T {
    if (items.length === 0) {
      throw new RangeError('pick expects a non-empty array');
    }
    const value = items[this.nextInt(0, items.length - 1)];
    // Индекс гарантированно в границах, но noUncheckedIndexedAccess требует проверки.
    if (value === undefined) {
      throw new Error('pick: selected index is out of bounds');
    }
    return value;
  }
}

export function createRng(seed: number | string): Rng {
  return new Rng(seed);
}
