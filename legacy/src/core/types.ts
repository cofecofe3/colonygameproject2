/**
 * Доменные типы «Меридиан-7». Чистый TypeScript: без DOM, PixiJS и Node API.
 * Соглашения по ID: item_*, wpn_*, enemy_*, loc_*, node_*, evt_*.
 * Источник правды по контенту — JSON-схемы в data/schemas/ и docs/GDD.md.
 */

import type { RngState } from './rng';

// ---------------------------------------------------------------------------
// Идентификаторы и перечисления
// ---------------------------------------------------------------------------

export type ItemId = string;
export type WeaponId = string;
/** ID записи инвентаря: предмет или оружие. */
export type InventoryId = ItemId | WeaponId;
export type EnemyId = string;
export type LocationId = string;
export type NodeId = string;
export type EventId = string;
export type EncounterId = string;
export type EndingId = string;

export type FactionId = 'directorate' | 'artel' | 'choir';
export type EnemyFaction = FactionId | 'outcasts' | 'fauna' | 'machine';

export type DamageType = 'kinetic' | 'energy';
export type WeaponCategory = 'melee' | 'ranged';
export type ItemCategory = 'ammo' | 'consumable' | 'medical' | 'tool' | 'material' | 'quest' | 'gear';

export type AttributeKey = 'strength' | 'agility' | 'technique' | 'will';

/** 8 перков вертикального среза. */
export type PerkId =
  | 'marksman'
  | 'brawler'
  | 'fleet_footed'
  | 'tough'
  | 'field_technician'
  | 'negotiator'
  | 'trader'
  | 'quiet_step';

export const PERK_IDS: readonly PerkId[] = [
  'marksman',
  'brawler',
  'fleet_footed',
  'tough',
  'field_technician',
  'negotiator',
  'trader',
  'quiet_step',
];

export const FACTION_IDS: readonly FactionId[] = ['directorate', 'artel', 'choir'];

export const ATTRIBUTE_KEYS: readonly AttributeKey[] = ['strength', 'agility', 'technique', 'will'];

// ---------------------------------------------------------------------------
// Контент: оружие, предметы, враги
// ---------------------------------------------------------------------------

export interface DamageRange {
  min: number;
  max: number;
  type: DamageType;
}

export interface WeaponDefinition {
  id: WeaponId;
  name: string;
  description: string;
  category: WeaponCategory;
  damage: DamageRange;
  /** Базовое попадание оружия, 1..100. */
  accuracy: number;
  apCost: number;
  /** Дистанция в клетках (1 — только ближний бой). */
  range: number;
  armorPenetration: number;
  /** 0 для оружия ближнего боя. */
  magazineSize: number;
  /** null для оружия ближнего боя. */
  ammoId: ItemId | null;
  weight: number;
  value: number;
  tags: string[];
}

export type ItemUseEffect =
  | { type: 'heal'; amount: number }
  | { type: 'restore_heat'; amount: number };

export interface ItemUseDefinition {
  apCost: number;
  effects: ItemUseEffect[];
}

export interface ItemDefinition {
  id: ItemId;
  name: string;
  description: string;
  category: ItemCategory;
  weight: number;
  value: number;
  stackable: boolean;
  maxStack: number;
  /** null, если предмет нельзя использовать. */
  use: ItemUseDefinition | null;
  /** Только для category === 'gear'. */
  armor?: number;
  tags: string[];
}

export interface EnemyStats {
  maxHp: number;
  armor: number;
  /** Модификатор к броску попадания оружием врага. */
  accuracyModifier: number;
  evasion: number;
  initiative: number;
  ap: number;
}

export interface LootEntry {
  itemId: ItemId;
  /** Шанс выпадения 0..1. */
  chance: number;
  min: number;
  max: number;
}

export interface EnemyDefinition {
  id: EnemyId;
  name: string;
  description: string;
  faction: EnemyFaction;
  stats: EnemyStats;
  weaponId: WeaponId;
  loot: LootEntry[];
  /** Награда опыта за победу. */
  xp: number;
  tags: string[];
}

// ---------------------------------------------------------------------------
// Состояние игрока
// ---------------------------------------------------------------------------

export interface Attributes {
  strength: number;
  agility: number;
  technique: number;
  will: number;
}

export interface InventoryEntry {
  itemId: InventoryId;
  count: number;
}

export interface EquipmentState {
  weaponId: WeaponId | null;
  gearId: ItemId | null;
}

export interface PlayerState {
  name: string;
  archetypeId: string;
  level: number;
  xp: number;
  attributes: Attributes;
  perks: PerkId[];
  /** Сколько перков игрок ещё должен выбрать при повышении уровня. */
  pendingPerkPicks: number;
  hp: number;
  maxHp: number;
  /** Тепло организма, 0..100. */
  heat: number;
  maxHeat: number;
  inventory: InventoryEntry[];
  equipment: EquipmentState;
  /** Внутристанционные жетоны («скрип»). */
  scrip: number;
  /** -100..100 по каждой из трёх фракций. */
  reputation: Record<FactionId, number>;
}

