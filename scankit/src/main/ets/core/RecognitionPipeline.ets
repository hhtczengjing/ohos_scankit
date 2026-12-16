import { common } from '@kit.AbilityKit';
import { display } from '@kit.ArkUI';
import { detectBarcode, scanBarcode, scanCore } from '@kit.ScanKit';
import { QrCodeResult, WeChatQRKit } from '@devzeng/wechat_qrcode';
import {
  ResolvedScanKitOptions,
  ScanCodeResult,
  ScanFormat,
  ScanPoint,
  ScanRect,
} from '../api/types';
import { ScanErrorCode, toScanKitError } from '../api/errors';
import { fromSystemScanType, toSystemScanTypes } from './ScanFormatMapper';
import { CameraFrame } from './CameraFrameSource';
import { mergeFrameCodes } from './ResultMerger';
import {
  averagePoint,
  boundsFromPoints,
  centerFromRect,
  mapAnalysisPoint,
  mapAnalysisPoints,
  mapAnalysisRect,
  PreviewTransformConfig,
} from '../geometry/PreviewTransform';

export interface RecognitionOutcome {
  codes: ScanCodeResult[];
  /** Mapped preview-space candidate quads; only populated when no code was decoded. */
  candidates: ScanPoint[][];
  viewportWidth: number;
  viewportHeight: number;
}

export interface RecognitionStats {
  frameWidth: number;
  frameHeight: number;
  wechatCount: number;
  scankitCount: number;
  wechatElapsedMs: number;
  scankitElapsedMs: number;
  wechatState: string;
}

export class RecognitionPipeline {
  private context: common.Context;
  private options: ResolvedScanKitOptions;
  private wechatInitPromise?: Promise<void>;
  private wechatState: 'disabled' | 'loading' | 'ready' | 'failed' = 'disabled';
  private wechatFailureCount: number = 0;
  private lastStats?: RecognitionStats;

  constructor(context: common.Context, options: ResolvedScanKitOptions) {
    this.context = context;
    this.options = options;
    if (this.shouldUseWechat()) {
      this.prepareWechat();
    }
  }

  getStats(): RecognitionStats | undefined {
    return this.lastStats;
  }

  async recognize(frame: CameraFrame, viewportWidth: number, viewportHeight: number,
                  cameraOrientation: number): Promise<RecognitionOutcome> {
    let rotation = 0;
    try {
      rotation = display.getDefaultDisplaySync().rotation;
    } catch (error) {
      rotation = 0;
    }
    const transform: PreviewTransformConfig = {
      frameWidth: frame.width,
      frameHeight: frame.height,
      viewportWidth: viewportWidth,
      viewportHeight: viewportHeight,
      cameraOrientation: cameraOrientation,
      displayRotation: rotation,
      mirrored: false,
    };

    const startedAt = Date.now();
    let wechatResults: ScanCodeResult[] = [];
    let wechatCandidates: ScanPoint[][] = [];
    let wechatElapsed = 0;
    if (this.shouldUseWechat() && this.wechatState !== 'failed') {
      const wechatStarted = Date.now();
      try {
        await this.wechatInitPromise;
        const outcome = await WeChatQRKit.detectFrameWithCandidates({
          data: frame.buffer,
          width: frame.width,
          height: frame.height,
          format: 'GRAY_8',
          stride: frame.width,
        });
        wechatResults = this.mapWechatResults(outcome.results, transform);
        wechatCandidates = outcome.candidates;
        this.wechatFailureCount = 0;
      } catch (error) {
        this.wechatFailureCount++;
        console.warn(`WeChat QR recognition failed (${this.wechatFailureCount}): ${String(error)}`);
        if (this.wechatFailureCount >= 5) {
          this.wechatState = 'failed';
        }
      }
      wechatElapsed = Date.now() - wechatStarted;
    }

    const scanKitStarted = Date.now();
    let scanKitResults: ScanCodeResult[] = [];
    const qrOnly = this.isQrOnlyFormat();
    const canSkipScanKit = qrOnly && wechatResults.length > 0;
    if (!canSkipScanKit) {
      try {
        const detectResult = await detectBarcode.decodeImage({
          byteBuffer: frame.buffer,
          width: frame.width,
          height: frame.height,
          format: detectBarcode.ImageFormat.NV21,
        }, {
          scanTypes: toSystemScanTypes(this.options.formats),
          enableMultiMode: true,
          enableAlbum: false,
        });
        scanKitResults = this.mapScanKitResults(detectResult.scanResults, transform);
      } catch (error) {
        if (wechatResults.length === 0) {
          console.error(`ScanKit frame recognition failed: ${String(error)}`);
          throw toScanKitError(error as Object, ScanErrorCode.INTERNAL,
            'Barcode recognition failed.');
        }
        console.warn(`ScanKit recognition failed after WeChat hit: ${String(error)}`);
      }
    }
    const scanKitElapsed = Date.now() - scanKitStarted;
    const merged = mergeFrameCodes(wechatResults.concat(scanKitResults));
    this.lastStats = {
      frameWidth: frame.width,
      frameHeight: frame.height,
      wechatCount: wechatResults.length,
      scankitCount: scanKitResults.length,
      wechatElapsedMs: wechatElapsed,
      scankitElapsedMs: scanKitElapsed,
      wechatState: this.wechatState,
    };
    if (merged.length > 0) {
      console.info(`Scan recognition: ${merged.length} codes in ${Date.now() - startedAt}ms; ` +
        `wechat=${wechatResults.length}, scankit=${scanKitResults.length}`);
    }
    const candidates: ScanPoint[][] = [];
    if (merged.length === 0) {
      for (const quad of wechatCandidates) {
        candidates.push(mapAnalysisPoints(quad, transform));
      }
    }
    return {
      codes: merged,
      candidates: candidates,
      viewportWidth: viewportWidth,
      viewportHeight: viewportHeight,
    };
  }

