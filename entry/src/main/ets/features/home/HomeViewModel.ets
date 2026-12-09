import { BookItem } from '../../core/library/BookItem';
import { LibraryStore } from '../../core/library/LibraryStore';
import { ReadingGoalStore } from '../../core/reading/ReadingGoalStore';
import { ReadingLedger } from '../../core/reading/ReadingLedger';
import { ReadingNote } from '../../core/reading/ReadingNoteModels';
import { ReadingNoteStore } from '../../core/reading/ReadingNoteStore';
import { ReadingStore } from '../../core/reading/ReadingStore';
import { SourceStore } from '../../core/sources/SourceStore';
import {
  dayNumberSeed,
  HomeBookCandidate,
  HomeNoteCandidate,
  isHomeNewUser,
  selectContinueBookIndex,
  selectDailyReviewNoteIndex
} from './HomeDashboardLogic';

@ObservedV2
export class HomeViewModel {
  @Trace noteOffset: number = 0;
  @Trace showGoalSheet: boolean = false;
  @Trace secondaryEpoch: number = 0;
  @Trace noteReady: boolean = false;

  readonly library: LibraryStore = LibraryStore.shared;
  readonly reading: ReadingStore = ReadingStore.shared;
  readonly notes: ReadingNoteStore = ReadingNoteStore.shared;
  readonly sources: SourceStore = SourceStore.shared;
  readonly goal: ReadingGoalStore = ReadingGoalStore.shared;

  continueBook(): BookItem | undefined {
    const candidates: HomeBookCandidate[] = this.library.books.map((b: BookItem): HomeBookCandidate => ({
      id: b.id,
      title: b.title,
      author: b.author,
      progress: b.progress,
      lastReadAt: b.lastReadAt
    }));
    const index = selectContinueBookIndex(candidates);
    return index >= 0 ? this.library.books[index] : undefined;
  }

  todaySeconds(): number {
    return this.reading.seconds(ReadingLedger.day(Date.now()));
  }

  todayMinutes(): number {
    return Math.floor(this.todaySeconds() / 60);
  }

  weekSeconds(): number {
    return this.reading.recentDays().reduce((acc: number, day: string) => acc + this.reading.seconds(day), 0);
  }

  totalSeconds(): number {
    return this.reading.seconds();
  }

  totalPages(): number {
    return this.reading.pages();
  }

  isNewUser(): boolean {
    return isHomeNewUser(this.totalSeconds(), this.totalPages(), this.continueBook() !== undefined);
  }

  reviewNote(): ReadingNote | undefined {
    if (!this.noteReady && this.notes.notes.length === 0) {
      return undefined;
    }
    const candidates: HomeNoteCandidate[] = this.notes.notes.map((n: ReadingNote): HomeNoteCandidate => ({
      id: n.id,
      bookId: n.bookId,
      bookTitle: n.bookTitle,
      chapter: n.chapter,
      excerpt: n.excerpt,
      note: n.note
    }));
    const index = selectDailyReviewNoteIndex(candidates, dayNumberSeed(), this.noteOffset);
    return index >= 0 ? this.notes.notes[index] : undefined;
  }

  cycleNote(): void {
    this.noteOffset += 1;
  }

  refreshSecondary(): void {
    const token = ++this.secondaryEpoch;
    Promise.resolve().then(() => {
      if (token !== this.secondaryEpoch) { return; }
      this.noteReady = true;
    });
  }
}
