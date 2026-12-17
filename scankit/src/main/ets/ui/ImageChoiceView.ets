import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { ScanCodeResult, ScanPoint } from '../api/types';
import { TrackedCode } from '../core/CodeTracker';
import { getWindowInsets } from '../core/WindowInsets';
import { calculateContainLayout, ImageContainLayout, mapImageNormalizedPoint } from '../geometry/ImageLayout';
import { CodeSelectionList } from './CodeSelectionList';

@Component
export struct ImageChoiceView {
  context: common.Context = getContext(this) as common.Context;
  sourceUri: string = '';
  sourcePixelMap?: image.PixelMap;
  results: ScanCodeResult[] = [];
  imageWidth: number = 0;
  imageHeight: number = 0;
  orientation: number = 1;
  title: string = '选择二维码';
  accentColor: string = '#07C160';
  onFinish: (result: ScanCodeResult | null) => void = () => {};

  @State private tracks: TrackedCode[] = [];
  @State private selectedTrackId: number = -1;
  @State private viewportWidth: number = 0;
  @State private viewportHeight: number = 0;
  @State private bottomInset: number = 0;
  @State private topInset: number = 0;
  private selectionTimer?: number;

  aboutToAppear(): void {
    const now = Date.now();
    const tracks: TrackedCode[] = [];
    for (let i = 0; i < this.results.length; i++) {
      tracks.push({ id: i + 1, result: this.results[i], lastSeen: now });
    }
    this.tracks = tracks;
    void getWindowInsets(this.context).then((insets) => {
      this.topInset = insets.top;
      this.bottomInset = insets.bottom;
    });
  }

  aboutToDisappear(): void {
    this.clearSelectionTimer();
  }

  private layout(): ImageContainLayout | undefined {
    if (this.orientation !== 1) {
      return undefined;
    }
    return calculateContainLayout(this.imageWidth, this.imageHeight,
      this.viewportWidth, this.viewportHeight);
  }

  private markerPoint(track: TrackedCode): ScanPoint | undefined {
    const center = track.result.center;
    if (center === undefined || !Number.isFinite(center.x) || !Number.isFinite(center.y)) {
      return undefined;
    }
    const layout = this.layout();
    if (layout === undefined) {
      return undefined;
    }
    return mapImageNormalizedPoint(center, layout);
  }

  private markerVisible(track: TrackedCode): boolean {
    const point = this.markerPoint(track);
    if (point === undefined) {
      return false;
    }
    return point.x >= 0 && point.x <= this.viewportWidth &&
      point.y >= 0 && point.y <= this.viewportHeight;
  }

  private unpositionedTracks(): TrackedCode[] {
    const unresolved: TrackedCode[] = [];
    for (const track of this.tracks) {
      if (!this.markerVisible(track)) {
        unresolved.push(track);
      }
    }
    return unresolved;
  }

  private panelHeight(count: number): number {
    return Math.min(230, 54 * count + 54);
  }

  private selectTrack(track: TrackedCode): void {
    if (this.selectedTrackId >= 0) {
      return;
    }
    this.selectedTrackId = track.id;
    this.clearSelectionTimer();
    this.selectionTimer = setTimeout(() => {
      this.selectionTimer = undefined;
      this.onFinish(track.result);
    }, 180);
  }

  private clearSelectionTimer(): void {
    if (this.selectionTimer !== undefined) {
      clearTimeout(this.selectionTimer);
      this.selectionTimer = undefined;
    }
  }

  @Builder
  topBar() {
    Row() {
      Stack() {
        Circle({ width: 36, height: 36 })
          .fill('rgba(0, 0, 0, 0.38)')
        Image($rawfile('icons/close.svg'))
          .width(22)
          .height(22)
      }
      .width(44)
      .height(44)
      .onClick(() => {
        this.clearSelectionTimer();
        this.onFinish(null);
      })
      Text(this.title)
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
  hint() {
    Row() {
      Text('点击图片上的标记选择要识别的二维码')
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

  build() {
    Stack() {
      if (this.sourceUri.length > 0) {
        Image(this.sourceUri)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Contain)
          .backgroundColor(Color.Black)
      } else if (this.sourcePixelMap !== undefined) {
        Image(this.sourcePixelMap)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Contain)
          .backgroundColor(Color.Black)
      }

      Stack() {
        ForEach(this.tracks, (track: TrackedCode) => {
          Stack() {
            Circle({ width: 32, height: 32 })
              .fill(this.accentColor)
              .stroke(Color.White)
              .strokeWidth(1.5)
            Text('→')
              .fontSize(20)
              .fontColor(Color.White)
              .textAlign(TextAlign.Center)
          }
          .width(32)
          .height(32)
          .position({
            x: this.markerPoint(track)?.x ?? 0,
            y: this.markerPoint(track)?.y ?? 0,
          })
          .markAnchor({ x: 16, y: 16 })
          .visibility(this.markerVisible(track) &&
            !(this.selectedTrackId >= 0 && this.selectedTrackId !== track.id)
            ? Visibility.Visible : Visibility.None)
          .scale({
            x: this.selectedTrackId === track.id ? 1.12 : 1,
            y: this.selectedTrackId === track.id ? 1.12 : 1,
          })
          .animation({ duration: 180, curve: Curve.EaseOut })
          .onClick(() => {
            this.selectTrack(track);
          })
        }, (track: TrackedCode): string => `image_marker_${track.id}`)
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.Transparent)
      .zIndex(10)

      this.topBar()
      this.hint()

      if (this.unpositionedTracks().length > 0) {
        Column() {
          CodeSelectionList({
            tracks: this.unpositionedTracks(),
            selectedTrackId: this.selectedTrackId,
            headerText: '选择一个二维码',
            showRescan: false,
            accentColor: this.accentColor,
            onSelect: (track: TrackedCode): void => {
              this.selectTrack(track);
            },
          })
        }
        .width('100%')
        .position({
          x: 0,
          y: this.viewportHeight - this.panelHeight(this.unpositionedTracks().length) - this.bottomInset,
        })
        .zIndex(20)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Color.Black)
    .onAreaChange((oldArea: Area, newArea: Area) => {
      this.viewportWidth = Number(newArea.width);
      this.viewportHeight = Number(newArea.height);
    })
  }
}
