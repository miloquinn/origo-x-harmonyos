import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { ReaderPalette, ReaderThemes } from './ReaderThemes';
import { ReaderCustomTheme } from './ReaderCustomTheme';

export type LoadingAnimationStyle = 'ring' | 'dots' | 'pulse' | 'minimal';
export type GlassStyle = 'thin' | 'regular' | 'thick';
export type ShelfLayoutMode = 'grid' | 'list';

export const LOADING_ANIMATION_STYLES: LoadingAnimationStyle[] = ['ring', 'dots', 'pulse', 'minimal'];
export const GLASS_STYLES: GlassStyle[] = ['thin', 'regular', 'thick'];
export const SHELF_LAYOUT_MODES: ShelfLayoutMode[] = ['grid', 'list'];
export const GLASS_OPACITY_MIN: number = 0.4;
export const GLASS_OPACITY_MAX: number = 1;
export const UI_FONT_SCALE_MIN: number = 0.85;
export const UI_FONT_SCALE_MAX: number = 1.25;
export const SHELF_COLUMNS_MIN: number = 2;
export const SHELF_COLUMNS_MAX: number = 4;

/** Switches other pages persist through AppearanceStore.setToggle. */
export enum PreferenceToggle {
  LiquidGlass = 'liquidGlassEnabled',
  ProgressiveBlur = 'progressiveBlurEnabled',
  FloatingNav = 'floatingNavEnabled',
  KeepScreenOn = 'keepScreenOn',
  VolumeKeyTurnPage = 'volumeKeyTurnPage',
  HapticFeedback = 'hapticFeedbackEnabled',
  AutoRestoreLastBook = 'autoRestoreLastBook',
  PowerSaving = 'powerSavingMode',
  ReduceAnimations = 'reduceAnimations'
}

/** Persisted preference payload; every field is read back defensively. */
export interface AppPreferencesState {
  version: number;
  loadingAnimationStyle: LoadingAnimationStyle;
  liquidGlassEnabled: boolean;
  progressiveBlurEnabled: boolean;
  glassStyle: GlassStyle;
  glassOpacity: number;
  uiFontScale: number;
  epubFontFamily: string;
  shelfLayoutMode: ShelfLayoutMode;
  shelfColumns: number;
  floatingNavEnabled: boolean;
  keepScreenOn: boolean;
  volumeKeyTurnPage: boolean;
  hapticFeedbackEnabled: boolean;
  autoRestoreLastBook: boolean;
  powerSavingMode: boolean;
  reduceAnimations: boolean;
}

export function defaultAppPreferences(): AppPreferencesState {
  return {
    version: 1,
    loadingAnimationStyle: 'ring',
    liquidGlassEnabled: true,
    progressiveBlurEnabled: true,
    glassStyle: 'regular',
    glassOpacity: 0.72,
    uiFontScale: 1,
    epubFontFamily: '',
    shelfLayoutMode: 'grid',
    shelfColumns: 3,
    floatingNavEnabled: true,
    keepScreenOn: false,
    volumeKeyTurnPage: true,
    hapticFeedbackEnabled: true,
    autoRestoreLastBook: true,
    powerSavingMode: false,
    reduceAnimations: false
  };
}

export function serializeAppPreferences(state: AppPreferencesState): string {
  return JSON.stringify(state);
}

