interface LegadoLoginControlData {
  name?: Object;
  type?: Object;
  viewName?: Object;
  action?: Object;
  default?: Object;
  chars?: Object;
}

/** Declarative login control; keys and action bytes come from the source unchanged. */
export class SourceLoginControl {
  readonly name: string;
  readonly type: string;
  readonly viewName: string;
  readonly action: string;
  readonly defaultValue: string;
  readonly chars: string[];

  constructor(name: string, type: string, viewName: string = '', action: string = '',
    defaultValue: string = '', chars: string[] = []) {
    this.name = name; this.type = type; this.viewName = viewName;
    this.action = action; this.defaultValue = defaultValue; this.chars = chars;
  }
  get label(): string { return this.viewName || this.name; }
  get isInput(): boolean { return this.type === 'text' || this.type === 'password'; }
  get isButton(): boolean { return this.type === 'button'; }
  get isHeading(): boolean { return this.isButton && this.action.length === 0; }
  get isChoice(): boolean { return this.chars.length > 0; }
}

export class SourceLoginBlock {
  readonly kind: string;
  readonly control: SourceLoginControl | undefined;
  readonly controls: SourceLoginControl[];

  constructor(kind: string, controls: SourceLoginControl[], control?: SourceLoginControl) {
    this.kind = kind; this.controls = controls; this.control = control;
  }
}

/** One evaluated login form: controls in declaration order plus restored values. */
export class SourceLoginForm {
  readonly controls: SourceLoginControl[];
  readonly values: Record<string, string>;

  constructor(controls: SourceLoginControl[], values: Record<string, string>) {
    this.controls = controls; this.values = values;
  }
  get blocks(): SourceLoginBlock[] { return loginBlocks(this.controls); }
  get hasActions(): boolean {
    return this.controls.some((control: SourceLoginControl) => control.isButton && !control.isHeading);
  }
  get hasFields(): boolean { return this.controls.some((control: SourceLoginControl) => !control.isButton); }
}

const maximumControls = 128;
const maximumFields = 24;
const maximumButtons = 96;
const maximumChars = 32;
const maximumAction = 64 * 1024;
const primaryLabels = new Set<string>(['登录', '登入', '账号登录', '帐号登录', '账户登录', '帳號登入',
  '登录书源', '登入書源', 'login', 'log in', 'sign in', 'sign-in']);
const logoutLabels = new Set<string>(['退出登录', '退出登入', '登出', 'logout', 'log out', 'sign out']);
const registerLabels = new Set<string>(['注册', '注册书源', '注册账号', '註冊', 'register', 'sign up']);
const passwordLabels = new Set<string>(['修改密码', '更改密码', '重设密码', '修改密碼', 'change password']);
const infoLabels = new Set<string>(['信息查询', '資訊查詢', 'account info', 'query info']);
const accountLabels = new Set<string>(['用户后台', '用户中心', '用戶後台', 'account', 'dashboard']);
const searchLabels = new Set<string>(['聚合搜索', '搜索', '搜尋', 'search']);
const refreshLabels = new Set<string>(['书源更新', '更新书源', '更新書源', 'update source', 'refresh']);
const supportLabels = new Set<string>(['打赏享福利', '打赏', '打賞', 'support', 'donate']);
const websiteLabels = new Set<string>(['书山发布页', '发布页', '永久发布页', '發布頁', 'website']);

function text(value: Object | undefined, limit: number): string {
  if (typeof value === 'string') { return value.slice(0, limit); }
  if (typeof value === 'number' || typeof value === 'boolean') { return String(value).slice(0, limit); }
  return '';
}

function options(value: Object | undefined): string[] {
  if (!Array.isArray(value)) { return []; }
  const result: string[] = [];
  for (const item of value as Object[]) {
    const option = text(item, 200).trim();
    if (option && !result.includes(option) && result.length < maximumChars) { result.push(option); }
  }
  return result;
}

/** Parses every declared control; JS-valued loginUi is loaded through the sandbox instead. */
export function parseLoginControls(value: Object | undefined): SourceLoginControl[] {
  let decoded: Object | undefined = value;
  if (typeof value === 'string') {
    const raw = value.trim();
    if (!raw || !raw.startsWith('[')) { return []; }
    try { decoded = JSON.parse(raw) as Object; }
    catch (_) { return []; }
  }
  if (!Array.isArray(decoded)) { return []; }
  const controls: SourceLoginControl[] = [];
  const fields = new Set<string>();
  let buttons = 0;
  for (const item of decoded as Object[]) {
    if (controls.length >= maximumControls) { break; }
    if (!item || typeof item !== 'object' || Array.isArray(item)) { continue; }
    const raw = item as LegadoLoginControlData;
    const name = text(raw.name, 100).trim();
    if (!name) { continue; }
    const declared = text(raw.type, 20).trim().toLowerCase();
    const type = declared === 'password' || declared === 'button' || declared === 'toggle' ? declared : 'text';
    const label = text(raw.viewName, 100).trim();
    const chars = options(raw.chars);
    if (type === 'button') {
      if (buttons >= maximumButtons) { continue; }
      controls.push(new SourceLoginControl(name, type, label, text(raw.action, maximumAction).trim(), '', chars));
      buttons++;
    } else if (!fields.has(name) && fields.size < maximumFields) {
      controls.push(new SourceLoginControl(name, type, label, '', text(raw.default, 1000), chars));
      fields.add(name);
    }
  }
  return controls;
}

