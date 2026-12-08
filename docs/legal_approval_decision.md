# DriveIt — Tek hukuki içerik ve yayın karar paketi

Tarih: 4 Kasım 2026. **ONAYA SUNULAN TASLAK; YAYIN/AKTİVASYON ONAYI DEĞİLDİR.**
<!-- candidate-version:2026-11-04.review.1 -->

Bu dosya önceki `docs/privacy_review/privacy_policy_draft_tr.md`, `kvkk_information_notice_draft_tr.md`, `account_deletion_and_retention_draft_tr.md` ve `pgr7h_play_legal_drafts.md` taslaklarını güncelleyerek birleştirir. Eski dosyalar tarihsel kayıttır; bu dosyayla çelişen “destek seçilmedi”, “SMTP yok”, “52 migration yalnız yerelde” ifadeleri güncel karar değildir. PROD'a bağlanılmadı; mevcut kabul kayıtları ve kod incelendi. P2, migration ve önceki DEV kabulleri yeniden açılmadı.

**Karar:** Teknik içerik paketi onaya hazır; **hukuki onay ve yayın BLOCKED**. Aşağıdaki `[KARAR D…]` alanları çözülmeden hiçbir belge `approved` yapılamaz. D1, D2, D4, D5 ve D6'nın belirtilen ürün kararları onaylanmıştır; bu, açık teknik/hukuki yükümlülüklerin veya belgelerin onayı değildir. Paket adayı `2026-11-04.review.1`; yürürlük tarihi değildir.

## 1. Kod ve kabul kanıtlarıyla veri akışı

| Akış | Doğrulanan davranış / kaynak | Sınır ve karar |
| --- | --- | --- |
| Hesap | E-posta, Auth UID, doğrulama/oturum; parola TLS üzerinden Supabase Auth'a iletilir. Uygulama parolayı kalıcı tutacak biçimde tasarlanmamış; sunucu parola materyalinin sağlayıcı saklaması ayrı. `supabase_account_service.dart`, `owner_profile_gateway.dart` | Auth sağlayıcı logları/region/alt işleyen süreleri koddan çıkmaz. |
| Profil | `profiles`: username, display_name, avatar_url ve zamanlar; authenticated SELECT `USING(true)`. E-posta bu tabloda değil. `supabase/prod/bootstrap/202609220001_canonical_planet_base.sql` | “Profil yalnız size görünür” denemez. Avatar URL'si harici sunucuyu işaret edebilir. Yerel profil görseli ile bulutta profil URL'sini aynı veri sayma. D4. |
| GPS/sürüş | Kullanıcının başlattığı sürüşte koordinatlar, zaman, hız, yön, irtifa, doğruluk; süre, mesafe, yükseklik, telemetri ve Drive Score türevleri. `lib/models/{route_point,canonical_telemetry_point,drive_session,drive_score_record}.dart`, `gps_session_store.dart` | Sensörden mutlaka ivmeölçer verisi toplandığı varsayılmadı; hız/konumdan türetilen analizler ayrı. Arka planda/ekran kapalıyken aktif kayıt sürebilir; OS kesintileri mümkündür. |
| Cihaz depoları | SQLite GPS journal; Hive ve owner-scoped dosyalar/tercihler; Guest ve hesap alanları ayrı. Auth access/refresh tokenları Android destekli `FlutterSecureStorage` kasasında, receipt de güvenli depoda. `owner_session_vault.dart`, `owner_scoped_local_store.dart`, `install_onboarding_store.dart` | Bütün sürüş verisinin şifreli kasada olduğu söylenemez. Yerel sürüş TTL'si görülmedi. Android `allowBackup=false` ve exclusion kuralları eski yedekleri uzaktan silmez. |
| Kişisel bulut | Profil seçildiğinde uygun yeni hesap sürüşleri otomatik sync; canonical mutation, schema2 rota/telemetri, skor, kaynak kimliği, fingerprint/provenance ve işlem sırası Supabase Database/Storage/Functions üzerinden. `production_owner_runtime_factory.dart`, `supabase_owner_drive_sync_adapter.dart` | Her sürüş için ayrı yükleme onayı varmış gibi yazma. Guest/eski arşiv otomatik hesaba geçirilmez; mevcut açık transfer ayrı. Fingerprint anonimlik kanıtı değildir. |
| Planet | Ayrı yayın eylemi; private `world-drive-sources` kaynak GPS dosyası, yayın ve türetilmiş yol/section geometrileri. `lib/features/my_world/`, Planet bootstrap ve migrations | Public-ish topluluk geometrisi kişisel kaynakla aynı şey değil; kesin görünürlük ve kimlik sunumu D4. Kullanıcı “yayınla” eylemi tek başına hukuki açık rıza sayılmaz. |
| Harita/yol eşleme | Google Maps SDK; Mapbox Matching çağrısında koordinatlar/radiuslar HTTPS POST ile sağlayıcıya gider. `mapbox_road_matching_provider.dart:_matchChunk`, `pubspec.yaml` | Google SDK'nın tam telemetri/IP/tanımlayıcı alanları, sağlayıcı amaçları ve süreleri sözleşme/SDK belgeleriyle D3. Kodda doğrudan analytics/Crashlytics/Sentry bağımlılığı görülmemesi “hiç tanılama yok” kanıtı değil. |
| E-posta/web | Auth e-postası: Supabase→Resend→alıcı. Destek: support@driveit.com.tr→Cloudflare Email Routing→Google/Gmail ve yetkili operatör. Site Cloudflare Pages. P2 teslimat kabulü ve kullanıcı doğrulaması esas alındı | Alıcı Gmail adresi kamuya açık metinlere yazılmadı. Cloudflare erişim/güvenlik logları ve e-posta alt işleyenleri D3/D5. Varsayılan tanıtım build'i Auth SDK'sı içermez; gelecekte portal oturum/receipt saklaması farklıdır. |
| Cihaz doğrulama/poster | `local_auth` Android cihaz doğrulaması; `image_picker`/cropper ve yerel profil/poster üretimi | Biyometrik şablonun Supabase'e yüklendiğine dair kod yok; cihaz doğrulaması bu veriyle karıştırılmamalı. Kullanıcının dış paylaşımı ayrıca kendi eylemidir. |
| Grup Sürüşü | İstemci ve sunucu gate kapalı; P3 profilinde false | Bu paket Group Drive'ı açmaz veya açıkmış gibi anlatmaz. |

