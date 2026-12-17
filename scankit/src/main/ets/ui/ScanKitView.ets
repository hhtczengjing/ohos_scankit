import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import {
  ResolvedScanKitOptions,
  ScanCodeResult,
  ScanKitOptions,
  ScanPoint,
  resolveScanKitOptions,
} from '../api/types';
import { ScanErrorCode, ScanKitError } from '../api/errors';
import { requestCameraPermission, openApplicationSettings } from '../core/PermissionHelper';
import { ScanSession, ScanViewState } from '../core/ScanSession';
import { TrackedCode } from '../core/CodeTracker';
import { pickImageUri, decodeImageUriWithMetadata } from '../core/GalleryDecoder';
import { getWindowInsets, restoreStatusBar, setScannerStatusBar } from '../core/WindowInsets';
import { calculateContainLayout, ImageContainLayout, mapImageNormalizedPoint } from '../geometry/ImageLayout';
import { CodeSelectionList } from './CodeSelectionList';
import { ScanFrameOverlay } from './ScanFrameOverlay';
import { FullScreenScanLine } from './FullScreenScanLine';

type PermissionState = 'checking' | 'granted' | 'denied';

let nextSurfaceId = 1;

export class ScanKitController {
  private session?: ScanSession;

  attach(session: ScanSession): void {
    this.session = session;
  }

  detach(session: ScanSession): void {
    if (this.session === session) {
      this.session = undefined;
    }
  }

  rescan(): void {
    void this.session?.rescan();
  }

  async setTorch(enabled: boolean): Promise<void> {
    await this.session?.setTorch(enabled);
  }
}

@Component
export struct ScanKitView {
  options?: ScanKitOptions;
  controller?: ScanKitController;
  onResult: (result: ScanCodeResult) => void = () => {};
  onResultsChange: (results: ScanCodeResult[]) => void = () => {};
  onCancel: () => void = () => {};
  onError: (error: Object) => void = () => {};

  @State private permissionState: PermissionState = 'checking';
  @State private viewState: ScanViewState = 'idle';
  @State private tracks: TrackedCode[] = [];
  @State private torchOn: boolean = false;
  @State private galleryBusy: boolean = false;
  @State private gallerySelection: boolean = false;
  @State private galleryImageUri: string = '';
  @State private galleryImageWidth: number = 0;
  @State private galleryImageHeight: number = 0;
  @State private galleryImageOrientation: number = 1;
  @State private selectionSnapshot?: image.PixelMap = undefined;
  @State private selectedTrackId: number = -1;
  @State private errorMessage: string = '';
  @State private topInset: number = 0;
  @State private bottomInset: number = 0;
  @State private viewportWidth: number = 0;
  @State private viewportHeight: number = 0;

  private readonly context: common.Context = getContext(this) as common.Context;
  private readonly componentId: string = `scankit_surface_${nextSurfaceId++}`;
  private xcomponentController: XComponentController = new XComponentController();
  private resolved: ResolvedScanKitOptions = resolveScanKitOptions();
  private session?: ScanSession;
  private surfaceReady: boolean = false;
  private startRequested: boolean = false;
  private alive: boolean = true;
  private resultDelivered: boolean = false;
  private cancelDelivered: boolean = false;
  private previousStatusBarColor: string = '';
  private currentWindow?: window.Window;
  private visibilityCallback?: (visible: boolean) => void;
  private resumeAfterForeground: boolean = false;
  private selectionTimer?: number;

