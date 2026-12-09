export enum FontDomain { App = 'app', Reader = 'reader' }

export class FontOption {
  readonly id: string;
  readonly label: string;
  readonly family: string;
  readonly description: string;
  readonly url: string;
  readonly bytes: number;
  readonly custom: boolean;
  constructor(id: string, label: string, family: string, description: string, url: string = '',
    bytes: number = 0, custom: boolean = false) {
    this.id = id; this.label = label; this.family = family; this.description = description;
    this.url = url; this.bytes = bytes; this.custom = custom;
  }
}

export class FontCatalog {
  static readonly systemFamily: string = 'HarmonyOS Sans';
  static readonly system: FontOption = new FontOption('system', '系统字体', FontCatalog.systemFamily, '跟随系统默认字体');
  static readonly harmony: FontOption = new FontOption('harmony_os_sans', 'HarmonyOS Sans', 'HarmonyOS Sans', '鸿蒙原生字体，离线可用');
  static readonly serif: FontOption = new FontOption('source_han_serif', '思源宋体', 'OrigoSourceHanSerif', '中文宋体',
    'https://raw.githubusercontent.com/google/fonts/main/ofl/notoserifsc/NotoSerifSC%5Bwght%5D.ttf', 25125512);
  static readonly sans: FontOption = new FontOption('source_han_sans', '思源黑体', 'OrigoSourceHanSans', '中文黑体',
    'https://cdn.jsdelivr.net/gh/google/fonts@main/ofl/notosanssc/NotoSansSC%5Bwght%5D.ttf', 17772300);
  static readonly instrument: FontOption = new FontOption('instrument_sans', 'Instrument Sans', 'OrigoInstrumentSans', '西文无衬线字体 · 中文使用系统字体',
    'https://cdn.jsdelivr.net/gh/google/fonts@main/ofl/instrumentsans/InstrumentSans%5Bwdth%2Cwght%5D.ttf', 194336);
  static readonly newsreader: FontOption = new FontOption('newsreader', 'Newsreader', 'OrigoNewsreader', '西文衬线字体 · 中文使用思源宋体',
    'https://cdn.jsdelivr.net/gh/google/fonts@main/ofl/newsreader/Newsreader%5Bopsz%2Cwght%5D.ttf', 451664);
  static readonly mono: FontOption = new FontOption('jetbrains_mono', 'JetBrains Mono', 'OrigoJetBrainsMono', '西文等宽字体 · 中文使用系统字体',
    'https://cdn.jsdelivr.net/gh/JetBrains/JetBrainsMono@2.304/fonts/ttf/JetBrainsMono-Regular.ttf', 273900);
  static all(): FontOption[] { return [FontCatalog.system, FontCatalog.serif, FontCatalog.sans, FontCatalog.harmony,
    FontCatalog.instrument, FontCatalog.newsreader, FontCatalog.mono]; }
  static forDomain(domain: FontDomain): FontOption[] {
    return domain === FontDomain.App ? [FontCatalog.system, FontCatalog.serif, FontCatalog.sans, FontCatalog.harmony, FontCatalog.instrument, FontCatalog.mono] :
      [FontCatalog.system, FontCatalog.serif, FontCatalog.newsreader, FontCatalog.sans, FontCatalog.harmony, FontCatalog.mono];
  }
}
