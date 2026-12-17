import { camera } from '@kit.CameraKit';
import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { ScanErrorCode, ScanKitError, toScanKitError } from '../api/errors';

export interface CameraFrame {
  width: number;
  height: number;
  /** Tightly packed NV21 buffer. Its first width * height bytes are the Y plane. */
  buffer: ArrayBuffer;
  rowStride: number;
}

export type CameraFrameListener = (frame: CameraFrame) => Promise<void>;

interface CameraProfileChoice {
  profile: camera.Profile;
}

export class CameraFrameSource {
  private cameraManager?: camera.CameraManager;
  private cameraInput?: camera.CameraInput;
  private previewOutput?: camera.PreviewOutput;
  private analysisOutput?: camera.PreviewOutput;
  private session?: camera.PhotoSession;
  private receiver?: image.ImageReceiver;
  private accepting: boolean = false;
  private runId: number = 0;
  private drainRun: number = -1;
  private pendingArrival: boolean = false;
  private lastFrameTime: number = 0;
  private frameLogged: boolean = false;
  private arrivalLogged: boolean = false;
  private listener?: CameraFrameListener;
  private profileWidth: number = 1920;
  private profileHeight: number = 1080;
  cameraOrientation: number = 90;

  async start(context: common.Context, surfaceId: string,
              listener: CameraFrameListener): Promise<void> {
    await this.stop();
    if (surfaceId.length === 0) {
      throw new ScanKitError(ScanErrorCode.CAMERA_UNAVAILABLE, 'Camera surface is not ready.');
    }
    this.listener = listener;
    try {
      this.cameraManager = camera.getCameraManager(context);
      const manager = this.cameraManager;
      const cameras = manager.getSupportedCameras();
      const device = this.findBackCamera(cameras);
      if (device === undefined) {
        throw new ScanKitError(ScanErrorCode.CAMERA_UNAVAILABLE, 'No back camera is available.');
      }
      this.cameraOrientation = device.cameraOrientation;

      const capability = manager.getSupportedOutputCapability(device, camera.SceneMode.NORMAL_PHOTO);
      const choice = this.chooseProfile(capability.previewProfiles);
      if (choice === undefined) {
        throw new ScanKitError(ScanErrorCode.CAMERA_UNAVAILABLE,
          'The device does not expose a compatible YUV preview profile.');
      }
      const profile = choice.profile;
      this.profileWidth = profile.size.width;
      this.profileHeight = profile.size.height;
      console.info(`Starting analysis profile ${this.profileWidth}x${this.profileHeight}, ` +
        `cameraOrientation=${device.cameraOrientation}`);

      this.receiver = image.createImageReceiver(
        { width: this.profileWidth, height: this.profileHeight },
        image.ImageFormat.JPEG, 8);
      const receiverSurfaceId = await this.receiver.getReceivingSurfaceId();

      this.previewOutput = manager.createPreviewOutput(profile, surfaceId);
      this.analysisOutput = manager.createPreviewOutput(profile, receiverSurfaceId);
      this.cameraInput = manager.createCameraInput(device);
      await this.cameraInput.open();

      const runId = ++this.runId;
      this.accepting = true;
      this.pendingArrival = false;
      this.lastFrameTime = 0;
      this.receiver.on('imageArrival', () => {
        if (!this.arrivalLogged) {
          this.arrivalLogged = true;
          console.info('First camera imageArrival event.');
        }
        if (runId !== this.runId || !this.accepting) {
          return;
        }
        this.pendingArrival = true;
        void this.drainFrames(runId);
      });

      this.session = manager.createSession(camera.SceneMode.NORMAL_PHOTO) as camera.PhotoSession;
      this.session.beginConfig();
      this.session.addInput(this.cameraInput);
      this.session.addOutput(this.previewOutput);
      this.session.addOutput(this.analysisOutput);
      await this.session.commitConfig();
      await this.session.start();
    } catch (error) {
      await this.stop();
      throw toScanKitError(error, ScanErrorCode.CAMERA_UNAVAILABLE,
        'Unable to start the camera preview.');
    }
  }

  /**
   * Stops the camera session but keeps the preview/output surfaces alive so
   * the last frame can remain visible on the selection page. Call stop() to
   * release all resources before a later restart.
   */
  async pauseForSelection(): Promise<void> {
    this.runId++;
    this.accepting = false;
    this.pendingArrival = false;
    this.listener = undefined;
    const session = this.session;
    if (session !== undefined) {
      try {
        await session.stop();
      } catch (error) {
        console.warn(`Pause camera session failed: ${String(error)}`);
      }
    }
  }

