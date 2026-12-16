# ohos_scankit

微信式全屏扫码组件，包含可复用 HAR `@devzeng/scankit` 和示例 App。

- 支持二维码、Code 39/93/128、Codabar、EAN-8/13、UPC-A/E、ITF-14、Data Matrix、PDF417、Aztec 等格式。
- 支持多码识别、实时码点标记、底部结果列表和点选返回。
- 默认使用 iOS 风格无框全屏扫描线，也可切换为带遮罩和四角的取景框模式。
- 支持基于微信候选二维码角点的自动拉近，远处小码识别失败时逐步放大。
- 相机帧先交给微信 QR 引擎，ScanKit 负责条码、补充二维码和识别兜底；重复结果优先保留微信文本、原始字节和角点。
- 提供一行调用的全屏弹窗 `ScanKit.open()`，也提供可嵌入页面的 `ScanKitView`。
- 支持相册选图、手电筒、权限引导、后台停止相机和状态栏恢复。

## 环境要求

- HarmonyOS `5.0.0(12)`（API 12）及以上，Stage 模型。
- 编译可使用较新的 HarmonyOS SDK；代码未使用 API 12 之后的 `ScanResult.source`、`isGS1` 等字段。
- 相机设备；微信 HAR 包含 `arm64-v8a`、`x86_64` 原生库。
- 相册使用系统 PhotoViewPicker，不需要相册读取权限。

> 当前已在较新的 HarmonyOS 真机上完成相机和图片识别验证；API 12 真机/云测仍需在发布前补测。

## 目录

```text
scankit/                  扫码组件 HAR
entry/                    示例 App
scripts/                  构建与发布辅助脚本
```

## 依赖与安装

`scankit` 已声明对 `@devzeng/wechat_qrcode` 的依赖。当前该包尚未正式发布到 ohpm，因此本仓库根 `oh-package.json5` 临时使用 `overrides` 指向本机相邻工程的构建产物：

```json5
{
  "overrides": {
    "@devzeng/wechat_qrcode": "file:../ohos_wechat_qrcode/wechat_qrcode/build/default/outputs/default/wechat_qrcode.har"
  }
}
```

这是**本地开发期间的临时配置**，不需要编写同步脚本，也不代表发布后的接入方式。如果该路径在本机不存在，可将 override 改为自己的微信 HAR 路径；待 `@devzeng/wechat_qrcode` 发布到 ohpm 后，直接删除 `overrides` 并重新执行 `ohpm install` 即可。

两个包发布后，第三方只需安装 `@devzeng/scankit`，微信识别能力会作为传递依赖自动引入：

```shell
ohpm install @devzeng/scankit
```

entry 模块也可以显式声明：

```json5
{
  "dependencies": {
    "@devzeng/scankit": "^0.1.0"
  }
}
```

发布前如需在其他工程中本地验证，可构建 `scankit.har`，通过 `file:` 依赖引入，并在该工程根目录临时 override 微信 HAR；配置方式与本仓库当前开发方式一致。

## 权限

在接入方 HAP 的 `src/main/module.json5` 中声明相机权限和用途说明：

```json5
{
  "module": {
    "requestPermissions": [
      {
        "name": "ohos.permission.CAMERA",
        "reason": "$string:permission_reason_camera",
        "usedScene": {
          "abilities": ["EntryAbility"],
          "when": "always"
        }
      },
      {
        "name": "ohos.permission.VIBRATE"
      }
    ]
  }
}
```

- `CAMERA` 必需；`permission_reason_camera` 需要接入方在自己的字符串资源中定义，例如“用于扫描二维码和条形码”。
- `VIBRATE` 可选。未声明或用户关闭触觉反馈时，震动会被安全跳过，不影响结果返回。

## 快速开始：一行打开全屏扫码

```ts
import { common } from '@kit.AbilityKit';
import { ScanKit, ScanCodeResult, ScanFormat } from '@devzeng/scankit';

async function scan(context: common.Context): Promise<void> {
  try {
    const result: ScanCodeResult | null = await ScanKit.open(context, {
      formats: [ScanFormat.ALL],
      multiMode: true,
      autoSelectSingle: true,
      enableWechatQr: true,
      showAlbum: true,
      showTorch: true,
      title: '扫一扫',
      scanMode: 'fullScreen',
      autoZoom: true,
      hint: '将二维码 / 条码放入框内', // 仅 scanMode: 'frame' 显示
    });

    if (result === null) {
      // 用户关闭页面或系统返回取消扫码。
      return;
    }
    console.info(`内容：${result.value}`);
    console.info(`格式：${result.format}，来源：${result.source}`);
  } catch (error) {
    // 窗口无效、重复打开、弹窗失败等。
    console.error(`ScanKit failed: ${String(error)}`);
  }
}
```

