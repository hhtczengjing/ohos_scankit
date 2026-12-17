# ScanKit usage

The complete integration guide, permissions, API examples and limitations are in [../README.md](../README.md).

Quick example:

```ts
const result = await ScanKit.open(context, {
  multiMode: true,
  autoSelectSingle: true,
  enableWechatQr: true,
  scanMode: 'fullScreen', // or 'frame'
  autoZoom: true,
});
```

`ScanKit.open()` resolves to `null` when the user cancels. Use `ScanKitView` when the scanner must be embedded in an existing page.

For long-press image actions, check for a QR code without showing UI:

```ts
const hasQr = await ScanKit.hasQrCode(context, imageUri);
```

Recognize one QR directly or let the user choose among multiple results:

```ts
const outcome = await ScanKit.recognizeQrCode(context, imageUri, {
  accentColor: '#07C160',
});
if (outcome.status === 'selected' && outcome.result) {
  console.info(outcome.result.value);
}
```

Both methods accept a local URI or a caller-owned PixelMap. Network URLs are not accepted; the caller must download them first. PixelMap ownership remains with the caller.

`enableWechatQr` defaults to `true`; title, accent color and other options also have built-in defaults. Use `ScanKit.setDefaultOptions({...})` to set process-wide defaults, with per-call options taking precedence.
