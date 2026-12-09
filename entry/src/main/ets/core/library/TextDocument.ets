import { util } from '@kit.ArkTS';

export interface TextParagraphSnapshot { offset: number; text: string; heading: boolean; image: string; }
export interface TextChapterSnapshot { title: string; paragraphIndex: number; }
export interface TextDocumentSnapshot { paragraphs: TextParagraphSnapshot[]; chapters: TextChapterSnapshot[]; }
export interface DownloadTextSnapshot { bytes: ArrayBuffer; characterCount: number; savedOffset: number; }

export class DecodedText {
  readonly text: string;
  readonly encoding: string;
  constructor(text: string, encoding: string) { this.text = text; this.encoding = encoding; }
}

export class TextParagraph implements TextParagraphSnapshot {
  readonly offset: number;
  readonly text: string;
  readonly heading: boolean;
  readonly image: string;
  constructor(offset: number, text: string, heading: boolean = false, image: string = '') {
    this.offset = offset; this.text = text; this.heading = heading; this.image = image;
  }
}

export class TextChapter implements TextChapterSnapshot {
  readonly title: string;
  readonly paragraphIndex: number;
  constructor(title: string, paragraphIndex: number) { this.title = title; this.paragraphIndex = paragraphIndex; }
}

/** Text decoding and indexes share the same normalized character offsets across launches. */
export class TextDocument {
  readonly paragraphs: TextParagraph[] = [];
  readonly chapters: TextChapter[] = [];
  private static readonly virtualChapterThreshold: number = 24000;
  private static readonly virtualChapterStride: number = 12000;
  private static readonly chapterPattern: RegExp = /^(第[零〇一二三四五六七八九十百千万两0-9]+[章节卷回部篇].{0,60}|(?:chapter|卷)[\s\d一二三四五六七八九十]+.{0,60}|序章|序言|前言|楔子|后记|尾声)$/i;
  static isHeading(text: string): boolean { return TextDocument.chapterPattern.test(text.trim()); }

  constructor(text: string, snapshot?: TextDocumentSnapshot) {
    if (snapshot) {
      this.paragraphs = snapshot.paragraphs as TextParagraph[];
      this.chapters = snapshot.chapters as TextChapter[];
      return;
    }
    let offset: number = 0;
    for (const line of text.split('\n')) {
      const trimmed: string = line.trim();
      if (trimmed.length > 0) {
        const heading: boolean = TextDocument.isHeading(trimmed);
        if (heading) {
          this.chapters.push(new TextChapter(trimmed, this.paragraphs.length));
        }
        // Bound each List item so long, unbroken TXT lines do not create giant layout nodes.
        let start: number = 0;
        while (start < line.length) {
          let end: number = Math.min(start + 400, line.length);
          if (end < line.length && line.charCodeAt(end - 1) >= 0xD800 && line.charCodeAt(end - 1) <= 0xDBFF) {
            end--;
          }
          this.paragraphs.push(new TextParagraph(offset + start, line.slice(start, end), heading && start === 0));
          start = end;
        }
      }
      offset += line.length + 1;
    }
    if (this.chapters.length === 0) {
      this.buildFallbackChapters(text.length);
    } else if (this.chapters[0].paragraphIndex !== 0) {
      this.chapters.unshift(new TextChapter('正文', 0));
    }
  }

  private buildFallbackChapters(totalLength: number): void {
    if (totalLength <= TextDocument.virtualChapterThreshold || this.paragraphs.length <= 1) {
      this.chapters.push(new TextChapter('正文', 0));
      return;
    }
    let sectionIndex: number = 1;
    let nextCutOffset: number = TextDocument.virtualChapterStride;
    this.chapters.push(new TextChapter(`正文 ${sectionIndex}`, 0));
    for (let i: number = 1; i < this.paragraphs.length; i++) {
      const paraOffset: number = this.paragraphs[i].offset;
      if (paraOffset >= nextCutOffset) {
        sectionIndex++;
        this.chapters.push(new TextChapter(`正文 ${sectionIndex}`, i));
        nextCutOffset = paraOffset + TextDocument.virtualChapterStride;
      }
    }
  }

