import { ReadingNote } from '../../../core/reading/ReadingNoteModels';
import { AppRouter, RouteName } from '../../../core/router/AppRouter';
import { Palette, Size, Spacing, Type } from '../../../core/theme/Tokens';
import { SettingsGroup } from '../../../core/widgets/list/SettingsGroup';

@ComponentV2
export struct NoteReviewCard {
  @Param @Require note: ReadingNote;
  @Param canCycle: boolean = false;
  @Event onCycle: () => void = () => {};

  private quoteText(): string {
    return this.note.excerpt.trim() || this.note.note.trim();
  }

  build() {
    SettingsGroup({ cardPadding: Spacing.lg }) {
      Column({ space: Spacing.md }) {
        Row({ space: Spacing.sm }) {
          SymbolGlyph($r('sys.symbol.doc_text'))
            .fontSize(Size.smallIcon)
            .fontColor([Palette.accent])
          Text('书摘回顾')
            .fontSize(Type.label)
            .fontWeight(FontWeight.Medium)
            .fontColor(Palette.textSecondary)
            .layoutWeight(1)
          if (this.canCycle) {
            Button('换一条')
              .buttonStyle(ButtonStyleMode.TEXTUAL)
              .controlSize(ControlSize.SMALL)
              .fontColor(Palette.accent)
              .id('homeCycleNoteButton')
              .onClick(() => this.onCycle())
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Button({ type: ButtonType.Normal, stateEffect: true }) {
          Column({ space: Spacing.sm }) {
            Text(this.quoteText())
              .fontSize(Type.body)
              .lineHeight(24)
              .fontColor(Palette.textPrimary)
              .maxLines(4)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
              .textAlign(TextAlign.Start)

            if (this.note.note.trim() && this.note.excerpt.trim()) {
              Text(this.note.note.trim())
                .fontSize(Type.label)
                .fontColor(Palette.textSecondary)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
                .textAlign(TextAlign.Start)
            }

            Text(this.note.chapter ? `${this.note.bookTitle} · ${this.note.chapter}` : this.note.bookTitle)
              .fontSize(Type.caption)
              .fontColor(Palette.textTertiary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
              .textAlign(TextAlign.Start)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .backgroundColor(Palette.transparent)
        .id('homeReviewNoteCard')
        .onClick(() => {
          if (this.note.bookId) {
            AppRouter.push(RouteName.reader, this.note.bookId);
          } else {
            AppRouter.push(RouteName.notesCenter);
          }
        })
      }
      .width('100%')
    }
  }
}
