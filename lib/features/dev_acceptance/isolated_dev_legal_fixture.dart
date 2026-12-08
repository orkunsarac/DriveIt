import '../onboarding/models/legal_document_catalog.dart';

/// Synthetic documents used only by the isolated debug app profile.
/// They are deliberately pending and carry no approval metadata.
LegalDocumentCatalog isolatedDevLegalFixture() => LegalDocumentCatalog([
  _document('kvkk', 'Test amaçlı KVKK ekranı'),
  _document('privacy', 'Test amaçlı gizlilik ekranı'),
  _document('terms', 'Test amaçlı kullanım koşulları ekranı'),
  _document('consent', 'Test amaçlı açık rıza ekranı'),
  _document('deletion', 'Test amaçlı hesap silme ekranı'),
  _document('support', 'Test amaçlı destek ekranı'),
]);

LegalDocumentContent _document(String id, String title) => LegalDocumentContent(
  id: id,
  title: title,
  status: LegalDocumentStatus.pendingLegalReview,
  body:
      'SENTETİK GELİŞTİRME TESTİ İÇERİĞİ. Bu metin hukuki belge değildir, '
      'onaylanmamıştır ve herhangi bir hukuki kabul veya açık rıza oluşturmaz. '
      'Yalnızca DriveIt onboarding ekranlarının yerel, izole debug testinde '
      'görüntülenmesi için kullanılır.',
);