  private prepareWechat(): void {
    this.wechatState = 'loading';
    this.wechatInitPromise = WeChatQRKit.init(this.context).then(() => {
      this.wechatState = 'ready';
      console.info('WeChat QR engine is ready.');
    }).catch((error: Object) => {
      this.wechatState = 'failed';
      console.warn(`WeChat QR initialization failed; ScanKit fallback enabled: ${String(error)}`);
    });
  }

  private shouldUseWechat(): boolean {
    if (!this.options.enableWechatQr) {
      return false;
    }
    for (const format of this.options.formats) {
      if (format === ScanFormat.ALL || format === ScanFormat.QR_CODE ||
          format === ScanFormat.TWO_D) {
        return true;
      }
    }
    return false;
  }

  private isQrOnlyFormat(): boolean {
    return this.options.formats.length === 1 && this.options.formats[0] === ScanFormat.QR_CODE;
  }

  private mapWechatResults(results: QrCodeResult[],
                           transform: PreviewTransformConfig): ScanCodeResult[] {
    const mapped: ScanCodeResult[] = [];
    for (const result of results) {
      const rawPoints: ScanPoint[] = [];
      for (const point of result.points) {
        rawPoints.push({ x: point.x, y: point.y });
      }
      const corners = mapAnalysisPoints(rawPoints, transform);
      let center: ScanPoint | undefined;
      if (result.center !== null) {
        center = mapAnalysisPoint({ x: result.center.x, y: result.center.y }, transform);
      } else {
        center = averagePoint(corners);
      }
      if (center === undefined) {
        center = averagePoint(corners);
      }
      mapped.push({
        value: result.text,
        format: ScanFormat.QR_CODE,
        scanType: scanCore.ScanType.QR_CODE,
        source: 'wechat',
        rawBytes: result.rawText,
        center: center,
        corners: corners.length > 0 ? corners : undefined,
        bounds: boundsFromPoints(corners),
      });
    }
    return mapped;
  }

  private mapScanKitResults(results: scanBarcode.ScanResult[],
                            transform: PreviewTransformConfig): ScanCodeResult[] {
    const mapped: ScanCodeResult[] = [];
    for (const result of results) {
      if (result.originalValue.length === 0) {
        continue;
      }
      let corners: ScanPoint[] = [];
      if (result.cornerPoints !== undefined && result.cornerPoints.length > 0) {
        const rawPoints: ScanPoint[] = [];
        for (const point of result.cornerPoints) {
          rawPoints.push({ x: point.x, y: point.y });
        }
        corners = mapAnalysisPoints(rawPoints, transform);
      }

      let bounds = boundsFromPoints(corners);
      let center = averagePoint(corners);
      if (result.scanCodeRect !== undefined) {
        const rect: ScanRect = {
          left: result.scanCodeRect.left,
          top: result.scanCodeRect.top,
          right: result.scanCodeRect.right,
          bottom: result.scanCodeRect.bottom,
        };
        const mappedRect = mapAnalysisRect(rect, transform);
        if (bounds === undefined) {
          bounds = mappedRect;
        }
        if (center === undefined) {
          center = centerFromRect(mappedRect);
        }
      }
      mapped.push({
        value: result.originalValue,
        format: fromSystemScanType(result.scanType),
        scanType: result.scanType,
        source: 'scankit',
        center: center,
        corners: corners.length > 0 ? corners : undefined,
        bounds: bounds,
      });
    }
    return mapped;
  }
}
