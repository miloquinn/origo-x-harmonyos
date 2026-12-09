import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';

/** Where a replacement rule applies. Reader-only rules leave library metadata untouched. */
export enum ReplaceScope { Reader = 'reader', All = 'all' }

export interface ReplaceRule {
  id: string;
  name: string;
  pattern: string;
  replacement: string;
  isRegex: boolean;
  enabled: boolean;
  scope: ReplaceScope;
}

interface ReplaceRulesState {
  version: number;
  rules: ReplaceRule[];
}

/** Guard rails: a damaged or hostile rule set must never freeze the reader. */
export const MAX_REPLACE_RULES: number = 50;
export const MAX_PATTERN_LENGTH: number = 500;
const MAX_STATE_LENGTH: number = 262144;

/**
 * Applies enabled rules in list order. An invalid regular expression is skipped instead of
 * throwing, so one bad user rule cannot break rendering of the whole chapter.
 */
export function applyReplaceRules(text: string, rules: ReplaceRule[]): string {
  if (!text || !rules || rules.length === 0) { return text; }
  let result = text;
  let applied = 0;
  for (const rule of rules) {
    if (applied >= MAX_REPLACE_RULES) { break; }
    if (!rule || !rule.enabled || !rule.pattern) { continue; }
    if (rule.pattern.length > MAX_PATTERN_LENGTH) { continue; }
    applied++;
    if (rule.isRegex) {
      try {
        result = result.replace(new RegExp(rule.pattern, 'g'), rule.replacement);
      } catch (_) {
        // Invalid pattern: leave this rule out and keep the remaining chain intact.
      }
    } else {
      // split/join keeps replacement text literal ($& and $1 stay untouched).
      result = result.split(rule.pattern).join(rule.replacement);
    }
  }
  return result;
}

export function rulesForScope(rules: ReplaceRule[], scope: ReplaceScope): ReplaceRule[] {
  if (!rules) { return []; }
  return rules.filter((rule: ReplaceRule) => rule.scope === ReplaceScope.All || rule.scope === scope);
}

/** Built-in examples stay disabled until the reader turns them on. */
export function defaultReplaceRules(): ReplaceRule[] {
  return [
    { id: 'builtin-url', name: '去除推广网址', pattern: '(?:https?://|www\\.)\\S+', replacement: '',
      isRegex: true, enabled: false, scope: ReplaceScope.All },
    { id: 'builtin-tail', name: '去除“本章未完”提示', pattern: '本章未完[^\\n]*', replacement: '',
      isRegex: true, enabled: false, scope: ReplaceScope.Reader },
    { id: 'builtin-gap', name: '合并多余空行', pattern: '\\n{3,}', replacement: '\n\n',
      isRegex: true, enabled: false, scope: ReplaceScope.Reader },
    { id: 'builtin-space', name: '全角空格转半角', pattern: '　', replacement: ' ',
      isRegex: false, enabled: false, scope: ReplaceScope.Reader }
  ];
}

/** Shared preferences-backed rule list, isolated from appearance and library settings. */
@ObservedV2
export class ReplaceRulesStore {
  private static instance: ReplaceRulesStore | undefined = undefined;
  static get shared(): ReplaceRulesStore {
    if (!ReplaceRulesStore.instance) { ReplaceRulesStore.instance = new ReplaceRulesStore(); }
    return ReplaceRulesStore.instance;
  }
  @Trace rules: ReplaceRule[] = [];
  @Trace error: string = '';
  private prefs: preferences.Preferences | undefined = undefined;
  private queue: Promise<void> = Promise.resolve();

  get ready(): boolean { return this.prefs !== undefined; }
  get count(): number { return this.rules.length; }
  get enabledCount(): number { return this.rules.filter((rule: ReplaceRule) => rule.enabled).length; }

  apply(text: string, scope: ReplaceScope = ReplaceScope.Reader): string {
    if (!text || this.enabledCount === 0) { return text; }
    return applyReplaceRules(text, rulesForScope(this.rules, scope));
  }

  async initialize(context: common.UIAbilityContext, name: string = 'replace_rules_v1'): Promise<void> {
    try {
      this.prefs = await preferences.getPreferences(context, { name });
      const raw = String(await this.prefs.get('rules_v1', ''));
      if (raw) {
        this.rules = ReplaceRulesStore.parse(raw);
      } else {
        this.rules = defaultReplaceRules();
        await this.writeRules(this.rules);
      }
      this.error = '';
    } catch (_) {
      this.rules = defaultReplaceRules();
      this.error = '替换净化规则暂时无法读取，已恢复默认规则';
    }
  }