`ScanKit.open()` 使用 `ComponentContent + openCustomDialog`，不需要接入方注册扫码页面路由。用户取消时返回 `null`；同一时间只允许一个弹窗扫码会话，重复调用会抛出 `ALREADY_OPEN`。

如果希望页面内容延伸到状态栏/导航区域，可在宿主 Ability 中调用：

```ts
windowStage.getMainWindow().then((win) => {
  win.setWindowLayoutFullScreen(true);
});
```

组件会读取安全区并临时把状态栏图标调整为白色，关闭后恢复原颜色。它不会永久修改宿主的窗口方向或全屏状态。

## 嵌入已有页面

```ts
import { common } from '@kit.AbilityKit';
import {
  ScanKitView,
  ScanKitController,
  ScanCodeResult,
} from '@devzeng/scankit';

@Entry
@Component
struct EmbeddedScanPage {
  private controller: ScanKitController = new ScanKitController();

  build() {
    Stack() {
      ScanKitView({
        controller: this.controller,
        options: {
          multiMode: true,
          autoSelectSingle: true,
          title: '嵌入扫码',
        },
        onResult: (result: ScanCodeResult): void => {
          console.info(result.value);
        },
        onCancel: (): void => {
          // 关闭当前宿主页面。
        },
        onError: (error: Object): void => {
          console.error(String(error));
        },
      })
        .width('100%')
        .height('100%')
    }
  }
}
```

控制器：

```ts
controller.rescan();
await controller.setTorch(true);
```

嵌入组件会在 `aboutToDisappear`、结果确认、相册切换和窗口不可见时停止/释放相机。请不要同时显示两个有效相机预览。

## 图片识别

识别已知图片 URI：

```ts
const codes = await ScanKit.scanImage(context, imageUri, {
  formats: [ScanFormat.ALL],
  enableWechatQr: true,
});
```

直接打开系统相册并识别：

```ts
const codes = await ScanKit.scanGallery(context, {
  multiMode: true,
});
// 用户取消选择时返回 []；未识别到码也返回 []。
```

图片识别同样先尝试微信，再使用 ScanKit 补充条码和兜底。微信识别前会处理常见 EXIF Orientation（1/3/6/8）。

## 结果结构

```ts
interface ScanCodeResult {
  value: string;
  format: ScanFormat;
  scanType: scanCore.ScanType;
  source: 'wechat' | 'scankit';
  rawBytes?: Uint8Array;
  center?: ScanPoint;
  corners?: ScanPoint[];
  bounds?: ScanRect;
}
```

- `value` 对应 ScanKit 的 `originalValue`。
- `rawBytes` 仅微信结果提供，可用于包含嵌入 NUL 或非 UTF-8 内容的场景。
- `center`、`corners`、`bounds` 是相对于可见预览的归一化坐标，通常位于 `[0, 1]`；超出裁剪区域的码可能略小于 0 或大于 1。
- 相册中的 ScanKit 结果不返回推测坐标，避免 EXIF 方向和原图坐标不一致。

## 主要选项

| 字段 | 默认值 | 说明 |
| --- | --- | --- |
| `formats` | `[ALL]` | 识别格式；可指定 `QR_CODE`、`CODE_128`、`EAN_13` 等 |
| `multiMode` | `true` | 多码时显示列表；`false` 时从多码中选择最靠近中心的一个 |
| `autoSelectSingle` | `true` | 只有一个码时是否自动返回；`false` 时仍需点击 |
| `enableWechatQr` | `true` | 微信 QR 优先；失败自动降级 ScanKit |
| `showAlbum` | `true` | 显示相册入口 |
| `showTorch` | `true` | 显示手电筒入口 |
| `showClose` | `true` | 显示左上角关闭按钮 |
| `vibrateOnSuccess` | `true` | 确认结果时震动，需要可选 VIBRATE 权限 |
| `title` | `扫一扫` | 顶部标题 |
| `hint` | `将二维码 / 条码放入框内` | 仅 `scanMode: 'frame'` 时显示的取景框提示 |
| `accentColor` | `#07C160` | 扫描线/扫描框和操作强调色；多码选择图标沿用参考示例的蓝色资源 |
| `scanMode` | `fullScreen` | `fullScreen`：无遮罩、无角框、无提示的全宽扫描线；`frame`：保留取景框、四角和提示 |
| `autoZoom` | `true` | 相机未识别到码时，根据微信候选角点自动拉近；可设为 `false` 关闭。仅作用于相机扫码 |

