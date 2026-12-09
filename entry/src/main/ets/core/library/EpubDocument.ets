import { EpubXml, EpubXmlNode } from './EpubXml';
import { TextChapter, TextDocument, TextParagraph, TextDocumentSnapshot } from './TextDocument';

export interface EpubPublicationSnapshot {
  title: string; author: string; cover: string; document: TextDocumentSnapshot; characterCount: number; images: string[];
}

export type EpubReadText = (path: string) => Promise<string>;
export type EpubHasResource = (path: string) => boolean;

class EpubResource {
  readonly id: string;
  readonly path: string;
  readonly type: string;
  readonly properties: string[];
  constructor(node: EpubXmlNode, base: string) {
    this.id = node.attr('id'); this.path = EpubXml.path(base, node.attr('href'));
    this.type = node.attr('media-type'); this.properties = node.attr('properties').split(/\s+/);
  }
}

class EpubTocEntry {
  readonly title: string;
  readonly target: string;
  constructor(title: string, target: string) { this.title = title; this.target = target; }
}

export class EpubPublication {
  readonly title: string;
  readonly author: string;
  readonly cover: string;
  readonly document: TextDocument;
  readonly characterCount: number;
  readonly images: string[];
  constructor(title: string, author: string, cover: string, document: TextDocument, characterCount: number, images: string[]) {
    this.title = title; this.author = author; this.cover = cover;
    this.document = document; this.characterCount = characterCount; this.images = images;
  }
}

/** Package, spine, TOC and XHTML conversion are independent of native file storage. */
export class EpubDocument {
  private document: TextDocument = new TextDocument('');
  private offset: number = 0;
  private pending: string = '';
  private heading: boolean = false;
  private anchors: Map<string, number> = new Map();
  private images: Set<string> = new Set();
  private imageResources: Set<string> = new Set();
  private file: string = '';
  private hasResource: EpubHasResource;
  private constructor(hasResource: EpubHasResource) {
    this.hasResource = hasResource;
    this.document.chapters.splice(0);
  }

  private flush(): void {
    const value = this.pending.replace(/[\t\n\r ]+/g, ' ').trim();
    this.pending = '';
    if (!value) { return; }
    const bounded = new TextDocument(value);
    for (const paragraph of bounded.paragraphs) {
      this.document.paragraphs.push(new TextParagraph(this.offset, paragraph.text, this.heading));
      this.offset += paragraph.text.length + 1;
    }
    if (this.offset > 20 * 1024 * 1024) { throw new Error('EPUB 正文过大，请拆分后再导入'); }
  }

  private walk(node: EpubXmlNode): void {
    if (['head', 'script', 'style', 'nav', 'rt', 'rp', 'audio', 'video'].includes(node.name) ||
      node.attributes.has('hidden') || node.attr('aria-hidden') === 'true' || /display\s*:\s*none|visibility\s*:\s*hidden/i.test(node.attr('style'))) { return; }
    if (node.name === '#text') { this.pending += node.value; return; }
    const block = /^(p|div|section|article|h[1-6]|li|blockquote|pre|tr|hr|figure|figcaption|dt|dd)$/.test(node.name);
    if (block || node.name === 'br' || node.attr('id') || node.attr('xml:id')) { this.flush(); }
    const id = node.attr('id') || node.attr('xml:id');
    if (id) { this.anchors.set(`${this.file}#${id}`, this.document.paragraphs.length); }
    const previousHeading = this.heading;
    if (/^h[1-6]$/.test(node.name)) { this.heading = true; }
    if (node.name === 'img' || node.name === 'image') {
      this.flush();
      const href = node.attr('src') || node.attr('href') || node.attr('xlink:href');
      let path: string = '';
      try { path = EpubXml.path(this.file, href); } catch (_error) { /* External images are never fetched. */ }
      if (path && this.imageResources.has(path) && this.hasResource(path)) {
        this.images.add(path);
        this.document.paragraphs.push(new TextParagraph(this.offset, '\uFFFC', false, path));
        this.offset += 2;
      } else { this.pending += node.attr('alt'); }
    } else {
      if (node.name === 'td' || node.name === 'th') { this.pending += ' '; }
      for (const child of node.children) { this.walk(child); }
    }
    if (block || node.name === 'br') { this.flush(); }
    this.heading = previousHeading;
  }

