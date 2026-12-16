import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
  }

  onDestroy(): void {
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        console.error(`Failed to load content: ${JSON.stringify(err)}`);
        return;
      }
      windowStage.getMainWindow().then((mainWindow) => {
        mainWindow.setWindowLayoutFullScreen(true).catch((error: Object) => {
          console.warn(`Set full-screen layout failed: ${String(error)}`);
        });
      }).catch((error: Object) => {
        console.warn(`Get main window failed: ${String(error)}`);
      });
    });
  }
}