## 2. Saklama ve silmede gerçekten bilinenler

- `supabase/functions/delete-account/index.ts` kaynak sözleşmesi: JWT sunucu doğrulaması + aynı UID için mevcut parola doğrulaması + beklenen owner eşleşmesi; receipt hash ile request/run. Storage nesneleri kaldırılıp tekrar kontrol edilir, Planet kalan katkıları güvenle yeniden oluşturulur veya `blocked_planet` olur, DB purge ardından **Auth hesabı en son** silinir. `pending/busy/purged/blocked_planet` tek başına tamamlandı değildir. Kaynak dosyadaki dağıtılmamış web CORS değişiklikleri canlı kabul sayılmadı.
- `supabase/account-deletion/migrations/202611010001_account_deletion.sql` ve sonraki zincir: owner'a ait Phase8 cancellation/tombstone/lease/snapshot/change/manifest/upload intent/sequence, profil, ilgili Planet yayın/kaynak ilişkileri ve eski grup ilişkilerini kapsayan kontrollü temizlik. Sonraki replay/road-generation migration'ları diğer katkıları korur. Başka hesabın bağımsız verisi silinmez.
- Yerel SQLite/Hive/Guest/arşiv bu backend işlemiyle otomatik silinmez. Hesap silme UI'sının başarı bildirmesi cihazdaki bütün kopyaların yok olduğu anlamına gelmez; kullanıcıya cihaz-içi kaldırma yolu ayrıca anlatılmalıdır. Bu görev veri silmedi.
- `202611010009_account_deletion_auth_lifecycle.sql`: tamamlanınca job owner UID/e-posta alanları null yapılır. `202611010002_account_deletion_audit.sql`: tamamlanmış operasyonel receipt/job kayıtları **24 saat sonrası prune için uygun** olur; scheduler kapalı olduğundan 24 saatte otomatik silinme vaadi verilmez.
- `202611010025_account_deletion_retention_audit.sql`: ayrı append-only imha kanıtı; olay/operasyon UUID, durum ve zaman; teknik minimum **1096 gün**. Bu sayı bütün e-postalar/GPS için süre değildir. Otomatik süre sonu imhası yok; mutation trigger UPDATE/DELETE'i reddeder. Minimum süre sonunda imha/anonimleştirme prosedürü ve hukuki dayanak D5'te kararlaştırılmalı; sırf takvim geçti diye güvenlik trigger'ı kaldırılmaz.
- Yeni bir genel TTL yok: cihaz sürüşü, hesap/bulut, Planet kaynak/ortak geometri, hizmet logu, destek kutusu ve PROD backup için kesin azami süre bu incelemede kanıtlanmadı. R6-B3 **DEV** backup/restore PASS, PROD backup takvimi veya PROD yedeklerinden silme kanıtı değildir. “Tümü anında ve geri döndürülemez silinir”, “her şey 3 yıl tutulur” ya da “süre sonunda otomatik silinir” ifadeleri kullanılmayacak.

## 3. Yalnız ürün sahibi/hukukça tamamlanabilecek kararlar

