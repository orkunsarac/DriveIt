import 'package:driveit_project/features/dev_acceptance/isolated_dev_legal_fixture.dart';
import 'package:driveit_project/features/onboarding/screens/onboarding_screen.dart';
import 'package:driveit_project/features/onboarding/services/onboarding_permission_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _GrantedPermissions implements OnboardingPermissionGateway {
  const _GrantedPermissions();

  static const snapshot = OnboardingPermissionSnapshot(
    locationGranted: true,
    locationPermanentlyDenied: false,
    notificationGranted: true,
  );

  @override
  Future<OnboardingPermissionSnapshot> readStatus() async => snapshot;

  @override
  Future<OnboardingPermissionSnapshot> requestSequentially() async => snapshot;

  @override
  Future<bool> openSettings() async => false;
}

void main() {
  testWidgets(
    'six-page isolated onboarding finishes without legal acceptance',
    (tester) async {
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var completed = false;
      var enteredApp = false;

      await tester.pumpWidget(
        MaterialApp(
          home: OnboardingScreen(
            legalTestMode: true,
            legalCatalogLoader: () async => isolatedDevLegalFixture(),
            permissionService: const _GrantedPermissions(),
            loadLocalProfile: false,
            profileReadyLoader: () async => false,
            installCompletionWriter: () async => completed = true,
            onEnterApp: () => enteredApp = true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('1 / 6'), findsOneWidget);

      await tester.tap(find.text('Başlayalım'));
      await tester.pumpAndSettle();
      expect(find.text('2 / 6'), findsOneWidget);
      await tester.tap(find.text('Devam Et'));
      await tester.pumpAndSettle();
      expect(find.text('3 / 6'), findsOneWidget);
      await tester.tap(find.text('Devam Et'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('continue_to_location_permission')),
      );
      await tester.pumpAndSettle();
      expect(find.text('4 / 6'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('isolated_legal_test_notice')),
        findsOneWidget,
      );

      for (final title in [
        'Test amaçlı KVKK ekranı',
        'Test amaçlı gizlilik ekranı',
        'Test amaçlı kullanım koşulları ekranı',
      ]) {
        await tester.tap(find.byKey(ValueKey('open_$title')));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('SENTETİK GELİŞTİRME TESTİ'),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('close_legal_document')));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const ValueKey('open_security_warning')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Anladım'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Test İçeriğini İnceledim, Devam Et'));
      await tester.pumpAndSettle();
      expect(find.text('5 / 6'), findsOneWidget);

      await tester.tap(find.text('Şimdilik Geç'));
      await tester.pumpAndSettle();
      expect(find.text('6 / 6'), findsOneWidget);
      await tester.tap(find.text("DriveIt'a Gir"));
      await tester.pumpAndSettle();

      expect(completed, isTrue);
      expect(enteredApp, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
