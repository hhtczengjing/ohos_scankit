import { common } from '@kit.AbilityKit';
import { ComponentContent } from '@kit.ArkUI';
import { promptAction } from '@kit.ArkUI';
import { window } from '@kit.ArkUI';
import {
  QrImageOptions,
  QrImageRecognitionOutcome,
  QrImageRecognizeOptions,
  QrImageSource,
  ResolvedScanKitOptions,
  mergeScanKitOptions,
  resolveScanKitOptions,
  ScanCodeResult,
  ScanFormat,
  ScanKitOptions,
} from './types';
import { ScanErrorCode, ScanKitError, toScanKitError } from './errors';
import {
  decodeImageSourceWithMetadata,
  decodeImageUri,
  GalleryDecodeOutcome,
  pickImageUri,
} from '../core/GalleryDecoder';
import { scanModalBuilder, ScanModalParams } from '../ui/ScanModal';
import { imageChoiceModalBuilder, ImageChoiceModalParams } from '../ui/ImageChoiceModal';

export class ScanKit {
  private static opening: boolean = false;
  private static defaultOptions: ScanKitOptions = {};

  static isOpen(): boolean {
    return ScanKit.opening;
  }

  /**
   * Sets process-wide defaults for ScanKit static scan methods. Per-call
   * options override these values. Built-in defaults apply when absent.
   */
  static setDefaultOptions(options: ScanKitOptions): void {
    ScanKit.defaultOptions = options;
  }

  private static resolveOptions(options?: ScanKitOptions): ResolvedScanKitOptions {
    return resolveScanKitOptions(mergeScanKitOptions(ScanKit.defaultOptions, options));
  }

