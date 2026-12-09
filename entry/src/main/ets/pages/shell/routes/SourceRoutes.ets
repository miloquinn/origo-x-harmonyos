import { RouteName, SourceWebTarget } from '../../../core/router/AppRouter';
import { BookSource, SourceChangeTarget, SourceSelection } from '../../../core/sources/SourceModels';
import { GlobalSearchPage } from '../../../features/discover/search/GlobalSearchPage';
import { SourceChangePage } from '../../../features/discover/SourceChangePage';
import { SourceDetailPage } from '../../../features/discover/SourceDetailPage';
import { SourceLoginPage } from '../../../features/discover/SourceLoginPage';
import { SourceManagementPage } from '../../../features/discover/SourceManagementPage';
import { SourceWebPage } from '../../../features/discover/SourceWebPage';

@Builder
export function buildSourceRoute(name: string, param: Object, inset: number): void {
  if (name === RouteName.sources) {
    SourceManagementPage({
      contentInset: inset,
      initialKey: typeof param === 'string' ? param as string : ''
    })
  } else if (name === RouteName.sourceLogin) {
    SourceLoginPage({ source: param as BookSource, contentInset: inset })
  } else if (name === RouteName.sourceWeb) {
    SourceWebPage({ target: param as SourceWebTarget })
  } else if (name === RouteName.sourceDetail) {
    SourceDetailPage({ selection: param as SourceSelection, contentInset: inset })
  } else if (name === RouteName.sourceChange) {
    if (param instanceof SourceChangeTarget) {
      SourceChangePage({
        selection: param.selection,
        chapterIndex: param.chapterIndex,
        chapterTitle: param.chapterTitle,
        contentInset: inset
      })
    } else {
      SourceChangePage({ selection: param as SourceSelection, contentInset: inset })
    }
  } else if (name === RouteName.globalSearch) {
    GlobalSearchPage({ contentInset: inset })
  }
}
