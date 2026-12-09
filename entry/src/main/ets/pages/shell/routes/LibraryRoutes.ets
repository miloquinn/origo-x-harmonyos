import { RouteName } from '../../../core/router/AppRouter';
import { BookPreviewPage } from '../../../features/shelf/BookPreviewPage';
import { DownloadTasksPage } from '../../../features/shelf/DownloadTasksPage';
import { StatsPage } from '../../../features/stats/StatsPage';

@Builder
export function buildLibraryRoute(name: string, param: Object,
  settingsInset: number, shelfInset: number, statsInset: number): void {
  if (name === RouteName.bookDetail) {
    BookPreviewPage({ bookTitle: param as string, contentInset: settingsInset })
  } else if (name === RouteName.downloadTasks) {
    DownloadTasksPage({ contentInset: shelfInset })
  } else if (name === RouteName.stats) {
    StatsPage({ contentInset: statsInset })
  }
}
