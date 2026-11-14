// @ai-generated
/**
 * Opening a screen while a root screen covers the tabs.
 *
 * The Mushaf, Translations and the link routes (app/*.tsx outside (tabs))
 * sit on the root stack above the tabs. Pushing a tab route (a reciter
 * profile, Uploads) from one of them does not switch to that tab: expo-router
 * stacks a second copy of the whole tab bar on top, holding only the new
 * screen. That screen has no back button, the Home tab of the copy shows the
 * same screen, and the screen underneath can no longer be reached.
 *
 * `openFromTabs` returns to the tabs first, then pushes onto the tab the
 * route belongs to. Use it for any navigation that can start from a sheet,
 * the player or a root screen.
 */
import {router, type Href} from 'expo-router';
import {StackActions} from 'expo-router/react-navigation';

const TABS = '(tabs)';

type NavRoute = {
  name: string;
  params?: Record<string, unknown>;
  state?: NavState;
};
type NavState = {key?: string; index?: number; routes: NavRoute[]};

/** The navigation container (useNavigationContainerRef). */
export type NavContainer = {
  isReady?(): boolean;
  getRootState(): unknown;
  dispatch(action: object): void;
};

let appContainer: NavContainer | null = null;

/** Called once by the root layout with useNavigationContainerRef(). */
export function registerNavigationContainer(
  container: NavContainer | null,
): void {
  appContainer = container;
}

/** Clears the registered container on unmount if it is still current. */
export function unregisterNavigationContainer(container: NavContainer): void {
  if (appContainer === container) appContainer = null;
}

function readRootState(container: NavContainer | null): unknown {
  if (!container) return undefined;
  if (container.isReady && !container.isReady()) return undefined;
  return container.getRootState();
}

function focusedIndex(state: NavState): number {
  return state.index ?? state.routes.length - 1;
}

/** The root stack: the navigator holding the tabs, on the focused path. */
export function findTabsHost(root: unknown): NavState | undefined {
  let state = root as NavState | undefined;
  while (state?.routes) {
    if (state.routes.some(route => route.name === TABS)) return state;
    state = state.routes[focusedIndex(state)]?.state;
  }
  return undefined;
}

function lastTabsIndex(host: NavState): number {
  for (let i = host.routes.length - 1; i >= 0; i--) {
    if (host.routes[i].name === TABS) return i;
  }
  return -1;
}

/** Names of the root screens above the tabs, bottom first. */
export function screensAboveTabs(root: unknown): string[] {
  const host = findTabsHost(root);
  if (!host) return [];
  return host.routes
    .slice(lastTabsIndex(host) + 1, focusedIndex(host) + 1)
    .map(route => route.name);
}

/**
 * The tab group showing in the tabs, e.g. `(b.search)`, whether or not a
 * root screen covers it.
 */
export function focusedTabGroup(root: unknown): string | undefined {
  const host = findTabsHost(root);
  if (!host) return undefined;
  const tabs = host.routes[lastTabsIndex(host)]?.state;
  return tabs?.routes ? tabs.routes[focusedIndex(tabs)]?.name : undefined;
}

/**
 * The focused leaf screen inside the active tab (even when covered by a root
 * screen), or undefined if the tab stack has not populated state yet.
 */
export function focusedTabLeafRoute(
  root: unknown,
): {tab: string; route: NavRoute} | undefined {
  const host = findTabsHost(root);
  if (!host) return undefined;
  const tabs = host.routes[lastTabsIndex(host)]?.state;
  const tab = tabs?.routes ? tabs.routes[focusedIndex(tabs)] : undefined;
  if (!tab) return undefined;
  let state = tab.state;
  let leaf: NavRoute | undefined;
  while (state?.routes?.length) {
    leaf = state.routes[focusedIndex(state)];
    state = leaf?.state;
  }
  return leaf ? {tab: tab.name, route: leaf} : undefined;
}

/**
 * Pop every root screen above the tabs. Returns whether anything was
 * popped.
 */
export function leaveRootScreens(
  container: NavContainer | null = appContainer,
): boolean {
  const root = readRootState(container);
  const host = findTabsHost(root);
  if (!container || !host?.key || screensAboveTabs(root).length === 0) {
    return false;
  }
  container.dispatch({...StackActions.popTo(TABS), target: host.key});
  return true;
}

/** Whether `routeName` (e.g. `'mushaf'`) is already in the root stack. */
export function hasRootScreen(
  routeName: string,
  container: NavContainer | null = appContainer,
): boolean {
  const host = findTabsHost(readRootState(container));
  if (!host) return false;
  const top = focusedIndex(host);
  for (let i = top; i >= 0; i--) {
    if (host.routes[i].name === routeName) return true;
  }
  return false;
}

/**
 * Pop any root screens stacked above `routeName` (e.g. Translations above an
 * open Mushaf) without touching `routeName` itself or its params. Returns
 * whether anything was popped.
 */
export function revealRootScreen(
  routeName: string,
  container: NavContainer | null = appContainer,
): boolean {
  const root = readRootState(container);
  const host = findTabsHost(root);
  if (!container || !host?.key) return false;
  const top = focusedIndex(host);
  let targetIdx = -1;
  for (let i = top; i >= 0; i--) {
    if (host.routes[i].name === routeName) {
      targetIdx = i;
      break;
    }
  }
  const count = targetIdx >= 0 ? top - targetIdx : 0;
  if (count <= 0) return false;
  container.dispatch({...StackActions.pop(count), target: host.key});
  return true;
}

/**
 * Open the Mushaf reader with `params` without stacking a second reader.
 * When the root stack already holds `'mushaf'`, pops back to it with
 * `dismissTo` so it turns to the target in place (handled by
 * `useReaderLinkPage`) instead of mounting a second reader. Otherwise leaves
 * any non-reader root screen and pushes one reader.
 */
export function openMushaf(
  params: Record<string, string>,
  container: NavContainer | null = appContainer,
): void {
  const href = {pathname: '/mushaf' as const, params};
  if (hasRootScreen('mushaf', container)) {
    router.dismissTo(href);
    return;
  }
  leaveRootScreens(container);
  router.push(href);
}

/**
 * Push `href` from the tabs: leave any root screen first, so a tab route
 * opens in the tabs underneath instead of a second copy of them. In a tab
 * not opened yet, the tab's first screen goes beneath the route, so it has
 * a back button.
 */
export function openFromTabs(
  href: Href,
  container: NavContainer | null = appContainer,
): void {
  leaveRootScreens(container);
  router.push(href, {withAnchor: true});
}

/**
 * The tab group showing under any root screen, from the app's container.
 * Undefined before the root layout mounts.
 */
export function currentTabGroup(): string | undefined {
  return focusedTabGroup(readRootState(appContainer));
}

/**
 * The focused leaf screen inside the active tab under any root screen, from
 * the app's container. Undefined before the root layout mounts or before the
 * tab stack has state.
 */
export function currentTabLeafRoute():
  | {tab: string; route: NavRoute}
  | undefined {
  return focusedTabLeafRoute(readRootState(appContainer));
}
