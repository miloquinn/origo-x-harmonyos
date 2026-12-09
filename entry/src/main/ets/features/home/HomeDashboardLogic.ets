export interface HomeBookCandidate {
  id: string;
  title: string;
  author: string;
  progress: number;
  lastReadAt: number;
}

export interface HomeNoteCandidate {
  id: string;
  bookId: string;
  bookTitle: string;
  chapter: string;
  excerpt: string;
  note: string;
}

export function selectContinueBookIndex(books: HomeBookCandidate[]): number {
  let bestIndex: number = -1;
  let bestTime: number = 0;
  for (let i = 0; i < books.length; i++) {
    const book = books[i];
    if (book.lastReadAt <= 0) { continue; }
    if (bestIndex < 0 || book.lastReadAt > bestTime) {
      bestIndex = i;
      bestTime = book.lastReadAt;
    }
  }
  return bestIndex;
}

export function selectContinueBook<T extends HomeBookCandidate>(books: T[]): T | undefined {
  const index = selectContinueBookIndex(books);
  return index >= 0 ? books[index] : undefined;
}

export function isHomeNewUser(totalReadingSeconds: number, totalReadingPages: number,
  hasContinueBook: boolean): boolean {
  return totalReadingSeconds <= 0 && totalReadingPages <= 0 && !hasContinueBook;
}

export function selectDailyReviewNoteIndex(notes: HomeNoteCandidate[],
  daySeed: number, offset: number = 0): number {
  const validIndices: number[] = [];
  for (let i = 0; i < notes.length; i++) {
    const item = notes[i];
    if (item.excerpt.trim().length > 0 || item.note.trim().length > 0) {
      validIndices.push(i);
    }
  }
  if (validIndices.length === 0) { return -1; }
  const normalizedSeed = Math.abs(Math.floor(daySeed)) + Math.max(0, Math.floor(offset));
  return validIndices[normalizedSeed % validIndices.length];
}

export function selectDailyReviewNote<T extends HomeNoteCandidate>(notes: T[],
  daySeed: number, offset: number = 0): T | undefined {
  const index = selectDailyReviewNoteIndex(notes, daySeed, offset);
  return index >= 0 ? notes[index] : undefined;
}

export function dayNumberSeed(nowMs: number = Date.now()): number {
  const d = new Date(nowMs);
  return d.getFullYear() * 10000 + (d.getMonth() + 1) * 100 + d.getDate();
}

export function formatHomeMinutesLabel(seconds: number): string {
  if (seconds <= 0) { return '0 分钟'; }
  if (seconds < 60) { return '不足 1 分钟'; }
  return `${Math.floor(seconds / 60)} 分钟`;
}
