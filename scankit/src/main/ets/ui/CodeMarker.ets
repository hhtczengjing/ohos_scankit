@Component
export struct CodeMarker {
  selected: boolean = false;
  onTap: () => void = () => {};

  build() {
    Image(this.selected
      ? $rawfile('icons/scan_selected.svg')
      : $rawfile('icons/scan_selected2.svg'))
      .width(40)
      .height(40)
      .objectFit(ImageFit.Contain)
      .onClick(() => {
        this.onTap();
      })
  }
}