  private static resolveQrImageOptions(options?: QrImageOptions): ResolvedScanKitOptions {
    const merged = mergeScanKitOptions(ScanKit.defaultOptions, options);
    merged.formats = [ScanFormat.QR_CODE];
    if (merged.title === undefined) {
      merged.title = '选择二维码';
    }
    return resolveScanKitOptions(merged);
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
    const resolvedOptions = ScanKit.resolveOptions(options);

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
        options: resolvedOptions,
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

  /** Returns whether a local URI or caller-owned PixelMap contains a QR code. */
  static async hasQrCode(context: common.Context, source: QrImageSource,
                         options?: QrImageOptions): Promise<boolean> {
    ScanKit.validateQrImageSource(source);
    const resolved = ScanKit.resolveQrImageOptions(options);
    const decoded = await decodeImageSourceWithMetadata(context, source, resolved, false);
    return decoded.results.length > 0;
  }

  /**
   * Recognizes a QR image. One result returns directly; multiple results open
   * an image marker chooser; zero results or cancellation returns a status.
   */
  static async recognizeQrCode(context: common.Context, source: QrImageSource,
                               options?: QrImageRecognizeOptions): Promise<QrImageRecognitionOutcome> {
    ScanKit.validateQrImageSource(source);
    if (ScanKit.opening) {
      throw new ScanKitError(ScanErrorCode.ALREADY_OPEN,
        'Another ScanKit session is already open.');
    }
    ScanKit.opening = true;
    try {
      const resolved = ScanKit.resolveQrImageOptions(options);
      const decoded = await decodeImageSourceWithMetadata(context, source, resolved, true);
      if (decoded.results.length === 0) {
        return { status: 'none' };
      }
      if (decoded.results.length === 1) {
        return { status: 'selected', result: decoded.results[0] };
      }
      const selected = await ScanKit.showImageChoice(context, source, decoded, resolved);
      if (selected === null) {
        return { status: 'canceled' };
      }
      return { status: 'selected', result: selected };
    } finally {
      ScanKit.opening = false;
    }
  }

  /** Decodes a selected local image URI. */
  static async scanImage(context: common.Context, uri: string,
                         options?: ScanKitOptions): Promise<ScanCodeResult[]> {
    if (uri.length === 0) {
      throw new ScanKitError(ScanErrorCode.INVALID_ARGUMENT, 'Image URI cannot be empty.');
    }
    return decodeImageUri(context, uri, ScanKit.resolveOptions(options));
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

  private static validateQrImageSource(source: QrImageSource): void {
    if (typeof source === 'string') {
      const value = source.trim().toLowerCase();
      if (value.length === 0) {
        throw new ScanKitError(ScanErrorCode.INVALID_ARGUMENT, 'Image URI cannot be empty.');
      }
      if (value.startsWith('http://') || value.startsWith('https://')) {
        throw new ScanKitError(ScanErrorCode.INVALID_ARGUMENT,
          'Network image URLs are not supported; download the image to a local URI first.');
      }
      return;
    }
    if (source === undefined || source === null) {
      throw new ScanKitError(ScanErrorCode.INVALID_ARGUMENT, 'PixelMap source is required.');
    }
  }

  private static async showImageChoice(context: common.Context, source: QrImageSource,
                                       decoded: GalleryDecodeOutcome,
                                       options: ResolvedScanKitOptions): Promise<ScanCodeResult | null> {
    let currentWindow: window.Window;
    try {
      currentWindow = await window.getLastWindow(context);
    } catch (error) {
      throw new ScanKitError(ScanErrorCode.INVALID_CONTEXT,
        'Image selection requires a UIAbilityContext with a visible window.');
    }
    const uiContext = currentWindow.getUIContext();
    const prompt = uiContext.getPromptAction();
    const windowRect = currentWindow.getWindowProperties().windowRect;

    return new Promise<ScanCodeResult | null>((resolve, reject) => {
      let settled = false;
      let content: ComponentContent<ImageChoiceModalParams> | undefined = undefined;
      let disposed = false;

      const disposeContent = (): void => {
        if (content === undefined || disposed) {
          return;
        }
        disposed = true;
        try {
          content.dispose();
        } catch (error) {
          console.warn(`Dispose image choice content failed: ${String(error)}`);
        }
      };

      const finish = (result: ScanCodeResult | null): void => {
        if (settled) {
          return;
        }
        settled = true;
        if (content === undefined) {
          disposeContent();
          resolve(result);
          return;
        }
        prompt.closeCustomDialog(content).then(() => {
          disposeContent();
          resolve(result);
        }).catch((error: Object) => {
          console.warn(`Close image choice dialog failed: ${String(error)}`);
          disposeContent();
          resolve(result);
        });
      };

      const params: ImageChoiceModalParams = {
        context: context,
        sourceUri: typeof source === 'string' ? source : '',
        sourcePixelMap: typeof source === 'string' ? undefined : source,
        results: decoded.results,
        imageWidth: decoded.imageWidth,
        imageHeight: decoded.imageHeight,
        orientation: decoded.orientation,
        title: options.title,
        accentColor: options.accentColor,
        widthVp: uiContext.px2vp(windowRect.width),
        heightVp: uiContext.px2vp(windowRect.height),
        onFinish: finish,
      };

      try {
        content = new ComponentContent<ImageChoiceModalParams>(uiContext,
          wrapBuilder(imageChoiceModalBuilder), params);
      } catch (error) {
        reject(toScanKitError(error as Object, ScanErrorCode.INTERNAL,
          'Unable to create the image selection page.'));
        return;
      }

      const dialogOptions: promptAction.BaseDialogOptions = {
        isModal: true,
        autoCancel: false,
        alignment: DialogAlignment.Center,
        maskColor: Color.Black,
        onWillDismiss: (action: DismissDialogAction): void => {
          action.dismiss();
          if (!settled) {
            settled = true;
            disposeContent();
            resolve(null);
          }
        },
        onDidDisappear: (): void => {
          if (!settled) {
            settled = true;
            disposeContent();
            resolve(null);
          }
        },
      };

      prompt.openCustomDialog(content, dialogOptions).catch((error: Object) => {
        if (!settled) {
          settled = true;
          disposeContent();
          reject(toScanKitError(error, ScanErrorCode.INTERNAL,
            'Unable to open the image selection page.'));
        }
      });
    });
  }
}
