import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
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
import { mergeFrameCodes } from './ResultMerger';

export async function pickImageUri(): Promise<string | undefined> {
  const options: photoAccessHelper.PhotoSelectOptions = {
    MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,
    maxSelectNumber: 1,
    isPhotoTakingSupported: false,
    isEditSupported: false,
  };
  const result = await new photoAccessHelper.PhotoViewPicker().select(options);
  if (result.photoUris.length === 0) {
    return undefined;
  }
  return result.photoUris[0];
}

export async function decodeImageUri(context: common.Context, uri: string,
                                     options: ResolvedScanKitOptions): Promise<ScanCodeResult[]> {
  const shouldUseWechat = options.enableWechatQr && hasQrFormat(options);
  let wechatResults: ScanCodeResult[] = [];
  if (shouldUseWechat) {
    try {
      await WeChatQRKit.init(context);
      wechatResults = await decodeWithWechat(uri);
    } catch (error) {
      console.warn(`WeChat image decoding failed; ScanKit fallback: ${String(error)}`);
    }
  }

  if (isQrOnly(options) && wechatResults.length > 0) {
    return wechatResults;
  }

  let scanKitResults: ScanCodeResult[] = [];
  try {
    const results = await detectBarcode.decode({ uri: uri }, {
      scanTypes: toSystemScanTypes(options.formats),
      enableMultiMode: true,
      enableAlbum: false,
    });
    scanKitResults = mapScanKitResults(results);
  } catch (error) {
    if (wechatResults.length === 0) {
      throw toScanKitError(error as Object, ScanErrorCode.INTERNAL,
        'Unable to decode the selected image.');
    }
    console.warn(`ScanKit image decoding failed after WeChat hit: ${String(error)}`);
  }
  return mergeFrameCodes(wechatResults.concat(scanKitResults));
}

function hasQrFormat(options: ResolvedScanKitOptions): boolean {
  for (const format of options.formats) {
    if (format === ScanFormat.ALL || format === ScanFormat.QR_CODE ||
        format === ScanFormat.TWO_D) {
      return true;
    }
  }
  return false;
}

function isQrOnly(options: ResolvedScanKitOptions): boolean {
  return options.formats.length === 1 && options.formats[0] === ScanFormat.QR_CODE;
}

async function decodeWithWechat(uri: string): Promise<ScanCodeResult[]> {
  let file: fs.File | undefined;
  let source: image.ImageSource | undefined;
  let pixelMap: image.PixelMap | undefined;
  try {
    file = fs.openSync(uri, fs.OpenMode.READ_ONLY);
    source = image.createImageSource(file.fd);
    const orientation = await readOrientation(source);
    pixelMap = await source.createPixelMap({
      desiredPixelFormat: image.PixelMapFormat.RGBA_8888,
    });
    if (orientation === 3) {
      await pixelMap.rotate(180);
    } else if (orientation === 6) {
      await pixelMap.rotate(90);
    } else if (orientation === 8) {
      await pixelMap.rotate(270);
    }

    const info = await pixelMap.getImageInfo();
    const results = await WeChatQRKit.detectPixelMap(pixelMap);
    return mapWechatResults(results, info.size.width, info.size.height);
  } finally {
    if (pixelMap !== undefined) {
      try {
        await pixelMap.release();
      } catch (error) {
        console.warn(`Release gallery PixelMap failed: ${String(error)}`);
      }
    }
    if (source !== undefined) {
      try {
        await source.release();
      } catch (error) {
        console.warn(`Release gallery ImageSource failed: ${String(error)}`);
      }
    }
    if (file !== undefined) {
      try {
        fs.closeSync(file);
      } catch (error) {
        console.warn(`Close gallery file failed: ${String(error)}`);
      }
    }
  }
}

async function readOrientation(source: image.ImageSource): Promise<number> {
  try {
    const value = await source.getImageProperty(image.PropertyKey.ORIENTATION);
    const orientation = Number.parseInt(value, 10);
    return Number.isFinite(orientation) ? orientation : 1;
  } catch (error) {
    return 1;
  }
}

function mapWechatResults(results: QrCodeResult[], width: number,
                          height: number): ScanCodeResult[] {
  const mapped: ScanCodeResult[] = [];
  for (const result of results) {
    const corners: ScanPoint[] = [];
    for (const point of result.points) {
      if (width > 0 && height > 0) {
        corners.push({ x: point.x / width, y: point.y / height });
      }
    }
    let center: ScanPoint | undefined;
    if (result.center !== null && width > 0 && height > 0) {
      center = { x: result.center.x / width, y: result.center.y / height };
    } else if (corners.length > 0) {
      center = average(corners);
    }
    mapped.push({
      value: result.text,
      format: ScanFormat.QR_CODE,
      scanType: scanCore.ScanType.QR_CODE,
      source: 'wechat',
      rawBytes: result.rawText,
      center: center,
      corners: corners.length > 0 ? corners : undefined,
      bounds: bounds(corners),
    });
  }
  return mapped;
}

function mapScanKitResults(results: scanBarcode.ScanResult[]): ScanCodeResult[] {
  const mapped: ScanCodeResult[] = [];
  for (const result of results) {
    if (result.originalValue.length === 0) {
      continue;
    }
    // ScanKit's image-result rectangle uses source-image coordinates and its
    // orientation behavior differs by source. Omit geometry rather than expose
    // incorrect normalized positions.
    mapped.push({
      value: result.originalValue,
      format: fromSystemScanType(result.scanType),
      scanType: result.scanType,
      source: 'scankit',
    });
  }
  return mapped;
}

function average(points: ScanPoint[]): ScanPoint | undefined {
  if (points.length === 0) {
    return undefined;
  }
  let x = 0;
  let y = 0;
  for (const point of points) {
    x += point.x;
    y += point.y;
  }
  return { x: x / points.length, y: y / points.length };
}

function bounds(points: ScanPoint[]): ScanRect | undefined {
  if (points.length === 0) {
    return undefined;
  }
  let left = points[0].x;
  let right = points[0].x;
  let top = points[0].y;
  let bottom = points[0].y;
  for (const point of points) {
    left = Math.min(left, point.x);
    right = Math.max(right, point.x);
    top = Math.min(top, point.y);
    bottom = Math.max(bottom, point.y);
  }
  return { left, top, right, bottom };
}