  private static target(base: string, href: string): string {
    const path = EpubXml.path(base, href);
    const fragment = href.includes('#') ? decodeURIComponent(href.slice(href.indexOf('#') + 1)) : '';
    return fragment ? `${path}#${fragment}` : path;
  }

  private static async cover(packagePath: string, tree: EpubXmlNode, resources: EpubResource[],
    read: EpubReadText, has: EpubHasResource, images: Set<string>): Promise<string> {
    const candidates: string[] = [];
    for (const resource of resources.filter((item: EpubResource) => item.properties.includes('cover-image'))) { candidates.push(resource.path); }
    const coverId = tree.all('metadata')[0]?.all('meta').find((node: EpubXmlNode) => node.attr('name') === 'cover')?.attr('content');
    const declared = resources.find((item: EpubResource) => item.id === coverId);
    if (declared) { candidates.push(declared.path); }
    for (const reference of tree.all('guide')[0]?.all('reference') ?? []) {
      if (reference.attr('type').toLowerCase().split(/\s+/).includes('cover')) {
        try { candidates.push(EpubXml.path(packagePath, reference.attr('href'))); } catch (_) { /* Optional malformed guide. */ }
      }
    }
    for (const candidate of candidates) {
      if (!has(candidate)) { continue; }
      if (images.has(candidate)) { return candidate; }
      const resource = resources.find((item: EpubResource) => item.path === candidate);
      if (!resource || !['application/xhtml+xml', 'text/html', 'image/svg+xml'].includes(resource.type)) { continue; }
      try {
        const page = EpubXml.parse(await read(candidate));
        for (const node of [...page.all('img'), ...page.all('image')]) {
          const path = EpubXml.path(candidate, node.attr('src') || node.attr('href') || node.attr('xlink:href'));
          if (images.has(path) && has(path)) { return path; }
        }
      } catch (_) { /* A broken optional cover must not block the book. */ }
    }
    return '';
  }

  private static async toc(resources: EpubResource[], spine: EpubXmlNode, read: EpubReadText): Promise<EpubTocEntry[]> {
    const nav = resources.find((resource: EpubResource) => resource.properties.includes('nav'));
    const ncx = resources.find((resource: EpubResource) => resource.id === spine.attr('toc')) ??
      resources.find((resource: EpubResource) => resource.type === 'application/x-dtbncx+xml');
    if (nav) {
      const tree = EpubXml.parse(await read(nav.path));
      const toc = tree.all('nav').find((node: EpubXmlNode) => (node.attr('epub:type') || node.attr('type')).split(/\s+/).includes('toc') || node.attr('role') === 'doc-toc');
      if (toc) {
        return toc.all('a').filter((node: EpubXmlNode) => node.attr('href').length > 0)
          .map((node: EpubXmlNode) => new EpubTocEntry(node.text.trim(), EpubDocument.target(nav.path, node.attr('href'))));
      }
    }
    if (ncx) {
      const tree = EpubXml.parse(await read(ncx.path));
      return tree.all('navpoint').map((node: EpubXmlNode) => {
        const label = node.children.find((child: EpubXmlNode) => child.name === 'navlabel');
        const content = node.children.find((child: EpubXmlNode) => child.name === 'content');
        return new EpubTocEntry(label?.text.trim() ?? '', EpubDocument.target(ncx.path, content?.attr('src') ?? ''));
      });
    }
    return [];
  }

