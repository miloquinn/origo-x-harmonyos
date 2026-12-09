import { Palette } from '../../theme/Tokens';

export interface ConfirmOptions {
  title: string;
  message: string;
  confirmText?: string;
  cancelText?: string;
  destructive?: boolean;
}

/**
 * Unified confirmation dialog wrapper replacing ad-hoc showDialog/AlertDialog calls across pages.
 */
export class AppConfirm {
  static async ask(uiContext: UIContext, options: ConfirmOptions): Promise<boolean> {
    try {
      const result = await uiContext.getPromptAction().showDialog({
        title: options.title,
        message: options.message,
        buttons: [
          { text: options.cancelText ?? '取消', color: Palette.textSecondary },
          {
            text: options.confirmText ?? '确定',
            color: options.destructive ? Palette.warning : Palette.accent
          }
        ]
      });
      return result.index === 1;
    } catch (_) {
      return false;
    }
  }
}
