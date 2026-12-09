/**
 * Speech-only text normalization.
 *
 * TTS engines voice whatever characters they are given: quotes become "左双引号",
 * bullets become "圆点", and long dashes produce long pauses. The reader should hear the
 * story, not the typography, so decorative marks are stripped before speaking while the
 * sentence punctuation that carries meaning (、，。！？；：) is kept.
 *
 * Offsets are computed against the original string by the caller, so this function only
 * returns display-ready speech text and the number of leading characters it trimmed.
 */
export class AloudText {
  readonly text: string;
  /** Characters removed from the start; callers add this to their own offset. */
  readonly leadingOffset: number;
  constructor(text: string, leadingOffset: number) {
    this.text = text;
    this.leadingOffset = leadingOffset;
  }
  get empty(): boolean { return !AloudText.hasReadable(this.text); }

  /**
   * Converts one paragraph into speech text.
   * Mirrors the Flutter reader's normalization: keep letters, digits and sentence
   * punctuation; replace typographic wrappers with spaces; turn long ellipses and dashes
   * into a comma so the engine pauses instead of spelling them out.
   */
  static from(source: string): AloudText {
    if (!source) { return new AloudText('', 0); }
    let value: string = source;
    // Typographic wrappers and decorative marks: silent.
    value = value.replace(/[“”„‟〝〞〟「」『』«»《》〈〉【】〔〕〖〗〘〙〚〛（）()\[\]{}｛｝"#＃*＊_＿`｀|｜•●○◆◇■□★☆※]/g, ' ');
    // A long dash or ellipsis reads as a pause, not as a word.
    value = value.replace(/[…⋯]+|\.{2,}|[—–―〜～~]+|-{2,}/g, '，');
    // Apostrophes inside words belong to the word (don't, O’Neill); elsewhere they are
    // quotation marks and must not be voiced. Protect the word-internal ones, remove the
    // rest, then restore — a single-pass replace would be undone by the removal below.
    const guarded: string = '\u0001';
    value = value.replace(/([A-Za-z])[\u2018\u2019\u201A\u201B\uFF07']([A-Za-z])/g, `$1${guarded}$2`);
    value = value.replace(/[\u2018\u2019\u201A\u201B\uFF07']/g, ' ');
    value = value.split(guarded).join("'");
    // Collapse the spaces introduced above; keep a single space between fragments.
    // Leading indentation is measured BEFORE collapsing so the caller's offset stays
    // correct: the reader must resume at the same character it started from.
    const leading = value.length - value.trimStart().length;
    value = value.replace(/[ \t\u3000]+/g, ' ');
    return new AloudText(value.trim(), leading);
  }

  /** True when the text has something worth speaking (a letter or a digit). */
  private static hasReadable(value: string): boolean {
    for (let index = 0; index < value.length; index++) {
      const code = value.charCodeAt(index);
      // Latin, CJK and digits: anything that is not punctuation or whitespace.
      if (code >= 0x30 && code <= 0x39) { return true; }          // 0-9
      if (code >= 0x41 && code <= 0x5A) { return true; }          // A-Z
      if (code >= 0x61 && code <= 0x7A) { return true; }          // a-z
      if (code >= 0x3400 && code <= 0x9FFF) { return true; }      // CJK
      if (code >= 0x3040 && code <= 0x30FF) { return true; }      // kana
      if (code >= 0xAC00 && code <= 0xD7AF) { return true; }      // hangul
      if (code >= 0xFF10 && code <= 0xFF19) { return true; }      // fullwidth digits
      if (code >= 0xFF21 && code <= 0xFF3A) { return true; }      // fullwidth A-Z
      if (code >= 0xFF41 && code <= 0xFF5A) { return true; }      // fullwidth a-z
    }
    return false;
  }
}