  snapshot(): TextDocumentSnapshot {
    return {
      paragraphs: this.paragraphs.map((p: TextParagraph): TextParagraphSnapshot => ({ offset: p.offset, text: p.text, heading: p.heading, image: p.image })),
      chapters: this.chapters.map((c: TextChapter): TextChapterSnapshot => ({ title: c.title, paragraphIndex: c.paragraphIndex }))
    };
  }

  static restore(snapshot: TextDocumentSnapshot): TextDocument { return new TextDocument('', snapshot); }

  static onlineSnapshot(text: string, title: string): TextDocumentSnapshot {
    const firstBreak = text.indexOf('\n');
    return new TextDocument(firstBreak > 0 && text.slice(0, firstBreak).trim() === title.trim()
      ? text.slice(firstBreak + 1) : text).snapshot();
  }

  static downloadSnapshot(original: string, chapterTitle: string, index: number, markOffset: number): DownloadTextSnapshot {
    let content = original.trimStart();
    const fullTitle = chapterTitle.replace(/[\r\n]/g, ' ').trim();
    const title = fullTitle.slice(0, 55).replace(/[\uD800-\uDBFF]$/, '');
    const firstBreak = content.indexOf('\n');
    if (firstBreak >= 0 && content.slice(0, firstBreak).trim() === fullTitle) { content = content.slice(firstBreak + 1).trimStart(); }
    const heading = TextDocument.isHeading(title) ? title : `第${index + 1}章 ${title}`;
    let savedOffset = -1;
    if (markOffset >= 0) {
      const firstOriginalBreak = original.indexOf('\n');
      const onlineStart = firstOriginalBreak > 0 && original.slice(0, firstOriginalBreak).trim() === chapterTitle.trim()
        ? firstOriginalBreak + 1 : 0;
      const contentStart = original.length - content.length;
      const position = Number.isFinite(markOffset) ? Math.max(0, Math.floor(markOffset)) : 0;
      const relative = Math.max(0, Math.min(content.length, onlineStart + position - contentStart));
      const document = new TextDocument(content.replace(/\r\n?/g, '\n'));
      if (document.paragraphs.length > 0) {
        const last = document.paragraphs[document.paragraphs.length - 1];
        const within = content.slice(0, relative).replace(/\r\n?/g, '\n').length;
        savedOffset = heading.length + 1 + Math.min(within, last.offset + last.text.length - 1);
      }
    }
    const text = `${heading}\n${content}\n\n`;
    const bytes = new util.TextEncoder().encodeInto(text);
    return { bytes: bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer,
      characterCount: text.replace(/\r\n?/g, '\n').length, savedOffset };
  }

  paragraphAt(offset: number): number {
    let low: number = 0;
    let high: number = this.paragraphs.length - 1;
    while (low < high) {
      const middle: number = Math.ceil((low + high) / 2);
      if (this.paragraphs[middle].offset <= offset) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    return low;
  }

  static decode(buffer: ArrayBuffer): DecodedText {
    const bytes: Uint8Array = new Uint8Array(buffer);
    let encoding: string = 'utf-8';
    let text: string;
    if (bytes[0] === 0xFF && bytes[1] === 0xFE) {
      encoding = 'utf-16le';
    } else if (bytes[0] === 0xFE && bytes[1] === 0xFF) {
      encoding = 'utf-16be';
    }
    try {
      text = util.TextDecoder.create(encoding, { fatal: true }).decodeToString(bytes);
    } catch (_error) {
      if (encoding !== 'utf-8') {
        throw new Error('无法识别文件编码，请另存为 UTF-8 格式后重试');
      }
      encoding = 'gb18030';
      text = util.TextDecoder.create(encoding, { fatal: true }).decodeToString(bytes);
    }
    text = text.replace(/^\uFEFF/, '').replace(/\r\n?/g, '\n');
    if (text.includes('\u0000') || /[\u0001-\u0008\u000E-\u001F]/.test(text)) {
      throw new Error('这不是有效的 TXT 文本文件');
    }
    if (text.trim().length === 0) {
      throw new Error('文件里没有内容，请重新选择');
    }
    return new DecodedText(text, encoding);
  }
}
