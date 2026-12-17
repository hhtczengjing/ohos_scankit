@Component
export struct CodeMarker {
  selected: boolean = false;
  showDot: boolean = false;
  onTap: () => void = () => {};

  build() {
    Image(this.selected || this.showDot
      ? $rawfile('icons/scan_selected.svg')
      : $rawfile('icons/scan_selected2.svg'))
      .width(32)
      .height(32)
      .objectFit(ImageFit.Contain)
      .onClick(() => {
        this.onTap();
      })
  }
}
