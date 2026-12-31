// @ai-generated
/**
 * Whether likes, comments, writing and reports are offered on QuranReflect
 * reflections: this build can offer them (reflectionInteractionsAvailable)
 * and the backend offers them (reflectionCapability.ts). Updates when a
 * reflections page or a refused action changes what the backend offers.
 */
import {reflectionInteractionsAvailable} from '@/services/reflections/reflectionInteractions';
import {
  interactionsOffered,
  useReflectCapabilityStore,
} from '@/services/reflections/reflectionCapability';

export function useReflectionInteractionsAvailable(): boolean {
  const offered = useReflectCapabilityStore(interactionsOffered);
  return offered && reflectionInteractionsAvailable();
}
