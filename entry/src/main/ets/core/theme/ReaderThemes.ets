import { CustomTheme } from '@kit.ArkUI';

/** Reader colors match Flutter's ReaderThemes; the app keeps its own system resources. */
export class ReaderPalette {
  readonly id: string;
  readonly label: string;
  readonly dark: boolean;
  readonly background: string;
  readonly text: string;
  readonly secondaryText: string;
  readonly surface: string;
  readonly controlBar: string;
  readonly controlFill: string;
  readonly accent: string;
  readonly onAccent: string;
  readonly border: string;
  constructor(id: string, label: string, dark: boolean, background: string, text: string, secondaryText: string,
    surface: string, controlBar: string, controlFill: string, accent: string, onAccent: string, border: string) {
    this.id = id; this.label = label; this.dark = dark; this.background = background; this.text = text;
    this.secondaryText = secondaryText; this.surface = surface; this.controlBar = controlBar;
    this.controlFill = controlFill; this.accent = accent; this.onAccent = onAccent; this.border = border;
  }

  theme(): CustomTheme {
    return { colors: {
      brand: this.accent, fontPrimary: this.text, fontSecondary: this.secondaryText,
      fontTertiary: this.secondaryText, fontEmphasize: this.accent, fontOnPrimary: this.onAccent,
      iconPrimary: this.text, iconSecondary: this.secondaryText, iconEmphasize: this.accent,
      backgroundPrimary: this.background, backgroundSecondary: this.surface,
      compBackgroundPrimary: this.surface, compBackgroundSecondary: this.controlFill,
      compBackgroundTertiary: this.controlBar, compBackgroundEmphasize: this.accent,
      compDivider: this.border
    } };
  }
}

export class ReaderThemes {
  static readonly day: ReaderPalette = new ReaderPalette('day', '白天', false,
    '#FFFFFF', '#202124', '#666A70', '#FFFFFF', '#F7F7F8', '#E8EAED', '#3F63B8', '#FFFFFF', '#D5D8DD');
  static readonly mist: ReaderPalette = new ReaderPalette('mist', '晨雾', false,
    '#F3F5F7', '#27313A', '#65717C', '#F9FAFB', '#E8EDF1', '#D8E0E7', '#55758E', '#FFFFFF', '#C3CDD5');
  static readonly green: ReaderPalette = new ReaderPalette('green', '护眼', false,
    '#E9F1E5', '#263126', '#5F6E5E', '#F0F6ED', '#DDE9D8', '#C9DBC2', '#527451', '#FFFFFF', '#AFC2A9');
  static readonly rose: ReaderPalette = new ReaderPalette('rose', '豆沙', false,
    '#F4E8E7', '#3A292B', '#765F62', '#FAF1F0', '#EBDAD9', '#DEC7C7', '#8B5A60', '#FFFFFF', '#C9AEAF');
  static readonly parchment: ReaderPalette = new ReaderPalette('parchment', '牛皮纸', false,
    '#DDC99F', '#38291C', '#67513A', '#E7D4AC', '#CAB184', '#B99A69', '#70451F', '#FFF7E7', '#92754F');
  static readonly navy: ReaderPalette = new ReaderPalette('navy', '深蓝', true,
    '#15202B', '#DDE7F0', '#AAB9C7', '#1B2A38', '#223443', '#304A5E', '#85B7D6', '#102330', '#526A7C');
  static readonly night: ReaderPalette = new ReaderPalette('night', '黑夜', true,
    '#151816', '#EAE5D9', '#B9B3A7', '#202420', '#272C27', '#3B433A', '#D4B77E', '#2B2112', '#596057');
  static readonly pureBlack: ReaderPalette = new ReaderPalette('pureBlack', '纯黑', true,
    '#000000', '#F2F2F2', '#B8B8B8', '#000000', '#101010', '#202020', '#E2E2E2', '#000000', '#4A4A4A');

  static all(systemDark: boolean): ReaderPalette[] {
    const source = systemDark ? ReaderThemes.pureBlack : ReaderThemes.day;
    return [new ReaderPalette('system', '跟随系统', source.dark, source.background, source.text,
      source.secondaryText, source.surface, source.controlBar, source.controlFill, source.accent,
      source.onAccent, source.border), ReaderThemes.day, ReaderThemes.mist, ReaderThemes.green,
      ReaderThemes.rose, ReaderThemes.parchment, ReaderThemes.navy, ReaderThemes.night, ReaderThemes.pureBlack];
  }

  static resolve(id: string, systemDark: boolean, custom: ReaderPalette[] = []): ReaderPalette {
    return custom.find((theme: ReaderPalette) => theme.id === id) ??
      ReaderThemes.all(systemDark).find((theme: ReaderPalette) => theme.id === id) ?? ReaderThemes.day;
  }
}
