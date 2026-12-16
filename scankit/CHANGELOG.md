# Changelog

## Unreleased

- Add `scanMode: 'fullScreen' | 'frame'`, defaulting to `fullScreen`; full-screen mode has no dim mask, corners or hint and uses a full-width 3-second scan line.
- Add `autoZoom` (default `true`) with WeChat detector candidate quads, deadband, half-step blending, cooldown and device-range clamping.
- Require `@devzeng/wechat_qrcode` `^0.1.1` for candidate-point output.
- Fix rescan after multi-code selection so new frames use the current session generation and zoom resets to 1x.

## 0.1.0

- Initial release.
- CameraKit full-screen preview and ScanKit barcode decoding.
- WeChat QR priority with ScanKit fallback.
- Multi-code tracking, normalized coordinates, markers and selection list.
- `ScanKit.open`, `ScanKit.scanImage`, `ScanKit.scanGallery`, `ScanKitView` and `ScanKitController`.
- Gallery decoding, flashlight, permission guidance and lifecycle cleanup.