  static async parse(read: EpubReadText, has: EpubHasResource): Promise<EpubPublication> {
    if ((await read('mimetype')).trim() !== 'application/epub+zip') { throw new Error('无法识别这份 EPUB 文件'); }
    const container = EpubXml.parse(await read('META-INF/container.xml'));
    const root = container.all('rootfile').find((node: EpubXmlNode) => node.attr('media-type') === 'application/oebps-package+xml') ?? container.all('rootfile')[0];
    if (!root?.attr('full-path')) { throw new Error('这本书的文件已损坏，无法打开'); }
    const packagePath = EpubXml.path('', root.attr('full-path'));
    const tree = EpubXml.parse(await read(packagePath));
    const metadata = tree.all('metadata')[0];
    const manifest = tree.all('manifest')[0];
    const spine = tree.all('spine')[0];
    if (!metadata || !manifest || !spine) { throw new Error('这本书的文件已损坏，无法打开'); }
    if (metadata.all('meta').some((node: EpubXmlNode) => node.attr('property') === 'rendition:layout' && node.text.trim() === 'pre-paginated')) {
      throw new Error('暂不支持固定排版格式的 EPUB 书籍');
    }
    const resources = manifest.children.filter((node: EpubXmlNode) => node.name === 'item').map((node: EpubXmlNode) => new EpubResource(node, packagePath));
    const resourceMap: Map<string, EpubResource> = new Map();
    for (const resource of resources) {
      if (!resource.id || resourceMap.has(resource.id)) { throw new Error('这本书的文件已损坏，无法打开'); }
      resourceMap.set(resource.id, resource);
    }
    const builder = new EpubDocument(has);
    for (const resource of resources) {
      if (/^image\/(jpeg|png|gif|webp|bmp)$/.test(resource.type)) { builder.imageResources.add(resource.path); }
    }
    const cover = await EpubDocument.cover(packagePath, tree, resources, read, has, builder.imageResources);
    if (cover) { builder.images.add(cover); }
    let toc: EpubTocEntry[] = [];
    try { toc = await EpubDocument.toc(resources, spine, read); } catch (_error) { /* Optional TOC falls back to spine headings. */ }
    const fallback: TextChapter[] = [];
    const fileRanges: Map<string, number[]> = new Map();
    const visited: Set<string> = new Set();
    let encrypted: Set<string> = new Set();
    if (has('META-INF/encryption.xml')) {
      const encryption = EpubXml.parse(await read('META-INF/encryption.xml'));
      encrypted = new Set(encryption.all('cipherreference').map((node: EpubXmlNode) => EpubXml.path('', node.attr('uri'))));
    }
    for (const item of spine.children.filter((node: EpubXmlNode) => node.name === 'itemref' && node.attr('linear') !== 'no')) {
      const resource = resourceMap.get(item.attr('idref'));
      if (!resource) { throw new Error('这本书的文件已损坏，无法打开'); }
      if (encrypted.has(resource.path)) { throw new Error('暂不支持已加密保护的 EPUB 书籍'); }
      if (!['application/xhtml+xml', 'text/html'].includes(resource.type)) { throw new Error('这本书的格式暂不支持'); }
      if (visited.has(resource.path)) { continue; }
      visited.add(resource.path);
      const content = EpubXml.parse(await read(resource.path));
      const body = content.all('body')[0];
      if (!body) { throw new Error('这本书的文件已损坏，无法打开'); }
      builder.file = resource.path;
      const start = builder.document.paragraphs.length;
      builder.anchors.set(resource.path, start);
      builder.walk(body);
      builder.flush();
      fileRanges.set(resource.path, [start, builder.document.paragraphs.length]);
      if (builder.document.paragraphs.length > start) {
        const firstHeading = content.all('h1')[0] ?? content.all('h2')[0] ?? content.all('title')[0];
        const tocTitle = toc.find((entry: EpubTocEntry) => entry.target.split('#')[0] === resource.path)?.title;
        fallback.push(new TextChapter(tocTitle || firstHeading?.text.trim() || `第 ${fallback.length + 1} 章`, start));
      }
    }
    if (builder.document.paragraphs.length === 0) { throw new Error('这本书没有可阅读的内容'); }
    const chapters: Map<number, string> = new Map();
    for (const entry of fallback) { chapters.set(entry.paragraphIndex, entry.title); }
    const tocIndexes: Set<number> = new Set();
    for (const entry of toc) {
      const index = builder.anchors.get(entry.target);
      const range = fileRanges.get(entry.target.split('#')[0]);
      if (index !== undefined && range && index >= range[0] && index < range[1] && entry.title && !tocIndexes.has(index)) {
        chapters.set(index, entry.title);
        tocIndexes.add(index);
      }
    }
    for (const index of Array.from(chapters.keys()).sort((a: number, b: number) => a - b)) {
      builder.document.chapters.push(new TextChapter(chapters.get(index) ?? '正文', index));
    }
    return new EpubPublication(metadata.all('title')[0]?.text.trim() ?? '',
      metadata.all('creator').map((node: EpubXmlNode) => node.text.trim()).filter((name: string) => name.length > 0).join('、') || '未知作者',
      cover, builder.document, builder.offset, Array.from(builder.images));
  }
}