| ID | Gerekli cevap | Hangi metni/yayını engeller? |
| --- | --- | --- |
| D1 | **Ürün sahibi ONAYLADI — D1-20261104-01:** veri sorumlusu ve hizmet sağlayıcı Orkun Saraç (gerçek kişi); geliştirici markası OSaracX, uygulama DriveIt, site driveit.com.tr, destek support@driveit.com.tr. İlk yayında şirket yok. Mevcut ikamet adresi yazılı başvuru adresi olarak kullanılabilir; zorunlu olmayan yerlerde kamuya açıklanmaz. Gelecekte hukuken geçerli ayrı iş/başvuru adresi seçilebilir. Şirketleşmede hukuki taraf, veri sorumluluğu, sağlayıcı sözleşmeleri ve marka/yazılım haklarının geçişi ayrı değerlendirilir. | **PENDING:** gerçek adresin güvenli kaydı ve yazılı başvuru için erişilebilirliği, hukuki uygunluk, VERBİS yükümlülüğü/istisnası ve gerekli adres açıklamalarının kapsamı. Adres sohbette istenmez veya GitHub'a, herkese açık yapılandırmaya ya da gereksiz kaynaklara eklenmez; gerektiğinde güvenli yerel giriş kullanılır. Yasal açıklama zorunluluğu varsa gizleme uyum sayılmaz. Kaynaklı değerlendirme: `docs/driveit_product_decisions.md`. |
| D2 | **PRODUCT_APPROVED — D2-20261104-01 (04.11.2026):** genel zorunlu açık rıza kullanılmaz; her amaç için KVKK m.5 şartı ayrıca belirlenir. Hukuken ayrı rıza gereken işlem varsa öncesinde özgür, ayrı seçim sunulur; ret yalnız ilgili özelliği etkiler ve temel sürüş kaydı, geçmiş ve diğer işlevler hukuken/teknik olarak mümkün olduğu ölçüde korunur. Geri almada işlem durdurulur ve mevcut verilerin hukuki durumu değerlendirilir. Android konum izni, Planet yayın düğmesi ve aydınlatmayı okuma tek başına genel açık rıza değildir. | **PENDING:** Hesap/Auth, GPS, otomatik bulut, Planet, harita/Mapbox, destek ve güvenlik/imha kayıtları için her amaç/veri kategorisinin nihai şartı doğrulanacak; mevcut adaylar `docs/driveit_legal_research_report.md` D2 matrisinde korunur. Rıza gerektiren işlemler kesinleşmedi; yeni rıza arayüzü uygulanmadı. D3 yurt dışı aktarım güvenceleri ayrıca tamamlanmalı. |
| D3 | Supabase/Resend/Cloudflare/Google/Mapbox rolleri, sözleşmeleri, kesin bölge/alt işleyenler ve KVKK m.9 kapsamında uygun aktarım düzeni; sağlayıcı verisi/süre envanteri. | Yurt dışı aktarım bölümü; bütün işlemler yalnız Frankfurt'tadır veya genel onay aktarımı çözer denemez. |
| D4 | **Ürün sahibi ONAYLADI — D4-20261104-01 (04.11.2026); 05.11.2026 güncellemesi PRODUCT_APPROVED:** ilk kapalı beta 18+ hedefli; profil dar, owner hesap/bulut verileri diğer kullanıcılara kapalı; Planet ayrı kullanıcı eylemi; Grup Sürüşü kapalı. Yalnız seçilen kullanıcı adı/takma ad gösterilir; normal geri çekme yoktur, hukuki silme ve varsa rıza geri alma hakları korunur. | Mevcut profil RLS ve Planet detay yolu bu karara göre ayrıca ele alınmalı; yaş beyanı gerçek yaş doğrulaması değildir. Görünür özet alanları, gizlilik/koşullar ve teknik/hukuki kabul bekliyor. Ayrıntılar: aşağıdaki güncelleme ve `docs/play_closed_beta_profile.md`. |
| D5 | **PRODUCT_APPROVED — D5-20261104-01 (04.11.2026); 05.11.2026 koşullu istisna:** kalıcı hesap silmede Auth/profil, hesaba bağlı bulut sürüşleri, GPS, rota, telemetri, Planet yayınları ve ilgili kişisel bağlantılar kaldırılır; yalnız gerçekten anonim olduğu kanıtlanan yol düzeyindeki ortak katkıların korunması hedeflenir. Başarı doğrulandıktan sonra mevcut cihazdaki ilgili SQLite/Hive verileri silinir; önceden mümkünse bağımsız konuma export sunulur. Silme, oturum kapatma/kullanıcı değiştirmeden ayrıdır ve yanlışlıkla veri kaybı önlenir. | **Teknik/hukuki uygulama PENDING:** anonimleştirme kanıtı yok; backend kısmi silme yapabilir, cihaz temizliği ve tam dışa aktarma yok; diğer cihazlar, saklama/log/yedek ve imha şartları açık. Güvenli anonimlik yoksa kişisel katkı kaldırılır veya yeniden hesaplanır. Ayrıntılar aşağıda ve ürün karar kaydında. |
| D6 | **Ürün sahibi ONAYLADI — D6-20261104-01:** ilk yetkili operatör Orkun Saraç; başvuru support@driveit.com.tr, yönlendirilen gelen kutusu özel operasyon posta kutusu; gerçek gelen teslimat PASS. KVKK ve hesap silme talepleri operatörce takip edilir; kimlik/yetki doğrulanmadan silme yapılmaz ve doğrulanmamış kişiye hesap varlığı açıklanmaz. Geçerli KVKK başvuruları en geç 30 günlük yanıt süresine göre takip edilir; genel destekten ayrılır. | **PENDING:** Gmail MFA doğrulaması; güvenli vaka/durum takibi; hesap erişimi olmayanlar için alternatif kimlik doğrulama; resmî KVKK başvuru kanalları; support adresiyle güvenli yanıt gönderimi; mesaj saklama/imha takvimi; 7 Kasım–2 Aralık 2026 erişim kısıtlılığında destek sürekliliği. Gelen teslimat PASS diğer operasyonların kabulü değildir. Ham kimlik belgesi rutin istenmeyecek. Ayrıntı: `docs/driveit_product_decisions.md`. |
| D7 | Nihai metinler, aday sürümün son kimliği, onay referansı ve onay tarihi; koşulların hizmet sağlayıcı/sorumluluk/uyuşmazlık hükümleri için hukuk kararı; yayın izni. | `approved` ve uygulama/web dağıtımı. Bu dosya yanıt verilmeden toplu onay kabul etmez. |