/** Missing fields fall back to defaults, so data written by older builds keeps loading. */
export function restoreAppPreferences(raw: string): AppPreferencesState {
  if (!raw) { throw new Error('Empty preference data'); }
  if (raw.length > 65536) { throw new Error('Preference data too large'); }
  const state = JSON.parse(raw) as AppPreferencesState;
  if (!state || typeof state !== 'object') { throw new Error('Invalid preference data'); }
  const defaults = defaultAppPreferences();
  return {
    version: 1,
    loadingAnimationStyle: normalizeLoadingStyle(
      typeof state.loadingAnimationStyle === 'string' ? state.loadingAnimationStyle : defaults.loadingAnimationStyle),
    liquidGlassEnabled: typeof state.liquidGlassEnabled === 'boolean' ? state.liquidGlassEnabled : defaults.liquidGlassEnabled,
    progressiveBlurEnabled: typeof state.progressiveBlurEnabled === 'boolean' ?
      state.progressiveBlurEnabled : defaults.progressiveBlurEnabled,
    glassStyle: normalizeGlassStyle(typeof state.glassStyle === 'string' ? state.glassStyle : defaults.glassStyle),
    glassOpacity: typeof state.glassOpacity === 'number' ? clampGlassOpacity(state.glassOpacity) : defaults.glassOpacity,
    uiFontScale: typeof state.uiFontScale === 'number' ? clampUiFontScale(state.uiFontScale) : defaults.uiFontScale,
    epubFontFamily: typeof state.epubFontFamily === 'string' ? state.epubFontFamily.slice(0, 120) : defaults.epubFontFamily,
    shelfLayoutMode: normalizeShelfLayout(
      typeof state.shelfLayoutMode === 'string' ? state.shelfLayoutMode : defaults.shelfLayoutMode),
    shelfColumns: typeof state.shelfColumns === 'number' ? clampShelfColumns(state.shelfColumns) : defaults.shelfColumns,
    floatingNavEnabled: typeof state.floatingNavEnabled === 'boolean' ? state.floatingNavEnabled : defaults.floatingNavEnabled,
    keepScreenOn: typeof state.keepScreenOn === 'boolean' ? state.keepScreenOn : defaults.keepScreenOn,
    volumeKeyTurnPage: typeof state.volumeKeyTurnPage === 'boolean' ? state.volumeKeyTurnPage : defaults.volumeKeyTurnPage,
    hapticFeedbackEnabled: typeof state.hapticFeedbackEnabled === 'boolean' ?
      state.hapticFeedbackEnabled : defaults.hapticFeedbackEnabled,
    autoRestoreLastBook: typeof state.autoRestoreLastBook === 'boolean' ?
      state.autoRestoreLastBook : defaults.autoRestoreLastBook,
    powerSavingMode: typeof state.powerSavingMode === 'boolean' ? state.powerSavingMode : defaults.powerSavingMode,
    reduceAnimations: typeof state.reduceAnimations === 'boolean' ? state.reduceAnimations : defaults.reduceAnimations
  };
}

export function clampGlassOpacity(value: number): number {
  if (!Number.isFinite(value)) { return 0.72; }
  return Math.min(GLASS_OPACITY_MAX, Math.max(GLASS_OPACITY_MIN, Math.round(value * 100) / 100));
}

export function clampUiFontScale(value: number): number {
  if (!Number.isFinite(value)) { return 1; }
  return Math.min(UI_FONT_SCALE_MAX, Math.max(UI_FONT_SCALE_MIN, Math.round(value * 100) / 100));
}

export function clampShelfColumns(value: number): number {
  if (!Number.isFinite(value)) { return 3; }
  return Math.min(SHELF_COLUMNS_MAX, Math.max(SHELF_COLUMNS_MIN, Math.round(value)));
}

export function normalizeLoadingStyle(value: string): LoadingAnimationStyle {
  if (value === 'ring' || value === 'dots' || value === 'pulse' || value === 'minimal') { return value; }
  return 'ring';
}

export function normalizeGlassStyle(value: string): GlassStyle {
  if (value === 'thin' || value === 'regular' || value === 'thick') { return value; }
  return 'regular';
}

export function normalizeShelfLayout(value: string): ShelfLayoutMode {
  return value === 'list' ? 'list' : 'grid';
}

export function loadingAnimationLabel(style: LoadingAnimationStyle): string {
  return style === 'dots' ? '点阵' : style === 'pulse' ? '呼吸' : style === 'minimal' ? '极简' : '圆环';
}

export function glassStyleLabel(style: GlassStyle): string {
  return style === 'thin' ? '纤细' : style === 'thick' ? '厚实' : '标准';
}

export function shelfLayoutLabel(mode: ShelfLayoutMode): string {
  return mode === 'list' ? '列表' : '网格';
}

