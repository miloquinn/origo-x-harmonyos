export interface SearchBookCandidate {
  id: string;
  title: string;
  author: string;
  lastReadAt: number;
}

export interface SearchSelectionCandidate {
  key: string;
  title: string;
  author: string;
}

export function normalizeSearchQuery(raw: string): string {
  return raw.trim().toLowerCase();
}

export function matchesSearchText(title: string, author: string, query: string, exact: boolean): boolean {
  const q = normalizeSearchQuery(query);
  if (!q) { return false; }
  const t = title.trim().toLowerCase();
  const a = author.trim().toLowerCase();
  if (exact) {
    return t === q || a === q;
  }
  return t.includes(q) || a.includes(q);
}

export function matchingBookIndices(books: SearchBookCandidate[], query: string, exact: boolean): number[] {
  const q = normalizeSearchQuery(query);
  if (!q) { return []; }
  const indices: number[] = [];
  for (let i = 0; i < books.length; i++) {
    if (matchesSearchText(books[i].title, books[i].author, q, exact)) {
      indices.push(i);
    }
  }
  return indices;
}

export function matchingSelectionIndices(items: SearchSelectionCandidate[], query: string, exact: boolean): number[] {
  const q = normalizeSearchQuery(query);
  if (!q) { return []; }
  const indices: number[] = [];
  for (let i = 0; i < items.length; i++) {
    if (!exact || matchesSearchText(items[i].title, items[i].author, q, true)) {
      indices.push(i);
    }
  }
  return indices;
}

export function recentBookIndices(books: SearchBookCandidate[], limit: number = 5): number[] {
  const ranked: number[] = [];
  for (let i = 0; i < books.length; i++) {
    if (books[i].lastReadAt > 0) {
      ranked.push(i);
    }
  }
  ranked.sort((a: number, b: number) => books[b].lastReadAt - books[a].lastReadAt);
  return ranked.slice(0, Math.max(0, limit));
}
