# DriveIt — Son DEV kabulü ve PROD yayın hazırlığı

Tarih: **3 Kasım 2026, Europe/Istanbul**. Karar: **NOT READY FOR PROD SETUP**.

Bu karar DEV Test 1–5 sonuçlarını geri açmaz. Kabul edilen servis akışları
çalışıyor; fakat aynı kapsamın gerçek Play release giriş noktasında etkin ve
doğrulanmış olduğu söylenemiyor. Yeni PROD hedefi henüz bağlanmamış; mevcut
release Auth/owner/sync kapıları kapalı ve tam cihaz kabulü tamamlanmamış.
READY kararı dahi PROD değişikliği veya yayına izin anlamına gelmeyecektir.

Sınıflar: **PASS** kanıtla doğrulandı; **FAIL** gerçek kontrol hatası;
**BLOCKED** eksik erişim/karar/bağımlılık; **NOT TESTED** kapsam çalıştırılmadı.
Denetlenen kaynak yerel çalışma ağacıdır; HEAD `329d26a`. Önceki ve bu oturumdaki
commit edilmemiş değişiklikler korunmuştur. Commit/push yapılmamıştır.

## 1. DEV kabul özeti

| Alan | Durum | Kanıt ve kapsam sınırı |
|---|---|---|
| Test 1 hesap girişi/profil | PASS | Kullanıcının gerçek A55 + DEV sonucu. Test hesapları önceden hazırlandı. |
| Hesap oluşturma / e-posta doğrulama | BLOCKED | DEV signup bilinçli kapalıdır; mevcut hesapla giriş PASS, yeni kayıt ekranı/SMTP kabulü anlamına gelmez. Gerçek e-posta teslimi denenmedi. |
| Test 2 sürüş ve Drive Score | PASS | A55'te sentetik rota/telemetri ve gerçek hesap; fiziksel GPS sensör kabulü değil. Skor 0–1000 sözleşmesi korunuyor. |
| Test 3 upload/finalize/download | PASS | Gerçek DEV, finalized ACK, canonical mutation/fingerprint/source doğrulaması. Manuel çağrı; normal uygulamanın otomatik sync kabulü değil. |
| Test 4 A/B izolasyonu | PASS | `docs/manual_storage_root_cause.md`, `tmp/dev_storage_verified_result.json`: gerçek A/B HTTP, A resmi okuma öncesi/sonrası, B feed reddi, fiziksel nesne=1, manifest/hash=1, eksik nesne=0. Yeniden araştırılmadı. |
| Test 5 restore/refresh/logout | PASS | Kullanıcının verdiği canlı otomasyon çıktısı `00:04 +1: All tests passed!`. `test/manual_session_dev_live_test.dart`: SDK yeniden oluşturma, sunucu UID/profil, refresh rotasyonu, yenilenmiş oturum ve yalnız test oturumunun logout sonrası reddi. Host volatile vault; Android kalıcılığı ayrı. |
| Hatalı/eksik/başka owner oturumu | PASS | Gerçek SDK'lı hedefli testler ve owner güvenlik sınırı; hata halinde kişisel erişim kapanıyor. |
| Otomatik sync ve ağ hatası toparlanması | PASS | Yerel/sentetik SDK lifecycle ve causality regresyonları; gerçek A55 radyo kesintisi kabulü NOT TESTED. |
| Tüm ürünün uçtan uca cihaz kabulü | NOT TESTED | Ayrı harness kabulleri, normal/Play release uygulamasının uçtan uca kabulü yerine geçmez. |

Önceki kapsamlı rapordaki “Test 5 sonucu bekleniyor” kaydı kullanıcı kanıtıyla
kapatıldı. Storage PASS yeniden çalıştırılmadı; 33 verifier kontrolü önceki
geçerli kanıttır. Kaynaklar: `docs/manual_session_restore_acceptance.md`,
`docs/r6_final_acceptance_20261103.md`, `docs/r6b5_dev_rollout_acceptance.md`.

## 2. A55 cihaz doğrulaması