interface ReaderAppearanceState {
  version: number;
  selectedId: string;
  themes: ReaderCustomTheme[];
}

export enum AppColorMode { System = 'system', Light = 'light', Dark = 'dark' }

/** A dedicated shared preference service, separate from library and window environment. */
@ObservedV2
export class AppearanceStore {
  private static instance: AppearanceStore | undefined = undefined;
  static get shared(): AppearanceStore {
    if (!AppearanceStore.instance) { AppearanceStore.instance = new AppearanceStore(); }
    return AppearanceStore.instance;
  }
  @Trace appMode: AppColorMode = AppColorMode.System;
  @Trace readerThemeId: string = 'day';
  @Trace customThemes: ReaderCustomTheme[] = [];
  @Trace systemDark: boolean = false;
  @Trace error: string = '';
  @Trace loadingAnimationStyle: LoadingAnimationStyle = 'ring';
  @Trace liquidGlassEnabled: boolean = true;
  @Trace progressiveBlurEnabled: boolean = true;
  @Trace glassStyle: GlassStyle = 'regular';
  @Trace glassOpacity: number = 0.72;
  @Trace uiFontScale: number = 1;
  @Trace epubFontFamily: string = '';
  @Trace shelfLayoutMode: ShelfLayoutMode = 'grid';
  @Trace shelfColumns: number = 3;
  @Trace floatingNavEnabled: boolean = true;
  @Trace keepScreenOn: boolean = false;
  @Trace volumeKeyTurnPage: boolean = true;
  @Trace hapticFeedbackEnabled: boolean = true;
  @Trace autoRestoreLastBook: boolean = true;
  @Trace powerSavingMode: boolean = false;
  @Trace reduceAnimations: boolean = false;
  private prefs: preferences.Preferences | undefined = undefined;
  private context: common.ApplicationContext | undefined = undefined;
  private queue: Promise<void> = Promise.resolve();
  private barListener: (() => void) | undefined = undefined;
  private readerVisible: boolean = false;

  @Computed
  get appDark(): boolean {
    return this.appMode === AppColorMode.Dark || (this.appMode === AppColorMode.System && this.systemDark);
  }
  @Computed
  get appModeLabel(): string {
    return AppearanceStore.modeLabel(this.appMode);
  }
  static modeLabel(mode: AppColorMode): string {
    return mode === AppColorMode.Light ? '浅色' : mode === AppColorMode.Dark ? '深色' : '跟随系统';
  }
  @Computed
  get readerPalette(): ReaderPalette { return this.resolveReaderTheme(this.readerThemeId); }
  @Computed
  get customPalettes(): ReaderPalette[] { return this.customThemes.map((theme: ReaderCustomTheme) => theme.palette()); }
  resolveReaderTheme(id: string): ReaderPalette {
    return ReaderThemes.resolve(id, this.systemDark, this.customThemes.map((theme: ReaderCustomTheme) => theme.palette()));
  }
  get systemBarDark(): boolean {
    // Read trace values directly: system bars update immediately, before the next UI/Computed cycle.
    return this.readerVisible ? this.resolveReaderTheme(this.readerThemeId).dark :
      this.appMode === AppColorMode.Dark || (this.appMode === AppColorMode.System && this.systemDark);
  }

