import {RECITERS, Reciter} from './reciterData';

export const FEATURED_RECITER_NAMES: readonly string[] = [
  // @ai
  'Albaraa Basfar',
  'Mishary Alafasi',
  'Abdulbasit Abdulsamad',
  'Mahmoud Khalil Al-Hussary',
  'Mohammed Siddiq Al-Minshawi',
  'Abdulrahman Alsudaes',
  'Saud Al-Shuraim',
  'Mohammed Ayyub',
  'Mohammed Jibreel',
  'Maher Al Meaqly',
  'Hazem Hassan',
  'Ahmad Deban',
  'Mohammed Hamed',
  'Ahmad Talib bin Humaid',
  'Idrees Abkr',
  'Abdullah Al-Johany',
  'Ahmad Al-Ajmy',
  'Saad Al-Ghamdi',
  'Mahmoud Ali Albanna',
  'Yasser Al-Dosari',
  'Ayyub Asif',
  'Haitham Aldukhain',
];

function normalizeReciterName(name: string): string {
  return name
    .toLowerCase()
    .replace(/[^a-z0-9]/g, '') // Remove special characters and spaces
    .trim();
}

function findReciterByName(name: string): Reciter | undefined {
  const normalizedName = normalizeReciterName(name);
  return RECITERS.find(
    reciter => normalizeReciterName(reciter.name) === normalizedName,
  );
}

/**
 * Every featured reciter in a fixed order, rotated by `seed` so different
 * callers (e.g. each curated playlist) start from different reciters but the
 * same caller always gets the same one. @ai
 */
export function getFeaturedRecitersStable(seed: string): Reciter[] {
  const list = FEATURED_RECITER_NAMES.map(findReciterByName).filter(
    (r): r is Reciter => r !== undefined,
  );
  if (list.length === 0) return list;
  let hash = 0;
  for (let i = 0; i < seed.length; i++) {
    hash = (hash * 31 + seed.charCodeAt(i)) >>> 0;
  }
  const start = hash % list.length;
  return [...list.slice(start), ...list.slice(0, start)];
}

export function getFeaturedReciters(count = 10): Reciter[] {
  const featuredReciters = FEATURED_RECITER_NAMES.map(findReciterByName).filter(
    (r): r is Reciter => r !== undefined,
  );

  const shuffled = [...featuredReciters].sort(() => 0.5 - Math.random());
  return shuffled.slice(0, count);
}

export function getFeaturedReciterOfTheDay(): Reciter {
  // Always return Albaraa Basfar as the featured reciter
  const albaraa = findReciterByName('Albaraa Basfar');
  if (!albaraa) {
    // Fallback to random selection if Albaraa is not found
    const featuredReciters = getFeaturedReciters(1);
    return featuredReciters[0];
  }
  return albaraa;
}
