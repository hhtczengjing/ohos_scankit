import { describe, expect, it } from '@ohos/hypium';
import { scanCore } from '@kit.ScanKit';
import {
  mergeScanKitOptions,
  resolveScanKitOptions,
  ScanCodeResult,
  ScanFormat,
  ScanPoint,
} from '../main/ets/api/types';
import {
  mapAnalysisPoint,
  resolveQuarterTurn,
  rotateNormalizedPoint,
} from '../main/ets/geometry/PreviewTransform';
import { mergeFrameCodes } from '../main/ets/core/ResultMerger';
import { CodeTracker } from '../main/ets/core/CodeTracker';
import {
  AutoZoomController,
  calculateAutoZoomTarget,
} from '../main/ets/core/AutoZoomController';
import {
  calculateContainLayout,
  mapImageNormalizedPoint,
} from '../main/ets/geometry/ImageLayout';

const ZOOM_VIEWPORT_WIDTH = 360;
const ZOOM_VIEWPORT_HEIGHT = 780;

function pixelQuad(left: number, top: number, right: number, bottom: number): ScanPoint[] {
  return [
    { x: left / ZOOM_VIEWPORT_WIDTH, y: top / ZOOM_VIEWPORT_HEIGHT },
    { x: right / ZOOM_VIEWPORT_WIDTH, y: top / ZOOM_VIEWPORT_HEIGHT },
    { x: right / ZOOM_VIEWPORT_WIDTH, y: bottom / ZOOM_VIEWPORT_HEIGHT },
    { x: left / ZOOM_VIEWPORT_WIDTH, y: bottom / ZOOM_VIEWPORT_HEIGHT },
  ];
}

function centeredSmallQuad(): ScanPoint[] {
  return pixelQuad(144, 340, 216, 440);
}

function nearEdgeQuad(): ScanPoint[] {
  return pixelQuad(10, 340, 82, 440);
}

function code(value: string, x: number, y: number,
              source: 'wechat' | 'scankit' = 'scankit'): ScanCodeResult {
  return {
    value: value,
    format: ScanFormat.QR_CODE,
    scanType: scanCore.ScanType.QR_CODE,
    source: source,
    center: { x, y },
  };
}

