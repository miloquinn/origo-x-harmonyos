/** Quiet paper colours with contrasting ink, chosen consistently for each book. */
export class DefaultCoverStyle {
  readonly paper: string;
  readonly ink: string;
  readonly accent: string;

  constructor(paper: string, ink: string, accent: string) {
    this.paper = paper;
    this.ink = ink;
    this.accent = accent;
  }

  private static readonly styles: DefaultCoverStyle[] = [
    new DefaultCoverStyle('#E3EBEF', '#243C4B', '#688C9F'),
    new DefaultCoverStyle('#E7EBDD', '#354936', '#819570'),
    new DefaultCoverStyle('#EBE5F0', '#493C59', '#9785AC'),
    new DefaultCoverStyle('#F0E4DE', '#5B3E38', '#B28879'),
    new DefaultCoverStyle('#EFE9D9', '#51472F', '#AD9864'),
    new DefaultCoverStyle('#DFECE8', '#2D4C47', '#719C91')
  ];

  static forBook(title: string, author: string): DefaultCoverStyle {
    const identity: string = `${title.trim()}\n${author.trim()}`;
    let hash: number = 0;
    for (let index: number = 0; index < identity.length; index++) {
      hash = (Math.imul(hash, 31) + identity.charCodeAt(index)) >>> 0;
    }
    return DefaultCoverStyle.styles[hash % DefaultCoverStyle.styles.length];
  }
}
