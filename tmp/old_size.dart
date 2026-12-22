/// Default window size for the boot window. Sized to land on the desktop
/// shell band (>= 1000) so the two-pane frame is visible from the first
/// launch; real surfaces (history panel, settings, files) manage their own
/// geometry.
const Size _kDefaultWindowSize = Size(1180, 760);