  async initialize(context: common.UIAbilityContext, name: string = 'appearance_v1'): Promise<void> {
    this.context = context.getApplicationContext();
    this.systemDark = context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    try {
      this.prefs = await preferences.getPreferences(context, { name });
      const mode = String(await this.prefs.get('app_color_mode', AppColorMode.System));
      this.appMode = mode === AppColorMode.Dark ? AppColorMode.Dark : mode === AppColorMode.Light ? AppColorMode.Light : AppColorMode.System;
      let selectedId = String(await this.prefs.get('reader_theme', 'day'));
      const raw = String(await this.prefs.get('reader_appearance_v2', ''));
      this.customThemes = [];
      let damaged = false;
      let preferencesDamaged = false;
      if (raw) {
        try {
          if (raw.length > 65536) { throw new Error('Theme data too large'); }
          const state = JSON.parse(raw) as ReaderAppearanceState;
          if (!state || state.version !== 1 || typeof state.selectedId !== 'string' || !Array.isArray(state.themes)) {
            throw new Error('Invalid theme data');
          }
          const themes: ReaderCustomTheme[] = [];
          for (const record of state.themes.slice(0, ReaderCustomTheme.maximum)) {
            const theme = ReaderCustomTheme.restore(record);
            if (theme && !themes.some((item: ReaderCustomTheme) => item.id === theme.id)) { themes.push(theme); }
            else { damaged = true; }
          }
          this.customThemes = themes;
          selectedId = state.selectedId;
          if (state.themes.length > ReaderCustomTheme.maximum) { damaged = true; }
        } catch (_) { damaged = true; }
      }
      const preferencesRaw = String(await this.prefs.get('app_preferences_v1', ''));
      if (preferencesRaw) {
        try {
          this.applyPreferences(restoreAppPreferences(preferencesRaw));
        } catch (_) { preferencesDamaged = true; }
      }
      this.readerThemeId = this.resolveReaderTheme(selectedId).id;
      this.applyAppMode();
      this.error = damaged ? '部分自定义主题无法读取，已保留可用主题' :
        preferencesDamaged ? '部分偏好设置无法读取，已使用默认值' : '';
    } catch (_) { this.error = '外观设置暂时无法读取，请重启后重试'; }
  }

  setBarListener(listener: (() => void) | undefined): void { this.barListener = listener; }
  setReaderVisible(visible: boolean): void { this.readerVisible = visible; this.barListener?.(); }
  updateSystemMode(mode: ConfigurationConstant.ColorMode | undefined): void {
    if (mode !== undefined && mode !== ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET) {
      this.systemDark = mode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    }
    this.barListener?.();
  }

  async setLoadingAnimationStyle(style: LoadingAnimationStyle): Promise<void> {
    await this.updatePreferences((state: AppPreferencesState) => {
      state.loadingAnimationStyle = normalizeLoadingStyle(style);
    });
  }
  async setGlassStyle(style: GlassStyle): Promise<void> {
    await this.updatePreferences((state: AppPreferencesState) => {
      state.glassStyle = normalizeGlassStyle(style);
    });
  }
  async setGlassOpacity(value: number): Promise<void> {
    await this.updatePreferences((state: AppPreferencesState) => {
      state.glassOpacity = clampGlassOpacity(value);
    });
  }
  async setUiFontScale(value: number): Promise<void> {
    await this.updatePreferences((state: AppPreferencesState) => {
      state.uiFontScale = clampUiFontScale(value);
    });
  }
  async setEpubFontFamily(family: string): Promise<void> {
    await this.updatePreferences((state: AppPreferencesState) => {
      state.epubFontFamily = family.slice(0, 120);
    });
  }
  async setShelfLayoutMode(mode: ShelfLayoutMode): Promise<void> {
    await this.updatePreferences((state: AppPreferencesState) => {
      state.shelfLayoutMode = normalizeShelfLayout(mode);
    });
  }
  async setShelfColumns(columns: number): Promise<void> {
    await this.updatePreferences((state: AppPreferencesState) => {
      state.shelfColumns = clampShelfColumns(columns);
    });
  }
  async setToggle(key: PreferenceToggle, value: boolean): Promise<void> {
    await this.updatePreferences((state: AppPreferencesState) => {
      switch (key) {
        case PreferenceToggle.LiquidGlass: state.liquidGlassEnabled = value; break;
        case PreferenceToggle.ProgressiveBlur: state.progressiveBlurEnabled = value; break;
        case PreferenceToggle.FloatingNav: state.floatingNavEnabled = value; break;
        case PreferenceToggle.KeepScreenOn: state.keepScreenOn = value; break;
        case PreferenceToggle.VolumeKeyTurnPage: state.volumeKeyTurnPage = value; break;
        case PreferenceToggle.HapticFeedback: state.hapticFeedbackEnabled = value; break;
        case PreferenceToggle.AutoRestoreLastBook: state.autoRestoreLastBook = value; break;
        case PreferenceToggle.PowerSaving: state.powerSavingMode = value; break;
        case PreferenceToggle.ReduceAnimations: state.reduceAnimations = value; break;
        default: break;
      }
    });
  }

