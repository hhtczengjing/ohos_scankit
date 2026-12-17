import { scanCore } from '@kit.ScanKit';

/**
 * Formats accepted by the scanner. Use ALL for the formats supported by ScanKit.
 */
export enum ScanFormat {
  UNKNOWN = -1,
  ALL = 0,
  QR_CODE = 1,
  AZTEC = 2,
  CODABAR = 3,
  CODE_39 = 4,
  CODE_93 = 5,
  CODE_128 = 6,
  DATA_MATRIX = 7,
  EAN_8 = 8,
  EAN_13 = 9,
  ITF_14 = 10,
  PDF_417 = 11,
  UPC_A = 12,
  UPC_E = 13,
  MULTIFUNCTIONAL = 14,
  ONE_D = 100,
  TWO_D = 101,
}

export type ScanEngineSource = 'wechat' | 'scankit';

/** Camera scanning visual style. */
export type ScanMode = 'frame' | 'fullScreen';

/** Normalized coordinates in the visible preview. Both axes are usually in [0, 1]. */
export interface ScanPoint {
  x: number;
  y: number;
}

export interface ScanRect {
  left: number;
  top: number;
  right: number;
  bottom: number;
}

export interface ScanCodeResult {
  /** Decoded text. */
  value: string;
  format: ScanFormat;
  /** Original ScanKit numeric type, useful for formats not represented by ScanFormat. */
  scanType: scanCore.ScanType;
  source: ScanEngineSource;
  /** Original bytes when the result was decoded by the WeChat engine. */
  rawBytes?: Uint8Array;
  /** Normalized center of the code in the visible preview. */
  center?: ScanPoint;
  /** Normalized corners in the visible preview. */
  corners?: ScanPoint[];
  /** Normalized bounding rectangle in the visible preview. */
  bounds?: ScanRect;
}

export interface ScanKitOptions {
  /** Defaults to [ScanFormat.ALL]. */
  formats?: ScanFormat[];
  /** Detect several codes and let the user choose. Defaults to true. */
  multiMode?: boolean;
  /** Return automatically when exactly one stable code is found. Defaults to true. */
  autoSelectSingle?: boolean;
  /** Use WeChat QR detection before ScanKit. Defaults to true. */
  enableWechatQr?: boolean;
  showAlbum?: boolean;
  showTorch?: boolean;
  showClose?: boolean;
  /** Vibrate when a code is selected. Requires ohos.permission.VIBRATE in the host HAP. */
  vibrateOnSuccess?: boolean;
  title?: string;
  hint?: string;
  /** Theme color for scan line/corners, selection markers and active actions. */
  accentColor?: string;
  /** Camera scan UI. Defaults to 'fullScreen'; 'frame' keeps the dimmed scan frame. */
  scanMode?: ScanMode;
  /** Zoom toward unresolved WeChat QR candidates. Defaults to true. Camera only. */
  autoZoom?: boolean;
}

export interface ResolvedScanKitOptions {
  formats: ScanFormat[];
  multiMode: boolean;
  autoSelectSingle: boolean;
  enableWechatQr: boolean;
  showAlbum: boolean;
  showTorch: boolean;
  showClose: boolean;
  vibrateOnSuccess: boolean;
  title: string;
  hint: string;
  accentColor: string;
  scanMode: ScanMode;
  autoZoom: boolean;
}

export interface ScanKitViewCallbacks {
  onResult?: (result: ScanCodeResult) => void;
  onResultsChange?: (results: ScanCodeResult[]) => void;
  onCancel?: () => void;
  onError?: (error: Object) => void;
}

export function resolveScanKitOptions(options?: ScanKitOptions): ResolvedScanKitOptions {
  const formats = options?.formats !== undefined && options.formats.length > 0
    ? options.formats.slice()
    : [ScanFormat.ALL];
  return {
    formats: formats,
    multiMode: options?.multiMode ?? true,
    autoSelectSingle: options?.autoSelectSingle ?? true,
    enableWechatQr: options?.enableWechatQr ?? true,
    showAlbum: options?.showAlbum ?? true,
    showTorch: options?.showTorch ?? true,
    showClose: options?.showClose ?? true,
    vibrateOnSuccess: options?.vibrateOnSuccess ?? true,
    title: options?.title ?? '扫一扫',
    hint: options?.hint ?? '将二维码 / 条码放入框内',
    accentColor: options?.accentColor ?? '#07C160',
    scanMode: options?.scanMode ?? 'fullScreen',
    autoZoom: options?.autoZoom ?? true,
  };
}
