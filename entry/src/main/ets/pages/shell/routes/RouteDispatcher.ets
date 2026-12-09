import { RouteName } from '../../../core/router/AppRouter';
import { ResponsiveLayout } from '../../../core/theme/ResponsiveLayout';
import { buildHelpRoute } from './HelpRoutes';
import { buildLibraryRoute } from './LibraryRoutes';
import { buildReaderRoute } from './ReaderRoutes';
import { buildSettingsRoute } from './SettingsRoutes';
import { buildSourceRoute } from './SourceRoutes';

function isReaderRoute(name: string): boolean {
  return name === RouteName.reader || name === RouteName.pdfReader ||
    name === RouteName.onlineReader || name === RouteName.notesCenter;
}

function isLibraryRoute(name: string): boolean {
  return name === RouteName.bookDetail || name === RouteName.downloadTasks ||
    name === RouteName.stats;
}

function isSourceRoute(name: string): boolean {
  return name === RouteName.sources || name === RouteName.sourceLogin ||
    name === RouteName.sourceWeb || name === RouteName.sourceDetail ||
    name === RouteName.sourceChange || name === RouteName.globalSearch;
}

function isHelpRoute(name: string): boolean {
  return name === RouteName.gettingStarted || name === RouteName.welcomeLetter ||
    name === RouteName.legal || name === RouteName.legalDocument ||
    name === RouteName.aboutSupport;
}

@Builder
export function dispatchAppRoute(name: string, param: Object, windowWidth: number): void {
  if (isReaderRoute(name)) {
    buildReaderRoute(name, param, ResponsiveLayout.inset(windowWidth, ResponsiveLayout.settingsMax))
  } else if (isLibraryRoute(name)) {
    buildLibraryRoute(
      name,
      param,
      ResponsiveLayout.inset(windowWidth, ResponsiveLayout.settingsMax),
      ResponsiveLayout.inset(windowWidth, ResponsiveLayout.shelfMax),
      ResponsiveLayout.inset(windowWidth, ResponsiveLayout.statsMax)
    )
  } else if (isSourceRoute(name)) {
    buildSourceRoute(name, param, ResponsiveLayout.inset(windowWidth, ResponsiveLayout.discoverMax))
  } else if (isHelpRoute(name)) {
    buildHelpRoute(name, param, ResponsiveLayout.inset(windowWidth, ResponsiveLayout.settingsMax))
  } else {
    buildSettingsRoute(name, param, ResponsiveLayout.inset(windowWidth, ResponsiveLayout.settingsMax))
  }
}