### D2/D4/D5 ürün tercihi güncellemesi — 05.11.2026

**PRODUCT_APPROVED; teknik uygulama, hukuki uygunluk ve kanıt PENDING.** Hesaplı kullanımda otomatik bulut sync hizmetin parçası olarak sürer; hesap oluşturulurken yerel sürüşten buluta veri akışı açıkça anlatılır. Bu tercih m.5/2-c gerekliliğini veya D3 m.9 güvencesini doğrulamaz.

Dünya/Planet yayını ayrı ve kullanıcı tarafından başlatılır; diğer kullanıcılara yalnız seçilen kullanıcı adı/takma ad gösterilir, e-posta, gerçek ad, Auth UID ve özel profil bilgileri sunulmaz. **D4-20261104-01 açıklaması:** dar profil ve ayrı yayın kararı korunurken, açık kalan yayın kimliği tercihi yalnız takma ad olarak belirlenmiştir; profiles RLS ve Planet SECURITY DEFINER yollarının teknik kabulü bekler. Kullanıcı normal kullanımda yayımladığı sürüşü geri çekemez; bu tercih geçerli hukuki silme taleplerini veya varsa rızanın geri alınmasından doğan yükümlülükleri sınırlamaz.

**D5-20261104-01 değişikliği:** hesap, özel sürüşler ve kişiyi belirleyen Planet bağlantıları silinir; gerçekten anonim hâle getirilebildiği kanıtlanan yol düzeyindeki ortak Dünya katkılarının korunması hedeflenir. Kullanıcı adını “Anonim” yapmak tek başına anonimleştirme değildir; yeniden ilişkilendirilebilir tekil GPS/rota/telemetri anonim veri diye saklanmaz. Güvenli anonimleştirme mümkün değilse kişisel katkı kaldırılır veya gerekli kısım yeniden hesaplanır. Ortak yol ve istatistiklerde gereksiz yeniden hesaplamadan kaçınılır; mevcut D5 cihaz silme kararı değişmez. Anonimlik, hukuki sonuç, yeniden hesaplama ve güvenli silme PENDING'dir.

GPS kaydı mümkün olduğunca cihazda bağımsız çalışır; Google Maps yalnız harita için gerekli teknik isteklere, Mapbox yalnız gerekli yol eşlemeye yöneliktir. Mapbox'a kullanıcı adı, e-posta veya Auth UID gönderilmemesi ürün tercihidir; rota koordinatları kişisel veri olabilir ve m.9 yükümlülüğü ayrıca değerlendirilir. Gerçek SDK/istek davranışı ve gereksiz veri gönderiminin önlenmesi doğrulanmadı. Ayrıntılı kayıt `docs/driveit_product_decisions.md` ve D2 matrisi içindedir.

## 4. Onaya sunulan kullanıcı metinleri

Bloklar önceki taslakların güncellenmiş içerikleridir; aynı dosyadan uygulama ve web kataloglarına hazırlanır. `[KARAR D…]` alanları son kullanıcıya yayımlanmaz; yayın öncesi tamamlanır. İfadeler teknik gerçekleri belirtir, bilinmeyen hukuki şartı karar verilmiş gibi göstermez.

### KVKK aydınlatma
<!-- legal:kvkk:start -->
Veri sorumlusu ve başvuru
DriveIt hizmeti kapsamında veri sorumlusu: [KARAR D1: ad/unvan ve adres]. Destek ve hesap silme başvurusu: support@driveit.com.tr. KVKK kapsamındaki geçerli başvuru yöntemleri ve varsa ek adresler: [KARAR D6]. Metin sürümü ve yürürlük tarihi: [KARAR D7].

Veriler, toplama yöntemi ve amaçlar
Hesap açılması/girişi sırasında e-posta, kullanıcı kimliği ve kimlik doğrulama bilgileri; profil için kullanıcı adı, görünen ad ve varsa profil görseli/URL'si işlenir. Aktif sürüşü siz başlattığınızda GPS koordinatları, zaman, hız, yön, irtifa ve doğruluk ile rota, süre, mesafe, sürüş ölçümleri ve Drive Score oluşturulur. Aktif sürüş kaydı ekran kapalıyken veya uygulama arka plandayken de sürebilir. Veriler cihazdan/izin verdiğiniz işletim sistemi hizmetlerinden, kullanıcı girdilerinden ve seçtiğiniz hesap/bulut/yayın işlemlerinden elde edilir.

Bu veriler hesabı ve profili sunmak, sürüşü kaydetmek/kurtarmak ve analiz etmek, hesap alanındaki uygun sürüşleri otomatik bulut senkronizasyonuyla yedeklemek, harita/yol eşleme sağlamak, ayrı yayın işleminizle Planet katkısı oluşturmak ve güvenlik/destek/silme taleplerini yürütmek için kullanılır. Misafir ve eski cihaz arşivi otomatik olarak başka hesaba taşınmaz. Her amaç için işleme hukuki şartı: [KARAR D2: amaç–veri–hukuki şart eşlemesi]. Bu aydınlatmayı okumanız açık rıza verdiğiniz anlamına gelmez.

