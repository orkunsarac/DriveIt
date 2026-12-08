import 'package:integration_test/integration_test.dart';

import '../test/legal_safety_onboarding_page_test.dart' as legal_regressions;

// UI-only release regression: approved documents are synthetic fixtures loaded
// by the test, never legal approval assets in the normal application APK.
// Does not create accounts, persist acceptance or touch GPS/owner stores.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  legal_regressions.main();
}
