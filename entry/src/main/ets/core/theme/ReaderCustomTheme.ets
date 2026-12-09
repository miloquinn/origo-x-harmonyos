import { ReaderPalette } from './ReaderThemes';

/** Opaque sRGB colors keep text, controls and system bars predictable. */
export class ThemeColor {
  static normalize(value: string): string | undefined {
    const hex = value.trim().replace(/^#/, '');
    return /^[0-9a-fA-F]{6}$/.test(hex) ? `#${hex.toUpperCase()}` : undefined;
  }

  static channel(color: string, index: number): number {
    return parseInt(color.slice(1 + index * 2, 3 + index * 2), 16);
  }

  static fromChannels(red: number, green: number, blue: number): string {
    return '#' + [red, green, blue].map((value: number) =>
      Math.max(0, Math.min(255, Math.round(value))).toString(16).padStart(2, '0')).join('').toUpperCase();
  }

  static mix(base: string, foreground: string, amount: number): string {
    return ThemeColor.fromChannels(
      ThemeColor.channel(base, 0) * (1 - amount) + ThemeColor.channel(foreground, 0) * amount,
      ThemeColor.channel(base, 1) * (1 - amount) + ThemeColor.channel(foreground, 1) * amount,
      ThemeColor.channel(base, 2) * (1 - amount) + ThemeColor.channel(foreground, 2) * amount);
  }

  static luminance(color: string): number {
    const values = [0, 1, 2].map((index: number) => {
      const value = ThemeColor.channel(color, index) / 255;
      return value <= 0.04045 ? value / 12.92 : Math.pow((value + 0.055) / 1.055, 2.4);
    });
    return values[0] * 0.2126 + values[1] * 0.7152 + values[2] * 0.0722;
  }

  static contrast(first: string, second: string): number {
    const a = ThemeColor.luminance(first);
    const b = ThemeColor.luminance(second);
    return (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05);
  }

  static foreground(background: string): string {
    return ThemeColor.contrast('#FFFFFF', background) >= ThemeColor.contrast('#000000', background) ? '#FFFFFF' : '#000000';
  }
}

/** Portable color data; derived control colors are never persisted separately. */
export class ReaderCustomTheme {
  static readonly maximum: number = 24;
  static readonly nameLimit: number = 24;
  readonly id: string;
  readonly name: string;
  readonly background: string;
  readonly text: string;
  readonly controlBar: string;
  readonly accent: string;

  constructor(id: string, name: string, background: string, text: string, controlBar: string, accent: string) {
    this.id = id; this.name = name; this.background = background; this.text = text;
    this.controlBar = controlBar; this.accent = accent;
  }

  static validate(theme: ReaderCustomTheme): ReaderCustomTheme {
    const name = theme.name.trim();
    if (!name || name.length > ReaderCustomTheme.nameLimit || /[\u0000-\u001F\u007F]/.test(name)) {
      throw new Error(`请填写 ${ReaderCustomTheme.nameLimit} 字以内的主题名称`);
    }
    if (theme.id && !/^custom:[a-zA-Z0-9_-]{1,80}$/.test(theme.id)) { throw new Error('主题信息无效，请重新创建'); }
    const background = ThemeColor.normalize(theme.background);
    const text = ThemeColor.normalize(theme.text);
    const controlBar = ThemeColor.normalize(theme.controlBar);
    const accent = ThemeColor.normalize(theme.accent);
    if (!background || !text || !controlBar || !accent) { throw new Error('请输入 6 位颜色值，例如 #F3F5F7'); }
    if (ThemeColor.contrast(text, background) < 4.5) { throw new Error('正文与背景太接近，请调深文字或调浅背景'); }
    if (ThemeColor.contrast(text, controlBar) < 4.5) { throw new Error('文字与控制栏太接近，请调整控制栏颜色'); }
    return new ReaderCustomTheme(theme.id, name, background, text, controlBar, accent);
  }

  static restore(value: ReaderCustomTheme): ReaderCustomTheme | undefined {
    if (!value || typeof value !== 'object' || typeof value.id !== 'string' || !value.id ||
      typeof value.name !== 'string' || typeof value.background !== 'string' || typeof value.text !== 'string' ||
      typeof value.controlBar !== 'string' || typeof value.accent !== 'string') { return undefined; }
    try { return ReaderCustomTheme.validate(value); } catch (_) { return undefined; }
  }

  palette(): ReaderPalette {
    const secondary = ThemeColor.mix(this.background, this.text, 0.72);
    const secondaryText = ThemeColor.contrast(secondary, this.background) >= 4.5 &&
      ThemeColor.contrast(secondary, this.controlBar) >= 4.5 ? secondary : this.text;
    const fill = ThemeColor.mix(this.controlBar, this.text, 0.06);
    const controlFill = ThemeColor.contrast(this.text, fill) >= 4.5 ? fill : this.controlBar;
    const accent = ThemeColor.contrast(this.accent, this.background) >= 4.5 &&
      ThemeColor.contrast(this.accent, this.controlBar) >= 4.5 &&
      ThemeColor.contrast(this.accent, controlFill) >= 4.5 ? this.accent : this.text;
    return new ReaderPalette(this.id, this.name, ThemeColor.foreground(this.background) === '#FFFFFF',
      this.background, this.text, secondaryText, this.controlBar, this.controlBar, controlFill,
      accent, ThemeColor.foreground(accent), ThemeColor.mix(this.background, this.text, 0.22));
  }
}