  async stop(): Promise<void> {
    this.runId++;
    this.accepting = false;
    this.pendingArrival = false;
    this.listener = undefined;
    const session = this.session;
    const input = this.cameraInput;
    const preview = this.previewOutput;
    const analysis = this.analysisOutput;
    const receiver = this.receiver;
    this.session = undefined;
    this.cameraInput = undefined;
    this.previewOutput = undefined;
    this.analysisOutput = undefined;
    this.receiver = undefined;

    if (session !== undefined) {
      try {
        await session.stop();
      } catch (error) {
        console.warn(`Camera session stop failed: ${String(error)}`);
      }
    }
    if (input !== undefined) {
      try {
        await input.close();
      } catch (error) {
        console.warn(`Camera input close failed: ${String(error)}`);
      }
    }
    if (preview !== undefined) {
      try {
        await preview.release();
      } catch (error) {
        console.warn(`Preview output release failed: ${String(error)}`);
      }
    }
    if (analysis !== undefined) {
      try {
        await analysis.release();
      } catch (error) {
        console.warn(`Analysis output release failed: ${String(error)}`);
      }
    }
    if (receiver !== undefined) {
      try {
        receiver.off('imageArrival');
      } catch (error) {
        console.warn(`Unregister imageArrival failed: ${String(error)}`);
      }
      try {
        await receiver.release();
      } catch (error) {
        console.warn(`ImageReceiver release failed: ${String(error)}`);
      }
    }
    this.cameraManager = undefined;
  }

  async setTorch(enabled: boolean): Promise<void> {
    const session = this.session;
    if (session === undefined || !session.hasFlash()) {
      if (enabled) {
        throw new ScanKitError(ScanErrorCode.CAMERA_UNAVAILABLE,
          'This device does not support the flashlight.');
      }
      return;
    }
    try {
      if (!enabled) {
        if (session.isFlashModeSupported(camera.FlashMode.FLASH_MODE_CLOSE)) {
          session.setFlashMode(camera.FlashMode.FLASH_MODE_CLOSE);
        }
        return;
      }
      if (session.isFlashModeSupported(camera.FlashMode.FLASH_MODE_ALWAYS_OPEN)) {
        session.setFlashMode(camera.FlashMode.FLASH_MODE_ALWAYS_OPEN);
      } else if (session.isFlashModeSupported(camera.FlashMode.FLASH_MODE_OPEN)) {
        session.setFlashMode(camera.FlashMode.FLASH_MODE_OPEN);
      } else {
        throw new ScanKitError(ScanErrorCode.CAMERA_UNAVAILABLE,
          'The flashlight mode is not supported.');
      }
    } catch (error) {
      throw toScanKitError(error, ScanErrorCode.CAMERA_UNAVAILABLE,
        'Unable to switch the flashlight.');
    }
  }

  getZoomRatioRange(): number[] {
    const session = this.session;
    if (session === undefined) {
      return [1, 1];
    }
    try {
      const range = session.getZoomRatioRange();
      if (range.length >= 2 && Number.isFinite(range[0]) && Number.isFinite(range[1])) {
        return [range[0], range[1]];
      }
    } catch (error) {
      console.warn(`Get camera zoom range failed: ${String(error)}`);
    }
    return [1, 1];
  }

  async setZoomRatio(ratio: number): Promise<number | undefined> {
    const session = this.session;
    if (session === undefined) {
      return undefined;
    }
    try {
      const range = session.getZoomRatioRange();
      if (range.length < 2) {
        return undefined;
      }
      const minimum = range[0];
      const maximum = range[1];
      const clamped = Math.max(minimum, Math.min(maximum, ratio));
      session.setZoomRatio(clamped);
      return clamped;
    } catch (error) {
      console.warn(`Set camera zoom failed: ${String(error)}`);
      return undefined;
    }
  }

  async getZoomRatio(): Promise<number> {
    if (this.session === undefined) {
      return 1;
    }
    try {
      return this.session.getZoomRatio();
    } catch (error) {
      return 1;
    }
  }

  private findBackCamera(cameras: camera.CameraDevice[]): camera.CameraDevice | undefined {
    for (const device of cameras) {
      if (device.cameraPosition === camera.CameraPosition.CAMERA_POSITION_BACK) {
        return device;
      }
    }
    return cameras.length > 0 ? cameras[0] : undefined;
  }

