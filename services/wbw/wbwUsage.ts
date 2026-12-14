// @ai-generated
/**
 * Whether the reader has used word by word this session: Word Study opened,
 * or a meanings edition picked. Content sync installs the synced editions
 * only for a reader who uses them (or keeps word-by-word mode on). Kept free
 * of imports so screens can report use without loading the engine.
 */
let used = false;
const listeners = new Set<() => void>();

export function noteWordByWordUsed(): void {
  used = true;
  listeners.forEach(listener => listener());
}

export function wasWordByWordUsed(): boolean {
  return used;
}

export function onWordByWordUsed(listener: () => void): () => void {
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
  };
}

export function resetWordByWordUsageForTesting(): void {
  used = false;
  listeners.clear();
}
