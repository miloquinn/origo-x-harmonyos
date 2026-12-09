/** Small bounded XML tree for EPUB metadata/XHTML. Never resolves DTDs or external entities. */
export class EpubXmlNode {
  readonly name: string;
  readonly attributes: Map<string, string> = new Map();
  readonly children: EpubXmlNode[] = [];
  value: string = '';
  constructor(name: string, value: string = '') { this.name = name; this.value = value; }
  attr(name: string): string { return this.attributes.get(name) ?? ''; }
  get text(): string { return this.value + this.children.map((node: EpubXmlNode) => node.text).join(''); }
  all(name: string): EpubXmlNode[] {
    const result: EpubXmlNode[] = [];
    for (const child of this.children) {
      if (child.name === name) { result.push(child); }
      for (const descendant of child.all(name)) { result.push(descendant); }
    }
    return result;
  }
}

export class EpubXml {
  static entities(text: string): string {
    return text.replace(/&(#x[\da-f]+|#\d+|amp|lt|gt|quot|apos|nbsp|mdash|ndash|hellip|lsquo|rsquo|ldquo|rdquo);/gi,
      (_whole: string, code: string): string => {
        if (code.startsWith('#')) {
          const value = code[1].toLowerCase() === 'x' ? parseInt(code.slice(2), 16) : parseInt(code.slice(1), 10);
          return value > 0 && value <= 0x10FFFF && !(value >= 0xD800 && value <= 0xDFFF) ? String.fromCodePoint(value) : '';
        }
        const names: string[] = ['amp', 'lt', 'gt', 'quot', 'apos', 'nbsp', 'mdash', 'ndash', 'hellip', 'lsquo', 'rsquo', 'ldquo', 'rdquo'];
        const values: string[] = ['&', '<', '>', '"', "'", '\u00a0', '—', '–', '…', '‘', '’', '“', '”'];
        return values[names.indexOf(code.toLowerCase())];
      });
  }

  static parse(source: string): EpubXmlNode {
    const root = new EpubXmlNode('#document');
    const stack: EpubXmlNode[] = [root];
    const tokens = /<!--[\s\S]*?-->|<!\[CDATA\[[\s\S]*?\]\]>|<\?[\s\S]*?\?>|<!DOCTYPE(?:[^>"'\[]|"[^"]*"|'[^']*')*>|<\/?[A-Za-z_](?:[^>"']|"[^"]*"|'[^']*')*>|[^<]+/gi;
    let match: RegExpExecArray | null;
    let end: number = 0;
    let count: number = 0;
    while ((match = tokens.exec(source)) !== null) {
      if (match.index !== end || ++count > 200000) { throw new Error('这份 EPUB 文件已损坏，无法打开'); }
      const token = match[0];
      end = tokens.lastIndex;
      const parent = stack[stack.length - 1];
      if (token.startsWith('<!--') || token.startsWith('<?') || /^<!DOCTYPE/i.test(token)) { continue; }
      if (token.startsWith('<![CDATA[')) { parent.children.push(new EpubXmlNode('#text', token.slice(9, -3))); continue; }
      if (token.startsWith('</')) {
        const name = token.slice(2, -1).trim().split(':').pop()?.toLowerCase();
        if (stack.length === 1 || parent.name !== name) { throw new Error('这份 EPUB 文件已损坏，无法打开'); }
        stack.pop();
      } else if (token.startsWith('<')) {
        const tag = /^<([^\s/>]+)/.exec(token);
        if (!tag) { throw new Error('这份 EPUB 文件已损坏，无法打开'); }
        const node = new EpubXmlNode(tag[1].split(':').pop()?.toLowerCase() ?? '');
        const attrs = /([^\s=]+)\s*=\s*(?:"([^"]*)"|'([^']*)')/g;
        let attr: RegExpExecArray | null;
        while ((attr = attrs.exec(token.slice(tag[0].length, -1))) !== null) {
          node.attributes.set(attr[1].toLowerCase(), EpubXml.entities(attr[2] ?? attr[3]));
        }
        parent.children.push(node);
        if (!token.endsWith('/>')) {
          if (stack.length >= 128) { throw new Error('这份 EPUB 文件结构异常，无法打开'); }
          stack.push(node);
        }
      } else { parent.children.push(new EpubXmlNode('#text', EpubXml.entities(token))); }
    }
    if (end !== source.length || stack.length !== 1) { throw new Error('这份 EPUB 文件已损坏，无法打开'); }
    return root;
  }

  /** Resolve package-relative URI references while keeping all resources inside the book. */
  static path(base: string, href: string): string {
    let path: string;
    try { path = decodeURIComponent(href.split('#')[0].split('?')[0]); }
    catch (_error) { throw new Error('这份 EPUB 文件结构异常，无法打开'); }
    if (/^[a-z][a-z\d+.-]*:/i.test(path) || path.startsWith('/') || /[\\\u0000-\u001f]/.test(path)) {
      throw new Error('这份 EPUB 文件结构异常，无法打开');
    }
    if (!path) { return base; }
    const parts = base.includes('/') ? base.slice(0, base.lastIndexOf('/') + 1).split('/').filter((part: string) => part.length > 0) : [];
    for (const part of path.split('/')) {
      if (part === '..') {
        if (parts.length === 0) { throw new Error('这份 EPUB 文件结构异常，无法打开'); }
        parts.pop();
      } else if (part && part !== '.') { parts.push(part); }
    }
    return parts.join('/');
  }
}
