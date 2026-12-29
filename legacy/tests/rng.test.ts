import { describe, expect, it } from 'vitest';
import { createRng, hashSeed, normalizeSeed, Rng } from '../src/core/rng';

describe('Rng', () => {
  it('выдаёт зафиксированную последовательность для seed=12345', () => {
    const rng = new Rng(12345);
    const values = Array.from({ length: 5 }, () => rng.nextUint32());
    expect(values).toEqual([4207900869, 1317490944, 2079646450, 3513001552, 2187978186]);

    const ints = new Rng(12345);
    const rolls = Array.from({ length: 8 }, () => ints.nextInt(1, 6));
    expect(rolls).toEqual([4, 1, 5, 5, 1, 2, 1, 4]);
  });

  it('детерминирован для одинаковых seed и различается для разных', () => {
    const a = createRng(777);
    const b = createRng(777);
    const c = createRng(778);

    const seqA = Array.from({ length: 20 }, () => a.nextUint32());
    const seqB = Array.from({ length: 20 }, () => b.nextUint32());
    const seqC = Array.from({ length: 20 }, () => c.nextUint32());

    expect(seqA).toEqual(seqB);
    expect(seqA).not.toEqual(seqC);
    expect(a.snapshot().calls).toBe(20);
  });

  it('нормализует числовые и строковые seed', () => {
    expect(normalizeSeed(42.9)).toBe(42);
    expect(normalizeSeed(-1)).toBe(0xffffffff);
    expect(normalizeSeed('meridian-7')).toBe(hashSeed('meridian-7'));
    expect(hashSeed('')).toBe(0x811c9dc5);
    expect(createRng('meridian-7').nextInt(1, 100)).toBe(74);
    expect(() => normalizeSeed(Number.NaN)).toThrow(RangeError);
    expect(() => normalizeSeed(Number.POSITIVE_INFINITY)).toThrow(RangeError);
  });

  it('восстанавливается из снимка без расхождения последовательности', () => {
    const original = new Rng(2026);
    original.nextUint32();
    original.nextInt(1, 100);

    const snapshot = original.snapshot();
    expect(snapshot).toEqual({ seed: 2026, state: snapshot.state, calls: 2 });

    const restored = Rng.fromState(snapshot);
    const expected = Array.from({ length: 12 }, () => original.nextUint32());
    const actual = Array.from({ length: 12 }, () => restored.nextUint32());

    expect(actual).toEqual(expected);
    expect(restored.snapshot().calls).toBe(snapshot.calls + 12);
    expect(restored.seed).toBe(original.seed);
  });

  it('отклоняет некорректный снимок', () => {
    const snapshot = new Rng(1).snapshot();
    expect(() => Rng.fromState({ ...snapshot, seed: -1 })).toThrow(RangeError);
    expect(() => Rng.fromState({ ...snapshot, state: 1.5 })).toThrow(RangeError);
    expect(() => Rng.fromState({ ...snapshot, state: 2 ** 32 })).toThrow(RangeError);
    expect(() => Rng.fromState({ ...snapshot, calls: -1 })).toThrow(RangeError);
  });

  it('nextInt возвращает целые в пределах [min, max] включительно', () => {
    const rng = new Rng('range-check');
    for (let i = 0; i < 500; i += 1) {
      const value = rng.nextInt(-3, 3);
      expect(Number.isInteger(value)).toBe(true);
      expect(value).toBeGreaterThanOrEqual(-3);
      expect(value).toBeLessThanOrEqual(3);
    }
    expect(rng.nextInt(9, 9)).toBe(9);
    expect(() => rng.nextInt(1.5, 3)).toThrow(RangeError);
    expect(() => rng.nextInt(5, 1)).toThrow(RangeError);
  });

  it('nextFloat возвращает числа из [0, 1)', () => {
    const rng = new Rng(99);
    for (let i = 0; i < 200; i += 1) {
      const value = rng.nextFloat();
      expect(value).toBeGreaterThanOrEqual(0);
      expect(value).toBeLessThan(1);
    }
  });

  it('chance обрабатывает границы и вероятность', () => {
    const rng = new Rng(5);
    expect(rng.chance(0)).toBe(false);
    expect(rng.chance(1)).toBe(true);
    expect(rng.snapshot().calls).toBe(0);

    expect(rng.chance(0.5)).toBe(rng.nextFloat() < 0.5);
    expect(() => rng.chance(Number.NaN)).toThrow(RangeError);
  });

  it('pick выбирает только из переданного непустого массива', () => {
    const rng = new Rng(314);
    const items = ['a', 'b', 'c'] as const;
    for (let i = 0; i < 50; i += 1) {
      expect(items).toContain(rng.pick(items));
    }
    expect(() => rng.pick([])).toThrow(RangeError);
  });
});