| Kontrol | Durum | Kanıt |
|---|---|---|
| Bağlı cihaz / paket ayrımı | PASS | A55 SM-A556E, R5CX42V8GSJ. `.isolated_test`, eski base ve Play paketleri ayrı kurulu. Bu görevde APK kurulmadı, cihaz verisi temizlenmedi. |
| Gerçek process-death / secure storage | PASS | Önceki A55 `force-stop` testleri: SAVED_EXPIRED → ROTATED_OWNER_A (1 refresh) → RESTORED_OWNER_A (0 refresh). Gerçek Keystore ve süreç sonlandırma, **sentetik HTTP**. Mevcut güvenli sonuç JSON'u yeniden okundu. |
| Gerçek DEV HTTP + aynı process-death koşulu | NOT TESTED | Host canlı restore ve cihazdaki sentetik restart ayrı kanıtlardır; birleşik kabul iddia edilmiyor. |
| Normal paketlerin korunması | PASS | Her iki normal pakette versionCode=1, versionName=1.0.0; lastUpdateTime base `2026-10-26 08:38:05`, Play `2026-11-01 22:29:13`, değişmedi. Sürüş içeriği okunmadı veya değiştirilmedi. |
| Gerçek sensör, ekran kapalı GPS, izinler, batarya | NOT TESTED | Mevcut manuel ekran sentetik sürüş üretir; fiziksel yol sürüşü kanıtı yok. |
| Geçmişin yeni paket kimliğinde görünmesi | BLOCKED | `com.osaracx.driveit`, eski `com.example.driveit_project` sandbox'ını otomatik devralmaz. Kayıtlar silinmez; fakat yeni pakete otomatik taşınmış sayılmaz. Onaylı mevcut import/backup akışıyla cihaz kabulü gerekir. |

## 3. Auth / Storage / GPS / Sync güvenliği

| Kontrol | Durum | Kanıt |
|---|---|---|
| Auth callback/restore/refresh owner sınırı | PASS | Önceki kabuller korunur. SDK otomatik Play callback/persistence/refresh kapalı; server getUser doğrulaması ve beklenen UID gerekli. |
| GPS owner pinning, journal/recovery | PASS | Bu görevde 139 hedefli test geçti. Account A→B, disk/ACK hatası, WAL/reopen, 4800/8000 örnek, transfer idempotency ve sahiplik kapıları yerel test kapsamındadır. Fiziksel GPS değildir. |
| Sunucu güvenlik durumu | PASS | `tool/release_readiness_dev_readonly.sql` gerçek DEV'de yalnız BEGIN READ ONLY/ROLLBACK: 52 migration, private staging=true, RLS=true, group=false, authenticated group-gate EXECUTE=false, deletion worker RPC mevcut. |
| Storage negatif kontrolü | PASS | Önceki gerçek HTTP + katalog kanıtı. Ham SELECT A için de yok; resmi Function hash doğrulaması pozitif kontroldür. Her 400/404 otomatik PASS olmaz. |
| Gizli veri taraması | PASS | 337 tracked release kaynak dosyasında private-key bloğu/uzun Supabase secret literal taramasında eşleşme yok. Bu, çalışma ağacındaki tüm özel dosyaların veya üçüncü taraf SDK davranışının kapsamlı sertifikasyonu değildir. Parola/anahtar değerleri okunmadı. |
| Google Maps istemci anahtarı kısıtları | NOT TESTED | Manifest'te istemci anahtarı literal'i var; değer raporlanmadı. Provider tarafında package + sertifika kısıtları doğrulanmalı. İstemci anahtarı varlığı tek başına service-role sızıntısı değildir. |
| Hesap silme hosted kabulü | BLOCKED | Mevcut DEV altyapı/deploy ve yerel receipt testleri geçerli; Test 4/5 bunu kanıtlamaz. Bu görevde gerçek kullanıcı silinmedi, canlı delete-account request/resume/purge kabulü yeniden yapılmadı. |

## 4. PROD altyapı hazırlığı

