import { common } from '@kit.AbilityKit';
import { ResolvedScanKitOptions, ScanCodeResult } from '../api/types';
import { ScanKitView } from './ScanKitView';

export interface ScanModalParams {
  context: common.Context;
  options?: ResolvedScanKitOptions;
  widthVp: number;
  heightVp: number;
  onFinish: (result: ScanCodeResult | null) => void;
  onScanError: (error: Object) => void;
}

@Builder
export function scanModalBuilder(params: ScanModalParams) {
  ScanKitView({
    options: params.options,
    onResult: (result: ScanCodeResult): void => {
      params.onFinish(result);
    },
    onCancel: (): void => {
      params.onFinish(null);
    },
    onError: (error: Object): void => {
      params.onScanError(error);
    },
  })
    .width(params.widthVp)
    .height(params.heightVp)
}
