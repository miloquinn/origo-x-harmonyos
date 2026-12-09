/**
 * Stable root navigation destination IDs aligned with Flutter's HomeNavigationDestination.
 * Persistence always stores stable IDs rather than localized labels or tab indices.
 */
export type HomeDestinationId = 'home' | 'library' | 'bookSources' | 'settings' | 'search';

export interface HomeDestinationMeta {
  id: HomeDestinationId;
  label: string;
  isPage: boolean;
}

export const DEFAULT_HOME_DESTINATION_ORDER: HomeDestinationId[] = [
  'home',
  'library',
  'bookSources',
  'settings',
  'search'
];

export const HOME_DESTINATIONS: HomeDestinationMeta[] = [
  { id: 'home', label: '首页', isPage: true },
  { id: 'library', label: '书库', isPage: true },
  { id: 'bookSources', label: '发现', isPage: true },
  { id: 'settings', label: '我的', isPage: true },
  { id: 'search', label: '搜索', isPage: false }
];

export function parseHomeDestinationId(id: string): HomeDestinationId | undefined {
  if (id === 'discover') { return 'bookSources'; }
  if (id === 'home' || id === 'library' || id === 'bookSources' || id === 'settings' || id === 'search') {
    return id;
  }
  return undefined;
}

export function isPageDestination(id: HomeDestinationId): boolean {
  return id !== 'search';
}

export function normalizeHomeNavigationOrder(storedIds?: string[]): HomeDestinationId[] {
  const normalized: HomeDestinationId[] = [];
  const seen: Set<HomeDestinationId> = new Set<HomeDestinationId>();

  if (storedIds) {
    for (const raw of storedIds) {
      const parsed = parseHomeDestinationId(raw);
      if (parsed && !seen.has(parsed)) {
        seen.add(parsed);
        normalized.push(parsed);
      }
    }
  }

  for (const fallback of DEFAULT_HOME_DESTINATION_ORDER) {
    if (!seen.has(fallback)) {
      seen.add(fallback);
      normalized.push(fallback);
    }
  }

  // Search action must never occupy the first slot (default landing page).
  if (normalized.length > 1 && normalized[0] === 'search') {
    normalized.splice(0, 1);
    normalized.splice(1, 0, 'search');
  }
  return normalized;
}

export function ensureSearchAfterFirstVisiblePage(
  order: HomeDestinationId[],
  hidden: Set<HomeDestinationId>,
  bookSourcesEnabled: boolean = true
): HomeDestinationId[] {
  const result = order.slice();
  const searchIndex = result.indexOf('search');
  if (searchIndex < 0) { return result; }
  const firstVisiblePageIndex = result.findIndex((item: HomeDestinationId) => {
    if (!isPageDestination(item) || hidden.has(item)) { return false; }
    if (item === 'bookSources' && !bookSourcesEnabled) { return false; }
    return true;
  });
  if (firstVisiblePageIndex >= 0 && searchIndex < firstVisiblePageIndex) {
    result.splice(searchIndex, 1);
    const target = Math.min(result.length, firstVisiblePageIndex);
    result.splice(target, 0, 'search');
  }
  return result;
}