  private async updatePreferences(mutate: (state: AppPreferencesState) => void): Promise<void> {
    const next = this.preferencesSnapshot();
    mutate(next);
    await this.changePreferences(async () => {
      await this.writePreferences(next);
      this.applyPreferences(next);
    });
  }
  private preferencesSnapshot(): AppPreferencesState {
    return {
      version: 1,
      loadingAnimationStyle: this.loadingAnimationStyle,
      liquidGlassEnabled: this.liquidGlassEnabled,
      progressiveBlurEnabled: this.progressiveBlurEnabled,
      glassStyle: this.glassStyle,
      glassOpacity: this.glassOpacity,
      uiFontScale: this.uiFontScale,
      epubFontFamily: this.epubFontFamily,
      shelfLayoutMode: this.shelfLayoutMode,
      shelfColumns: this.shelfColumns,
      floatingNavEnabled: this.floatingNavEnabled,
      keepScreenOn: this.keepScreenOn,
      volumeKeyTurnPage: this.volumeKeyTurnPage,
      hapticFeedbackEnabled: this.hapticFeedbackEnabled,
      autoRestoreLastBook: this.autoRestoreLastBook,
      powerSavingMode: this.powerSavingMode,
      reduceAnimations: this.reduceAnimations
    };
  }
  private applyPreferences(state: AppPreferencesState): void {
    this.loadingAnimationStyle = normalizeLoadingStyle(state.loadingAnimationStyle);
    this.liquidGlassEnabled = state.liquidGlassEnabled === true;
    this.progressiveBlurEnabled = state.progressiveBlurEnabled === true;
    this.glassStyle = normalizeGlassStyle(state.glassStyle);
    this.glassOpacity = clampGlassOpacity(state.glassOpacity);
    this.uiFontScale = clampUiFontScale(state.uiFontScale);
    this.epubFontFamily = state.epubFontFamily;
    this.shelfLayoutMode = normalizeShelfLayout(state.shelfLayoutMode);
    this.shelfColumns = clampShelfColumns(state.shelfColumns);
    this.floatingNavEnabled = state.floatingNavEnabled === true;
    this.keepScreenOn = state.keepScreenOn === true;
    this.volumeKeyTurnPage = state.volumeKeyTurnPage === true;
    this.hapticFeedbackEnabled = state.hapticFeedbackEnabled === true;
    this.autoRestoreLastBook = state.autoRestoreLastBook === true;
    this.powerSavingMode = state.powerSavingMode === true;
    this.reduceAnimations = state.reduceAnimations === true;
  }
  private changePreferences(change: () => Promise<void>): Promise<void> {
    const write = this.queue.catch(() => {}).then(change);
    this.queue = write;
    return write.then(() => { this.error = ''; }).catch((error: Error) => {
      this.error = error.message || '偏好设置暂时无法保存，请检查剩余空间';
      throw new Error(this.error);
    });
  }
  private async writePreferences(state: AppPreferencesState): Promise<void> {
    if (!this.prefs) { throw new Error('外观设置正在加载，请稍后重试'); }
    const previous = String(await this.prefs.get('app_preferences_v1', ''));
    try {
      await this.prefs.put('app_preferences_v1', serializeAppPreferences(state));
      await this.prefs.flush();
    } catch (_) {
      try { await this.prefs.put('app_preferences_v1', previous); await this.prefs.flush(); } catch (_) {}
      throw new Error('偏好设置暂时无法保存，请检查剩余空间');
    }
  }

