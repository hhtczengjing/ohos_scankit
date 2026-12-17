import { display } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { CameraFrame } from './CameraFrameSource';
import { resolveQuarterTurn } from '../geometry/PreviewTransform';

/**
 * Converts the Y plane of a camera frame into a rotated grayscale PixelMap.
 * The resulting image can be rendered with ImageFit.Cover behind selection
 * markers, matching the center-cropped camera preview.
 */
export async function createCameraFrameSnapshot(frame: CameraFrame,
                                                cameraOrientation: number): Promise<image.PixelMap> {
  const pixelCount = frame.width * frame.height;
  if (pixelCount <= 0 || frame.buffer.byteLength < pixelCount) {
    throw new Error('Camera frame does not contain a complete Y plane.');
  }
  const yPlane = new Uint8Array(frame.buffer, 0, pixelCount);
  const rgba = new Uint8Array(pixelCount * 4);
  for (let i = 0; i < pixelCount; i++) {
    const value = yPlane[i];
    const offset = i * 4;
    rgba[offset] = value;
    rgba[offset + 1] = value;
    rgba[offset + 2] = value;
    rgba[offset + 3] = 255;
  }

  const pixelMap = await image.createPixelMap(rgba.buffer, {
    size: { width: frame.width, height: frame.height },
    pixelFormat: image.PixelMapFormat.RGBA_8888,
    editable: false,
  });

  let displayRotation = 0;
  try {
    displayRotation = display.getDefaultDisplaySync().rotation;
  } catch (error) {
    displayRotation = 0;
  }
  const quarterTurn = resolveQuarterTurn(cameraOrientation, displayRotation);
  if (quarterTurn === 1) {
    await pixelMap.rotate(90);
  } else if (quarterTurn === 2) {
    await pixelMap.rotate(180);
  } else if (quarterTurn === 3) {
    await pixelMap.rotate(270);
  }
  return pixelMap;
}
