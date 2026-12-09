import { HdsSnackBar, SnackBarIconType, SnackBarOperationType } from '@kit.UIDesignKit';
import { Palette } from '../../theme/Tokens';

/**
 * Unified transient feedback helper: plain toast via promptAction, and undoable actions via HdsSnackBar
 * with automatic promptAction fallback if UIDesignKit snackbar is unavailable.
 */
export class AppFeedback {
  static show(uiContext: UIContext, message: string, duration: number = 2000): void {
    if (!message) { return; }
    try {
      uiContext.getPromptAction().showToast({ message, duration });
    } catch (_) {
      // Ignore if UI context is tearing down.
    }
  }

  static showAction(uiContext: UIContext, message: string, actionLabel: string,
    onAction: () => void, duration: number = 4000): void {
    if (!message) { return; }
    try {
      const snackBar = new HdsSnackBar(uiContext);
      snackBar.show(
        {
          icon: $r('sys.symbol.checkmark_circle'),
          iconType: SnackBarIconType.SMALL
        },
        {
          title: message
        },
        {
          operationType: SnackBarOperationType.TEXT_WITH_CLOSE,
          content: actionLabel,
          onContentClick: () => {
            try { snackBar.dismiss(); } catch (_) {}
            onAction();
          }
        },
        {
          duration
        }
      );
    } catch (_) {
      AppFeedback.show(uiContext, message, Math.min(duration, 2500));
    }
  }

  static showColorAccent(): ResourceColor {
    return Palette.accent;
  }
}
