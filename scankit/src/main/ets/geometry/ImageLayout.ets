import { ScanPoint } from '../api/types';

export interface ImageContainLayout {
  /** Offset of the displayed image inside the viewport. */
  offsetX: number;
  offsetY: number;
  /** Displayed image size in viewport units. */
  width: number;
  height: number;
  scale: number;
}

/**
 * Computes the rect of an ImageFit.Contain rendering. Input dimensions may be
 * image pixels and viewport dimensions may be vp; only ratios matter, but the
 * returned offsets and sizes use viewport units.
 */
export function calculateContainLayout(imageWidth: number, imageHeight: number,
                                       viewportWidth: number,
                                       viewportHeight: number): ImageContainLayout | undefined {
  if (!Number.isFinite(imageWidth) || !Number.isFinite(imageHeight) ||
      !Number.isFinite(viewportWidth) || !Number.isFinite(viewportHeight) ||
      imageWidth <= 0 || imageHeight <= 0 || viewportWidth <= 0 || viewportHeight <= 0) {
    return undefined;
  }
  const scale = Math.min(viewportWidth / imageWidth, viewportHeight / imageHeight);
  const width = imageWidth * scale;
  const height = imageHeight * scale;
  return {
    offsetX: (viewportWidth - width) / 2,
    offsetY: (viewportHeight - height) / 2,
    width: width,
    height: height,
    scale: scale,
  };
}

/** Maps a point normalized in the source image to viewport coordinates. */
export function mapImageNormalizedPoint(point: ScanPoint,
                                        layout: ImageContainLayout): ScanPoint {
  return {
    x: layout.offsetX + point.x * layout.width,
    y: layout.offsetY + point.y * layout.height,
  };
}
