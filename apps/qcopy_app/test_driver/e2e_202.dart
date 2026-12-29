// flutter drive harness for the integration_test suite (issue #202 E2E).
//
//   flutter drive \
//     --driver=test_driver/e2e_202.dart \
//     --target=integration_test/e2e_202_menu.dart \
//     -d windows --debug
//
// The integration binding reports results back through this driver; input is
// dispatched at the FRAMEWORK level (PointerEvents inside the app), so the
// real mouse cursor and window focus stay untouched.
import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver();
