import Ajv2020, { type ValidateFunction } from 'ajv/dist/2020.js';
import { describe, expect, it } from 'vitest';
import weaponSchema from '../data/schemas/weapon.schema.json';
import itemSchema from '../data/schemas/item.schema.json';
import enemySchema from '../data/schemas/enemy.schema.json';
import weaponExample from '../data/weapons/wpn_nail_sawedoff.json';
import itemExample from '../data/items/item_ammo_nails.json';
import enemyExample from '../data/enemies/enemy_scavenger.json';

const ajv = new Ajv2020({ allErrors: true });
const validateWeapon = ajv.compile(weaponSchema);
const validateItem = ajv.compile(itemSchema);
const validateEnemy = ajv.compile(enemySchema);

function expectValid(validate: ValidateFunction, data: unknown): void {
  const valid = validate(data);
  expect(valid, JSON.stringify(validate.errors, null, 2)).toBe(true);
}

describe('JSON-схемы и примеры контента', () => {
  it('примеры оружия, предмета и врага проходят свои схемы', () => {
    expectValid(validateWeapon, weaponExample);
    expectValid(validateItem, itemExample);
    expectValid(validateEnemy, enemyExample);
  });

  it('ссылки между примерами согласованы', () => {
    expect(weaponExample.category).toBe('ranged');
    expect(weaponExample.ammoId).toBe(itemExample.id);
    expect(itemExample.category).toBe('ammo');

    expect(enemyExample.weaponId).toBe(weaponExample.id);
    expect(enemyExample.loot.length).toBeGreaterThan(0);
    for (const entry of enemyExample.loot) {
      expect(entry.itemId).toBe(itemExample.id);
      expect(entry.min).toBeLessThanOrEqual(entry.max);
    }

    expect(weaponExample.damage.max).toBeGreaterThanOrEqual(weaponExample.damage.min);
  });

  it('схема оружия требует патрон и магазин для дальнего боя', () => {
    expect(validateWeapon({ ...weaponExample, ammoId: null })).toBe(false);
    expect(validateWeapon({ ...weaponExample, magazineSize: 0 })).toBe(false);
    expect(
      validateWeapon({
        ...weaponExample,
        category: 'melee',
        ammoId: null,
        magazineSize: 0,
        range: 1,
      }),
    ).toBe(true);
  });

  it('схема предмета следит за стопками и экипировкой', () => {
    expect(validateItem({ ...itemExample, stackable: false, maxStack: 5 })).toBe(false);
    expect(validateItem({ ...itemExample, maxStack: 1 })).toBe(false);
    expect(validateItem({ ...itemExample, category: 'gear' })).toBe(false);
    expect(
      validateItem({
        ...itemExample,
        id: 'item_thermo_coat',
        category: 'gear',
        stackable: false,
        maxStack: 1,
        armor: 1,
      }),
    ).toBe(true);
  });

  it('схема врага отклоняет отсутствующее оружие и лишние поля', () => {
    const { weaponId: _weaponId, ...withoutWeapon } = enemyExample;
    expect(validateEnemy(withoutWeapon)).toBe(false);
    expect(validateEnemy({ ...enemyExample, hp: 999 })).toBe(false);
  });
});