  private applyAppMode(): void {
    this.context?.setColorMode(this.appMode === AppColorMode.Dark ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK :
      this.appMode === AppColorMode.Light ? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT : ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    // setColorMode does not emit onConfigurationUpdate for a manual change.
    this.barListener?.();
  }

  async setAppMode(mode: AppColorMode): Promise<void> {
    await this.changeReaderState(async () => {
      if (!this.prefs) { throw new Error('外观设置正在加载，请稍后重试'); }
      const previous = this.appMode;
      try {
        await this.prefs.put('app_color_mode', mode);
        await this.prefs.flush();
        this.appMode = mode;
        this.applyAppMode();
      } catch (_) {
        this.appMode = previous;
        try { await this.prefs.put('app_color_mode', previous); await this.prefs.flush(); this.applyAppMode(); } catch (_) {}
        throw new Error('外观设置暂时无法保存，请检查剩余空间后重试');
      }
    });
  }
  async setReaderTheme(id: string): Promise<void> {
    await this.changeReaderState(async () => {
      await this.writeReaderState(this.customThemes, this.resolveReaderTheme(id).id);
    });
  }

  async saveCustomTheme(draft: ReaderCustomTheme): Promise<string> {
    const validated = ReaderCustomTheme.validate(draft);
    let savedId = '';
    await this.changeReaderState(async () => {
      const index = this.customThemes.findIndex((theme: ReaderCustomTheme) => theme.id === validated.id);
      if (validated.id && index < 0) { throw new Error('主题已被删除，请重新创建'); }
      if (index < 0 && this.customThemes.length >= ReaderCustomTheme.maximum) {
        throw new Error(`最多保存 ${ReaderCustomTheme.maximum} 个主题，请先删除不需要的主题`);
      }
      savedId = validated.id || `custom:${Date.now()}-${Math.random().toString(36).slice(2, 10)}`;
      const theme = new ReaderCustomTheme(savedId, validated.name, validated.background, validated.text,
        validated.controlBar, validated.accent);
      const themes = this.customThemes.slice();
      if (index >= 0) { themes[index] = theme; } else { themes.push(theme); }
      await this.writeReaderState(themes, savedId);
    });
    return savedId;
  }

  async removeCustomTheme(id: string): Promise<void> {
    await this.changeReaderState(async () => {
      const themes = this.customThemes.filter((theme: ReaderCustomTheme) => theme.id !== id);
      await this.writeReaderState(themes, this.readerThemeId === id ? 'day' : this.readerThemeId);
    });
  }

  async moveCustomTheme(id: string, direction: number): Promise<void> {
    await this.changeReaderState(async () => {
      const themes = this.customThemes.slice();
      const index = themes.findIndex((theme: ReaderCustomTheme) => theme.id === id);
      const target = index + Math.sign(direction);
      if (index < 0 || target < 0 || target >= themes.length || index === target) { return; }
      const theme = themes[index]; themes[index] = themes[target]; themes[target] = theme;
      await this.writeReaderState(themes, this.readerThemeId);
    });
  }

  private changeReaderState(change: () => Promise<void>): Promise<void> {
    const write = this.queue.catch(() => {}).then(change);
    this.queue = write;
    return write.then(() => { this.error = ''; }).catch((error: Error) => {
      this.error = error.message || '外观设置暂时无法保存，请检查剩余空间';
      throw new Error(this.error);
    });
  }

  private async writeReaderState(themes: ReaderCustomTheme[], selectedId: string): Promise<void> {
    if (!this.prefs) { throw new Error('外观设置正在加载，请稍后重试'); }
    const previous = String(await this.prefs.get('reader_appearance_v2', ''));
    const previousId = String(await this.prefs.get('reader_theme', 'day'));
    const state: ReaderAppearanceState = { version: 1, selectedId, themes };
    try {
      await this.prefs.put('reader_appearance_v2', JSON.stringify(state));
      await this.prefs.put('reader_theme', selectedId);
      await this.prefs.flush();
    } catch (_) {
      // Restore the native Preferences cache too, so a later flush cannot commit a rejected edit.
      try {
        await this.prefs.put('reader_appearance_v2', previous);
        await this.prefs.put('reader_theme', previousId);
        await this.prefs.flush();
      } catch (_) {}
      throw new Error('外观设置暂时无法保存，请检查剩余空间');
    }
    this.customThemes = themes.slice();
    this.readerThemeId = selectedId;
    this.barListener?.();
  }
}
