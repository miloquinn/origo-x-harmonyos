/** System resources follow the device's light/dark appearance. */
export class Palette {
  static readonly transparent: string = '#00000000';
  static readonly bg: Resource = $r('sys.color.ohos_id_color_sub_background');
  static readonly surface: Resource = $r('sys.color.ohos_id_color_card_bg');
  static readonly surfaceAlt: Resource = $r('sys.color.ohos_id_color_button_normal');
  static readonly accent: Resource = $r('sys.color.ohos_id_color_emphasize');
  static readonly warning: Resource = $r('sys.color.ohos_id_color_alert');
  static readonly accentSoft: Resource = $r('app.color.accent_soft');
  static readonly textPrimary: Resource = $r('sys.color.ohos_id_color_primary');
  static readonly textSecondary: Resource = $r('sys.color.ohos_id_color_secondary');
  static readonly textTertiary: Resource = $r('sys.color.ohos_id_color_tertiary');
  static readonly hairline: Resource = $r('sys.color.ohos_id_color_list_separator');
  static readonly cardBorder: Resource = $r('app.color.card_border');
  static readonly cardShadow: Resource = $r('app.color.card_shadow');
  static readonly segmentTrack: Resource = $r('app.color.segment_track');
  static readonly tintGreen: Resource = $r('app.color.tint_green');
  static readonly tintGreenSoft: Resource = $r('app.color.tint_green_soft');
  static readonly tintAmber: Resource = $r('app.color.tint_amber');
  static readonly tintAmberSoft: Resource = $r('app.color.tint_amber_soft');
  static readonly tintPurple: Resource = $r('app.color.tint_purple');
  static readonly tintPurpleSoft: Resource = $r('app.color.tint_purple_soft');
  static readonly tintNeutralSoft: Resource = $r('app.color.tint_neutral_soft');
  static readonly tintWarningSoft: Resource = $r('app.color.tint_warning_soft');
  static readonly heatmapLevels: Resource[] = [
    $r('app.color.heatmap_0'),
    $r('app.color.heatmap_1'),
    $r('app.color.heatmap_2'),
    $r('app.color.heatmap_3'),
    $r('app.color.heatmap_4')
  ];
  static readonly glassTint: Resource = $r('app.color.glass_tint');
  static readonly onCover: string = '#FFFFFF';
  static readonly systemBarDark: string = '#182431';
  static readonly coverMuted: string = '#CCFFFFFF';
  static readonly coverRule: string = '#55FFFFFF';
  static readonly coverShadow: string = '#18000000';
  static readonly blueTop: string = '#456982';
  static readonly blueBottom: string = '#223C52';
}
