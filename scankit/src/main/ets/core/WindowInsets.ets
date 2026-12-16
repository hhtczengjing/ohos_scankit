import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';

export interface WindowInsets {
  top: number;
  bottom: number;
}

export async function setScannerStatusBar(context: common.Context): Promise<string> {
  try {
    const currentWindow = await window.getLastWindow(context);
    const previous = currentWindow.getWindowSystemBarProperties().statusBarContentColor ?? '';
    console.info(`Save previous status bar color: ${previous}`);
    await currentWindow.setWindowSystemBarProperties({ statusBarContentColor: '#FFFFFF' });
    return previous;
  } catch (error) {
    console.warn(`Set scanner status bar failed: ${String(error)}`);
    return '';
  }
}

export async function restoreStatusBar(context: common.Context, previousColor: string): Promise<void> {
  try {
    const currentWindow = await window.getLastWindow(context);
    const restored = previousColor.length > 0 ? previousColor : '#000000';
    console.info(`Restore status bar color: ${restored}`);
    await currentWindow.setWindowSystemBarProperties({
      statusBarContentColor: restored,
    });
  } catch (error) {
    console.warn(`Restore status bar failed: ${String(error)}`);
  }
}

export async function getWindowInsets(context: common.Context): Promise<WindowInsets> {
  try {
    const currentWindow = await window.getLastWindow(context);
    if (!currentWindow.getWindowProperties().isLayoutFullScreen) {
      return { top: 0, bottom: 0 };
    }
    const avoidArea = currentWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
    const uiContext = currentWindow.getUIContext();
    return {
      top: uiContext.px2vp(avoidArea.topRect.height),
      bottom: uiContext.px2vp(avoidArea.bottomRect.height),
    };
  } catch (error) {
    console.warn(`Get window insets failed: ${String(error)}`);
    return { top: 0, bottom: 0 };
  }
}
