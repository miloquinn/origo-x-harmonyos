import { FontDomain } from '../../../core/fonts/FontCatalog';
import { AppRouter, RouteName } from '../../../core/router/AppRouter';
import { AppearancePage } from '../../../features/settings/AppearancePage';
import { CacheManagementPage } from '../../../features/settings/CacheManagementPage';
import { DataPage } from '../../../features/settings/DataPage';
import { FontSettingsPage } from '../../../features/settings/FontSettingsPage';
import { LibraryLayoutPage } from '../../../features/settings/LibraryLayoutPage';
import { PreferencesPage } from '../../../features/settings/PreferencesPage';
import { ReaderThemeEditorPage } from '../../../features/settings/ReaderThemeEditorPage';
import { ReaderThemesPage } from '../../../features/settings/ReaderThemesPage';
import { ReplaceRulesPage } from '../../../features/settings/ReplaceRulesPage';
import { WebDavPage } from '../../../features/settings/WebDavPage';

@Builder
export function buildSettingsRoute(name: string, param: Object, inset: number): void {
  if (name === RouteName.appearance) {
    AppearancePage({ contentInset: inset })
  } else if (name === RouteName.readerThemes) {
    ReaderThemesPage({ contentInset: inset })
  } else if (name === RouteName.themeEditor) {
    ReaderThemeEditorPage({
      themeId: typeof param === 'string' ? param as string : '',
      contentInset: inset
    })
  } else if (name === RouteName.fonts) {
    FontSettingsPage({
      domain: param === FontDomain.Reader ? FontDomain.Reader : FontDomain.App,
      contentInset: inset
    })
  } else if (name === RouteName.data) {
    DataPage({ contentInset: inset })
  } else if (name === RouteName.replaceRules) {
    ReplaceRulesPage({ contentInset: inset })
  } else if (name === RouteName.libraryLayout) {
    LibraryLayoutPage({ contentInset: inset })
  } else if (name === RouteName.preferences) {
    PreferencesPage({
      contentInset: inset,
      onOpenVisuals: () => AppRouter.push(RouteName.appearance),
      onOpenFonts: () => AppRouter.push(RouteName.fonts, FontDomain.App),
      onOpenLibraryLayout: () => AppRouter.push(RouteName.libraryLayout)
    })
  } else if (name === RouteName.webDav) {
    WebDavPage({ contentInset: inset })
  } else if (name === RouteName.cacheManagement) {
    CacheManagementPage({ contentInset: inset })
  }
}
