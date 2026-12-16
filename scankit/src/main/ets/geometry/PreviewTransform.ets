import { ScanPoint, ScanRect } from '../api/types';

export interface PreviewTransformConfig {
  frameWidth: number;
  frameHeight: number;
  viewportWidth: number;
  viewportHeight: number;
  /** CameraDevice.cameraOrientation, in degrees. */
  cameraOrientation: number;
  /** display.Rotation: 0, 1, 2 or 3. */
  displayRotation: number;
  mirrored?: boolean;
}

interface UprightFrame {
  width: number;
  height: number;
}

/**
 * Back-camera sensor coordinates are usually landscape while the UI is portrait.
 * Returns a quarter turn in clockwise order. For a 90 degree sensor and portrait
 * display this is 1, matching the official CameraKit YUV sample.
 */
export function resolveQuarterTurn(cameraOrientation: number, displayRotation: number): number {
  const sensorDegrees = ((cameraOrientation % 360) + 360) % 360;
  const displayDegrees = ((displayRotation * 90) % 360 + 360) % 360;
  return (((sensorDegrees - displayDegrees) / 90) % 4 + 4) % 4;
}

export function rotateNormalizedPoint(point: ScanPoint, quarterTurn: number): ScanPoint {
  const turn = ((quarterTurn % 4) + 4) % 4;
  switch (turn) {
    case 1:
      return { x: 1 - point.y, y: point.x };
    case 2:
      return { x: 1 - point.x, y: 1 - point.y };
    case 3:
      return { x: point.y, y: 1 - point.x };
    default:
      return { x: point.x, y: point.y };
  }
}

export function uprightFrameSize(frameWidth: number, frameHeight: number,
                                  quarterTurn: number): UprightFrame {
  const turn = ((quarterTurn % 4) + 4) % 4;
  if (turn === 1 || turn === 3) {
    return { width: frameHeight, height: frameWidth };
  }
  return { width: frameWidth, height: frameHeight };
}

/**
 * Maps analysis-frame pixels to normalized coordinates of a center-cropped
 * preview. Viewport width/height may be px or vp; only their ratio is used.
 */
export function mapAnalysisPoint(point: ScanPoint, config: PreviewTransformConfig): ScanPoint {
  if (config.frameWidth <= 0 || config.frameHeight <= 0 ||
      config.viewportWidth <= 0 || config.viewportHeight <= 0) {
    return { x: 0, y: 0 };
  }
  const quarterTurn = resolveQuarterTurn(config.cameraOrientation, config.displayRotation);
  const normalized = rotateNormalizedPoint({
    x: point.x / config.frameWidth,
    y: point.y / config.frameHeight,
  }, quarterTurn);
  if (config.mirrored === true) {
    normalized.x = 1 - normalized.x;
  }

  const upright = uprightFrameSize(config.frameWidth, config.frameHeight, quarterTurn);
  const scale = Math.max(config.viewportWidth / upright.width,
    config.viewportHeight / upright.height);
  const scaledWidth = upright.width * scale;
  const scaledHeight = upright.height * scale;
  const offsetX = (config.viewportWidth - scaledWidth) / 2;
  const offsetY = (config.viewportHeight - scaledHeight) / 2;

  return {
    x: (offsetX + normalized.x * scaledWidth) / config.viewportWidth,
    y: (offsetY + normalized.y * scaledHeight) / config.viewportHeight,
  };
}

export function mapAnalysisPoints(points: ScanPoint[],
                                  config: PreviewTransformConfig): ScanPoint[] {
  const mapped: ScanPoint[] = [];
  for (const point of points) {
    mapped.push(mapAnalysisPoint(point, config));
  }
  return mapped;
}

export function mapAnalysisRect(rect: ScanRect, config: PreviewTransformConfig): ScanRect {
  const corners: ScanPoint[] = [
    mapAnalysisPoint({ x: rect.left, y: rect.top }, config),
    mapAnalysisPoint({ x: rect.right, y: rect.top }, config),
    mapAnalysisPoint({ x: rect.right, y: rect.bottom }, config),
    mapAnalysisPoint({ x: rect.left, y: rect.bottom }, config),
  ];
  let left = corners[0].x;
  let right = corners[0].x;
  let top = corners[0].y;
  let bottom = corners[0].y;
  for (const corner of corners) {
    left = Math.min(left, corner.x);
    right = Math.max(right, corner.x);
    top = Math.min(top, corner.y);
    bottom = Math.max(bottom, corner.y);
  }
  return { left, top, right, bottom };
}

export function centerFromRect(rect: ScanRect): ScanPoint {
  return { x: (rect.left + rect.right) / 2, y: (rect.top + rect.bottom) / 2 };
}

export function boundsFromPoints(points: ScanPoint[]): ScanRect | undefined {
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

export function averagePoint(points: ScanPoint[]): ScanPoint | undefined {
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

export function isPointVisible(point: ScanPoint, margin: number = 0.08): boolean {
  return point.x >= -margin && point.x <= 1 + margin &&
    point.y >= -margin && point.y <= 1 + margin;
}

export function distanceBetween(a: ScanPoint, b: ScanPoint): number {
  const dx = a.x - b.x;
  const dy = a.y - b.y;
  return Math.sqrt(dx * dx + dy * dy);
}
