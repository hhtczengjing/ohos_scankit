import { router } from '@kit.ArkUI';
import {
  ScanCodeResult,
  ScanFormat,
  ScanKitView,
  scanFormatLabel,
} from '@devzeng/scankit';

@Entry
@Component
struct EmbeddedScanPage {
  @State private result: ScanCodeResult | null = null;

  onBackPress(): boolean {
    router.back();
    return true;
  }

  build() {
    Stack() {
      ScanKitView({
        options: {
          formats: [ScanFormat.ALL],
          multiMode: true,
          autoSelectSingle: true,
          enableWechatQr: true,
          showAlbum: true,
          showTorch: true,
          showClose: true,
          title: '嵌入扫码',
        },
        onResult: (result: ScanCodeResult): void => {
          this.result = result;
        },
        onCancel: (): void => {
          router.back();
        },
      })
        .width('100%')
        .height('100%')

      if (this.result !== null) {
        Column({ space: 10 }) {
          Text('识别结果')
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
          Text(this.result.value)
            .fontSize(14)
            .fontColor('#D1D5DB')
            .width('100%')
            .maxLines(5)
          Text(`${scanFormatLabel(this.result.format)} · ` +
            `${this.result.source === 'wechat' ? '微信 QR' : 'ScanKit'}`)
            .fontSize(12)
            .fontColor('#07C160')
          Button('返回首页')
            .width('100%')
            .height(42)
            .backgroundColor('#07C160')
            .fontColor(Color.White)
            .margin({ top: 6 })
            .onClick(() => {
              router.back();
            })
        }
        .width('86%')
        .padding(20)
        .backgroundColor('#1F242C')
        .borderRadius(16)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Color.Black)
  }
}
