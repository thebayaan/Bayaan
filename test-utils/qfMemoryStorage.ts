// @ai-generated
import type {QfKeyValueStorage} from '@/services/analytics/qf/qfIdentity';

/** A Map-backed QfKeyValueStorage; `map` survives a simulated restart. */
export function memoryStorage(
  map = new Map<string, string>(),
): QfKeyValueStorage & {map: Map<string, string>} {
  return {
    map,
    getString: key => map.get(key),
    set: (key, value) => {
      map.set(key, value);
    },
    remove: key => {
      map.delete(key);
    },
    getAllKeys: () => [...map.keys()],
  };
}
