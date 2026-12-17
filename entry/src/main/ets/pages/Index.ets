import { common } from '@kit.AbilityKit';
import { router } from '@kit.ArkUI';
import { fileIo as fs } from '@kit.CoreFileKit';
import {
  ScanCodeResult,
  ScanFormat,
  ScanKit,
  ScanKitError,
  ScanKitOptions,
  scanFormatLabel,
} from '@devzeng/scankit';

@Entry
@Component
struct Index {
  @State private multiMode: boolean = true;
  @State private autoSelectSingle: boolean = true;
  @State private enableWechat: boolean = true;
  @State private qrOnly: boolean = false;
  @State private fullScreen: boolean = true;
  @State private autoZoom: boolean = true;
  @State private accentColor: string = '#07C160';
  @State private busy: boolean = false;
  @State private status: string = '点击下方按钮开始扫码';
  @State private statusIsError: boolean = false;
  @State private resultValue: string = '';
  @State private resultMeta: string = '';

  private context: common.Context = getContext(this) as common.Context;

  private buildOptions(): ScanKitOptions {
    return {
      formats: this.qrOnly ? [ScanFormat.QR_CODE] : [ScanFormat.ALL],
      multiMode: this.multiMode,
      autoSelectSingle: this.autoSelectSingle,
      enableWechatQr: this.enableWechat,
      showAlbum: true,
      showTorch: true,
      showClose: true,
      title: '扫一扫',
      scanMode: this.fullScreen ? 'fullScreen' : 'frame',
      autoZoom: this.autoZoom,
      accentColor: this.accentColor,
    };
  }

  private async openScanner(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.statusIsError = false;
    this.status = '正在打开相机…';
    try {
      const result = await ScanKit.open(this.context, this.buildOptions());
      if (result === null) {
        this.status = '已取消扫码';
        return;
      }
      this.showResult(result);
    } catch (error) {
      this.statusIsError = true;
      const scanError = error as ScanKitError;
      this.status = `打开扫码失败 [${scanError.code ?? 'UNKNOWN'}] ${scanError.message ?? String(error)}`;
    } finally {
      this.busy = false;
    }
  }

  private async scanGallery(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.statusIsError = false;
    this.status = '正在打开相册…';
    try {
      const results = await ScanKit.scanGallery(this.context, this.buildOptions());
      if (results.length === 0) {
        this.status = '未识别到二维码或条码';
        return;
      }
      this.showResult(results[0]);
      if (results.length > 1) {
        this.status = `图片中识别到 ${results.length} 个码，当前展示第一个`;
      }
    } catch (error) {
      this.statusIsError = true;
      this.status = `图片识别失败：${String(error)}`;
    } finally {
      this.busy = false;
    }
  }

