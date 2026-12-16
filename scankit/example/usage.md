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
