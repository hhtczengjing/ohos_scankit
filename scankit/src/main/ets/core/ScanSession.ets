import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { vibrator } from '@kit.SensorServiceKit';
import {
  ResolvedScanKitOptions,
  ScanCodeResult,
} from '../api/types';
import { CameraFrame, CameraFrameSource } from './CameraFrameSource';
import { RecognitionPipeline, RecognitionStats } from './RecognitionPipeline';
import { CodeTracker, TrackedCode } from './CodeTracker';
import { AutoZoomController } from './AutoZoomController';
import { createCameraFrameSnapshot } from './CameraFrameSnapshot';

export type ScanViewState =
  'idle' | 'starting' | 'scanning' | 'settling' | 'selecting' | 'paused' | 'finished' | 'error';

export interface ScanSessionCallbacks {
  onStateChange: (state: ScanViewState, message?: string) => void;
  onTracksChange: (tracks: TrackedCode[]) => void;
  onResult: (result: ScanCodeResult) => void;
  onSessionError: (error: Object) => void;
  onSelectionSnapshot: (snapshot: image.PixelMap | undefined) => void;
}

const SETTLE_WINDOW_MS = 420;

export class ScanSession {
  private context: common.Context;
  private options: ResolvedScanKitOptions;
  private callbacks: ScanSessionCallbacks;
  private camera: CameraFrameSource = new CameraFrameSource();
  private tracker: CodeTracker = new CodeTracker();
  private pipeline?: RecognitionPipeline;
  private state: ScanViewState = 'idle';
  private generation: number = 0;
  private settleTimer?: number;
  private latestCodes: ScanCodeResult[] = [];
  private viewportWidth: number = 1;
  private viewportHeight: number = 1;
  private surfaceId: string = '';
  private torchEnabled: boolean = false;
  private cameraActive: boolean = false;
  private cameraPausedForSelection: boolean = false;
  private lastCodeFrame?: CameraFrame;
  private autoZoom: AutoZoomController;

  constructor(context: common.Context, options: ResolvedScanKitOptions,
              callbacks: ScanSessionCallbacks) {
    this.context = context;
    this.options = options;
    this.callbacks = callbacks;
    this.autoZoom = new AutoZoomController(options.autoZoom);
  }

  getState(): ScanViewState {
    return this.state;
  }

  getStats(): RecognitionStats | undefined {
    return this.pipeline?.getStats();
  }

  updateViewport(width: number, height: number): void {
    if (width > 0 && height > 0) {
      this.viewportWidth = width;
      this.viewportHeight = height;
    }
  }

  async start(surfaceId: string): Promise<void> {
    this.surfaceId = surfaceId;
    const generation = ++this.generation;
    this.cameraPausedForSelection = false;
    this.clearSettleTimer();
    this.tracker.clear();
    this.latestCodes = [];
    this.lastCodeFrame = undefined;
    this.setState('starting');
    this.pipeline = new RecognitionPipeline(this.context, this.options);
    try {
      await this.camera.start(this.context, surfaceId, async (frame) => {
        await this.handleFrame(frame);
      });
      if (generation !== this.generation) {
        await this.camera.stop();
        return;
      }
      this.cameraActive = true;
      this.configureAutoZoom();
      await this.resetAutoZoom();
      if (generation !== this.generation) {
        return;
      }
      this.setState('scanning');
    } catch (error) {
      if (generation !== this.generation) {
        return;
      }
      this.setState('error', String(error));
      this.callbacks.onSessionError(error as Object);
    }
  }

  async stop(): Promise<void> {
    this.generation++;
    this.clearSettleTimer();
    this.latestCodes = [];
    this.tracker.clear();
    this.torchEnabled = false;
    this.cameraActive = false;
    this.cameraPausedForSelection = false;
    this.autoZoom.freeze();
    this.setState('idle');
    await this.camera.stop();
  }

  async pauseForGallery(): Promise<void> {
    this.generation++;
    this.clearSettleTimer();
    this.latestCodes = [];
    this.tracker.clear();
    this.callbacks.onTracksChange([]);
    this.autoZoom.freeze();
    this.setState('paused');
    if (this.torchEnabled) {
      await this.setTorch(false);
    }
    this.cameraActive = false;
    this.cameraPausedForSelection = false;
    await this.camera.stop();
  }

  async resumeAfterGallery(): Promise<void> {
    if (this.state !== 'paused') {
      return;
    }
    await this.start(this.surfaceId);
  }

  showGalleryResults(results: ScanCodeResult[]): void {
    this.generation++;
    this.clearSettleTimer();
    this.latestCodes = results;
    this.tracker.clear();
    this.autoZoom.freeze();
    const tracks = this.tracker.update(results, Date.now());
    this.callbacks.onTracksChange(tracks);
    this.setState('selecting');
  }

  async rescan(): Promise<void> {
    if (this.state !== 'selecting' && this.state !== 'settling') {
      return;
    }
    const generation = ++this.generation;
    this.clearSettleTimer();
    this.latestCodes = [];
    this.tracker.clear();
    this.callbacks.onTracksChange([]);
    if (this.cameraActive && !this.cameraPausedForSelection) {
      await this.resetAutoZoom();
      if (generation !== this.generation) {
        return;
      }
      this.setState('scanning');
    } else {
      await this.start(this.surfaceId);
    }
  }

  select(result: ScanCodeResult): void {
    if (this.state === 'finished' || this.state === 'idle' || this.state === 'paused') {
      return;
    }
    this.finishWithResult(result);
  }

  async setTorch(enabled: boolean): Promise<void> {
    await this.camera.setTorch(enabled);
    this.torchEnabled = enabled;
  }

  async setZoomRatio(ratio: number): Promise<void> {
    await this.camera.setZoomRatio(ratio);
  }