  private async copyBundledImage(): Promise<string> {
    const bytes = await this.context.resourceManager.getRawFileContent('qr_multi.png');
    const path = `${this.context.filesDir}/qr_multi.png`;
    const file = fs.openSync(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
    try {
      const buffer = bytes.byteOffset === 0 && bytes.byteLength === bytes.buffer.byteLength
        ? bytes.buffer
        : bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
      fs.writeSync(file.fd, buffer);
    } finally {
      fs.closeSync(file);
    }
    return path;
  }

  private async scanBundledMultiImage(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.statusIsError = false;
    this.status = '正在识别内置多码图片…';
    try {
      const path = await this.copyBundledImage();

      const results = await ScanKit.scanImage(this.context, path, this.buildOptions());
      console.info(`Bundled multi-image result count: ${results.length}`);
      for (const item of results) {
        console.info(`Bundled code [${item.source}] ${item.value}`);
      }
      if (results.length === 0) {
        this.status = '未识别到二维码或条码';
        return;
      }
      this.showResult(results[0]);
      this.status = `图片中识别到 ${results.length} 个码，当前展示第一个`;
    } catch (error) {
      this.statusIsError = true;
      this.status = `内置图片识别失败：${String(error)}`;
    } finally {
      this.busy = false;
    }
  }

  private async checkBundledQr(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.statusIsError = false;
    this.status = '正在检测图片二维码…';
    try {
      const path = await this.copyBundledImage();
      const hasQr = await ScanKit.hasQrCode(this.context, path);
      this.status = `图片${hasQr ? '包含' : '不包含'}二维码`;
    } catch (error) {
      this.statusIsError = true;
      this.status = `图片二维码检测失败：${String(error)}`;
    } finally {
      this.busy = false;
    }
  }

  private async recognizeBundledQr(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.statusIsError = false;
    this.status = '正在识别图片二维码…';
    try {
      const path = await this.copyBundledImage();
      const outcome = await ScanKit.recognizeQrCode(this.context, path, {
        title: '选择二维码',
        accentColor: this.accentColor,
      });
      if (outcome.status === 'selected' && outcome.result !== undefined) {
        this.showResult(outcome.result);
      } else if (outcome.status === 'none') {
        this.status = '图片中未识别到二维码';
      } else {
        this.status = '已取消选择';
      }
    } catch (error) {
      this.statusIsError = true;
      this.status = `图片二维码识别失败：${String(error)}`;
    } finally {
      this.busy = false;
    }
  }

  private showResult(result: ScanCodeResult): void {
    this.resultValue = result.value;
    const engine = result.source === 'wechat' ? '微信 QR' : 'ScanKit';
    const rawLength = result.rawBytes?.length ?? 0;
    this.resultMeta = `${scanFormatLabel(result.format)} · ${engine}` +
      `${rawLength > 0 ? ` · 原始字节 ${rawLength}` : ''}`;
    this.status = '扫码成功';
    this.statusIsError = false;
  }

  @Builder
  switchRow(title: string, subtitle: string, value: boolean, onChange: (on: boolean) => void) {
    Row() {
      Column({ space: 3 }) {
        Text(title)
          .fontSize(15)
          .fontColor('#1F2937')
        Text(subtitle)
          .fontSize(12)
          .fontColor('#8A94A6')
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: value })
        .selectedColor('#07C160')
        .onChange((on: boolean) => {
          onChange(on);
        })
    }
    .width('100%')
    .padding({ top: 10, bottom: 10 })
  }

  @Builder
  colorDot(color: string) {
    Stack() {
      Circle({ width: 28, height: 28 })
        .fill(color)
      if (this.accentColor === color) {
        Text('✓')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
      }
    }
    .width(36)
    .height(36)
    .onClick(() => {
      this.accentColor = color;
    })
  }