| Kalem | Durum | Sonuç |
|---|---|---|
| Temiz kurulum ilkesi | PASS | Yalnız şema/kod: DEV kullanıcıları, sürüşleri ve Storage içeriği yeni PROD'a taşınmayacak. Mevcut DEV yedek/restore kabulleri tekrar edilmedi. |
| Kaynak manifest'i | PASS | İlk `prepare_prod.ps1 -SelfTest` eski hash nedeniyle FAIL oldu. Tek fark `_shared/common.ts` için önceden kabul edilmiş `95e2561` Score 100→1000 düzeltmesiydi. Eski hash'in tam önceki blob'a, güncel kaynağın onaylı blob'a eşitliği doğrulanıp yalnız manifest hash'i yenilendi. Validator/ACL değişmedi. |
| Offline migration ve Function paketi | PASS | 12 preparation kontrolü, 7 Deno contract/builder testi; `tmp/release_readiness_20261103_offline/` üretildi. 25 taban → 25 deletion → 2 correction = 52 sıralaması. Yalnız offline üretim, yeni hedefe kurulmuş sayılmaz. |
| Yeni PROD hedef bağlama | BLOCKED | `upgrade_manifest.json`, `correction_manifest.json`, upgrade builder ve `SupabaseEnvironmentPolicy` eski `arwnbogcswisfesayosy` hedefine bağlı. Yeni boş proje ref'i/onayı olmadan hedef değiştirilmedi, eski PROD sorgulanmadı veya dağıtılmadı. |
| Auth/redirect/SMTP | BLOCKED | Yeni PROD config yok. Signup başlangıçta kapalı; Android callback ve kontrollü PKCE sınırı korunmalı. Onaylı domain, SMTP sağlayıcısı/sender ve callback allowlist kabulü gerekir. Supabase varsayılan e-posta servisi genel kullanıcı teslimi için uygun varsayılmamalı. [Resmî SMTP rehberi](https://supabase.com/docs/guides/auth/auth-smtp) |
| RLS/ACL/bucket baseline | PASS | Kaynak ve DEV kabulü mevcut; yeni PROD için least-privilege katalog karşılaştırması zorunlu. DEV'e özgü deny baseline'ı referansın daha geniş grant'leriyle körlemesine değiştirilmez. Yeni PROD katalog kabulü NOT TESTED. |
| Group Drive server gate | PASS | DEV'de false, kaynak migration false başlatıyor ve wrapper'lar kapıyı denetliyor. Yeni PROD'da migration sonrası authenticated istemci ve server Function üzerinden create/publish reddi tekrar kabul edilecek. |
| Secret / worker yönetimi | BLOCKED | `ACCOUNT_DELETION_WORKER_TOKEN` yalnız sunucu secret'ı; receipt/JWT/parola doğrulaması Function içinde kalmalı. `verify_jwt=false` sadece delete-account/cleanup için mevcut tasarımdır. Yeni hedef secret'ları sağlanmadı; cron/scheduler başlatılmayacak. |

Offline Function envanteri: `process-world-publish`, `planet-trace-detail`,
`phase8-drive-begin`, `phase8-drive-cleanup`, `phase8-drive-delete`,
`phase8-drive-download`, `phase8-drive-finalize`, `phase8-drive-lease`,
`phase8-group-publish`, `delete-account`. Grup Function'ını envanterde tutmak
grubu aktifleştirmez. Herhangi biri bu görevde deploy edilmedi.

**Free plan — PASS (resmî sınırlar), BLOCKED (hesap kapasitesi/işletim kararı):**
500 MB DB, 1 GB Storage, 5 GB egress + 5 GB cached egress, 50.000 MAU; iki aktif
Free proje sınırı ve bir haftalık hareketsizlikte duraklama riski mevcut.
Yeni proje için hesapta yer olduğu doğrulanmadı. [Supabase fiyatlandırması](https://supabase.com/pricing)
Free otomatik backup/PITR varsayılmaz; DB export yanında fiziksel Storage
nesneleri ve harici servis ayarları ayrı korunmalı. R6-B3 yöntemi temel alınarak
yeni hedef için periyodik şifreli export/restore planı gerekir. [Yedek rehberi](https://supabase.com/docs/guides/platform/backups)
`docs/prod_free_capacity_assessment.md` sentetik kapasite modelidir; 100 kullanıcı
ve uzun rota saklama için 1 GB'ın yeterli olacağı garantisi vermez.

## 5. Android / AAB hazırlığı

| Kontrol | Durum | Gerçek sonuç |
|---|---|---|
| ApplicationId ve SDK | PASS | Play `com.osaracx.driveit`; base ve `.isolated_test` ayrılmış. Aday `1.0.1+2`, minSdk24, targetSdk36. Play Console versionCode kullanılabilirliği NOT TESTED. |
| Build güvenlik kapıları | PASS | Normal debug build/izinler, izole build kimliği, yapılandırmasız AAB reddi, eksik signing reddi, DEV Supabase reddi, Play debug reddi. İlk wrapper false-negative nedeni: beklenen native ret LASTEXITCODE bırakıyordu; guard script başarı sonunda exit0 ile düzeltildi ve tekrar çalıştırıldı. |
| Mevcut manuel APK korunması | PASS | Guard testleri sadece build yaptı, APK kurmadı. Önceki manuel debug APK yedeklendi ve hash karşılaştırmasıyla geri kondu. |
| APK imzası | PASS | Mevcut izole debug APK apksigner doğrulaması; sertifika SHA256 `0b946cfdee1f4c10c2395475b952b4822944e64494d5ffbdeba4ed71f3422e21`. Bu Play upload sertifikası kabulü değildir. |
| Yeni imzalı AAB | BLOCKED | Keystore dosyasının varlığı doğrulandı, değiştirilmedi/içeriği okunmadı. Güvenli alias/parola girdileri ve onaylı Play upload certificate eşlemesi yok. Signing talep edilmedi; sınırda duruldu. Mevcut 1 Kasım tarihli AAB yeni kodun build kanıtı sayılamaz. |
| Release davranışı | BLOCKED | `SupabaseBootstrap.playAuthEnabled=false`; Gradle Play'de Supabase config ve owner/sync/deletion/grup opt-in'lerini reddediyor. Bu güvenli ret PASS, istenen hesaplı beta davranışı henüz kabul edilmiş değil. Kapılar bu görevde açılmadı. |
| Manifest | PASS | Fine/coarse/background location, foreground service + location tipi, notification, wake lock, biometric izinleri mevcut. `allowBackup=false` ve mevcut data-extraction önlemleri korunuyor. İzin varlığı runtime izin/Play onayı değildir. |
| Tam Flutter analyze | FAIL | Komut exit1: 3 `unnecessary_non_null_assertion` (iki device archive integration test dosyası); 2 string interpolation info (home/map), WillPopScope deprecation (map), withOpacity deprecation (route_preview): toplam7. Derleme hatası yok; bu denetimde ilgisiz navigation davranışı yeniden yazılmadı, lint'ler gizlenmedi. |
| Native 16 KB | BLOCKED | Yeni imzalı AAB olmadığından o artefakt için ELF/ZIP/bundle alignment ve gerçek 16 KB cihaz kabulü yok. `verify_play_candidate.ps1` ve `check_aab_native_alignment.ps1` hazır; eski AAB veya debug APK yeni release yerine geçmez. |
| GitHub'dan tekrar üretim | BLOCKED | Yerel kabul edilmiş düzeltmeler commit edilmemiştir; görev commit/push yasaklıyor. Onaylı kaynak checkpoint'i dondurulmadan GitHub release reproducibility PASS olmaz. |

Otomatik komutlar: `flutter analyze`; 14 ilgili Flutter test dosyası **139 PASS**;
`deno test --allow-read` Score contract + transaction/upgrade builder **7 PASS**;
`prepare_prod.ps1 -SelfTest` **12 PASS**; offline package üretimi PASS.
İlk Deno denemesi global cache'te `Cannot find module 'tslib'` verdi; yalnız
`tmp/readiness-deno-cache` altında yeni bağımlılık cache'iyle tekrar geçti.
Kaynak bağımlılık sürümleri yükseltilmedi, pubspec.lock değişmedi.

## 6. Google Play kapalı beta uygunluğu

| Gereklilik | Durum | Resmî kaynak / kalan işlem |
|---|---|---|
| Target API | PASS | 31 Ağustos2026 sonrası yeni app/update için API36 gerekir; kaynak ve debug manifest36. [Google Play target API](https://support.google.com/googleplay/android-developer/answer/11926878) |
| Kapalı test kullanıcıları | BLOCKED | Hesap tipi/tarihi ve Console listeleri erişimle doğrulanmadı. 13 Kasım2023 sonrası kişisel hesaplarda production access öncesi en az12 tester'ın14 gün kesintisiz opt-in'i gerekir. Bu süre kapalı test yayımlamanın ön şartıyla karıştırılmaz. [Resmî testing gereklilikleri](https://support.google.com/googleplay/android-developer/answer/14151465) |
| AAB / App signing / Console sürümü | BLOCKED | Güncel imzalı AAB, upload certificate, son versionCode, 64-bit/16KB çıktıları ve Pre-launch report kabulü yok. Yükleme yapılmadı. |
| Data Safety | BLOCKED | Kapalı testte de form gerekir; internal-test istisnası kapalı betaya taşınmaz. Mevcut taslaklar konum, hesap, sürüş/telemetri, Maps/Mapbox üçüncü taraf veri davranışıyla nihai AAB'ye göre doğrulanmalı. [Data Safety](https://support.google.com/googleplay/android-developer/answer/10787469) |
| Hesap silme | BLOCKED | Hesap oluşturma sunuluyorsa uygulama içi silme yolu ve uygulama dışı çalışan talep URL'si gerekir. Taslak sayfa çalışan kanal/onaylı yayın yerine geçmez. [Hesap silme politikası](https://support.google.com/googleplay/android-developer/answer/13327111) |
| Konum / FGS | BLOCKED | Background location gerekçesi, kullanıcı başlatmalı sürüş, görünür bildirim, durdurma davranışı, prominent disclosure, izin beyanı ve video gerçek build üzerinden kabul edilmeli. [Konum politikası](https://support.google.com/googleplay/android-developer/answer/9799150) |
| Gizlilik / KVKK / şartlar | BLOCKED | `assets/legal/legal_documents.json` hâlâ `pending_legal_review`; onboarding onaylanmış gibi açılmadı. Veri sorumlusu, amaç/hukuki sebep, alıcı/aktarım, saklama ve haklar onaylanıp yayımlanmalı. [KVKK aydınlatma açıklaması](https://www.kvkk.gov.tr/Icerik/6765/AYDINLATMA-YUKUMLULUGUNUN-YERINE-GETIRILMESI-HAKKINDA-KAMUOYU-DUYURUSU) |
| İçerik beyanları | NOT TESTED | Content rating, hedef yaş, reklam, app access/reviewer hesabı, ülkeler/closed track erişimi ve destek adresi Console'da tamamlanıp teyit edilmedi. |

16KB konusunda eski raporlardaki tarih kopyalanmadı: bugün erişilen Android
rehberi API35+ 64-bit uyumluluğunu ve update engeli için 1 Şubat2027 tarihini
belirtiyor. Console'daki uygulamaya özel durum ayrıca kontrol edilmeli; tarih
ne olursa olsun yeni aday teknik olarak test edilmeden uygun sayılmaz.
[Güncel Android 16KB rehberi](https://developer.android.com/guide/practices/page-sizes)

## 7. Kritik engeller

1. **BLOCKED:** Yeni boş PROD'un onaylı ref/URL/organizasyon/bölgesi ve Free proje
   kontenjanı yok; kaynak korumaları eski hedefe bağlı. Eski PROD'a yönelmek çözüm değildir.
2. **BLOCKED:** Hedeflenen hesaplı beta ile kapalı Play Auth/owner/sync profile'ı
   uyuşmuyor. Yeni hedefin güvenli bağlanması ve yalnız onaylı release aktivasyonu
   ayrı inceleme ister; bir dart-define ile atlanmaz.
3. **NOT TESTED:** Aynı artefakta ait gerçek DEV + A55 process-death/GPS/ağ
   kesintisi uçtan uca kabulü eksik. Bileşen PASS'leri birleştirilip cihaz PASS yapılmadı.
4. **BLOCKED:** Signing, güncel AAB, Console certificate/version ve 16KB kabulü.
5. **BLOCKED:** Hukuki onay, çalışan destek/silme kanalı, SMTP/domain ve izin beyanları.
6. **FAIL:** Tam analizde7 bildirim devam ediyor; teknik borç görünür bırakıldı.

Tek önerilen çözüm: **yeni boş hedef için kapalı bir release profile'ını önce
onaylayıp dondurmak**, sonra sıralı kurulum/kabul yapmak. Mevcut DEV'i PROD'a
çevirmek, DEV verisi taşımak veya güvenlik kapısını test uğruna açmak önerilmiyor.

## 8. Gereken kullanıcı işlemleri

**BLOCKED — tek toplu karar paketi:** yeni PROD hedef kimliği ve kuruluma ayrı
açık onay; Free işletim/backup sorumlusu; domain/SMTP ve çalışan destek-silme
URL'si; hukuki metin onayı; Play Console app kaydı/sertifika/versionCode; güvenli
yerel signing girdileri; closed test kullanıcı listesi. Secret'lar chat/rapor/Git'e
yazılmamalı. Bu görevde bunlar için canlı işlem veya maliyet oluşturulmadı.

**NOT TESTED — tek toplu A55 kontrol listesi**, yalnız onaylı izole gerçek ürün
akışlı test artefaktı hazır olduktan ve hukuki onboarding engeli yetkili şekilde
çözüldükten sonra (mevcut sentetik GPS ekranı bu maddeleri ölçmez):

- Konum/notification izinleri ve disclosure; kullanıcı başlatmalı gerçek sensör
  sürüşü, ekran kapalı FGS/bildirim, bitirme ve kalıcı geçmiş/recovery.
- Aktif ve kurtarılabilir kayıtta A→B/logout geçişinin güvenli engellenmesi,
  kayıtların aynı owner altında kalması.
- Gerçek DEV upload sırasında uçak modu/geri dönüş; otomatik retry, tek ACK,
  yeniden download içerik bütünlüğü ve B'de A kaydının görünmemesi.
- Gerçek DEV oturumuyla süreç sonlandırıp aynı izole paketi açma; gerekli
  runtime publishable key girişi sonrası server-verified owner ve refresh.
- Önceki paket geçmişini mevcut onaylı export/import yolu ile yeni izole
  sandbox'a test etme; normal paket verisini silmeme veya üzerine yazmama.

## 9. Yayına geçiş için sıralı uygulama planı

1. **BLOCKED:** Yukarıdaki tek karar paketini al; yeni hedef seçimi, hukuki ve
   maliyet/işletim sınırlarını dondur. Mevcut DEV verileri korunur.
2. **BLOCKED:** Onaylı yeni ref için istemci allowlist ve offline manifest/builder
   bağlarını dar kapsamda uyarlayıp sınır testlerini çalıştır; Play kapıları kapalı.
3. **NOT TESTED:** Korunan DEV yedeğine dokunmadan ayrı boş yerel ortamda yeni
   hedef paketiyle 25+25+2 migration provası, RLS/ACL/trigger/RPC ve group=false.
   Önceki DEV provası bu yeni paketin kabulünün otomatik karşılığı değildir.
4. **BLOCKED:** Ayrı açık kurulum onayından sonra yalnız yeni PROD'a şema, private
   bucket,10 Function ve sunucu secret'ları; signup/grup kapalı, scheduler kapalı.
   Hata olursa zinciri durdur; reset/FK-RLS gevşetme/DEV verisi import etme yok.
5. **NOT TESTED:** Yeni PROD'da yalnız geçici test hesaplarıyla Auth/owner,
   upload/download, receipt/purge ve grup create/publish reddi kabulü; resmi
   temizlik. Canlı aktivasyon/cron/signup için ayrıca onay.
6. **BLOCKED:** Güvenli release profile'ını ayrıca onayla; tam analiz bildirimleri,
   hukuki onboarding ve paketler arası geçmiş koruma kabulünü tamamla. Auth/sync
   kapılarını yalnız bu inceleme kapsamında aç; Grup Sürüşü kapalı kalır.
7. **NOT TESTED:** Toplu izole A55 kabul listesini çalıştır. Yeni imzalı AAB'yi
   güvenli signing oturumunda üret; bundletool, beklenen upload cert, sürüm,
   manifest, ELF/ZIP16KB ve16KB cihaz kontrolü; kaynak SHA/artefakt hash'i kaydet.
8. **BLOCKED:** Kullanıcının ayrı yayın onayıyla Console beyanları, reviewer
   erişimi ve closed track dağıtımı. Kullanıcı listesi/opt-in/geri bildirim ve
   uygulanıyorsa14 günlük production-access şartı tamamlanır. Bu rapor yükleme izni değildir.

**Son karar: NOT READY FOR PROD SETUP.** DEV servis Test1–5 kabulleri kapatıldı;
yukarıdaki release/cihaz/hedef bağımlılıkları çözülmeden kapsamlı hazırlık PASS değildir.
