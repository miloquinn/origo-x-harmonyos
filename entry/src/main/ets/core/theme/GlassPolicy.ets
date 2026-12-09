export type GlassTier = 'material' | 'blur' | 'solid';
export type GlassSurfaceKind = 'bar' | 'panel' | 'header';
export type GlassStyleLevel = 'thin' | 'regular' | 'thick';

/**
 * Pure material tier resolver (no ArkUI runtime imports so Node contract tests can execute it directly).
 */
export function resolveGlassTier(api26: boolean, supported: boolean, enabled: boolean): GlassTier {
  if (!enabled) { return 'solid'; }
  if (api26 && supported) { return 'material'; }
  return 'blur';
}

export function resolveGlassStyleLevel(kind: GlassSurfaceKind, style?: string): GlassStyleLevel {
  if (style === 'thin' || style === 'regular' || style === 'thick') {
    return style;
  }
  return kind === 'header' ? 'thick' : 'thin';
}

export function resolveFallbackAlpha(opacity?: number): number {
  if (opacity === undefined || !Number.isFinite(opacity)) { return 0.72; }
  return Math.min(1, Math.max(0.4, Math.round(opacity * 100) / 100));
}