  build() {
    Scroll() {
      Column({ space: 18 }) {
        Column({ space: 8 }) {
          Text('扫码 Kit')
            .fontSize(30)
            .fontWeight(FontWeight.Bold)
            .fontColor('#111827')
            .width('100%')
          Text('微信式全屏扫码 · 多码点选 · 微信 QR 优先')
            .fontSize(13)
            .fontColor('#6B7280')
            .width('100%')
        }
        .width('100%')
        .margin({ top: 50 })

        Column() {
          this.switchRow('多码识别', '发现多个码时停止相机并点选标记', this.multiMode, (on) => {
            this.multiMode = on;
          })
          Divider().color('#EEF0F3')
          this.switchRow('单码自动返回', '关闭后即使只有一个码也需点击', this.autoSelectSingle, (on) => {
            this.autoSelectSingle = on;
          })
          Divider().color('#EEF0F3')
          this.switchRow('微信二维码引擎优先', '关闭后完全使用 ScanKit', this.enableWechat, (on) => {
            this.enableWechat = on;
          })
          Divider().color('#EEF0F3')
          this.switchRow('仅识别二维码', '关闭后识别全部支持的条码格式', this.qrOnly, (on) => {
            this.qrOnly = on;
          })
          Divider().color('#EEF0F3')
          this.switchRow('全屏扫描线', '关闭后使用带遮罩和四角的取景框', this.fullScreen, (on) => {
            this.fullScreen = on;
          })
          Divider().color('#EEF0F3')
          this.switchRow('自动拉近', '远处二维码识别失败时自动放大', this.autoZoom, (on) => {
            this.autoZoom = on;
          })
          Divider().color('#EEF0F3')
          Row() {
            Column({ space: 3 }) {
              Text('主题配色')
                .fontSize(15)
                .fontColor('#1F2937')
              Text('应用于扫描线、标记和强调按钮')
                .fontSize(12)
                .fontColor('#8A94A6')
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            Row({ space: 4 }) {
              this.colorDot('#07C160')
              this.colorDot('#0A59F7')
              this.colorDot('#7A5AF8')
              this.colorDot('#F79009')
              this.colorDot('#F04438')
            }
          }
          .width('100%')
          .padding({ top: 10, bottom: 10 })
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
        .backgroundColor(Color.White)
        .borderRadius(16)

        Button(this.busy ? '处理中…' : (this.fullScreen ? '打开全屏扫码' : '打开框式扫码'))
          .width('100%')
          .height(50)
          .backgroundColor(this.accentColor)
          .fontColor(Color.White)
          .fontSize(16)
          .enabled(!this.busy)
          .onClick(() => {
            void this.openScanner();
          })

        Row({ space: 12 }) {
          Button('相册识别')
            .layoutWeight(1)
            .height(44)
            .backgroundColor('#E9F9F0')
            .fontColor('#06AD56')
            .enabled(!this.busy)
            .onClick(() => {
              void this.scanGallery();
            })
          Button('嵌入组件示例')
            .layoutWeight(1)
            .height(44)
            .backgroundColor('#F2F4F7')
            .fontColor('#344054')
            .onClick(() => {
              router.pushUrl({ url: 'pages/EmbeddedScanPage' });
            })
        }
        .width('100%')

        Button('识别内置多码图片（返回数组）')
          .width('100%')
          .height(40)
          .backgroundColor(Color.Transparent)
          .fontColor('#079455')
          .fontSize(14)
          .enabled(!this.busy)
          .onClick(() => {
            void this.scanBundledMultiImage();
          })

        Row({ space: 12 }) {
          Button('检测是否含二维码')
            .layoutWeight(1)
            .height(40)
            .backgroundColor(Color.Transparent)
            .fontColor('#079455')
            .fontSize(14)
            .enabled(!this.busy)
            .onClick(() => {
              void this.checkBundledQr();
            })
          Button('识别并选择结果')
            .layoutWeight(1)
            .height(40)
            .backgroundColor(Color.Transparent)
            .fontColor('#079455')
            .fontSize(14)
            .enabled(!this.busy)
            .onClick(() => {
              void this.recognizeBundledQr();
            })
        }
        .width('100%')

        Column({ space: 10 }) {
          Text('扫描结果')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor('#374151')
            .width('100%')
          Text(this.resultValue.length > 0 ? this.resultValue : this.status)
            .fontSize(14)
            .fontColor(this.statusIsError ? '#D92D20' : '#4B5563')
            .width('100%')
            .maxLines(6)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.resultMeta.length > 0) {
            Text(this.resultMeta)
              .fontSize(12)
              .fontColor('#98A2B3')
              .width('100%')
          }
          if (this.resultValue.length > 0) {
            Text(this.status)
              .fontSize(12)
              .fontColor(this.statusIsError ? '#D92D20' : '#079455')
              .width('100%')
          }
        }
        .width('100%')
        .padding(16)
        .backgroundColor(Color.White)
        .borderRadius(16)
      }
      .width('100%')
      .padding({ left: 20, right: 20, bottom: 36 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#F5F6F8')
    .scrollBar(BarState.Off)
  }
}