  async saveRule(draft: ReplaceRule): Promise<string> {
    const name = draft.name.trim() || '未命名规则';
    const pattern = draft.pattern;
    if (!pattern) { throw new Error('请填写要替换的内容'); }
    if (pattern.length > MAX_PATTERN_LENGTH) { throw new Error(`匹配内容最多 ${MAX_PATTERN_LENGTH} 个字符`); }
    if (draft.isRegex) {
      try { new RegExp(pattern); } catch (_) { throw new Error('正则表达式无效，请检查括号与转义'); }
    }
    let saved = '';
    await this.changeRules(async () => {
      const rules = this.rules.slice();
      const index = rules.findIndex((rule: ReplaceRule) => rule.id === draft.id);
      if (draft.id && index < 0) { throw new Error('该规则已被删除，请重新创建'); }
      if (index < 0 && rules.length >= MAX_REPLACE_RULES) {
        throw new Error(`最多保存 ${MAX_REPLACE_RULES} 条替换规则，请先删除不需要的规则`);
      }
      saved = draft.id || `rule:${Date.now()}-${Math.random().toString(36).slice(2, 8)}`;
      const rule: ReplaceRule = {
        id: saved, name, pattern, replacement: draft.replacement,
        isRegex: draft.isRegex === true, enabled: draft.enabled === true,
        scope: draft.scope === ReplaceScope.All ? ReplaceScope.All : ReplaceScope.Reader
      };
      if (index >= 0) { rules[index] = rule; } else { rules.push(rule); }
      await this.writeRules(rules);
    });
    return saved;
  }

  async setEnabled(id: string, enabled: boolean): Promise<void> {
    await this.changeRules(async () => {
      const rules: ReplaceRule[] = [];
      for (const rule of this.rules) {
        rules.push(rule.id === id ? {
          id: rule.id, name: rule.name, pattern: rule.pattern, replacement: rule.replacement,
          isRegex: rule.isRegex, enabled: enabled, scope: rule.scope
        } : rule);
      }
      await this.writeRules(rules);
    });
  }

  async removeRule(id: string): Promise<void> {
    await this.changeRules(async () => {
      const rules = this.rules.filter((rule: ReplaceRule) => rule.id !== id);
      await this.writeRules(rules);
    });
  }

  async resetDefaults(): Promise<void> {
    await this.changeRules(async () => { await this.writeRules(defaultReplaceRules()); });
  }

  private changeRules(change: () => Promise<void>): Promise<void> {
    const write = this.queue.catch(() => {}).then(change);
    this.queue = write;
    return write.then(() => { this.error = ''; }).catch((error: Error) => {
      this.error = error.message || '替换规则暂时无法保存，请检查剩余空间';
      throw new Error(this.error);
    });
  }

  private async writeRules(rules: ReplaceRule[]): Promise<void> {
    if (!this.prefs) { throw new Error('替换规则正在加载，请稍后重试'); }
    const previous = String(await this.prefs.get('rules_v1', ''));
    const state: ReplaceRulesState = { version: 1, rules };
    try {
      await this.prefs.put('rules_v1', JSON.stringify(state));
      await this.prefs.flush();
    } catch (_) {
      try { await this.prefs.put('rules_v1', previous); await this.prefs.flush(); } catch (_) {}
      throw new Error('替换规则暂时无法保存，请检查剩余空间');
    }
    this.rules = rules.slice();
  }

  private static parse(raw: string): ReplaceRule[] {
    if (raw.length > MAX_STATE_LENGTH) { throw new Error('规则数据过大'); }
    const state = JSON.parse(raw) as ReplaceRulesState;
    if (!state || state.version !== 1 || !Array.isArray(state.rules)) { throw new Error('规则数据无效'); }
    const rules: ReplaceRule[] = [];
    for (const record of state.rules.slice(0, MAX_REPLACE_RULES)) {
      const rule = ReplaceRulesStore.restore(record);
      if (rule && !rules.some((item: ReplaceRule) => item.id === rule.id)) { rules.push(rule); }
    }
    return rules;
  }

  private static restore(record: ReplaceRule): ReplaceRule | undefined {
    if (!record || typeof record.id !== 'string' || typeof record.name !== 'string' ||
      typeof record.pattern !== 'string' || typeof record.replacement !== 'string') { return undefined; }
    if (!record.id || record.pattern.length > MAX_PATTERN_LENGTH) { return undefined; }
    return {
      id: record.id,
      name: record.name || '未命名规则',
      pattern: record.pattern,
      replacement: record.replacement,
      isRegex: record.isRegex === true,
      enabled: record.enabled === true,
      scope: record.scope === ReplaceScope.All ? ReplaceScope.All : ReplaceScope.Reader
    };
  }
}
