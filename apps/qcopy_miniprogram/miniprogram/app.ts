// QCopy mini program entry (T-51): session lifecycle hooks.
import { session_manager } from "./utils/store/session_manager";

App({
  onLaunch() {
    // Pairing state determines whether we can connect at all.
  },
  onShow() {
    session_manager.on_app_show();
  },
  onHide() {
    session_manager.on_app_hide();
  },
});
