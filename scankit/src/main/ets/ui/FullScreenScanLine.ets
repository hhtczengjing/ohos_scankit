@Component
export struct FullScreenScanLine {
  viewportHeight: number = 0;
  accentColor: string = '#07C160';
  @State private progress: number = 0;
  private animationStarted: boolean = false;

  build() {
    Stack() {
      Row()
        .width('100%')
        .height(2)
        .linearGradient({
          angle: 90,
          colors: [
            ['#00000000', 0.0],
            [this.accentColor, 0.5],
            ['#00000000', 1.0],
          ],
        })
        .shadow({ radius: 12, color: this.accentColor, offsetX: 0, offsetY: 0 })
        .position({ x: 0, y: this.viewportHeight * 0.15 })
        .translate({ y: this.viewportHeight * 0.60 * this.progress })
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
    .onAreaChange(() => {
      if (this.animationStarted) {
        return;
      }
      this.animationStarted = true;
      animateTo({
        duration: 3000,
        iterations: -1,
        curve: Curve.Linear,
        playMode: PlayMode.Normal,
      }, () => {
        this.progress = 1;
      });
    })
  }
}