// ---------------------------------------------------------------------------
// События (текстовые сцены с выборами и проверками)
// ---------------------------------------------------------------------------

export type FlagValue = string | number | boolean;

export type Requirement =
  | { type: 'attribute'; attribute: AttributeKey; min: number }
  | { type: 'perk'; perk: PerkId }
  | { type: 'item'; itemId: InventoryId; count: number }
  | { type: 'scrip'; min: number }
  | { type: 'reputation'; faction: FactionId; min: number }
  /** equals === null означает «флаг ещё не установлен». */
  | { type: 'flag'; flag: string; equals: FlagValue | null };

export type EventEffect =
  | { type: 'add_item'; itemId: InventoryId; count: number }
  | { type: 'remove_item'; itemId: InventoryId; count: number }
  | { type: 'scrip'; delta: number }
  | { type: 'hp'; delta: number }
  | { type: 'heat'; delta: number }
  | { type: 'xp'; amount: number }
  | { type: 'reputation'; faction: FactionId; delta: number }
  | { type: 'set_flag'; flag: string; value: FlagValue }
  | { type: 'set_quest_stage'; stage: QuestStage }
  | { type: 'start_combat'; encounterId: EncounterId }
  | { type: 'move'; locationId: LocationId; nodeId: NodeId }
  | { type: 'ending'; endingId: EndingId };

export interface EventOutcome {
  text: string;
  effects: EventEffect[];
}

export interface EventCheck {
  attribute: AttributeKey;
  /** Модификатор сложности: от -20 (легче) до +20 (сложнее). */
  modifier: number;
  success: EventOutcome;
  failure: EventOutcome;
}

export interface EventChoice {
  id: string;
  text: string;
  requires?: Requirement[];
  /** Если true — недоступный выбор показывается заблокированным, иначе скрывается. */
  showWhenLocked?: boolean;
  /** Проверка выполняется только если задана; иначе используется outcome. */
  check?: EventCheck;
  outcome?: EventOutcome;
}

export interface EventDefinition {
  id: EventId;
  title: string;
  text: string;
  choices: EventChoice[];
}

// ---------------------------------------------------------------------------
// Исследование, бой, финал
// ---------------------------------------------------------------------------

export type QuestStage = 'find_core' | 'deliver_core' | 'done';

export interface WorldState {
  locationId: LocationId;
  nodeId: NodeId;
  /** Узлы, уже посещённые игроком: id в формате `${locationId}:${nodeId}`. */
  visitedNodes: string[];
  flags: Record<string, FlagValue>;
  questStage: QuestStage;
}

export interface GridPosition {
  x: number;
  y: number;
}

export interface CombatGrid {
  width: number;
  height: number;
  blocked: GridPosition[];
}

export type CombatPhase = 'player_turn' | 'enemy_turn' | 'victory' | 'defeat';

export interface CombatantState {
  id: string;
  kind: 'player' | 'enemy';
  /** EnemyId для врага, 'player' для игрока. */
  definitionId: string;
  name: string;
  position: GridPosition;
  hp: number;
  maxHp: number;
  armor: number;
  evasion: number;
  initiative: number;
  ap: number;
  maxAp: number;
  weaponId: WeaponId | null;
  ammoInMagazine: number;
}

export interface CombatLogEntry {
  round: number;
  text: string;
}

export interface CombatState {
  encounterId: EncounterId;
  grid: CombatGrid;
  round: number;
  /** Порядок ходов на текущий раунд (id бойцов). */
  order: string[];
  activeIndex: number;
  phase: CombatPhase;
  combatants: CombatantState[];
  log: CombatLogEntry[];
}

export interface EndingState {
  id: EndingId;
  faction: FactionId | null;
}

export type GameMode = 'exploration' | 'combat' | 'ending';

export interface GameState {
  /** Начальный seed партии (uint32). Текущее состояние RNG — в rng. */
  seed: number;
  rng: RngState;
  player: PlayerState;
  world: WorldState;
  mode: GameMode;
  /** Не null только при mode === 'combat'. */
  combat: CombatState | null;
  /** Не null только при mode === 'ending'. */
  ending: EndingState | null;
}

// ---------------------------------------------------------------------------
// Контракт команд ядра
// ---------------------------------------------------------------------------

/** Кратковременное уведомление для UI (тост, строка лога). В сохранение не попадает. */
export interface Notice {
  type: string;
  text: string;
}

/**
 * Результат команды ядра.
 * Успешная команда возвращает новое состояние (входное не мутируется) и уведомления.
 * Ошибочная — не меняет состояние и объясняет причину по-русски.
 */
export type CommandResult =
  | { ok: true; state: GameState; notices: Notice[] }
  | { ok: false; error: string };

// ---------------------------------------------------------------------------
// Сохранения
// ---------------------------------------------------------------------------

export const SAVE_FORMAT_VERSION = 1;

export interface SaveEnvelope {
  formatVersion: number;
  /** ISO-строка; не влияет на детерминизм игрового состояния. */
  savedAt: string;
  state: GameState;
}
