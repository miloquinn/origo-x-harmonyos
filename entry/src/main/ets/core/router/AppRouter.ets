export interface SourceWebTarget {
  url: string;
  title: string;
}

/**
 * 全局路由栈。页面内跳转一律通过 AppRouter.push，禁止硬编码 new NavPathStack。
 * 阅读器、书源详情等二级页接入时：在 Index 的 navDestination 里注册名字 → 组件。
 */
export class RouteName {
  static readonly gettingStarted: string = 'gettingStarted';
  static readonly welcomeLetter: string = 'welcomeLetter';
  static readonly legal: string = 'legal';
  static readonly legalDocument: string = 'legalDocument';
  static readonly data: string = 'data';
  static readonly sources: string = 'sources';
  static readonly sourceDetail: string = 'sourceDetail';
  static readonly sourceLogin: string = 'sourceLogin';
  static readonly sourceWeb: string = 'sourceWeb';
  static readonly sourceChange: string = 'sourceChange';
  static readonly appearance: string = 'appearance';
  static readonly readerThemes: string = 'readerThemes';
  static readonly themeEditor: string = 'themeEditor';
  static readonly fonts: string = 'fonts';
  static readonly reader: string = 'reader';
  static readonly pdfReader: string = 'pdfReader';
  static readonly onlineReader: string = 'onlineReader';
  static readonly notesCenter: string = 'notesCenter';
  static readonly bookDetail: string = 'bookDetail';
  static readonly stats: string = 'stats';
  static readonly globalSearch: string = 'globalSearch';
  static readonly replaceRules: string = 'replaceRules';
  static readonly libraryLayout: string = 'libraryLayout';
  static readonly preferences: string = 'preferences';
  static readonly webDav: string = 'webDav';
  static readonly cacheManagement: string = 'cacheManagement';
  static readonly aboutSupport: string = 'aboutSupport';
  static readonly downloadTasks: string = 'downloadTasks';
}

export class AppRouter {
  static readonly stack: NavPathStack = new NavPathStack();

  static push(name: string, param?: Object): void {
    AppRouter.stack.pushPathByName(name, param ?? null);
  }

  static pop(): void {
    AppRouter.stack.pop();
  }
}