Alıcılar ve aktarım
Hesap/bulut için Supabase; Auth e-postası için Resend ve alıcı e-posta sağlayıcısı; destek ve web için Cloudflare ile Google/Gmail; harita için Google Maps ve rota eşleme çağrısında Mapbox kullanılmaktadır. Yol eşlemede koordinatlar Mapbox'a iletilir. Planet'e ayrıca yayınladığınız katkıdan türetilen yollar/ayrıntılar diğer kullanıcılara sunulabilir. Kullanıcı adı, görünen ad ve avatar URL'si mevcut profil erişim kuralları kapsamında diğer giriş yapmış kullanıcılarca okunabilir. Kesin yayın alanları/kimlik sunumu: [KARAR D4]. Sağlayıcı rolleri, veri konumları ve yurt dışı aktarım mekanizması: [KARAR D3]. Grup Sürüşü bu sürümde kapalıdır.

Saklama ve silme
Saklama ve imha takvimi: [KARAR D5: kategori bazında süre/tetikleyici, log ve yedekler dahil]. Hesap silme, kimlik doğrulandıktan sonra hesapla ilişkili sunucu verileri ve Storage kaynaklarını kontrollü olarak kaldırır; Auth hesabı son aşamada kaldırılır. Ortak Planet katkısı güvenle ayrıştırılamazsa işlem beklemede kalır, tamamlandı sayılmaz. Yerel sürüş arşivi ayrıca cihazda kalabilir. Asgari imha kanıtı kayıtları ayrı tutulur; bunların kapsam ve süre açıklaması [KARAR D5] ile tamamlanacaktır.

Haklarınız
KVKK kapsamında kişisel verilerinizin işlenip işlenmediğini ve işlenmişse buna ilişkin bilgiyi öğrenme; işleme amacını ve amacına uygun kullanımı, yurt içinde/dışında aktarılan tarafları öğrenme; eksik veya yanlış verilerin düzeltilmesini; kanuni şartları oluştuğunda silinmesini/yok edilmesini ve düzeltme/silmenin aktarılan taraflara bildirilmesini isteme; yalnız otomatik analizle aleyhinize oluşan sonuca itiraz ve kanuna aykırı işleme nedeniyle zararın giderilmesini talep haklarınız vardır. Başvurular kimlik ve yetki güvenle doğrulanarak değerlendirilir; talebin niteliğine göre en kısa sürede ve en geç otuz gün içinde sonuçlandırılır. Bu süre bütün yedeklerin otuz günde fiziksel imhası vaadi değildir.
<!-- legal:kvkk:end -->

### Gizlilik politikası
<!-- legal:privacy:start -->
Kapsam ve iletişim
Bu politika DriveIt mobil uygulaması, hesap özellikleri ve DriveIt web sayfaları içindir. Veri sorumlusu [KARAR D1]; sürüm/yürürlük [KARAR D7]. Sorularınız ve hesap silme başvurunuz için support@driveit.com.tr adresini kullanabilirsiniz.

Cihazda oluşan veriler
Başlattığınız sürüşte kesin konum ve rota, zaman, hız, yön, irtifa, doğruluk ve türetilen mesafe/süre/Drive Score ölçümleri kaydedilir. Aktif kayıt arka planda veya ekran kapalıyken sürebilir; işletim sistemi kaydı kesebilir. Yerel sürüş ve kurtarma günlüğü, kullanıcı tercihleri ve profil/poster içeriği cihazda saklanabilir. Auth oturum bilgileri Android destekli güvenli kasada tutulur; bu, bütün yerel sürüş verisinin aynı kasada olduğu anlamına gelmez. Cihaz doğrulaması Android aracılığıyla yapılır; DriveIt'in biyometrik şablonunuzu sunucuya yüklediği bir akış yoktur.

Hesap, bulut ve topluluk
Hesap e-postası ve Auth kimliği, profil kullanıcı adı/görünen adı ve varsa avatar URL'si kullanılır. Hesap özelliğiyle uygun yeni hesap sürüşleri, rota/telemetri/skor ve bütünlük/kaynak bilgileriyle kişisel buluta otomatik senkronize edilir. Guest/eski arşiv kayıtları kendiliğinden hesaba taşınmaz. Bulut sürüşleri owner güvenliğiyle sınırlandırılır; profil alanları ise diğer giriş yapmış kullanıcılara açık olabilir. Planet yayını bulut yedeğinden ayrıdır: ayrıca başlattığınız yayın private kaynak dosyası ve diğer kullanıcılara sunulabilen türetilmiş yol katkısı üretir. Görünür alanlar/kimlik kararı [KARAR D4]. Grup Sürüşü kapalıdır.

Harita, e-posta ve web sağlayıcıları
Hesap ve bulut Supabase'de, Auth e-postaları Resend üzerinden çalışır. Mapbox rota eşlemede koordinatları alır; Google Maps harita SDK'sı kullanılır. Site Cloudflare Pages'te barınır. Support e-postası Cloudflare Email Routing üzerinden Google/Gmail kutusuna ve yetkili destek operatörüne ulaşır. İlgili hizmetler ağ bağlantısı, IP ve teknik güvenlik kayıtları işleyebilir; kesin SDK/log alanları, alıcı rolleri, bölgeler ve aktarım düzeni [KARAR D3]. Bu sağlayıcıların hiçbir veri toplamadığı veya bütün verilerin tek ülkede kaldığı iddia edilmez. Tanıtım sayfasında hesap girişi yoktur; gelecekte etkin portalın oturum/receipt depolaması ayrıca kullanıcıya açıklanır.

