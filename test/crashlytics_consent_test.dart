import 'package:flutter_test/flutter_test.dart';
import 'package:libresco/objects/singletons/crash_reporter.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CrashReporter consent', () {
    test('null par défaut, choix persisté dans SharedPreferences', () async {
      SharedPreferences.setMockInitialValues({});
      final reporter = CrashReporter();

      expect(await reporter.loadConsent(), isNull);
      expect(reporter.consent, isNull);

      await reporter.setConsent(true);
      expect(reporter.consent, isTrue);
      expect(await reporter.loadConsent(), isTrue);

      await reporter.setConsent(false);
      expect(reporter.consent, isFalse);
      expect(await reporter.loadConsent(), isFalse);
    });
  });
}
