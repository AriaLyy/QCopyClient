const fs = require("fs");
const ROOT = "D:/WeokSpace/QCopyClient/apps/qcopy_app/";

const EDITS = [
  {
    file: "lib/features/pairing/guide/pairing_guide_providers.dart",
    from: "    } catch (_) {\n      results = const [];",
    to: "    } catch (e, st) {\n      logPipelineError('pairing.mdns', e, st);\n      results = const [];",
  },
  {
    file: "lib/features/pairing/guide/pairing_guide_providers.dart",
    from: "    } on PairingException catch (e) {",
    to: "    } on PairingException catch (e) {\n      logPipelineError('pairing.handshake', e);",
  },
  {
    file: "lib/features/pairing/guide/pairing_guide_providers.dart",
    from: "    } catch (e) {\n      final latest = state.valueOrNull;",
    to: "    } catch (e, st) {\n      logPipelineError('pairing.handshake', e, st);\n      final latest = state.valueOrNull;",
  },
  {
    file: "lib/services/sync_session.dart",
    from: "      } catch (_) {\n        // Network-level failure (unreachable, TLS, timeout): retry later.",
    to: "      } catch (e, st) {\n        logPipelineError('session.connect', e, st);\n        // Network-level failure (unreachable, TLS, timeout): retry later.",
  },
  {
    file: "lib/core/di/app_startup.dart",
    from: "      } on Object {\n        // Degraded outbound: manual send surfaces keep working.",
    to: "      } on Object catch (e) {\n        logPipelineError('startup.outbound', e);\n        // Degraded outbound: manual send surfaces keep working.",
  },
  {
    file: "lib/core/router/startup_gate.dart",
    from: "  } catch (_) {\n    return true;",
    to: "  } catch (e, st) {\n    logPipelineError('startup.needsPairing', e, st);\n    return true;",
  },
];

const IMP = "import 'package:qcopy_app/core/di/debug_log.dart';";
const NEEDS_IMP = [
  "lib/features/pairing/guide/pairing_guide_providers.dart",
  "lib/services/sync_session.dart",
  "lib/core/di/app_startup.dart",
  "lib/core/router/startup_gate.dart",
];

let touched = 0;
for (const edit of EDITS) {
  const abs = ROOT + edit.file;
  let s = fs.readFileSync(abs, "utf8").split("\r\n").join("\n");
  if (!s.includes(edit.from)) { console.error("MISS " + edit.file + ": " + edit.from.slice(0, 50)); continue; }
  s = s.replace(edit.from, edit.to);
  if (NEEDS_IMP.includes(edit.file) && !s.includes("debug_log.dart")) {
    const lines = s.split("\n");
    let last = -1;
    lines.forEach((l, i) => { if (l.startsWith("import ")) last = i; });
    lines.splice(last + 1, 0, IMP);
    s = lines.join("\n");
  }
  fs.writeFileSync(abs, s);
  touched++;
}
console.log("patched " + touched);