Kontroller ve saklama
Android izinlerini cihaz ayarlarından yönetebilir, sürüş kaydını durdurabilir ve Planet yayınını ayrıca seçebilirsiniz. Android izni veya aydınlatmayı okuma kaydı kendiliğinden tüm işlemlere açık rıza değildir. İşleme amaçları ve hukuki sebepleri [KARAR D2], varsa ayrı rıza seçenekleri ve geri alma yöntemi aynı karar doğrultusunda sunulur. Veri kategorileri, loglar, destek ve yedekler için saklama/sonlandırma takvimi [KARAR D5]. Yeni uygulama Android otomatik yedek/cihaz aktarımını dışlar; bu ayar önceki yedek kopyalarını uzaktan silmez.

Hesap ve veri silme
Uygulama içi owner ve parola doğrulamalı silme akışını veya support@driveit.com.tr üzerinden başvuruyu kullanabilirsiniz. Başvuru almak, silmenin bittiği anlamına gelmez. Hesapla ilişkili sunucu verileri/Storage, Planet katkılarının diğer kullanıcıları koruyacak şekilde işlenmesi ve Auth'un en son kaldırılması ayrı doğrulanır. Bekleyen/başarısız işlemler başarı diye bildirilmez. Yerel cihaz arşivi backend tarafından otomatik kaldırılmaz. Asgari imha kanıtı ve hukuken korunması gereken kayıtların kapsam/süre/dayanakları [KARAR D5]; yedekler için hemen yok olma garantisi verilmez. Haklar ve başvuru usulü KVKK aydınlatma metninde açıklanır.
<!-- legal:privacy:end -->

### Kullanım koşulları
<!-- legal:terms:start -->
Hizmet ve taraflar
DriveIt hizmetini sunan [KARAR D1: kişi/kurum ve adres], iletişim support@driveit.com.tr; sürüm/yürürlük [KARAR D7]. Bu koşullar sürüş kaydı, sürüş geçmişi/puanı, kişisel dünya, kariyer/poster, hesap, kişisel bulut ve ayrıca seçilen Planet yayın işlevlerini kapsar. Grup Sürüşü kapalıdır. Hedef yaş/hesap uygunluğu [KARAR D4].

Güvenli kullanım ve veri kontrolü
Uygulamayı araç kullanırken elinizle yönetmeyin; sürüşü hareket etmeden başlatın. Puan ve analizler sürüş hakkında yardımcı bilgi sağlar; resmi güvenlik veya sürüş yeterliliği belgesi değildir. İzinler ve işletim sistemi kesintileri kayıt sürekliliğini etkileyebilir. Hesabınızın güvenliğinden sorumlu olmanız, hizmet sağlayıcının mevzuattan doğan yükümlülüklerini ortadan kaldırmaz.

İçerik ve hesap
Hesap özelliklerinde uygun yeni sürüşler owner kapsamlı buluta senkronize edilir; Guest/arşiv aktarımı ayrı seçimdir. Planet'e yayınlama ayrı eylemdir ve ortak türetilmiş içerik oluşturabilir. İçerik hakları, yayın kullanım izninin kapsamı/geri çekilmesi ve diğer kullanıcıların katkıları [KARAR D4 ve D7]. Veri işleme bu sözleşmeye genel bir açık rıza maddesi eklenerek çözümlenmez; aydınlatma ve gerektiğinde özellik bazlı seçim ayrı sunulur.

Hizmet sonu ve hukuki hükümler
Hesap silme kanalları ve yerel/sunucu verisi ayrımı hesap silme sayfasında açıklanır. Kesinti, sorumluluk sınırları, yasal haklar, hesap kapatma/itiraz, değişiklik bildirimi, uygulanacak hukuk ve uyuşmazlık hükümleri [KARAR D7: hukuk incelemesiyle tamamlanacak]. Bu alanlar doldurulmadan koşullar yürürlüğe konulamaz.
<!-- legal:terms:end -->

### Ayrı açık rıza — koşullu taslak, genel zorunlu rıza değildir
<!-- legal:consent:start -->
Açık rıza bu aydınlatma metninden ve kullanım koşullarından ayrıdır. Aydınlatmayı okumanız veya Android konum izni vermeniz bütün veri işleme ve aktarımlarına rıza verdiğiniz anlamına gelmez.

[KARAR D2 ve D3: açık rıza gerektiren belirli işlem, veri kategorisi, amaç, alıcı/aktarım, reddin yalnız ilgili özelliğe etkisi, geri alma yolu ve saklama sonucu belirlenecek.] Böyle bir işlem kararlaştırılırsa, işlem başlamadan ayrı bilgilendirme ve önceden seçili olmayan, reddetme/geri alma imkânı olan seçim sunulur. Onboarding'in zorunlu devam koşuluna genel açık rıza konulmaz. Hukuki şartı başka temele dayanan işlemler için sırf bu paketi tamamlamak amacıyla rıza istenmez.

Bu koşullu belgeyle şu anda rıza toplanmaz. Karar ve ilgili özellik kontrolü tamamlanmadan bu belge onaylı rıza metni olarak kullanılamaz.
<!-- legal:consent:end -->

