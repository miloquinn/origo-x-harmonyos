import { SourceSummary } from '../../core/sources/SourceModels';
import { SourceHealthRecord, SourceHealthPolicy } from '../../core/sources/SourceHealth';

const typeLabels: string[] = ['文本', '音频', '图片', '文件', '视频'];
const controlPrefixes: string[] = ['☁️', '☃', '💭', '🔍', '🔄', '⚙️', '⚙', '♂️', '♀️', '📖', '🎧', '🌈', '▶️', '🟢', '🔵', '✅'];

export function sourceTypeLabel(sourceType: number): string {
  return typeLabels[sourceType] ?? '文本';
}
export function sourceDate(timestamp: number): string {
  if (!timestamp) { return '未知'; }
  const date = new Date(timestamp);
  const pad = (value: number): string => value < 10 ? `0${value}` : `${value}`;
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`;
}
export function sourceGroupsLabel(source: SourceSummary): string {
  return source.groups.length > 0 ? source.groups.join(' · ') : '未分组';
}
/** Display-only cleanup; the source-supplied title stays unchanged for scripts. */
export function sourceControlLabel(value: string): string {
  let label = value.trim();
  for (const prefix of controlPrefixes) {
    if (label.startsWith(prefix)) { label = label.slice(prefix.length).trimStart(); }
  }
  return label || value;
}
export function sourceLoginLabel(source: SourceSummary): string {
  if (source.loginRequiresBrowser) { return '需要网页登录'; }
  if (source.loginControlCount > 0) { return source.lastLoginAt > 0 ? `已登录 · ${sourceDate(source.lastLoginAt)}` : '支持登录'; }
  return '无需登录';
}
/** Health is shown only once observed; an unused source is not labelled as broken. */
export function sourceHealthLabel(record: SourceHealthRecord): string {
  return record.known ? SourceHealthPolicy.label(record) : '';
}

export function sourceBadges(source: SourceSummary, health?: SourceHealthRecord): string[] {
  const badges: string[] = [];
  if (source.hasSearch) { badges.push('搜索'); }
  if (source.canRead) { badges.push('阅读'); }
  if (source.hasExplore) { badges.push('发现'); }
  if (source.loginControlCount > 0) { badges.push(source.lastLoginAt > 0 ? '已登录' : '可登录'); }
  else if (source.loginRequiresBrowser) { badges.push('网页登录'); }
  // A failed source stays visible and selectable; the label only informs.
  const healthLabel = health ? sourceHealthLabel(health) : '';
  if (healthLabel) { badges.push(healthLabel); }
  return badges;
}

/** Compact row tags: only show actionable status (login/health), leaving full capabilities for the detail sheet. */
export function sourceCompactTags(source: SourceSummary, health?: SourceHealthRecord): string[] {
  const tags: string[] = [];
  if (source.loginControlCount > 0 && source.lastLoginAt > 0) { tags.push('已登录'); }
  const healthLabel = health ? sourceHealthLabel(health) : '';
  if (healthLabel) { tags.push(healthLabel); }
  return tags;
}
