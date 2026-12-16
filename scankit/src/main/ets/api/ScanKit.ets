import { common } from '@kit.AbilityKit';
import { ComponentContent } from '@kit.ArkUI';
import { promptAction } from '@kit.ArkUI';
import { window } from '@kit.ArkUI';
import {
  resolveScanKitOptions,
  ScanCodeResult,
  ScanKitOptions,
} from './types';
import { ScanErrorCode, ScanKitError, toScanKitError } from './errors';
import { decodeImageUri, pickImageUri } from '../core/GalleryDecoder';
import { scanModalBuilder, ScanModalParams } from '../ui/ScanModal';

export class ScanKit {
  private static opening: boolean = false;

  static isOpen(): boolean {
    return ScanKit.opening;
  }

  /**
   * Opens the full-screen scanner and resolves with the selected code.
   * User cancellation resolves to null; camera/context errors reject.
   */
  static async open(context: common.Context,
                    options?: ScanKitOptions): Promise<ScanCodeResult | null> {
    if (ScanKit.opening) {
      throw new ScanKitError(ScanErrorCode.ALREADY_OPEN,
        'Another ScanKit session is already open.');
    }
    ScanKit.opening = true;

    let currentWindow: window.Window;
    try {
      currentWindow = await window.getLastWindow(context);
    } catch (error) {
      ScanKit.opening = false;
      throw new ScanKitError(ScanErrorCode.INVALID_CONTEXT,
        'ScanKit.open requires a UIAbilityContext with a visible window.');
    }
    const uiContext = currentWindow.getUIContext();
    const prompt = uiContext.getPromptAction();

    return new Promise<ScanCodeResult | null>((resolve, reject) => {
      let settled = false;
      let content: ComponentContent<ScanModalParams> | undefined = undefined;
      let contentDisposed = false;

      const disposeContent = (): void => {
        if (content === undefined || contentDisposed) {
          return;
        }
        contentDisposed = true;
        try {
          content.dispose();
        } catch (error) {
          console.warn(`Dispose scan dialog content failed: ${String(error)}`);
        }
      };

      const finish = (result: ScanCodeResult | null): void => {
        if (settled) {
          return;
        }
        settled = true;
        if (content === undefined) {
          ScanKit.opening = false;
          resolve(result);
          return;
        }
        prompt.closeCustomDialog(content).then(() => {
          disposeContent();
          ScanKit.opening = false;
          resolve(result);
        }).catch((error: Object) => {
          console.warn(`Close scan dialog failed: ${String(error)}`);
          disposeContent();
          ScanKit.opening = false;
          resolve(result);
        });
      };

      const windowRect = currentWindow.getWindowProperties().windowRect;
      const params: ScanModalParams = {
        context: context,
        options: options,
        widthVp: uiContext.px2vp(windowRect.width),
        heightVp: uiContext.px2vp(windowRect.height),
        onFinish: finish,
        onScanError: (error: Object): void => {
          console.error(`ScanKit session error: ${String(error)}`);
        },
      };
      content = new ComponentContent<ScanModalParams>(uiContext,
        wrapBuilder(scanModalBuilder), params);

      const dialogOptions: promptAction.BaseDialogOptions = {
        isModal: true,
        autoCancel: false,
        alignment: DialogAlignment.Center,
        maskColor: Color.Black,
        onWillDismiss: (action: DismissDialogAction): void => {
          if (!settled) {
            settled = true;
            ScanKit.opening = false;
            action.dismiss();
            disposeContent();
            resolve(null);
          } else {
            action.dismiss();
          }
        },
        onDidDisappear: (): void => {
          if (!settled) {
            settled = true;
            ScanKit.opening = false;
            disposeContent();
            resolve(null);
          }
        },
      };

      prompt.openCustomDialog(content, dialogOptions).then(() => {
        console.info('ScanKit dialog opened.');
      }).catch((error: Object) => {
        if (!settled) {
          settled = true;
          ScanKit.opening = false;
          disposeContent();
          reject(toScanKitError(error, ScanErrorCode.INTERNAL,
            'Unable to open the scanner.'));
        }
      });
    });
  }

  /** Decodes a selected local image URI. */
  static async scanImage(context: common.Context, uri: string,
                         options?: ScanKitOptions): Promise<ScanCodeResult[]> {
    if (uri.length === 0) {
      throw new ScanKitError(ScanErrorCode.INVALID_ARGUMENT, 'Image URI cannot be empty.');
    }
    return decodeImageUri(context, uri, resolveScanKitOptions(options));
  }

  /** Opens the system photo picker and decodes the selected image; cancellation returns []. */
  static async scanGallery(context: common.Context,
                           options?: ScanKitOptions): Promise<ScanCodeResult[]> {
    const uri = await pickImageUri();
    if (uri === undefined) {
      return [];
    }
    return ScanKit.scanImage(context, uri, options);
  }
}