  aboutToAppear(): void {
    this.resolved = resolveScanKitOptions(this.options);
    this.session = new ScanSession(this.context, this.resolved, {
      onStateChange: (state: ScanViewState, message?: string): void => {
        if (!this.alive) {
          return;
        }
        this.viewState = state;
        if (state === 'starting' || state === 'scanning') {
          this.resetSelectionView();
        }
        if (state === 'starting') {
          // A new camera session starts with the flash off even when the
          // previous session was stopped while the torch was enabled.
          this.torchOn = false;
        }
        if (state === 'finished' || state === 'idle' || state === 'error') {
          this.releaseSelectionSnapshot();
        }
        if (state === 'error') {
          this.startRequested = false;
          this.errorMessage = message ?? '相机启动失败，请重试。';
        }
      },
      onTracksChange: (tracks: TrackedCode[]): void => {
        if (!this.alive) {
          return;
        }
        this.tracks = tracks;
        const results: ScanCodeResult[] = [];
        for (const track of tracks) {
          results.push(track.result);
        }
        this.onResultsChange(results);
      },
      onResult: (result: ScanCodeResult): void => {
        this.resultDelivered = true;
        this.onResult(result);
      },
      onSessionError: (error: Object): void => {
        const scanError = error instanceof ScanKitError
          ? error
          : new ScanKitError(ScanErrorCode.CAMERA_UNAVAILABLE, String(error));
        this.onError(scanError);
      },
      onSelectionSnapshot: (snapshot: image.PixelMap | undefined): void => {
        if (!this.alive) {
          if (snapshot !== undefined) {
            void snapshot.release();
          }
          return;
        }
        const previous = this.selectionSnapshot;
        this.selectionSnapshot = snapshot;
        if (previous !== undefined) {
          void previous.release();
        }
      },
    });
    this.controller?.attach(this.session);
    void this.checkPermission();
    void this.loadInsets();
    void this.registerWindowLifecycle();
    void setScannerStatusBar(this.context).then((previous: string) => {
      this.previousStatusBarColor = previous;
    });
  }

  aboutToDisappear(): void {
    this.alive = false;
    this.clearSelectionTimer();
    this.releaseSelectionSnapshot();
    if (this.session !== undefined) {
      this.controller?.detach(this.session);
    }
    void this.session?.stop();
    if (this.currentWindow !== undefined && this.visibilityCallback !== undefined) {
      try {
        this.currentWindow.off('windowVisibilityChange', this.visibilityCallback);
      } catch (error) {
        console.warn(`Unregister window visibility callback failed: ${String(error)}`);
      }
    }
    void restoreStatusBar(this.context, this.previousStatusBarColor);
  }

  private async registerWindowLifecycle(): Promise<void> {
    try {
      this.currentWindow = await window.getLastWindow(this.context);
      if (!this.alive) {
        return;
      }
      this.visibilityCallback = (visible: boolean): void => {
        if (visible) {
          if (this.resumeAfterForeground && !this.galleryBusy) {
            this.resumeAfterForeground = false;
            void this.session?.resumeAfterGallery();
          }
          return;
        }
        if (this.galleryBusy) {
          return;
        }
        const state = this.session?.getState();
        if (state === 'scanning' || state === 'settling' || state === 'starting') {
          this.resumeAfterForeground = true;
          void this.session?.pauseForGallery();
        }
      };
      this.currentWindow.on('windowVisibilityChange', this.visibilityCallback);
    } catch (error) {
      console.warn(`Register window visibility callback failed: ${String(error)}`);
    }
  }

  private async loadInsets(): Promise<void> {
    const insets = await getWindowInsets(this.context);
    if (this.alive) {
      this.topInset = insets.top;
      this.bottomInset = insets.bottom;
    }
  }

  private async checkPermission(): Promise<void> {
    this.permissionState = 'checking';
    try {
      const granted = await requestCameraPermission(this.context);
      if (!this.alive) {
        return;
      }
      if (granted) {
        this.permissionState = 'granted';
        this.startRequested = false;
        this.startWhenReady();
      } else {
        this.permissionState = 'denied';
      }
    } catch (error) {
      if (!this.alive) {
        return;
      }
      this.permissionState = 'denied';
      const scanError = error instanceof ScanKitError
        ? error
        : new ScanKitError(ScanErrorCode.PERMISSION_DENIED, String(error));
      this.errorMessage = scanError.message;
      this.onError(scanError);
    }
  }

