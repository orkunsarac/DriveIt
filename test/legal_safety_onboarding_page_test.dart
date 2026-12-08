import 'package:driveit_project/features/onboarding/models/legal_document_catalog.dart';
import 'package:driveit_project/features/onboarding/screens/legal_safety_onboarding_page.dart';
import 'package:driveit_project/features/onboarding/screens/profile_onboarding_page.dart';
import 'package:driveit_project/features/onboarding/widgets/onboarding_primary_button.dart';
import 'package:driveit_project/features/dev_acceptance/isolated_dev_legal_fixture.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

LegalDocumentContent document(String id, String title, {String? body}) =>
    LegalDocumentContent(
      id: id,
      title: title,
      status: LegalDocumentStatus.approved,
      body: body ?? 'Approved fixture content for widget testing only.',
      version: 'test-1',
      approvalReference: 'SYNTHETIC-TEST-FIXTURE',
      approvedAt: DateTime.utc(2026, 1, 1),
    );

Future<void> pumpPage(
  WidgetTester tester, {
  required ValueChanged<bool> onContinued,
  LegalDocumentCatalogLoader? catalogLoader,
  Size size = const Size(430, 900),
  double textScale = 1,
  bool testMode = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: LegalSafetyOnboardingPage(
          onContinue: () => onContinued(true),
          catalogLoader: catalogLoader,
          testMode: testMode,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('pending legal drafts cannot be accepted or advance onboarding', (
    tester,
  ) async {
    var continued = false;
    await pumpPage(tester, onContinued: (_) => continued = true);

    expect(find.text('Yasal ve Güvenlik'), findsOneWidget);
    expect(find.textContaining('hukuk incelemesinde'), findsOneWidget);
    expect(
      find.text('Hukuki inceleme bekleniyor — kabul alınmıyor.'),
      findsNWidgets(3),
    );
    expect(
      find.byKey(const ValueKey('checkbox_KVKK Aydınlatma Metni')),
      findsNothing,
    );

    await tester.tap(find.byKey(const ValueKey('open_KVKK Aydınlatma Metni')));
    await tester.pumpAndSettle();
    expect(find.textContaining('HUKUKİ İNCELEME BEKLİYOR'), findsOneWidget);
    await tester.tap(find.text('Kapat'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('open_security_warning')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Anladım'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Okudum, Devam Et'), warnIfMissed: false);
    await tester.pump();

    expect(continued, isFalse);
  });

  testWidgets('isolated test fixture advances without legal acceptance', (
    tester,
  ) async {
    var continued = false;
    await pumpPage(
      tester,
      onContinued: (_) => continued = true,
      testMode: true,
      catalogLoader: () async => isolatedDevLegalFixture(),
    );

    expect(
      find.byKey(const ValueKey('isolated_legal_test_notice')),
      findsOneWidget,
    );
    expect(find.text('Test İçeriğini İnceledim, Devam Et'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('checkbox_Test amaçlı KVKK ekranı')),
      findsNothing,
    );

    for (final title in [
      'Test amaçlı KVKK ekranı',
      'Test amaçlı gizlilik ekranı',
      'Test amaçlı kullanım koşulları ekranı',
    ]) {
      await tester.tap(find.byKey(ValueKey('open_$title')));
      await tester.pumpAndSettle();
      expect(find.textContaining('SENTETİK GELİŞTİRME TESTİ'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('close_legal_document')));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byKey(const ValueKey('open_security_warning')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Anladım'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Test İçeriğini İnceledim, Devam Et'));
    await tester.pump();

    expect(continued, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('approved versioned documents can pass the UI gate', (
    tester,
  ) async {
    final catalog = LegalDocumentCatalog([
      document('kvkk', 'KVKK Aydınlatma Metni'),
      document('privacy', 'Gizlilik Politikası'),
      document('terms', 'Kullanım Koşulları'),
      document('consent', 'Açık Rıza Metni'),
    ]);
    var continued = false;
    await pumpPage(
      tester,
      onContinued: (_) => continued = true,
      catalogLoader: () async => catalog,
    );

    for (final title in <String>[
      'KVKK Aydınlatma Metni',
      'Gizlilik Politikası',
      'Kullanım Koşulları',
    ]) {
      await tester.tap(find.byKey(ValueKey('open_$title')));
      await tester.pumpAndSettle();
      expect(find.text('Sürüm test-1'), findsOneWidget);
      await tester.tap(find.text('Kapat'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('checkbox_$title')));
      await tester.pumpAndSettle();
    }

    await tester.tap(find.byKey(const ValueKey('open_security_warning')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Anladım'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Okudum, Devam Et'));
    await tester.pump();

    expect(continued, isTrue);
  });

  testWidgets(
    'long documents require their own end and explicit acceptance on a short large-text screen',
    (tester) async {
      final catalog = LegalDocumentCatalog([
        for (final id in ['kvkk', 'privacy', 'terms', 'consent'])
          document(
            id,
            id,
            body: List.filled(
              45,
              'Synthetic legal fixture; reading does not grant consent.',
            ).join('\n'),
          ),
      ]);
      var continued = false;
      await pumpPage(
        tester,
        onContinued: (_) => continued = true,
        catalogLoader: () async => catalog,
        size: const Size(360, 640),
        textScale: 1.5,
      );
      expect(tester.takeException(), isNull);

      Future<void> showCard(String id) async {
        await tester.ensureVisible(find.byKey(ValueKey('open_$id')));
        await tester.tap(find.byKey(ValueKey('open_$id')));
        await tester.pumpAndSettle();
      }

      Checkbox checkbox(String id) =>
          tester.widget<Checkbox>(find.byKey(ValueKey('checkbox_$id')));
      void attemptContinue() => tester
          .widget<OnboardingPrimaryButton>(find.byType(OnboardingPrimaryButton))
          .onPressed();

      await showCard('kvkk');
      expect(find.text('Metnin sonuna kadar kaydır.'), findsOneWidget);
      // Opening and closing before the end must not enable even the checkbox.
      await tester.tap(find.byKey(const ValueKey('close_legal_document')));
      await tester.pumpAndSettle();
      expect(checkbox('kvkk').onChanged, isNull);
      attemptContinue();
      expect(continued, isFalse);

      for (final id in ['kvkk', 'privacy', 'terms']) {
        await showCard(id);
        final scroll = find.byKey(ValueKey('document_scroll_$id'));
        await tester.drag(scroll, const Offset(0, -180));
        await tester.pumpAndSettle();
        expect(find.text('Metnin sonuna kadar kaydır.'), findsOneWidget);
        await tester.dragUntilVisible(
          find.byKey(ValueKey('document_end_$id')),
          scroll,
          const Offset(0, -400),
          maxIteration: 100,
        );
        // Reach the actual scroll extent, not merely a partially visible marker.
        final state = tester.state<ScrollableState>(
          find.descendant(of: scroll, matching: find.byType(Scrollable)).first,
        );
        state.position.jumpTo(state.position.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(find.text('Metnin tamamı görüntülendi.'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byKey(const ValueKey('close_legal_document')));
        await tester.pumpAndSettle();
        expect(checkbox(id).onChanged, isNotNull);
        expect(checkbox(id).value, isFalse);
        attemptContinue();
        expect(continued, isFalse);
        await tester.ensureVisible(find.byKey(ValueKey('checkbox_$id')));
        await tester.tap(find.byKey(ValueKey('checkbox_$id')));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(
        find.byKey(const ValueKey('open_security_warning')),
      );
      await tester.tap(find.byKey(const ValueKey('open_security_warning')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Anladım'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Okudum, Devam Et'));
      await tester.tap(find.text('Okudum, Devam Et'));
      await tester.pumpAndSettle();
      expect(continued, isTrue);

      // An unfinished install must not inherit read/accept state on recreation.
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpPage(
        tester,
        onContinued: (_) {},
        catalogLoader: () async => catalog,
      );
      expect(checkbox('kvkk').onChanged, isNull);
      expect(checkbox('kvkk').value, isFalse);
    },
  );

  testWidgets(
    'all approved documents plus safety advance to real profile page 5',
    (tester) async {
      final catalog = LegalDocumentCatalog([
        for (final id in ['kvkk', 'privacy', 'terms', 'consent'])
          document(id, id),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: LegalSafetyOnboardingPage(
                catalogLoader: () async => catalog,
                onContinue: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ProfileOnboardingPage(
                        loadLocalProfile: false,
                        onContinue: () {},
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final id in ['kvkk', 'privacy', 'terms']) {
        await tester.ensureVisible(find.byKey(ValueKey('open_$id')));
        await tester.tap(find.byKey(ValueKey('open_$id')));
        await tester.pumpAndSettle();
        expect(find.text('Metnin tamamı görüntülendi.'), findsOneWidget);
        await tester.tap(find.text('Kapat'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(ValueKey('checkbox_$id')));
        await tester.tap(find.byKey(ValueKey('checkbox_$id')));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(
        find.byKey(const ValueKey('open_security_warning')),
      );
      await tester.tap(find.byKey(const ValueKey('open_security_warning')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Anladım'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Okudum, Devam Et'));
      await tester.tap(find.text('Okudum, Devam Et'));
      await tester.pumpAndSettle();
      expect(find.byType(ProfileOnboardingPage), findsOneWidget);
      expect(find.text('5 / 6'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