/** Saved values are restricted to declared fields, since the session also holds internal state. */
export function loginValues(controls: SourceLoginControl[], saved: Object | undefined): Record<string, string> {
  const values: Record<string, string> = {};
  if (!saved || typeof saved !== 'object' || Array.isArray(saved)) { return values; }
  const source = saved as Record<string, Object>;
  for (const control of controls) {
    if (control.isButton || source[control.name] === undefined) { continue; }
    values[control.name] = text(source[control.name], 2000);
  }
  return values;
}

/** Saved input wins; declared defaults and choice membership fill the rest. */
export function loginInitialValues(controls: SourceLoginControl[], saved: Object | undefined): Record<string, string> {
  const stored = loginValues(controls, saved);
  const values: Record<string, string> = {};
  for (const control of controls) {
    if (control.isButton) { continue; }
    let value = stored[control.name] !== undefined ? stored[control.name] : control.defaultValue;
    if (control.chars.length > 0 && !control.chars.includes(value)) {
      value = control.chars.includes(control.defaultValue) ? control.defaultValue : control.chars[0];
    }
    values[control.name] = value;
  }
  return values;
}

function decorativeRune(code: number): boolean {
  return (code >= 0x1f000 && code <= 0x1faff) || (code >= 0x2600 && code <= 0x27bf) ||
    (code >= 0x2b00 && code <= 0x2bff) || (code >= 0x2300 && code <= 0x23ff) ||
    (code >= 0x25a0 && code <= 0x25ff) || (code >= 0xfe00 && code <= 0xfe0f) ||
    (code >= 0xe0100 && code <= 0xe01ef) || code === 0x200b || code === 0x200c ||
    code === 0x200d || code === 0x2060 || code === 0x20e3 || code === 0xfeff;
}

/** Flutter strips leading decorative runes; source keys and actions keep their exact bytes. */
export function loginActionLabel(control: SourceLoginControl): string {
  const original = control.label.trim();
  let start = 0;
  while (start < original.length) {
    const code = original.codePointAt(start) ?? 0;
    const unit = original.slice(start, start + 1);
    if (!decorativeRune(code) && unit.trim().length > 0) { break; }
    start += code > 0xffff ? 2 : 1;
  }
  const label = original.slice(start).trim();
  return label || original;
}

function normalizedLabel(control: SourceLoginControl): string {
  return loginActionLabel(control).toLowerCase().replace(/\s+/g, ' ');
}

export function isPrimaryLoginAction(control: SourceLoginControl): boolean {
  return primaryLabels.has(normalizedLabel(control));
}

/** Presentation-only classification; source bytes are never rewritten. */
export function loginActionKind(control: SourceLoginControl): string {
  const label = normalizedLabel(control);
  if (logoutLabels.has(label)) { return 'logout'; }
  if (primaryLabels.has(label)) { return 'login'; }
  if (registerLabels.has(label)) { return 'register'; }
  if (passwordLabels.has(label)) { return 'password'; }
  if (infoLabels.has(label)) { return 'info'; }
  if (accountLabels.has(label)) { return 'account'; }
  if (searchLabels.has(label)) { return 'search'; }
  if (refreshLabels.has(label)) { return 'refresh'; }
  if (supportLabels.has(label)) { return 'support'; }
  if (websiteLabels.has(label)) { return 'website'; }
  return 'more';
}

export function isBrowserLoginAction(control: SourceLoginControl): boolean {
  return /^https?:\/\//i.test(control.action.trim());
}

/** Keeps declaration order; consecutive actions share one native grid. */
export function loginBlocks(controls: SourceLoginControl[]): SourceLoginBlock[] {
  const blocks: SourceLoginBlock[] = [];
  let firstAction = true;
  let index = 0;
  while (index < controls.length) {
    const control = controls[index];
    if (control.isButton) {
      if (control.isHeading) {
        blocks.push(new SourceLoginBlock('heading', [control], control));
        index++;
        continue;
      }
      const run: SourceLoginControl[] = [];
      while (index < controls.length && controls[index].isButton && !controls[index].isHeading) {
        run.push(controls[index++]);
      }
      if (firstAction && isPrimaryLoginAction(run[0])) {
        blocks.push(new SourceLoginBlock('primary', [run[0]], run[0]));
        if (run.length > 1) { blocks.push(new SourceLoginBlock('actions', run.slice(1))); }
      } else {
        blocks.push(new SourceLoginBlock('actions', run));
      }
      firstAction = false;
    } else {
      const group: SourceLoginControl[] = [];
      while (index < controls.length && !controls[index].isButton) { group.push(controls[index++]); }
      blocks.push(new SourceLoginBlock('fields', group));
    }
  }
  return blocks;
}
