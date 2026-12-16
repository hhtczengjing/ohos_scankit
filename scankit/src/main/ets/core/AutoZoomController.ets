import { ScanPoint } from '../api/types';

const MIN_TARGET_RATIO = 1;
const MAX_TARGET_RATIO = 5;
const MIN_ZOOM_DELTA = 0.5;
const ZOOM_BLEND = 0.5;
const ZOOM_COOLDOWN_MS = 650;

/**
 * Estimates a zoom target from unresolved detector quads in normalized preview
 * coordinates. This mirrors the iOS clearance heuristic: a small code near the
 * center has more room around it and therefore requests a larger zoom, while a
 * code near the preview edge stays close to 1x so it is not cropped further.
 */
export function calculateAutoZoomTarget(candidates: ScanPoint[][],
                                         viewportWidth: number,
                                         viewportHeight: number): number | undefined {
  if (!Number.isFinite(viewportWidth) || !Number.isFinite(viewportHeight) ||
      viewportWidth <= 0 || viewportHeight <= 0 || candidates.length === 0) {
    return undefined;
  }

  let minEdgeDistance = Number.MAX_VALUE;
  let validQuadCount = 0;
  for (const quad of candidates) {
    if (quad.length < 4) {
      continue;
    }
    let valid = true;
    for (const point of quad) {
      if (!Number.isFinite(point.x) || !Number.isFinite(point.y)) {
        valid = false;
        break;
      }
    }
    if (!valid) {
      continue;
    }
    validQuadCount++;
    for (const point of quad) {
      const x = point.x * viewportWidth;
      const y = point.y * viewportHeight;
      const edgeDistance = Math.min(x, viewportWidth - x, y, viewportHeight - y);
      if (edgeDistance < minEdgeDistance) {
        minEdgeDistance = edgeDistance;
      }
    }
  }
  if (validQuadCount === 0 || !Number.isFinite(minEdgeDistance)) {
    return undefined;
  }

  const shortSide = Math.min(viewportWidth, viewportHeight);
  const halfSide = shortSide / 2;
  const clearance = Math.max(0, minEdgeDistance);
  const denominator = halfSide - 0.8 * clearance;
  if (denominator <= 0) {
    return MAX_TARGET_RATIO;
  }
  const target = halfSide / denominator;
  return Math.max(MIN_TARGET_RATIO, Math.min(MAX_TARGET_RATIO, target));
}

export class AutoZoomController {
  private enabled: boolean;
  private lowerBound: number = MIN_TARGET_RATIO;
  private upperBound: number = MAX_TARGET_RATIO;
  private currentRatio: number = MIN_TARGET_RATIO;
  private frozen: boolean = false;
  private cooldownUntil: number = 0;
  private framesToSkip: number = 0;

  constructor(enabled: boolean) {
    this.enabled = enabled;
  }

  configureRange(deviceMin: number, deviceMax: number): void {
    if (!this.enabled) {
      return;
    }
    if (!Number.isFinite(deviceMin) || !Number.isFinite(deviceMax) || deviceMax < deviceMin) {
      this.enabled = false;
      return;
    }
    this.lowerBound = Math.max(MIN_TARGET_RATIO, deviceMin);
    this.upperBound = Math.min(MAX_TARGET_RATIO, deviceMax);
    if (this.upperBound < this.lowerBound) {
      this.enabled = false;
      return;
    }
    this.currentRatio = this.clamp(this.currentRatio);
  }

  reset(): void {
    this.frozen = false;
    this.currentRatio = this.lowerBound;
    this.cooldownUntil = 0;
    this.framesToSkip = 1;
  }

  freeze(): void {
    this.frozen = true;
  }

  unfreeze(): void {
    this.frozen = false;
  }

  disable(): void {
    this.enabled = false;
  }

  isEnabled(): boolean {
    return this.enabled;
  }

  /**
   * Returns the next camera zoom ratio, or undefined when no command should be
   * issued. The baseline advances immediately because frame processing is
   * serial and a cooldown prevents reacting to stale pre-zoom frames.
   */
  onEmptyFrame(candidates: ScanPoint[][], viewportWidth: number, viewportHeight: number,
               nowMs: number): number | undefined {
    if (!this.enabled || this.frozen) {
      return undefined;
    }
    if (this.framesToSkip > 0) {
      this.framesToSkip--;
      return undefined;
    }
    if (nowMs < this.cooldownUntil) {
      return undefined;
    }

    const target = calculateAutoZoomTarget(candidates, viewportWidth, viewportHeight);
    if (target === undefined) {
      return undefined;
    }
    if (target - this.currentRatio <= MIN_ZOOM_DELTA) {
      return undefined;
    }

    // Blend toward the unclamped clearance target, then cap the commanded ratio
    // at the device maximum. Clamping the target before blending would stop at
    // a midpoint below a low device's actual maximum.
    const next = this.clamp(
      this.currentRatio + (target - this.currentRatio) * ZOOM_BLEND);
    if (!Number.isFinite(next) || next <= this.currentRatio + 0.01) {
      return undefined;
    }
    this.currentRatio = next;
    this.cooldownUntil = nowMs + ZOOM_COOLDOWN_MS;
    this.framesToSkip = 1;
    return next;
  }

  private clamp(ratio: number): number {
    return Math.max(this.lowerBound, Math.min(this.upperBound, ratio));
  }
}
