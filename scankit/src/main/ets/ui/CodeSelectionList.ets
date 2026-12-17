import { ScanCodeResult } from '../api/types';
import { TrackedCode } from '../core/CodeTracker';
import { scanFormatLabel } from '../core/ScanFormatMapper';

@Component
export struct CodeSelectionList {
  @Prop tracks: TrackedCode[] = [];
  @Prop selectedTrackId: number = -1;
  @Prop headerText: string = '';
  @Prop showRescan: boolean = true;
  accentColor: string = '#0A59F7';
  onSelect: (track: TrackedCode) => void = () => {};
  onRescan: () => void = () => {};

  private listHeight(): number {
    return Math.min(230, 54 * this.tracks.length + 54);
  }

  build() {
    Column() {
      Row() {
        Text(this.headerText.length > 0
          ? this.headerText
          : `发现 ${this.tracks.length} 个码，点击选择`)
          .fontSize(14)
          .fontColor(Color.White)
          .layoutWeight(1)
        if (this.showRescan) {
          Text('重新扫描')
            .fontSize(13)
            .fontColor(this.accentColor)
            .padding({ left: 8, top: 6, bottom: 6 })
            .onClick(() => {
              this.onRescan();
            })
        }
      }
      .width('100%')
      .padding({ left: 16, right: 12, top: 10, bottom: 6 })

      List({ space: 4 }) {
        ForEach(this.tracks, (track: TrackedCode) => {
          ListItem() {
            Row({ space: 12 }) {
              Image(track.id === this.selectedTrackId
                ? $rawfile('icons/scan_selected.svg')
                : $rawfile('icons/scan_selected2.svg'))
                .width(28)
                .height(28)
                .objectFit(ImageFit.Contain)
              Column({ space: 2 }) {
                Text(scanFormatLabel(track.result.format))
                  .fontSize(12)
                  .fontColor('#9CA3AF')
                Text(track.result.value)
                  .fontSize(14)
                  .fontColor(Color.White)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 9, bottom: 9 })
            .borderRadius(10)
            .backgroundColor(track.id === this.selectedTrackId ? '#243451' : '#262B33')
            .onClick(() => {
              this.onSelect(track);
            })
          }
        }, (track: TrackedCode): string => `${track.id}`)
      }
      .width('100%')
      .height(this.listHeight() - 48)
      .padding({ left: 12, right: 12, bottom: 10 })
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .backgroundColor('#171A20')
    .borderRadius({ topLeft: 18, topRight: 18 })
  }
}