  private async handleFrame(frame: CameraFrame): Promise<void> {
    const generation = this.generation;
    if (this.state !== 'scanning' && this.state !== 'settling') {
      return;
    }
    try {
      const outcome = await this.pipeline?.recognize(frame, this.viewportWidth,
        this.viewportHeight, this.camera.cameraOrientation);
      if (outcome === undefined || generation !== this.generation ||
          this.state !== 'scanning' && this.state !== 'settling') {
        return;
      }
      const codes = outcome.codes;
      const now = Date.now();
      if (codes.length === 0) {
        // Empty frames are common between successful detections. During the
        // settling window keep the last non-empty batch so it cannot restart
        // the timer or hide the selection panel.
        if (this.state === 'scanning') {
          this.callbacks.onTracksChange(this.tracker.update([], now));
          const nextZoom = this.autoZoom.onEmptyFrame(outcome.candidates,
            outcome.viewportWidth, outcome.viewportHeight, now);
          if (nextZoom !== undefined) {
            console.info(`Auto zoom requested: ${nextZoom.toFixed(2)}x`);
            const applied = await this.camera.setZoomRatio(nextZoom);
            if (applied === undefined) {
              this.autoZoom.disable();
            } else {
              console.info(`Auto zoom applied: ${applied.toFixed(2)}x`);
            }
          }
        }
        return;
      }
      this.latestCodes = codes;
      this.lastCodeFrame = frame;
      this.autoZoom.freeze();
      const tracks = this.tracker.update(codes, now);
      this.callbacks.onTracksChange(tracks);

      if (this.state === 'scanning') {
        this.setState('settling');
        this.scheduleSettle(generation);
      }
    } catch (error) {
      console.warn(`Scan frame pipeline error: ${String(error)}`);
    }
  }

  private scheduleSettle(generation: number): void {
    this.clearSettleTimer();
    this.settleTimer = setTimeout(() => {
      this.settleTimer = undefined;
      if (generation !== this.generation || this.state !== 'settling') {
        return;
      }
      const codes = this.latestCodes;
      if (codes.length === 0) {
        this.autoZoom.unfreeze();
        this.setState('scanning');
        return;
      }
      if (codes.length === 1 && this.options.autoSelectSingle) {
        this.finishWithResult(codes[0]);
        return;
      }
      if (codes.length > 1 && !this.options.multiMode) {
        this.finishWithResult(this.pickBestCode(codes));
        return;
      }
      this.enterSelection();
    }, SETTLE_WINDOW_MS);
  }

  private pickBestCode(codes: ScanCodeResult[]): ScanCodeResult {
    let best = codes[0];
    let bestDistance = Number.MAX_VALUE;
    for (const code of codes) {
      if (code.center === undefined) {
        continue;
      }
      const dx = code.center.x - 0.5;
      const dy = code.center.y - 0.5;
      const distance = dx * dx + dy * dy;
      if (distance < bestDistance) {
        bestDistance = distance;
        best = code;
      }
    }
    return best;
  }

  private finishWithResult(result: ScanCodeResult): void {
    if (this.state === 'finished') {
      return;
    }
    this.generation++;
    this.clearSettleTimer();
    this.autoZoom.freeze();
    this.setState('finished');
    if (this.options.vibrateOnSuccess) {
      void this.vibrate();
    }
    this.callbacks.onResult(result);
    // Stop the camera as soon as a result is accepted. The host usually closes
    // or disposes the component immediately; stop() is also safe to call again.
    this.cameraActive = false;
    this.cameraPausedForSelection = false;
    void this.camera.stop();
  }

  private async vibrate(): Promise<void> {
    try {
      await vibrator.startVibration({ type: 'time', duration: 30 }, {
        id: 0,
        usage: 'notification',
      });
    } catch (error) {
      // VIBRATE is optional and must never affect scan result delivery.
      console.warn(`Scan vibration skipped: ${String(error)}`);
    }
  }

  private enterSelection(): void {
    // Invalidate recognition already in flight, but keep the tracks and latest
    // results visible for the selection page.
    this.generation++;
    this.autoZoom.freeze();
    this.cameraPausedForSelection = true;
    this.setState('selecting');
    void this.camera.pauseForSelection();
    void this.captureSelectionSnapshot(this.generation);
  }

  private async captureSelectionSnapshot(generation: number): Promise<void> {
    const frame = this.lastCodeFrame;
    if (frame === undefined) {
      return;
    }
    try {
      const snapshot = await createCameraFrameSnapshot(frame, this.camera.cameraOrientation);
      if (generation !== this.generation || this.state !== 'selecting') {
        await snapshot.release();
        return;
      }
      this.callbacks.onSelectionSnapshot(snapshot);
    } catch (error) {
      console.warn(`Create selection snapshot failed: ${String(error)}`);
    }
  }

  private configureAutoZoom(): void {
    const range = this.camera.getZoomRatioRange();
    console.info(`Camera zoom ratio range: ${range[0]}-${range[1]}`);
    this.autoZoom.configureRange(range[0], range[1]);
  }

  private async resetAutoZoom(): Promise<void> {
    this.autoZoom.reset();
    if (!this.options.autoZoom || !this.autoZoom.isEnabled()) {
      return;
    }
    const applied = await this.camera.setZoomRatio(1);
    if (applied === undefined) {
      this.autoZoom.disable();
    }
  }

  private clearSettleTimer(): void {
    if (this.settleTimer !== undefined) {
      clearTimeout(this.settleTimer);
      this.settleTimer = undefined;
    }
  }

  private setState(state: ScanViewState, message?: string): void {
    this.state = state;
    this.callbacks.onStateChange(state, message);
  }
}