### Hesap silme başvuru sayfası
<!-- legal:deletion:start -->
DriveIt hesabı ve ilişkili verilerin silinmesi
Başvurunuzu support@driveit.com.tr adresine, mümkünse hesabınıza kayıtlı e-posta adresinden, “DriveIt hesap silme talebi” konusu ve kısa talebinizle gönderebilirsiniz. Parolanızı, doğrulama kodunu, erişim/refresh tokenını, kurtarma bağlantısını, receipt bilgisini veya GPS/rota dosyanızı e-postaya eklemeyin. E-posta uygulamasının açılması mesajın gönderildiği veya silmenin tamamlandığı anlamına gelmez.

Kimlik ve açık talep doğrulaması
Destek, gönderici başlığına güvenerek silme yapmaz; hesap varlığını doğrulanmamış kişiye açıklamaz. Vaka açılır, talep doğrulanmış hesap kanalı ve mümkünse uygulamadaki oturum/parola kontrollü silme akışıyla ilişkilendirilir. Başka kişinin hesabı için işlem yapılamaz. Hesabınıza erişemiyorsanız orantılı alternatif doğrulama yöntemi destek tarafından açıklanır; parola veya ham kimlik belgesi rutin olarak istenmez. Onaylı operatör/alternatif yöntem [KARAR D6]. Bu sayfada otomatik silme formunun açık olduğu iddia edilmez.

Silme kapsamı ve sonucu
Doğrulanmış resmi işlem; hesaba bağlı kişisel bulut sürüş/telemetri ve işlem kayıtlarını, Storage nesnelerini, profili ve Planet katkısını güvenli biçimde ele alır; Auth hesabı en son kaldırılır. Diğer kullanıcıların verileri korunur. Ortak Planet verisi güvenli yeniden hesaplanamazsa işlem beklemede kalır ve size tamamlandı diye bildirilmez. Yerel cihaz sürüş arşivi otomatik olarak silinmez; yerel kopyalar için ayrıca cihazda işlem gerekir.

Saklanan istisnalar ve başvuru süresi
Asgari imha/güvenlik kanıtları ve varsa hukuki saklama istisnalarının kapsamı, sebebi ve süresi [KARAR D5]; log ve yedeklerden kaldırma takvimi de bu kararda tamamlanacaktır. Başvurular talebin niteliğine göre en kısa sürede ve en geç otuz gün içinde sonuçlandırılır; bu süre her teknik yedek kopyasının fiziksel silinme garantisi değildir. İşlem sonucu ve varsa gerekçeli sınırlamalar doğrulanmış kanaldan bildirilir. Veri sorumlusu [KARAR D1], belge sürümü/yürürlük [KARAR D7].
<!-- legal:deletion:end -->

### Destek sayfası
<!-- legal:support:start -->
DriveIt destek
Destek ve hesap silme başvurusu: support@driveit.com.tr. Hesabınızla ilgili talebi mümkünse kayıtlı e-posta adresinizden, konuyu ve hassas bilgi içermeyen kısa açıklamayı yazarak iletin. Eski bir Gmail adresini doğrudan başvuru adresi olarak kullanmayın.

Güvenli başvuru
Parola, doğrulama kodu, token, kurtarma bağlantısı, receipt veya GPS/rota kaydı göndermeyin. Hesap varlığı ve işlem ayrıntıları doğrulanmamış kişiye açıklanmaz; kimlik doğrulanmadan silme yapılmaz. Başvuru almak silme tamamlandı demek değildir. Hesap silme sayfası işlem kapsamı ve doğrulama adımlarını açıklar. Her destek mesajının hukuken geçerli KVKK başvurusu sayılacağı varsayılmaz; ilgili başvuru usulü [KARAR D6] ile kesinleştirilir.

Sorumlu ve saklama
Veri sorumlusu ve adres [KARAR D1]. Mesajınız Cloudflare yönlendirmesiyle Google/Gmail kutusuna ve yetkili destek operatörüne ulaşır. Operatör yetkisi, vaka takibi ve mesaj saklama takvimi [KARAR D5 ve D6]. Belge sürümü/yürürlük [KARAR D7].
<!-- legal:support:end -->

## 5. Onboarding 4/6 kararı

- KVKK ve gizlilik: belge sonu görüntüleme + “Metni okudum ve bilgilendirildim”/“Gizlilik Politikasını okudum” geri bildirimi; **rıza değildir**. Veri işlemenin hukuki sebebi bu kutu olamaz.
- Koşullar: ayrı ve açık “Kullanım Koşullarını kabul ediyorum” seçimi. Sürüş güvenliği ayrı bilgilendirme. Son CTA **“Okudum, Devam Et”**; koşul kutusu gerekliliğini kaldırmaz.
- Açık rıza: genel zorunlu onboarding kutusu yok, halen toplanmıyor. D2/D3 gerektirirse yalnız ilgili özellik/işlemde önceden seçilmemiş ayrı seçim ve geri alma yolu; gerekli kontrol yapılmadan ilgili rızaya dayalı işlem başlatılmaz. Böyle bir kontrolün tasarımı bu dosyayla uygulanmış sayılmaz.
- Tüm zorunlu belgeler için mevcut `pending_legal_review`, sürüm/onay tarihi/referansı ve belgeyi okuma koşulları korunur. A55 sayfa 5 kabulü, D1–D7 ve onaylı metin paketi olmadan PASS değildir.

