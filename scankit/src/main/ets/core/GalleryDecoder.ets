import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { detectBarcode, scanBarcode, scanCore } from '@kit.ScanKit';
import { QrCodeResult, WeChatQRKit } from '@devzeng/wechat_qrcode';
import {
  QrImageSource,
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

export interface GalleryDecodeOutcome {
  results: ScanCodeResult[];
  imageWidth: number;
  imageHeight: number;
  orientation: number;
}

interface ImageMetadata {
  width: number;
  height: number;
  orientation: number;
}

let temporaryImageCounter = 0;

export async function decodeImageUri(context: common.Context, uri: string,
                                     options: ResolvedScanKitOptions): Promise<ScanCodeResult[]> {
  const outcome = await decodeImageUriWithMetadata(context, uri, options);
  return outcome.results;
}

export async function decodeImageSourceWithMetadata(context: common.Context,
                                                     source: QrImageSource,
                                                     options: ResolvedScanKitOptions,
                                                     exhaustive: boolean = false): Promise<GalleryDecodeOutcome> {
  if (typeof source === 'string') {
    return decodeImageUriWithMetadata(context, source, options, exhaustive);
  }
  return decodePixelMapWithMetadata(context, source, options, exhaustive);
}

export async function decodeImageUriWithMetadata(context: common.Context, uri: string,
                                                 options: ResolvedScanKitOptions,
                                                 exhaustive: boolean = false): Promise<GalleryDecodeOutcome> {
  const metadata = await readImageMetadata(uri);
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

  if (!exhaustive && isQrOnly(options) && wechatResults.length > 0) {
    return {
      results: normalizeGalleryGeometry(wechatResults, metadata),
      imageWidth: metadata.width,
      imageHeight: metadata.height,
      orientation: metadata.orientation,
    };
  }

  let scanKitResults: ScanCodeResult[] = [];
  try {
    const results = await detectBarcode.decode({ uri: uri }, {
      scanTypes: toSystemScanTypes(options.formats),
      enableMultiMode: true,
      enableAlbum: false,
    });
    scanKitResults = mapScanKitResults(results, metadata, metadata.orientation === 1);
  } catch (error) {
    if (wechatResults.length === 0) {
      throw toScanKitError(error as Object, ScanErrorCode.INTERNAL,
        'Unable to decode the selected image.');
    }
    console.warn(`ScanKit image decoding failed after WeChat hit: ${String(error)}`);
  }
  const merged = mergeFrameCodes(wechatResults.concat(scanKitResults));
  return {
    results: normalizeGalleryGeometry(merged, metadata),
    imageWidth: metadata.width,
    imageHeight: metadata.height,
    orientation: metadata.orientation,
  };
}

async function decodePixelMapWithMetadata(context: common.Context, pixelMap: image.PixelMap,
                                           options: ResolvedScanKitOptions,
                                           exhaustive: boolean): Promise<GalleryDecodeOutcome> {
  const info = await pixelMap.getImageInfo();
  const metadata: ImageMetadata = {
    width: info.size.width,
    height: info.size.height,
    orientation: 1,
  };

  let wechatResults: ScanCodeResult[] = [];
  if (options.enableWechatQr && hasQrFormat(options)) {
    try {
      await WeChatQRKit.init(context);
      const qrResults = await WeChatQRKit.detectPixelMap(pixelMap);
      wechatResults = mapWechatResults(qrResults, metadata.width, metadata.height);
    } catch (error) {
      console.warn(`WeChat PixelMap decoding failed; ScanKit fallback: ${String(error)}`);
    }
  }

  if (!exhaustive && isQrOnly(options) && wechatResults.length > 0) {
    return {
      results: wechatResults,
      imageWidth: metadata.width,
      imageHeight: metadata.height,
      orientation: 1,
    };
  }

  let scanKitResults: ScanCodeResult[] = [];
  let temporaryPath: string | undefined = undefined;
  try {
    temporaryPath = await packPixelMapToCache(context, pixelMap);
    const systemOptions: ResolvedScanKitOptions = {
      formats: options.formats,
      multiMode: options.multiMode,
      autoSelectSingle: options.autoSelectSingle,
      enableWechatQr: false,
      showAlbum: options.showAlbum,
      showTorch: options.showTorch,
      showClose: options.showClose,
      vibrateOnSuccess: options.vibrateOnSuccess,
      title: options.title,
      hint: options.hint,
      accentColor: options.accentColor,
      scanMode: options.scanMode,
      autoZoom: options.autoZoom,
    };
    const systemOutcome = await decodeImageUriWithMetadata(context,
      fileUri.getUriFromPath(temporaryPath), systemOptions, true);
    scanKitResults = systemOutcome.results;
  } catch (error) {
    if (wechatResults.length === 0) {
      throw toScanKitError(error as Object, ScanErrorCode.INTERNAL,
        'Unable to decode the selected PixelMap.');
    }
    console.warn(`ScanKit PixelMap fallback failed after WeChat hit: ${String(error)}`);
  } finally {
    if (temporaryPath !== undefined) {
      try {
        fs.unlinkSync(temporaryPath);
      } catch (error) {
        console.warn(`Delete temporary PixelMap image failed: ${String(error)}`);
      }
    }
  }

  return {
    results: mergeFrameCodes(wechatResults.concat(scanKitResults)),
    imageWidth: metadata.width,
    imageHeight: metadata.height,
    orientation: 1,
  };
}

async function packPixelMapToCache(context: common.Context,
                                   pixelMap: image.PixelMap): Promise<string> {
  const path = `${context.cacheDir}/scankit_qr_${Date.now()}_${temporaryImageCounter++}.jpg`;
  let file: fs.File | undefined = undefined;
  let packer: image.ImagePacker | undefined = undefined;
  try {
    file = fs.openSync(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
    packer = image.createImagePacker();
    await packer.packToFile(pixelMap, file.fd, {
      format: 'image/jpeg',
      quality: 95,
    });
    fs.closeSync(file.fd);
    file = undefined;
    return path;
  } catch (error) {
    try {
      fs.unlinkSync(path);
    } catch (unlinkError) {
      // Ignore cleanup failure and rethrow the original packing error.
    }
    throw new Error(String(error));
  } finally {
    if (file !== undefined) {
      try {
        fs.closeSync(file.fd);
      } catch (error) {
        console.warn(`Close temporary image file failed: ${String(error)}`);
      }
    }
    if (packer !== undefined) {
      try {
        await packer.release();
      } catch (error) {
        console.warn(`Release image packer failed: ${String(error)}`);
      }
    }
  }
}

function normalizeGalleryGeometry(results: ScanCodeResult[],
                                  metadata: ImageMetadata): ScanCodeResult[] {
  if (metadata.orientation === 1) {
    return results;
  }
  // EXIF rotation behavior differs between ScanKit, WeChat and the Image
  // component. Do not risk misplaced markers; the caller offers a text list
  // for these results instead.
  return results.map((result: ScanCodeResult): ScanCodeResult => {
    return {
      value: result.value,
      format: result.format,
      scanType: result.scanType,
      source: result.source,
      rawBytes: result.rawBytes,
    };
  });
}

async function readImageMetadata(uri: string): Promise<ImageMetadata> {
  let file: fs.File | undefined;
  let source: image.ImageSource | undefined;
  try {
    file = fs.openSync(uri, fs.OpenMode.READ_ONLY);
    source = image.createImageSource(file.fd);
    const info = await source.getImageInfo(0);
    const orientation = await readOrientation(source);
    return {
      width: info.size.width,
      height: info.size.height,
      orientation: orientation,
    };
  } catch (error) {
    console.warn(`Read gallery image metadata failed: ${String(error)}`);
    return { width: 0, height: 0, orientation: 1 };
  } finally {
    if (source !== undefined) {
      try {
        await source.release();
      } catch (error) {
        console.warn(`Release metadata ImageSource failed: ${String(error)}`);
      }
    }
    if (file !== undefined) {
      try {
        fs.closeSync(file);
      } catch (error) {
        console.warn(`Close metadata file failed: ${String(error)}`);
      }
    }
  }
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

function mapScanKitResults(results: scanBarcode.ScanResult[], metadata: ImageMetadata,
                           includeGeometry: boolean): ScanCodeResult[] {
  const mapped: ScanCodeResult[] = [];
  for (const result of results) {
    if (result.originalValue.length === 0) {
      continue;
    }
    const corners = includeGeometry
      ? scanKitResultCorners(result, metadata.width, metadata.height)
      : undefined;
    mapped.push({
      value: result.originalValue,
      format: fromSystemScanType(result.scanType),
      scanType: result.scanType,
      source: 'scankit',
      center: corners !== undefined ? average(corners) : undefined,
      corners: corners,
      bounds: corners !== undefined ? bounds(corners) : undefined,
    });
  }
  return mapped;
}

function scanKitResultCorners(result: scanBarcode.ScanResult, width: number,
                              height: number): ScanPoint[] | undefined {
  if (width <= 0 || height <= 0) {
    return undefined;
  }
  if (result.cornerPoints !== undefined && result.cornerPoints.length >= 4) {
    const points: ScanPoint[] = [];
    for (const point of result.cornerPoints) {
      if (!Number.isFinite(point.x) || !Number.isFinite(point.y)) {
        return undefined;
      }
      points.push({ x: point.x / width, y: point.y / height });
    }
    return points;
  }
  const rect = result.scanCodeRect;
  if (rect === undefined) {
    return undefined;
  }
  if (!Number.isFinite(rect.left) || !Number.isFinite(rect.top) ||
      !Number.isFinite(rect.right) || !Number.isFinite(rect.bottom) ||
      rect.right <= rect.left || rect.bottom <= rect.top) {
    return undefined;
  }
  return [
    { x: rect.left / width, y: rect.top / height },
    { x: rect.right / width, y: rect.top / height },
    { x: rect.right / width, y: rect.bottom / height },
    { x: rect.left / width, y: rect.bottom / height },
  ];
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
