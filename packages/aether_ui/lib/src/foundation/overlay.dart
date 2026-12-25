enum AetherOverlayLayer {
  drawer(100),
  dialog(200),
  popover(300),
  menu(400),
  commandPalette(500),
  toast(600),
  tooltip(700);

  const AetherOverlayLayer(this.z);
  final int z;
}