  private startWhenReady(): void {
    if (!this.alive || this.permissionState !== 'granted' || !this.surfaceReady ||
        this.viewportWidth <= 0 || this.viewportHeight <= 0 || this.startRequested) {
      return;
    }
    this.startRequested = true;
    this.errorMessage = '';
    this.selectedTrackId = -1;
    this.session?.updateViewport(this.viewportWidth, this.viewportHeight);
    void this.session?.start(this.xcomponentController.getXComponentSurfaceId());
  }

  private retryCamera(): void {
    this.startRequested = false;
    this.startWhenReady();
  }

  private async closeScanner(): Promise<void> {
    if (this.cancelDelivered || this.resultDelivered) {
      return;
    }
    this.cancelDelivered = true;
    this.clearSelectionTimer();
    await this.session?.stop();
    this.onCancel();
  }

  private async toggleTorch(): Promise<void> {
    const next = !this.torchOn;
    try {
      await this.session?.setTorch(next);
      this.torchOn = next;
    } catch (error) {
      this.showToast('当前设备不支持闪光灯');
    }
  }

  private async openGallery(): Promise<void> {
    if (this.galleryBusy || this.session === undefined) {
      return;
    }
    this.galleryBusy = true;
    this.resetSelectionView();
    await this.session.pauseForGallery();
    try {
      const uri = await pickImageUri();
      if (!this.alive) {
        return;
      }
      if (uri === undefined) {
        await this.session.resumeAfterGallery();
        return;
      }
      const gallery = await decodeImageUriWithMetadata(this.context, uri, this.resolved);
      const results = gallery.results;
      if (!this.alive) {
        return;
      }
      if (results.length === 0) {
        this.showToast('未识别到二维码或条码');
        await this.session.resumeAfterGallery();
        return;
      }
      this.galleryImageUri = uri;
      this.galleryImageWidth = gallery.imageWidth;
      this.galleryImageHeight = gallery.imageHeight;
      this.galleryImageOrientation = gallery.orientation;
      this.gallerySelection = true;
      this.selectedTrackId = -1;
      if (!this.resolved.multiMode && results.length > 1) {
        this.session.showGalleryResults([results[0]]);
      } else {
        this.session.showGalleryResults(results);
      }
      if (results.length === 1 && this.resolved.autoSelectSingle) {
        this.session.select(results[0]);
      }
    } catch (error) {
      console.warn(`Gallery scan failed: ${String(error)}`);
      this.showToast('图片识别失败，请换一张重试');
      await this.session.resumeAfterGallery();
    } finally {
      if (this.alive) {
        this.galleryBusy = false;
      }
    }
  }

  private rescan(): void {
    this.resetSelectionView();
    void this.session?.rescan();
  }

  private resetSelectionView(): void {
    this.gallerySelection = false;
    this.galleryImageUri = '';
    this.galleryImageWidth = 0;
    this.galleryImageHeight = 0;
    this.galleryImageOrientation = 1;
    this.selectedTrackId = -1;
    this.clearSelectionTimer();
    this.releaseSelectionSnapshot();
  }

  private releaseSelectionSnapshot(): void {
    const snapshot = this.selectionSnapshot;
    this.selectionSnapshot = undefined;
    if (snapshot !== undefined) {
      void snapshot.release();
    }
  }

  private selectTrack(track: TrackedCode): void {
    if (this.selectedTrackId >= 0) {
      return;
    }
    this.selectedTrackId = track.id;
    this.clearSelectionTimer();
    this.selectionTimer = setTimeout(() => {
      this.selectionTimer = undefined;
      this.session?.select(track.result);
    }, 180);
  }

  private clearSelectionTimer(): void {
    if (this.selectionTimer !== undefined) {
      clearTimeout(this.selectionTimer);
      this.selectionTimer = undefined;
    }
  }

