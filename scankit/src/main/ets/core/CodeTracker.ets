import { ScanCodeResult } from '../api/types';
import { distanceBetween } from '../geometry/PreviewTransform';

export interface TrackedCode {
  id: number;
  result: ScanCodeResult;
  lastSeen: number;
}

const TRACK_TTL_MS = 600;
const MATCH_DISTANCE = 0.18;

export class CodeTracker {
  private tracks: TrackedCode[] = [];
  private nextId: number = 1;

  update(codes: ScanCodeResult[], now: number): TrackedCode[] {
    const matched: boolean[] = [];
    for (let i = 0; i < this.tracks.length; i++) {
      matched.push(false);
    }

    for (const code of codes) {
      let bestIndex = -1;
      let bestDistance = MATCH_DISTANCE;
      for (let i = 0; i < this.tracks.length; i++) {
        if (matched[i] || this.tracks[i].result.value !== code.value ||
            this.tracks[i].result.scanType !== code.scanType) {
          continue;
        }
        const oldCenter = this.tracks[i].result.center;
        if (oldCenter !== undefined && code.center !== undefined) {
          const distance = distanceBetween(oldCenter, code.center);
          if (distance <= bestDistance) {
            bestDistance = distance;
            bestIndex = i;
          }
        } else if (bestIndex < 0) {
          bestIndex = i;
        }
      }

      if (bestIndex >= 0) {
        matched[bestIndex] = true;
        this.tracks[bestIndex].result = code;
        this.tracks[bestIndex].lastSeen = now;
      } else {
        this.tracks.push({
          id: this.nextId++,
          result: code,
          lastSeen: now,
        });
        matched.push(true);
      }
    }

    const alive: TrackedCode[] = [];
    for (const track of this.tracks) {
      if (now - track.lastSeen <= TRACK_TTL_MS) {
        alive.push(track);
      }
    }
    this.tracks = alive;
    return this.tracks.slice();
  }

  clear(): void {
    this.tracks = [];
    this.nextId = 1;
  }

  getTracks(): TrackedCode[] {
    return this.tracks.slice();
  }
}