  private chooseProfile(profiles: camera.Profile[]): CameraProfileChoice | undefined {
    const candidates: camera.Profile[] = [];
    for (const profile of profiles) {
      if (profile.format !== camera.CameraFormat.CAMERA_FORMAT_YUV_420_SP) {
        continue;
      }
      const width = Math.max(profile.size.width, profile.size.height);
      const height = Math.min(profile.size.width, profile.size.height);
      if (width >= 640 && width <= 1920 && height >= 480) {
        candidates.push(profile);
      }
    }
    if (candidates.length === 0) {
      for (const profile of profiles) {
        if (profile.format === camera.CameraFormat.CAMERA_FORMAT_YUV_420_SP) {
          candidates.push(profile);
        }
      }
    }
    if (candidates.length === 0) {
      return undefined;
    }

    let best = candidates[0];
    let bestScore = Number.MAX_VALUE;
    for (const profile of candidates) {
      const width = Math.max(profile.size.width, profile.size.height);
      const height = Math.min(profile.size.width, profile.size.height);
      const ratio = width / height;
      const ratioPenalty = Math.abs(ratio - 16 / 9) * 120;
      const sizePenalty = Math.abs(width - 1280) * 0.012 + Math.abs(height - 720) * 0.02;
      const score = ratioPenalty + sizePenalty;
      if (score < bestScore) {
        bestScore = score;
        best = profile;
      }
    }
    return { profile: best };
  }

  private async drainFrames(runId: number): Promise<void> {
    if (this.drainRun === runId) {
      return;
    }
    // A newer run may supersede an old drain. Its finally block must not
    // clear the ownership token of the new run.
    this.drainRun = runId;
    try {
      while (runId === this.runId && this.accepting &&
             this.receiver !== undefined && this.pendingArrival) {
        this.pendingArrival = false;
        const receiver = this.receiver;
        let nextImage: image.Image | undefined = undefined;
        try {
          nextImage = await this.readNextImage(receiver);
        } catch (error) {
          if (runId === this.runId && this.accepting) {
            const businessError = error as BusinessError;
            const code = typeof error === 'number' ? error : businessError.code;
            console.warn(`Read camera frame failed: code=${code}, ` +
              `message=${businessError.message}`);
          }
          continue;
        }

        if (runId === this.runId && this.accepting) {
          const now = Date.now();
          const shouldRecognize = now - this.lastFrameTime >= 220;
          if (shouldRecognize) {
            this.lastFrameTime = now;
            try {
              const frame = await this.copyFrame(nextImage);
              if (frame !== undefined && runId === this.runId &&
                  this.accepting && this.listener !== undefined) {
                await this.listener(frame);
              }
            } catch (error) {
              console.warn(`Process camera frame failed: ${String(error)}`);
            }
          }
        }
        await this.releaseImage(nextImage);
      }
    } finally {
      if (this.drainRun === runId) {
        this.drainRun = -1;
        if (runId === this.runId && this.accepting && this.pendingArrival) {
          void this.drainFrames(runId);
        }
      }
    }
  }

  private async copyFrame(nextImage: image.Image): Promise<CameraFrame | undefined> {
    let component: image.Component;
    try {
      // The CameraKit YUV preview surface exposes its buffer through JPEG component type,
      // matching the official ScanKit dual-preview sample.
      component = await nextImage.getComponent(image.ComponentType.JPEG);
    } catch (error) {
      console.warn(`Get camera frame component failed: ${String(error)}`);
      return undefined;
    }
    const source = new Uint8Array(component.byteBuffer);
    const width = this.profileWidth;
    const height = this.profileHeight;
    const stride = component.rowStride >= width ? component.rowStride : width;
    const packedSize = Math.floor(width * height * 1.5);
    const packed = new Uint8Array(packedSize);
    const rowCount = Math.min(Math.floor(height * 1.5), Math.floor(source.length / stride));
    let copiedRows = 0;
    for (let row = 0; row < rowCount; row++) {
      const sourceStart = row * stride;
      if (sourceStart + width > source.length) {
        break;
      }
      packed.set(source.subarray(sourceStart, sourceStart + width), row * width);
      copiedRows++;
    }
    if (copiedRows < height) {
      console.warn(`Camera frame contains only ${copiedRows} rows; Y plane is incomplete.`);
      return undefined;
    }
    if (!this.frameLogged) {
      this.frameLogged = true;
      console.info(`Camera frame ${width}x${height}, stride=${stride}, ` +
        `pixelStride=${component.pixelStride}, bytes=${source.length}, copiedRows=${copiedRows}`);
    }
    return {
      width: width,
      height: height,
      buffer: packed.buffer as ArrayBuffer,
      rowStride: stride,
    };
  }

  private readNextImage(receiver: image.ImageReceiver): Promise<image.Image> {
    return new Promise<image.Image>((resolve: (value: image.Image) => void,
                                    reject: (error: Object) => void) => {
      receiver.readNextImage((error: BusinessError, nextImage: image.Image) => {
        if (error) {
          reject(error);
          return;
        }
        resolve(nextImage);
      });
    });
  }

  private async releaseImage(nextImage: image.Image): Promise<void> {
    try {
      await nextImage.release();
    } catch (error) {
      console.warn(`Release camera image failed: ${String(error)}`);
    }
  }
}
