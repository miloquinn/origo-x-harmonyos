export enum ReaderMode {
  Scroll = 'scroll',
  Horizontal = 'horizontalSlide',
  Cover = 'coverSlide'
}

export function readerMode(value: string): ReaderMode {
  if (value === ReaderMode.Horizontal) { return ReaderMode.Horizontal; }
  if (value === ReaderMode.Cover) { return ReaderMode.Cover; }
  return ReaderMode.Scroll;
}
