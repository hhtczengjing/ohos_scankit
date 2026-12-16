import { ScanCodeResult, ScanPoint } from '../api/types';
import { distanceBetween } from '../geometry/PreviewTransform';

const SAME_CODE_DISTANCE = 0.16;

export function mergeFrameCodes(codes: ScanCodeResult[]): ScanCodeResult[] {
  const merged: ScanCodeResult[] = [];
  for (const code of codes) {
    let matchIndex = -1;
    for (let i = 0; i < merged.length; i++) {
      if (isSameCode(code, merged[i])) {
        matchIndex = i;
        break;
      }
    }
    if (matchIndex < 0) {
      merged.push(code);
    } else {
      merged[matchIndex] = preferResult(merged[matchIndex], code);
    }
  }
  return merged;
}

export function isSameCode(a: ScanCodeResult, b: ScanCodeResult): boolean {
  if (a.value !== b.value || a.scanType !== b.scanType) {
    return false;
  }
  if (a.center !== undefined && b.center !== undefined) {
    return distanceBetween(a.center, b.center) <= SAME_CODE_DISTANCE;
  }
  // Without geometry there is no reliable way to distinguish repeated values.
  return true;
}

function preferResult(current: ScanCodeResult, candidate: ScanCodeResult): ScanCodeResult {
  const preferred = candidate.source === 'wechat' ? candidate :
    (current.source === 'wechat' ? current : candidate);
  const other = preferred === candidate ? current : candidate;
  const center = preferred.center ?? other.center;
  const corners = preferred.corners !== undefined && preferred.corners.length > 0
    ? preferred.corners : other.corners;
  const bounds = preferred.bounds ?? other.bounds;
  const rawBytes = preferred.rawBytes ?? other.rawBytes;
  return {
    value: preferred.value,
    format: preferred.format,
    scanType: preferred.scanType,
    source: preferred.source,
    rawBytes: rawBytes,
    center: center,
    corners: corners,
    bounds: bounds,
  };
}

export function codeCenterOrUndefined(code: ScanCodeResult): ScanPoint | undefined {
  if (code.center !== undefined) {
    return code.center;
  }
  if (code.bounds !== undefined) {
    return {
      x: (code.bounds.left + code.bounds.right) / 2,
      y: (code.bounds.top + code.bounds.bottom) / 2,
    };
  }
  return undefined;
}