export default function localUnitTest(): void {
  describe('PreviewTransform', () => {
    it('resolves portrait back-camera quarter turn', 0, () => {
      expect(resolveQuarterTurn(90, 0)).assertEqual(1);
      expect(resolveQuarterTurn(90, 1)).assertEqual(0);
      expect(resolveQuarterTurn(270, 0)).assertEqual(3);
    });

    it('rotates normalized points', 0, () => {
      const point = rotateNormalizedPoint({ x: 0, y: 0 }, 1);
      expect(point.x).assertEqual(1);
      expect(point.y).assertEqual(0);
      const point2 = rotateNormalizedPoint({ x: 0.25, y: 0.75 }, 2);
      expect(point2.x).assertEqual(0.75);
      expect(point2.y).assertEqual(0.25);
    });

    it('keeps the frame center at the preview center', 0, () => {
      const center = mapAnalysisPoint({ x: 960, y: 540 }, {
        frameWidth: 1920,
        frameHeight: 1080,
        viewportWidth: 360,
        viewportHeight: 780,
        cameraOrientation: 90,
        displayRotation: 0,
      });
      expect(Math.abs(center.x - 0.5) < 0.0001).assertTrue();
      expect(Math.abs(center.y - 0.5) < 0.0001).assertTrue();
    });
  });

  describe('ResultMerger', () => {
    it('prefers WeChat data for a duplicate', 0, () => {
      const scankit = code('hello', 0.5, 0.5);
      const wechat = code('hello', 0.51, 0.51, 'wechat');
      wechat.rawBytes = new Uint8Array([104, 105]);
      const merged = mergeFrameCodes([scankit, wechat]);
      expect(merged.length).assertEqual(1);
      expect(merged[0].source).assertEqual('wechat');
      expect(merged[0].rawBytes?.length).assertEqual(2);
    });

    it('does not merge equal values at distant positions', 0, () => {
      const merged = mergeFrameCodes([
        code('same', 0.2, 0.5),
        code('same', 0.8, 0.5),
      ]);
      expect(merged.length).assertEqual(2);
    });
  });

  describe('CodeTracker', () => {
    it('keeps separate tracks for repeated values', 0, () => {
      const tracker = new CodeTracker();
      const tracks = tracker.update([
        code('same', 0.2, 0.5),
        code('same', 0.8, 0.5),
      ], 1000);
      expect(tracks.length).assertEqual(2);
      expect(tracks[0].id !== tracks[1].id).assertTrue();
    });

    it('updates an existing track and expires missing codes', 0, () => {
      const tracker = new CodeTracker();
      tracker.update([code('hello', 0.5, 0.5)], 1000);
      const updated = tracker.update([code('hello', 0.51, 0.5)], 1100);
      expect(updated.length).assertEqual(1);
      expect(updated[0].lastSeen).assertEqual(1100);
      const expired = tracker.update([], 2000);
      expect(expired.length).assertEqual(0);
    });
  });

  describe('ScanKitOptions', () => {
    it('defaults to full-screen UI and auto zoom', 0, () => {
      const resolved = resolveScanKitOptions();
      expect(resolved.scanMode).assertEqual('fullScreen');
      expect(resolved.autoZoom).assertTrue();

      const frame = resolveScanKitOptions({ scanMode: 'frame', autoZoom: false });
      expect(frame.scanMode).assertEqual('frame');
      expect(frame.autoZoom).assertFalse();
    });

    it('merges global defaults with per-call overrides', 0, () => {
      const merged = mergeScanKitOptions({
        enableWechatQr: false,
        accentColor: '#123456',
        title: 'Global title',
      }, {
        accentColor: '#ABCDEF',
      });
      expect(merged.enableWechatQr).assertFalse();
      expect(merged.title).assertEqual('Global title');
      expect(merged.accentColor).assertEqual('#ABCDEF');

      const resolved = resolveScanKitOptions(merged);
      expect(resolved.enableWechatQr).assertFalse();
      expect(resolved.title).assertEqual('Global title');
      expect(resolved.accentColor).assertEqual('#ABCDEF');
    });
  });

  describe('AutoZoomController', () => {
    it('estimates a larger target for a centered small code', 0, () => {
      const target = calculateAutoZoomTarget([centeredSmallQuad()],
        ZOOM_VIEWPORT_WIDTH, ZOOM_VIEWPORT_HEIGHT);
      expect(target !== undefined).assertTrue();
      if (target !== undefined) {
        expect(target > 2).assertTrue();
        expect(target < 5).assertTrue();
      }

      const edgeTarget = calculateAutoZoomTarget([nearEdgeQuad()],
        ZOOM_VIEWPORT_WIDTH, ZOOM_VIEWPORT_HEIGHT);
      expect(edgeTarget !== undefined).assertTrue();
      if (target !== undefined && edgeTarget !== undefined) {
        expect(edgeTarget < 1.2).assertTrue();
        expect(edgeTarget < target).assertTrue();
      }
    });

    it('ignores empty and malformed candidates', 0, () => {
      expect(calculateAutoZoomTarget([], ZOOM_VIEWPORT_WIDTH,
        ZOOM_VIEWPORT_HEIGHT) === undefined).assertTrue();
      expect(calculateAutoZoomTarget([[{ x: 0.5, y: 0.5 }]],
        ZOOM_VIEWPORT_WIDTH, ZOOM_VIEWPORT_HEIGHT) === undefined).assertTrue();
      const invalid = pixelQuad(144, 340, 216, 440);
      invalid[0].x = Number.NaN;
      expect(calculateAutoZoomTarget([invalid], ZOOM_VIEWPORT_WIDTH,
        ZOOM_VIEWPORT_HEIGHT) === undefined).assertTrue();
      expect(calculateAutoZoomTarget([centeredSmallQuad()], 0,
        ZOOM_VIEWPORT_HEIGHT) === undefined).assertTrue();
    });

    it('applies the deadband and half-step blend', 0, () => {
      const controller = new AutoZoomController(true);
      controller.configureRange(1, 5);
      controller.reset();
      controller.onEmptyFrame([], ZOOM_VIEWPORT_WIDTH, ZOOM_VIEWPORT_HEIGHT, 0);

      const low = controller.onEmptyFrame([nearEdgeQuad()],
        ZOOM_VIEWPORT_WIDTH, ZOOM_VIEWPORT_HEIGHT, 10);
      expect(low === undefined).assertTrue();

      const next = controller.onEmptyFrame([centeredSmallQuad()],
        ZOOM_VIEWPORT_WIDTH, ZOOM_VIEWPORT_HEIGHT, 20);
      expect(next !== undefined).assertTrue();
      if (next !== undefined) {
        expect(Math.abs(next - 1.8889) < 0.01).assertTrue();
      }
    });

    it('enforces cooldown and skips a frame after a command', 0, () => {
      const controller = new AutoZoomController(true);
      controller.configureRange(1, 5);
      controller.reset();
      controller.onEmptyFrame([], ZOOM_VIEWPORT_WIDTH, ZOOM_VIEWPORT_HEIGHT, 0);

      const first = controller.onEmptyFrame([centeredSmallQuad()],
        ZOOM_VIEWPORT_WIDTH, ZOOM_VIEWPORT_HEIGHT, 0);
      expect(first !== undefined).assertTrue();
      expect(controller.onEmptyFrame([centeredSmallQuad()],
        ZOOM_VIEWPORT_WIDTH, ZOOM_VIEWPORT_HEIGHT, 100) === undefined).assertTrue();
      expect(controller.onEmptyFrame([centeredSmallQuad()],
        ZOOM_VIEWPORT_WIDTH, ZOOM_VIEWPORT_HEIGHT, 200) === undefined).assertTrue();
      const second = controller.onEmptyFrame([centeredSmallQuad()],
        ZOOM_VIEWPORT_WIDTH, ZOOM_VIEWPORT_HEIGHT, 700);
      expect(second !== undefined).assertTrue();
      if (first !== undefined && second !== undefined) {
        expect(second > first).assertTrue();
      }
    });

    it('never zooms out when the target becomes smaller', 0, () => {
      const controller = new AutoZoomController(true);
      controller.configureRange(1, 5);
      controller.reset();
      controller.onEmptyFrame([], ZOOM_VIEWPORT_WIDTH, ZOOM_VIEWPORT_HEIGHT, 0);
      const first = controller.onEmptyFrame([centeredSmallQuad()],
        ZOOM_VIEWPORT_WIDTH, ZOOM_VIEWPORT_HEIGHT, 0);
      expect(first !== undefined).assertTrue();
      controller.onEmptyFrame([centeredSmallQuad()],
        ZOOM_VIEWPORT_WIDTH, ZOOM_VIEWPORT_HEIGHT, 100);
      expect(controller.onEmptyFrame([nearEdgeQuad()],
        ZOOM_VIEWPORT_WIDTH, ZOOM_VIEWPORT_HEIGHT, 1000) === undefined).assertTrue();
    });

    it('clamps to the device maximum instead of resetting to 1x', 0, () => {
      const controller = new AutoZoomController(true);
      controller.configureRange(1, 1.6);
      controller.reset();
      controller.onEmptyFrame([], ZOOM_VIEWPORT_WIDTH, ZOOM_VIEWPORT_HEIGHT, 0);
      const next = controller.onEmptyFrame([centeredSmallQuad()],
        ZOOM_VIEWPORT_WIDTH, ZOOM_VIEWPORT_HEIGHT, 0);
      expect(next).assertEqual(1.6);
    });

    it('reset clears cooldown and freeze stops updates', 0, () => {
      const controller = new AutoZoomController(true);
      controller.configureRange(1, 5);
      controller.reset();
      controller.onEmptyFrame([], ZOOM_VIEWPORT_WIDTH, ZOOM_VIEWPORT_HEIGHT, 0);
      controller.onEmptyFrame([centeredSmallQuad()],
        ZOOM_VIEWPORT_WIDTH, ZOOM_VIEWPORT_HEIGHT, 0);

      controller.reset();
      controller.onEmptyFrame([], ZOOM_VIEWPORT_WIDTH, ZOOM_VIEWPORT_HEIGHT, 10);
      const afterReset = controller.onEmptyFrame([centeredSmallQuad()],
        ZOOM_VIEWPORT_WIDTH, ZOOM_VIEWPORT_HEIGHT, 20);
      expect(afterReset !== undefined).assertTrue();

      const frozen = new AutoZoomController(true);
      frozen.configureRange(1, 5);
      frozen.reset();
      frozen.onEmptyFrame([], ZOOM_VIEWPORT_WIDTH, ZOOM_VIEWPORT_HEIGHT, 0);
      frozen.freeze();
      expect(frozen.onEmptyFrame([centeredSmallQuad()],
        ZOOM_VIEWPORT_WIDTH, ZOOM_VIEWPORT_HEIGHT, 1000) === undefined).assertTrue();
    });

    it('disables itself for invalid ranges or when turned off', 0, () => {
      const invalid = new AutoZoomController(true);
      invalid.configureRange(3, 2);
      expect(invalid.isEnabled()).assertFalse();
      expect(invalid.onEmptyFrame([centeredSmallQuad()],
        ZOOM_VIEWPORT_WIDTH, ZOOM_VIEWPORT_HEIGHT, 0) === undefined).assertTrue();

      const disabled = new AutoZoomController(false);
      expect(disabled.isEnabled()).assertFalse();
      disabled.configureRange(1, 5);
      disabled.reset();
      expect(disabled.onEmptyFrame([centeredSmallQuad()],
        ZOOM_VIEWPORT_WIDTH, ZOOM_VIEWPORT_HEIGHT, 0) === undefined).assertTrue();
    });
  });

  describe('ImageLayout', () => {
    it('centers a landscape image inside a tall viewport', 0, () => {
      const layout = calculateContainLayout(680, 370, 360, 780);
      expect(layout !== undefined).assertTrue();
      if (layout === undefined) {
        return;
      }
      expect(Math.abs(layout.width - 360) < 0.001).assertTrue();
      expect(layout.offsetX).assertEqual(0);
      expect(layout.height > 195 && layout.height < 196).assertTrue();
      expect(layout.offsetY > 292 && layout.offsetY < 293).assertTrue();

      const center = mapImageNormalizedPoint({ x: 0.5, y: 0.5 }, layout);
      expect(Math.abs(center.x - 180) < 0.001).assertTrue();
      expect(Math.abs(center.y - 390) < 0.001).assertTrue();
    });

    it('centers a portrait image inside a wide viewport', 0, () => {
      const layout = calculateContainLayout(1080, 1920, 780, 360);
      expect(layout !== undefined).assertTrue();
      if (layout === undefined) {
        return;
      }
      expect(layout.offsetY).assertEqual(0);
      expect(Math.abs(layout.height - 360) < 0.001).assertTrue();
      expect(Math.abs(layout.width - 202.5) < 0.001).assertTrue();
      expect(Math.abs(layout.offsetX - 288.75) < 0.001).assertTrue();
    });

    it('rejects invalid image or viewport dimensions', 0, () => {
      expect(calculateContainLayout(0, 370, 360, 780) === undefined).assertTrue();
      expect(calculateContainLayout(680, 0, 360, 780) === undefined).assertTrue();
      expect(calculateContainLayout(680, 370, 0, 780) === undefined).assertTrue();
      expect(calculateContainLayout(680, 370, 360, Number.NaN) === undefined).assertTrue();
    });
  });
}
