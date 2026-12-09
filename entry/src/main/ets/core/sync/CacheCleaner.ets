import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';

export type CacheCategoryId = 'tempExports' | 'epubAssets' | 'onlineFonts' | 'systemCache';

export interface CacheCategoryReport {
  id: CacheCategoryId;
  title: string;
  description: string;
  bytes: number;
  fileCount: number;
}

export interface CacheScanSummary {
  totalBytes: number;
  categories: CacheCategoryReport[];
}

interface CacheScopeStats {
  bytes: number;
  count: number;
}

const TEMP_EXPORT_PREFIXES: string[] = [
  'origo-backup-',
  'origo-restore-',
  'orsp-',
  'starter-',
  'font-'
];

const ONLINE_FONT_IDS: string[] = [
  'source_han_serif',
  'source_han_sans',
  'instrument_sans',
  'newsreader',
  'jetbrains_mono'
];

/**
 * Safe sandbox cache inspector and cleaner.
 * Strictly protects user books (*.txt/*.epub), custom/embedded covers, reading ledgers,
 * imported custom fonts (custom_*), source RDB/sessions, and Asset Store credentials.
 */
export class CacheCleaner {
  static formatBytes(bytes: number): string {
    if (!Number.isFinite(bytes) || bytes <= 0) { return '0 KB'; }
    if (bytes < 1024) { return `${Math.round(bytes)} B`; }
    const kb = bytes / 1024;
    if (kb < 1024) { return `${kb.toFixed(1)} KB`; }
    const mb = kb / 1024;
    if (mb < 1024) { return `${mb.toFixed(1)} MB`; }
    return `${(mb / 1024).toFixed(2)} GB`;
  }

  static classifyEntry(scope: 'cache' | 'books' | 'fonts', name: string): CacheCategoryId | undefined {
    if (!name || name === '.' || name === '..' || name.includes('/') || name.includes('\\')) {
      return undefined;
    }
    if (scope === 'books') {
      // Only unpacked EPUB asset directories are regenerable cache; never touch .txt/.epub or covers.
      return /^[a-f0-9]{64}-assets$/i.test(name) ? 'epubAssets' : undefined;
    }
    if (scope === 'fonts') {
      if (name.startsWith('custom_')) { return undefined; }
      const base = name.replace(/\.(ttf|otf)$/i, '');
      return ONLINE_FONT_IDS.includes(base) ? 'onlineFonts' : undefined;
    }
    if (TEMP_EXPORT_PREFIXES.some((prefix: string) => name.startsWith(prefix)) || name.endsWith('.tmp') || name.endsWith('.zip')) {
      return 'tempExports';
    }
    return 'systemCache';
  }

  async scan(context: common.Context): Promise<CacheScanSummary> {
    const temp = await this.measureScope(context.cacheDir, 'cache', 'tempExports');
    const system = await this.measureScope(context.cacheDir, 'cache', 'systemCache');
    const epub = await this.measureScope(`${context.filesDir}/books`, 'books', 'epubAssets');
    const fonts = await this.measureScope(`${context.filesDir}/fonts_v1`, 'fonts', 'onlineFonts');

    const categories: CacheCategoryReport[] = [
      {
        id: 'tempExports',
        title: '临时备份与导出文件',
        description: '备份、导出与下载产生的临时文件',
        bytes: temp.bytes,
        fileCount: temp.count
      },
      {
        id: 'epubAssets',
        title: 'EPUB 图片缓存',
        description: 'EPUB 书籍中的图片缓存，重新打开书籍会自动加载',
        bytes: epub.bytes,
        fileCount: epub.count
      },
      {
        id: 'onlineFonts',
        title: '在线字体缓存',
        description: '在线下载的字体文件，不影响手动导入的字体',
        bytes: fonts.bytes,
        fileCount: fonts.count
      },
      {
        id: 'systemCache',
        title: '网络与系统缓存',
        description: '浏览网页、图片预览与日常使用产生的临时缓存',
        bytes: system.bytes,
        fileCount: system.count
      }
    ];
    const totalBytes = categories.reduce((sum: number, item: CacheCategoryReport) => sum + item.bytes, 0);
    return { totalBytes, categories };
  }

  async clearCategory(context: common.Context, category: CacheCategoryId): Promise<void> {
    if (category === 'tempExports' || category === 'systemCache') {
      await this.purgeScope(context.cacheDir, 'cache', category);
      return;
    }
    if (category === 'epubAssets') {
      await this.purgeScope(`${context.filesDir}/books`, 'books', category);
      return;
    }
    await this.purgeScope(`${context.filesDir}/fonts_v1`, 'fonts', category);
  }

  async clearAll(context: common.Context): Promise<void> {
    await this.clearCategory(context, 'tempExports');
    await this.clearCategory(context, 'epubAssets');
    await this.clearCategory(context, 'onlineFonts');
    await this.clearCategory(context, 'systemCache');
  }

  private async measureScope(directory: string, scope: 'cache' | 'books' | 'fonts',
    target: CacheCategoryId): Promise<CacheScopeStats> {
    let bytes = 0;
    let count = 0;
    if (!fs.accessSync(directory)) {
      const empty: CacheScopeStats = { bytes: 0, count: 0 };
      return empty;
    }
    const entries = await fs.listFile(directory);
    for (const name of entries) {
      if (CacheCleaner.classifyEntry(scope, name) !== target) { continue; }
      const stat = await this.measurePath(`${directory}/${name}`);
      bytes += stat.bytes;
      count += stat.count;
    }
    const total: CacheScopeStats = { bytes, count };
    return total;
  }

  private async purgeScope(directory: string, scope: 'cache' | 'books' | 'fonts',
    target: CacheCategoryId): Promise<void> {
    if (!fs.accessSync(directory)) { return; }
    const entries = await fs.listFile(directory);
    for (const name of entries) {
      if (CacheCleaner.classifyEntry(scope, name) !== target) { continue; }
      await this.removePath(`${directory}/${name}`);
    }
  }

  private async measurePath(path: string): Promise<CacheScopeStats> {
    try {
      const stat = await fs.stat(path);
      if (!stat.isDirectory()) {
        const fileStats: CacheScopeStats = { bytes: Math.max(0, stat.size), count: 1 };
        return fileStats;
      }
      let bytes = 0;
      let count = 0;
      const children = await fs.listFile(path);
      for (const child of children) {
        const sub = await this.measurePath(`${path}/${child}`);
        bytes += sub.bytes;
        count += sub.count;
      }
      const dirStats: CacheScopeStats = { bytes, count };
      return dirStats;
    } catch (_) {
      const empty: CacheScopeStats = { bytes: 0, count: 0 };
      return empty;
    }
  }

  private async removePath(path: string): Promise<void> {
    try {
      const stat = await fs.stat(path);
      if (stat.isDirectory()) {
        await fs.rmdir(path);
      } else {
        await fs.unlink(path);
      }
    } catch (_) {}
  }
}