## 6. Uygulama/web ortak sürüm ve yayın listesi

Tek içerik kaynağı bu dosyanın işaretli bloklarıdır. `node tool/prepare_legal_content.mjs` sadece onaysız katalog üretir; `--check` sapmayı denetler. Uygulama `assets/legal/legal_documents.json` okur; portal aynı JSON'u import eder. Gövdeler için SHA-256, aday sürüm ve sıfır onay bilgisi korunur. Bir belgeyi web tarafında bağımsız “onaylı” kopyaya çevirmek yoktur.

Yayın hedefleri: `/gizlilik`, `/kvkk`, `/kullanim-kosullari`, `/hesap-silme`, `/iletisim`. Web'in varsayılan tanıtım build'i bu taslakları yayımlamaz; `--mode portal` yalnız yerel inceleme adayıdır, dağıtım yapılmadı. Destek adresi portalda varsayılan olarak doğrulanmış `support@driveit.com.tr`; mailto sadece konu açar, mesaj veya silme göndermez. Portal Auth/otomatik web silme gate'leri açılmaz. `site/` eski statik taslakları korunur, yayın kaynağı olarak seçilmez.

Onay sonrası sıra: D1–D7 cevaplarını gövdelere işle → hukuk/ürün sahibinin belirli içerik hash'leri ve sürüm için onay referansı/tarihini kaydet → placeholder kalmadığını denetle → aynı onaylı JSON'u web/uygulamaya bağla → ayrı yayın ve APK dağıtım izni → gerçek cihazda aydınlatma/koşul ve gerekirse ayrı rıza kabulü → ayrıca canlı signup/Auth/Sync onayı. Bu görev hiçbir aşamayı kendiliğinden onaylamaz.

## 7. Kaynaklar ve güncel hukuk sınırı

- KVKK [Aydınlatma Tebliği m.5](https://www.kvkk.gov.tr/Icerik/4132/aydinlatma-yukumlulugunun-yerine-getirilmesinde-uyulacak-usul-ve-esaslar-hakkinda-teblig) ve [2018/90 karar özeti](https://www.kvkk.gov.tr/Icerik/5420/2018-90): aydınlatma/okuma geri bildirimi ile açık rıza süreçlerini ayırma dayanağı. Bu paket özel işlemler için hukuki şart seçmez.
- KVKK [başvurulara cevap duyurusu](https://www.kvkk.gov.tr/Icerik/9024/ilgili-kisilerin-basvurularina-verilecek-cevabin-bildirim-usulune-iliskin-kamuoyu-duyurusu): en kısa sürede, en geç otuz gün; gerekçeli yanıt. Bu bir bütün yedekleri silme süresi değildir.
- Teknik kaynaklar: yukarıdaki dosyalar, `docs/play_closed_beta_profile.md`, `docs/p3_onboarding_legal_read_fix.md`, `docs/r6b5_dev_rollout_acceptance.md`, mevcut PROD kabul kayıtları. Gerçek PROD veri/konfigürasyonu bu görevde sorgulanmadı veya değiştirilmedi.

## 8. Yerel doğrulama

- Ortak kaynak/katalog eşlemesi: `node tool/prepare_legal_content.mjs --check` PASS. Altı gövde/hash/adaya ait sürüm eşleşiyor; tüm belgeler `pending_legal_review`, onay tarihi/referansı ve yürürlük sürümü null.
- Web: 14 test PASS; taslak senkronizasyonu, approval overwrite reddi, hatalı kaynak bloklarının reddi, güvenli destek talebi açıklaması ve mevcut Auth/CORS kapıları dahil. `npm run build` ve `npm run build -- --mode portal --outDir dist-legal-review` PASS.
- Çıktı denetimi PASS: portal inceleme bundle'ında aday sürüm, destek adresi ve hukuki sayfalar var; normal `dist` tanıtım bundle'ında bu taslak paket yok. İlk inceleme build'inde mevcut Vite giriş değiştirme hook'unun geç çalıştığı bulundu; yalnız `order: pre` düzeltmesiyle gerçek portal graph'ı 88 modülle derlendi, negatif/default tanıtım yolu korunuyor. İnceleme çıktısı yayımlanmadı.
- Flutter: hukuki ekran + install-wide onboarding state hedefli 5 test PASS. Yeni gerçek taslaklar onay kapısını açmıyor; son CTA yalnız bilgilendirme diliyle `Okudum, Devam Et`, koşullar için ayrı mevcut kabul kutusu korunuyor. Layout/owner/Auth sistemi yeniden geliştirilmedi.
- İlgili Flutter ekranı ve testinin statik analizi PASS (no issues); değişen kaynaklar için whitespace kontrolü PASS.
- A55'e bu görevde APK yüklenmedi, hesap/eposta/silme işlemi yapılmadı; PROD, destek sağlayıcı ayarları ve GitHub değiştirilmedi. `site/` ve önceki taslaklar korundu.

Hukuki inceleme, web yayını veya A55 sayfa 5 geçişi teknik test PASS sonucundan türetilemez. Tek sonraki karar, D1–D7 cevaplarıyla bu belirli içerik adayının tamamlanıp onaya sunulmasıdır; yalnız `pending_legal_review` değerini değiştirmek kabul edilen çözüm değildir.