## 错误码

`ScanKitError.code`：

- `INVALID_CONTEXT`：没有可用窗口或不是有效的 UIAbility 上下文。
- `ALREADY_OPEN`：已有弹窗扫码会话。
- `INVALID_ARGUMENT`：参数非法，例如空图片 URI。
- `CAMERA_UNAVAILABLE`：无后置相机、预览 profile 不兼容、闪光灯不可用等。
- `PERMISSION_DENIED`：权限流程异常；用户拒绝时组件会显示重新授权和系统设置入口。
- `GALLERY_UNAVAILABLE`、`INTERNAL`、`CANCELED`：相册、识别和取消相关错误。

## 实现说明与限制

- 相机使用 CameraKit 双路预览：一路显示，一路通过 ImageReceiver 获取 YUV 帧；识别单飞并丢帧，避免任务堆积。
- 微信使用 Y 平面灰度识别，ScanKit 使用紧凑 NV21 数据。不同设备的 `rowStride` 已按行复制。
- `frame` 模式的取景框是视觉提示，不是硬性识别裁剪区域；`fullScreen` 模式不显示遮罩、角框和提示文字，识别区域仍是完整预览。
- 自动拉近只在 `scanning` 状态且本帧没有解码结果时工作，候选点来自微信检测器。关闭微信引擎、微信初始化失败或仅识别一维码时不会产生候选点，自动拉近随之失效。
- 自动拉近只放大、不因候选消失而自动缩小；重扫或重新启动相机会恢复到 1 倍。它不是双指缩放，当前也未实现前置镜像、点击对焦和手动捏合缩放。
- `scanMode` 和 `autoZoom` 只影响相机扫码；`scanImage`、`scanGallery` 会忽略这两个选项。
- 弹窗尺寸在打开时按当前窗口计算，旋转屏幕后建议关闭并重新打开；嵌入组件可随宿主布局变化重新计算坐标。
- 微信图片识别不处理 EXIF 镜像类方向值（2/4/5/7）；常见旋转值 1/3/6/8 已处理。
- 相机和 ScanKit 的系统能力取决于设备；不支持时会显示错误或回退。
- 发布前请在 API 12 真机覆盖相机启动、相册和权限流程。

## 开发与验证

```shell
ohpm install

# HAR
hvigorw --mode module -p module=scankit@default -p product=default assembleHar

# Demo HAP
hvigorw --mode module -p module=entry@default -p product=default assembleHap

# 纯逻辑单元测试
hvigorw test --mode module -p module=scankit@default -p product=default
```

已验证：

- 16 个坐标变换、结果合并、轨迹跟踪、选项默认值和自动拉近纯逻辑单元测试全部通过。
- 真机单码识别、微信来源和原始字节返回。
- 真机双码实时标记，标记位置与二维码中心对齐。
- 内置双码图片通过微信返回两个结果。
- 弹窗关闭、系统返回取消、状态栏恢复和嵌入页面启动。
- 本地临时 override 微信 HAR 的开发构建通过；正式发布前还需在无 override 的环境验证 ohpm 传递依赖。

## 第三方许可

本项目自身代码使用 MIT 许可证。微信 QR、ZXing、OpenCV、Protobuf 和 Caffe 模型的许可与再分发要求见：

- [THIRD_PARTY_NOTICE.md](./THIRD_PARTY_NOTICE.md)
- [THIRD_PARTY_LICENSES.md](./THIRD_PARTY_LICENSES.md)
- [SCANKIT_SAMPLE_LICENSE.txt](./SCANKIT_SAMPLE_LICENSE.txt)：多码选择图标来自 HarmonyOS 官方 ScanKit 示例项目，遵循 Apache License 2.0。

再分发 `wechat_qrcode.har` 前请确认这些声明和模型许可要求。
