import { abilityAccessCtrl, bundleManager, common, Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { ScanErrorCode, ScanKitError } from '../api/errors';

const CAMERA_PERMISSION = 'ohos.permission.CAMERA';

export async function hasCameraPermission(context: common.Context): Promise<boolean> {
  try {
    const bundleInfo = await bundleManager.getBundleInfoForSelf(
      bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION);
    const tokenId = bundleInfo.appInfo.accessTokenId;
    const status = abilityAccessCtrl.createAtManager().checkAccessTokenSync(tokenId, CAMERA_PERMISSION);
    return status === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
  } catch (error) {
    console.error(`Check camera permission failed: ${String(error)}`);
    return false;
  }
}

export async function requestCameraPermission(context: common.Context): Promise<boolean> {
  if (await hasCameraPermission(context)) {
    return true;
  }
  try {
    const atManager = abilityAccessCtrl.createAtManager();
    const result = await atManager.requestPermissionsFromUser(context, [CAMERA_PERMISSION]);
    return result.authResults.length > 0 &&
      result.authResults[0] === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
  } catch (error) {
    const businessError = error as BusinessError;
    if (businessError.code === 12100001) {
      throw new ScanKitError(ScanErrorCode.INVALID_CONTEXT,
        'ScanKit requires a UIAbilityContext to request camera permission.');
    }
    console.error(`Request camera permission failed: ${String(error)}`);
    return false;
  }
}

export async function openApplicationSettings(context: common.Context): Promise<void> {
  try {
    const bundleInfo = await bundleManager.getBundleInfoForSelf(
      bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
    const want: Want = {
      bundleName: 'com.huawei.hmos.settings',
      abilityName: 'com.huawei.hmos.settings.MainAbility',
      uri: 'application_info_entry',
      parameters: {
        pushParams: bundleInfo.name,
      },
    };
    await (context as common.UIAbilityContext).startAbility(want);
  } catch (error) {
    console.error(`Open application settings failed: ${String(error)}`);
  }
}
