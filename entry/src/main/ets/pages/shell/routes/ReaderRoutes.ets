import { RouteName } from '../../../core/router/AppRouter';
import { LibraryStore } from '../../../core/library/LibraryStore';
import { SourceReaderTarget } from '../../../core/sources/SourceModels';
import { NotesCenterPage } from '../../../features/notes/NotesCenterPage';
import { OnlineReaderPage } from '../../../features/reader/OnlineReaderPage';
import { PdfReaderPage } from '../../../features/reader/PdfReaderPage';
import { ReaderPage } from '../../../features/reader/ReaderPage';

@Builder
export function buildReaderRoute(name: string, param: Object, inset: number): void {
  if (name === RouteName.reader) {
    if (LibraryStore.shared.find(param as string)?.isPdf()) {
      PdfReaderPage({ bookId: param as string })
    } else {
      ReaderPage({ bookId: param as string })
    }
  } else if (name === RouteName.pdfReader) {
    PdfReaderPage({ bookId: param as string })
  } else if (name === RouteName.onlineReader) {
    OnlineReaderPage({ target: param as SourceReaderTarget })
  } else if (name === RouteName.notesCenter) {
    NotesCenterPage({
      contentInset: inset,
      initialBookId: typeof param === 'string' ? param as string : ''
    })
  }
}
