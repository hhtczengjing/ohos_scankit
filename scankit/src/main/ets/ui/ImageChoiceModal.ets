import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { ScanCodeResult } from '../api/types';
import { ImageChoiceView } from './ImageChoiceView';

export interface ImageChoiceModalParams {
  context: common.Context;
  sourceUri: string;
  sourcePixelMap?: image.PixelMap;
  results: ScanCodeResult[];
  imageWidth: number;
  imageHeight: number;
  orientation: number;
  title: string;
  accentColor: string;
  widthVp: number;
  heightVp: number;
  onFinish: (result: ScanCodeResult | null) => void;
}

@Builder
export function imageChoiceModalBuilder(params: ImageChoiceModalParams) {
  ImageChoiceView({
    context: params.context,
    sourceUri: params.sourceUri,
    sourcePixelMap: params.sourcePixelMap,
    results: params.results,
    imageWidth: params.imageWidth,
    imageHeight: params.imageHeight,
    orientation: params.orientation,
    title: params.title,
    accentColor: params.accentColor,
    onFinish: params.onFinish,
  })
    .width(params.widthVp)
    .height(params.heightVp)
}
