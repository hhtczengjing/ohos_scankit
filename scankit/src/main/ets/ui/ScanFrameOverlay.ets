@Component
struct ScanCorner {
  cornerSize: number = 26;
  accentColor: string = '#07C160';
  borderTop: boolean = false;
  borderLeft: boolean = false;
  borderBottom: boolean = false;
  borderRight: boolean = false;

  build() {
    Row()
      .width(this.cornerSize)
      .height(this.cornerSize)
      .border({
        width: {
          top: this.borderTop ? 3 : 0,
          left: this.borderLeft ? 3 : 0,
          bottom: this.borderBottom ? 3 : 0,
          right: this.borderRight ? 3 : 0,
        },
        color: this.accentColor,
      })
  }
}

@Component
export struct ScanFrameOverlay {
  viewportWidth: number = 1;
  viewportHeight: number = 1;
  accentColor: string = '#07C160';
  hint: string = '';
  active: boolean = true;
  @State private lineOffset: number = 0;
  private animationStarted: boolean = false;

  private frameSize(): number {
    if (this.viewportWidth <= 1) {
      return 240;
    }
    return Math.min(272, this.viewportWidth * 0.68);
  }

  private frameLeft(): number {
    return Math.max(0, (this.viewportWidth - this.frameSize()) / 2);
  }

  private frameTop(): number {
    const centered = (this.viewportHeight - this.frameSize()) / 2 - 46;
    return Math.max(104, centered);
  }

  build() {
    Stack() {
      Column()
        .width('100%')
        .height(this.frameTop())
        .backgroundColor('rgba(0, 0, 0, 0.48)')
        .position({ x: 0, y: 0 })
      Column()
        .width('100%')
        .height(Math.max(0, this.viewportHeight - this.frameTop() - this.frameSize()))
        .backgroundColor('rgba(0, 0, 0, 0.48)')
        .position({ x: 0, y: this.frameTop() + this.frameSize() })
      Column()
        .width(this.frameLeft())
        .height(this.frameSize())
        .backgroundColor('rgba(0, 0, 0, 0.48)')
        .position({ x: 0, y: this.frameTop() })
      Column()
        .width(this.frameLeft())
        .height(this.frameSize())
        .backgroundColor('rgba(0, 0, 0, 0.48)')
        .position({ x: this.frameLeft() + this.frameSize(), y: this.frameTop() })

      Stack() {
        if (this.active) {
          Row()
            .width('78%')
            .height(2)
            .backgroundColor(this.accentColor)
            .shadow({ radius: 10, color: this.accentColor, offsetX: 0, offsetY: 0 })
            .translate({ y: this.lineOffset })
        }
        ScanCorner({ accentColor: this.accentColor, borderTop: true, borderLeft: true })
          .position({ x: 0, y: 0 })
        ScanCorner({ accentColor: this.accentColor, borderTop: true, borderRight: true })
          .position({ x: this.frameSize() - 26, y: 0 })
        ScanCorner({ accentColor: this.accentColor, borderBottom: true, borderLeft: true })
          .position({ x: 0, y: this.frameSize() - 26 })
        ScanCorner({ accentColor: this.accentColor, borderBottom: true, borderRight: true })
          .position({ x: this.frameSize() - 26, y: this.frameSize() - 26 })
      }
      .width(this.frameSize())
      .height(this.frameSize())
      .position({ x: this.frameLeft(), y: this.frameTop() })
      .onAreaChange(() => {
        if (!this.animationStarted && this.active) {
          this.animationStarted = true;
          animateTo({
            duration: 1800,
            iterations: -1,
            curve: Curve.Linear,
          }, () => {
            this.lineOffset = this.frameSize() - 4;
          });
        }
      })

      Text(this.hint)
        .fontSize(13)
        .fontColor('rgba(255, 255, 255, 0.82)')
        .textAlign(TextAlign.Center)
        .width('100%')
        .position({ x: 0, y: this.frameTop() + this.frameSize() + 20 })
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