  private showToast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 2000 });
    } catch (error) {
      console.warn(`Show toast failed: ${String(error)}`);
    }
  }

  private galleryLayout(): ImageContainLayout | undefined {
    if (!this.gallerySelection || this.galleryImageOrientation !== 1) {
      return undefined;
    }
    return calculateContainLayout(this.galleryImageWidth, this.galleryImageHeight,
      this.viewportWidth, this.viewportHeight);
  }

  private markerPoint(track: TrackedCode): ScanPoint | undefined {
    const center = track.result.center;
    if (center === undefined || !Number.isFinite(center.x) || !Number.isFinite(center.y)) {
      return undefined;
    }
    if (!this.gallerySelection) {
      return {
        x: center.x * this.viewportWidth,
        y: center.y * this.viewportHeight,
      };
    }
    const layout = this.galleryLayout();
    if (layout === undefined) {
      return undefined;
    }
    return mapImageNormalizedPoint(center, layout);
  }

  private markerX(track: TrackedCode): number {
    return this.markerPoint(track)?.x ?? 0;
  }

  private markerY(track: TrackedCode): number {
    return this.markerPoint(track)?.y ?? 0;
  }

  private markerVisible(track: TrackedCode): boolean {
    const point = this.markerPoint(track);
    if (point === undefined) {
      return false;
    }
    const marginX = this.viewportWidth * 0.08;
    const marginY = this.viewportHeight * 0.08;
    return point.x >= -marginX && point.x <= this.viewportWidth + marginX &&
      point.y >= -marginY && point.y <= this.viewportHeight + marginY;
  }

  private unpositionedTracks(): TrackedCode[] {
    if (this.viewState !== 'selecting') {
      return [];
    }
    const unresolved: TrackedCode[] = [];
    for (const track of this.tracks) {
      if (!this.markerVisible(track)) {
        unresolved.push(track);
      }
    }
    return unresolved;
  }

  private markerVisibility(track: TrackedCode): Visibility {
    const visible = this.markerVisible(track) &&
      !(this.selectedTrackId >= 0 && this.selectedTrackId !== track.id);
    return visible ? Visibility.Visible : Visibility.None;
  }

  private fallbackPanelHeight(count: number): number {
    return Math.min(230, 54 * count + 54);
  }

  @Builder
  topBar() {
    Row() {
      if (this.resolved.showClose) {
        Stack() {
          if (this.gallerySelection) {
            Circle({ width: 36, height: 36 })
              .fill('rgba(0, 0, 0, 0.38)')
          }
          Image($rawfile('icons/close.svg'))
            .width(22)
            .height(22)
        }
        .width(44)
        .height(44)
        .onClick(() => {
          void this.closeScanner();
        })
      } else {
        Row().width(44).height(44)
      }
      Text(this.resolved.title)
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
        .textAlign(TextAlign.Center)
        .layoutWeight(1)
      Row().width(44).height(44)
    }
    .width('100%')
    .height(48)
    .padding({ left: 4, right: 4 })
    .position({ x: 0, y: this.topInset + 4 })
    .zIndex(20)
  }

  @Builder
  selectionHint() {
    Row() {
      Text(this.gallerySelection ? '点击图片上的标记选择要打开的码' : '扫描到多个码，请选择一个打开')
        .fontSize(14)
        .fontColor(Color.White)
        .textAlign(TextAlign.Center)
        .padding({ left: 14, right: 14, top: 8, bottom: 8 })
        .backgroundColor('rgba(0, 0, 0, 0.38)')
        .borderRadius(18)
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .position({ x: 0, y: this.topInset + 64 })
    .hitTestBehavior(HitTestMode.Transparent)
    .zIndex(20)
  }

  @Builder
  rescanAction() {
    Row() {
      Text('重新扫描')
        .fontSize(14)
        .fontColor(Color.White)
        .padding({ left: 22, right: 22, top: 10, bottom: 10 })
        .backgroundColor('rgba(0, 0, 0, 0.58)')
        .borderRadius(20)
        .onClick(() => {
          this.rescan();
        })
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .position({ x: 0, y: this.viewportHeight - this.bottomInset - 62 })
    .zIndex(20)
  }

  @Builder
  bottomControls() {
    Row({ space: 72 }) {
      if (this.resolved.showTorch) {
        Column({ space: 7 }) {
          Stack() {
            Circle({ width: 48, height: 48 })
              .fill(this.torchOn ? this.resolved.accentColor : 'rgba(0, 0, 0, 0.46)')
            Image($rawfile('icons/torch.svg'))
              .width(23)
              .height(23)
          }
          .width(48)
          .height(48)
          Text('手电筒')
            .fontSize(12)
            .fontColor(Color.White)
        }
        .onClick(() => {
          void this.toggleTorch();
        })
      }
      if (this.resolved.showAlbum) {
        Column({ space: 7 }) {
          Stack() {
            Circle({ width: 48, height: 48 })
              .fill('rgba(0, 0, 0, 0.46)')
            Image($rawfile('icons/album.svg'))
              .width(23)
              .height(23)
          }
          .width(48)
          .height(48)
          Text('相册')
            .fontSize(12)
            .fontColor(Color.White)
        }
        .onClick(() => {
          void this.openGallery();
        })
      }
    }
    .justifyContent(FlexAlign.Center)
    .width('100%')
    .position({ x: 0, y: this.viewportHeight - this.bottomInset - 104 })
    .zIndex(15)
  }

  @Builder
  permissionView() {
    Column({ space: 16 }) {
      Text('需要相机权限')
        .fontSize(20)
        .fontWeight(FontWeight.Medium)
        .fontColor(Color.White)
      Text(this.errorMessage.length > 0 ? this.errorMessage : '扫码需要使用相机，请允许访问。')
        .fontSize(14)
        .fontColor('rgba(255, 255, 255, 0.68)')
        .textAlign(TextAlign.Center)
        .padding({ left: 36, right: 36 })
      Button('允许相机权限')
        .width(220)
        .height(44)
        .backgroundColor(this.resolved.accentColor)
        .fontColor(Color.White)
        .onClick(() => {
          void this.checkPermission();
        })
      Button('打开系统设置')
        .width(220)
        .height(44)
        .backgroundColor('#2A2F38')
        .fontColor(Color.White)
        .onClick(() => {
          void openApplicationSettings(this.context);
        })
      Text('关闭')
        .fontSize(14)
        .fontColor('rgba(255, 255, 255, 0.6)')
        .padding(12)
        .onClick(() => {
          void this.closeScanner();
        })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor('#111418')
  }

  @Builder
  errorView() {
    Column({ space: 14 }) {
      Text('相机暂时无法启动')
        .fontSize(20)
        .fontColor(Color.White)
        .fontWeight(FontWeight.Medium)
      Text(this.errorMessage)
        .fontSize(13)
        .fontColor('rgba(255, 255, 255, 0.62)')
        .textAlign(TextAlign.Center)
        .maxLines(3)
        .padding({ left: 36, right: 36 })
      Button('重试')
        .width(200)
        .height(42)
        .backgroundColor(this.resolved.accentColor)
        .fontColor(Color.White)
        .onClick(() => {
          this.retryCamera();
        })
      Text('关闭')
        .fontSize(14)
        .fontColor('rgba(255, 255, 255, 0.6)')
        .padding(12)
        .onClick(() => {
          void this.closeScanner();
        })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor('#111418')
  }

  build() {
    Stack() {
      if (this.permissionState === 'granted') {
        XComponent({
          id: this.componentId,
          type: XComponentType.SURFACE,
          controller: this.xcomponentController,
        })
          .width('100%')
          .height('100%')
          .onLoad(() => {
            this.surfaceReady = true;
            this.startWhenReady();
          })
          .onDestroy(() => {
            this.surfaceReady = false;
          })
          .visibility(this.viewState === 'selecting' ? Visibility.Hidden : Visibility.Visible)
      }

      if (this.viewState === 'selecting' && !this.gallerySelection &&
          this.selectionSnapshot !== undefined) {
        Image(this.selectionSnapshot)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
      }

      if (this.gallerySelection && this.viewState === 'selecting' &&
          this.galleryImageUri.length > 0) {
        Image(this.galleryImageUri)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Contain)
          .backgroundColor(Color.Black)
      }

      if (this.viewState === 'selecting' && !this.gallerySelection) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('rgba(0, 0, 0, 0.5)')
          .hitTestBehavior(HitTestMode.Transparent)
          .zIndex(1)
      }

      if (this.resolved.scanMode === 'frame' &&
          (this.viewState === 'scanning' || this.viewState === 'settling' ||
           this.viewState === 'starting')) {
        ScanFrameOverlay({
          viewportWidth: this.viewportWidth,
          viewportHeight: this.viewportHeight,
          accentColor: this.resolved.accentColor,
          hint: this.resolved.hint,
          active: this.viewState !== 'starting',
        })
      }

      if (this.resolved.scanMode === 'fullScreen' &&
          (this.viewState === 'scanning' || this.viewState === 'settling')) {
        FullScreenScanLine({
          viewportHeight: this.viewportHeight,
          accentColor: this.resolved.accentColor,
        })
      }

      if (this.viewState === 'selecting') {
        Stack() {
          ForEach(this.tracks, (track: TrackedCode) => {
            Stack() {
              Circle({ width: 32, height: 32 })
                .fill(this.resolved.accentColor)
                .stroke(Color.White)
                .strokeWidth(1.5)
              Text('→')
                .fontSize(20)
                .fontColor(Color.White)
                .textAlign(TextAlign.Center)
            }
            .width(32)
            .height(32)
            .position({ x: this.markerX(track), y: this.markerY(track) })
            .markAnchor({ x: 16, y: 16 })
            .visibility(this.markerVisibility(track))
            .scale({
              x: this.selectedTrackId === track.id ? 1.12 : 1,
              y: this.selectedTrackId === track.id ? 1.12 : 1,
            })
            .animation({ duration: 180, curve: Curve.EaseOut })
            .onClick(() => {
              this.selectTrack(track);
            })
          }, (track: TrackedCode): string => `marker_${track.id}`)
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.Transparent)
        .zIndex(10)
      }

      if (this.viewState === 'scanning' || this.viewState === 'settling') {
        this.topBar()
        this.bottomControls()
      } else if (this.viewState === 'selecting') {
        this.topBar()
        this.selectionHint()
        if (this.unpositionedTracks().length === 0) {
          this.rescanAction()
        }
      }

      if (this.viewState === 'selecting' && this.unpositionedTracks().length > 0) {
        Column() {
          CodeSelectionList({
            tracks: this.unpositionedTracks(),
            selectedTrackId: this.selectedTrackId,
            headerText: `选择其余 ${this.unpositionedTracks().length} 个码`,
            accentColor: this.resolved.accentColor,
            onSelect: (track: TrackedCode): void => {
              this.selectTrack(track);
            },
            onRescan: (): void => {
              this.rescan();
            },
          })
        }
        .width('100%')
        .position({
          x: 0,
          y: this.viewportHeight -
            this.fallbackPanelHeight(this.unpositionedTracks().length) - this.bottomInset,
        })
      }

      if (this.galleryBusy || this.viewState === 'starting' ||
          this.permissionState === 'checking') {
        Column({ space: 12 }) {
          Progress({ value: 0, total: 100, type: ProgressType.Ring })
            .width(38)
            .height(38)
            .color(this.resolved.accentColor)
          Text(this.galleryBusy ? '正在识别图片…' : '正在启动相机…')
            .fontSize(13)
            .fontColor(Color.White)
        }
        .padding(22)
        .borderRadius(14)
        .backgroundColor('rgba(0, 0, 0, 0.72)')
      }

      if (this.permissionState === 'denied') {
        this.permissionView()
      } else if (this.viewState === 'error') {
        this.errorView()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Color.Black)
    .onAreaChange((oldArea: Area, newArea: Area) => {
      this.viewportWidth = Number(newArea.width);
      this.viewportHeight = Number(newArea.height);
      this.session?.updateViewport(this.viewportWidth, this.viewportHeight);
      this.startWhenReady();
    })
  }
}
