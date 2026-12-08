# DriveIt P2 — Auth, HTTPS, SMTP ve Play hazırlığı

Tarih: 4 Kasım 2026. Kapsam: yerel hazırlık ve testler. Canlı PROD ayarı, signup, Function deploy, yayın, satın alma, Play yüklemesi ve Git commit/push yapılmadı.

## Karar

**P2: BLOCKED — teknik hazırlık var; kamuya açık hesap oluşturma ve Play kapalı beta için gerekli HTTPS/yasal sayfalar, gerçek e-posta kabulü ve release Auth/Sync onayı tamamlanmadı.** PROD Site URL `localhost` olarak kalıyor. Grup Sürüşü, signup, cron/worker ve release Auth/Sync kapıları kapalı.

## A. Site URL ve Android Auth

Supabase `Site URL`, istemci kodunun her Auth çağrısında verdiği `redirectTo` ile aynı şey değildir. Onay listesinde yer alan açık yönlendirme verildiğinde uygulama onu kullanabilir; Site URL, redirect belirtilmeyen akışın varsayılanına döner. Supabase dokümanı Site URL’nin e-posta doğrulama ve parola sıfırlamada varsayılan yönlendirmeyi etkilediğini, Flutter `signUp` çağrısının `emailRedirectTo` alabildiğini ve e-posta şablonunda yönlendirmeli akışın `{{ .RedirectTo }}` kullanması gerekebileceğini belirtiyor. [Redirect URL yapılandırması](https://supabase.com/docs/guides/auth/redirect-urls), [Flutter signUp](https://supabase.com/docs/reference/dart/auth-signup), [e-posta şablon değişkenleri](https://supabase.com/docs/guides/auth/auth-email-templates)

Mevcut Flutter kodu `DriveItAuthCallback.uri` değerini hem kayıt hem kurtarma çağrısına açıkça veriyor. Android intent filter aynı dar scheme/host/path callback’ini kabul ediyor; Play kimliği `com.osaracx.driveit` için scheme `com.osaracx.driveit://auth/callback`. Bu tam adres, Supabase allowlist’inde ayrı bir Android redirect olarak kalmalı. Web kurtarma redirect’i ayrı, exact HTTPS origin/path olmalı; ikisini tek URL’ye çevirmek yanlış olur. Callback’i uygulama yaşam döngüsüne bağlayan kontrollü PKCE/owner hattı mevcut; otomatik SDK handler ve release Auth ana kapısı kapalıdır.

Sonuç: localhost değeri Android uygulamasının açıkça gönderdiği izinli callback’i kendi başına bozmuyor; fakat yanlış fallback ve web e-posta akışları için yayın engeli. Site URL daha sonra HTTPS Pages adresine, Android callback ise ayrı allowlist girdisine ayarlanmalı. Değişiklik PROD’a uygulanmadı.

## B. HTTPS ve kamu sayfaları

**Öneri: Cloudflare Pages Free Direct Upload, satın alınmış domain olmadan `<proje>.pages.dev` HTTPS adresi. Statik sayfalar için platform plan ücreti yoktur; hesap/limit koşulları ayrıca geçerlidir.** Direct Upload ile `web/dist` elle yüklenebilir; bu proje türü sonradan Git integration'a çevrilemez, dolayısıyla ilk projeyi bilerek seçmek gerekir. [Cloudflare Pages Direct Upload](https://developers.cloudflare.com/pages/get-started/direct-upload/), [Pages limitleri](https://developers.cloudflare.com/pages/platform/limits/)

Hazırlanan yerel rotalar: `/gizlilik`, `/kvkk`, `/kullanim-kosullari`, `/hesap-silme`, `/iletisim`. Hukuki metinler her sayfada görünür şekilde taslaktır. Veri sorumlusunun gerçek/tüzel kişi adı ve adresi, KEP/başvuru yöntemi, saklama süreleri, veri işleyen/yurt dışı aktarım kararları, yayıncı iletişimi ve son veri envanteri eksiktir. Eski/devre dışı Gmail adresi hiçbir aktif destek veya silme bağlantısında gösterilmiyor.

Uygulama içi silme yolu mevcut owner/parola/receipt korumalı `delete-account` altyapısını kullanıyor. Play için harici receipt yenileme sistemini zorunlu tutmak yerine, kullanıcıdan doğrulanmış destek adresine hesabındaki e-postadan talep göndermesini isteyen e-posta yolu hazırlandı. Google Play, müşteri hizmetleri e-postasını veya başvuru formunu uygun yöntem örnekleri arasında açıkça sayıyor; linkin erişilebilir, DriveIt adına bağlı ve talebi gerçekten başlatır durumda olması gerekir. [Google Play hesap silme şartları](https://support.google.com/googleplay/android-developer/answer/13327111)

`VITE_ACCOUNT_DELETION_EMAIL` boş varsayılanlıdır. Geçerli, gerçek ve izlenen adres yapılandırılınca dış sayfa yalnız `mailto:` başvuru bağlantısı gösterir; parola, token, receipt veya rota içeriği URL'ye eklenmez. Başvuru göndermek silme tamamlandı demek değildir; operatör hesap sahipliğini doğrulamalı ve mevcut resmi silme sürecini tamamlamalıdır. Daha gelişmiş sekme/receipt kurtarma mekanizması bu basit talep yolu için kritik şart değildir. Destek adresi verilmediğinden bağlantı şu an devre dışıdır; web yayını da kapalıdır.

## C. SMTP

Supabase’in yerleşik SMTP servisi yalnız ekipte izin verilen adreslere gönderiyor, şu an proje başına 2 ileti/saat ile sınırlı ve teslimat SLA’sı vermiyor; 14 test kullanıcısının doğrulaması için uygun değil. [Supabase custom SMTP](https://supabase.com/docs/guides/auth/auth-smtp), [Auth e-posta test akışları](https://supabase.com/docs/guides/auth/testing-auth-flows)

En düşük maliyetli uygulanabilir gönderim adayı Resend Free: mevcut resmi fiyat sayfası $0/ay, 3.000 ileti/ay ve 100/gün gösteriyor; bununla birlikte gönderen domaininin doğrulanması gerekiyor. DNS sahipliği için bir domain gerekir; satın alma izni olmadığı için bu koşul şu an karşılanmıyor. [Resend fiyatları](https://www.resend.com/pricing), [domain doğrulama adımları](https://resend.com/changelog/domain-verification-events). Kişisel Gmail/uygulama parolası teknik SMTP denemesi olabilir, fakat kurumsal gönderici kimliği ve teslimat garantisi sağlamaz; üretim çözümü olarak seçilmedi.

Gerekli erişim: kullanıcıya ait bir gönderen domaini ve DNS yönetimi; Resend hesabı; gönderici adresi; Supabase Dashboard’da SMTP host/port/username/password’ı güvenli biçimde elle girme. SPF, DKIM ve DMARC kaydı/son doğrulaması; link tracking kapalı; signup doğrulama, recovery, email-change ve security bildirimleri için gerçek alıcı posta kutusu kabulü. Secret sohbet, kaynak, build define veya rapora alınmamalıdır. Domain olmadan hem ücretsiz hem güvenilir, markalı Auth e-postası doğrulanmış değil.

Kurulum sırası: (1) domain sahipliği ve `auth.<domain>` gönderen alt alanı belirlenir; (2) Resend’de yalnız bu gönderen alanı eklenip DNS'teki sağlayıcı kayıtları aynen girilir; (3) SPF/DKIM doğrulanır, alan için DMARC politikası kararlaştırılır; (4) From alanı doğrulanan domain ile aynı olur; (5) Supabase Dashboard’da `smtp.resend.com`, 465/SSL (veya 587/STARTTLS), kullanıcı `resend`, Resend API key güvenli Dashboard girdisi olarak ayarlanır; (6) Auth e-posta limitleri 14 kişilik kontrollü beta ihtiyacına göre ayarlanır; (7) confirm signup, recovery, email change ve security bildirimleri alıcı testleriyle doğrulanır. Supabase email şablonları yalnız `RedirectTo` allowlist değerlerini kullanır; link tracking kapalı kalır. Resend SMTP bilgileri ve TLS portları [Resend SMTP](https://resend.com/changelog/smtp-service) kaynağında açıklanıyor. Bu görevde DNS, SMTP, template, Site URL veya signup ayarı değiştirilmedi.

14 kullanıcılık kabul senaryosu hazır: her testçi kendi adresiyle kayıt olur; doğrulama e-postasının teslimi ve tekrar gönderme limiti, Android callback ile doğrulama, hatalı/eskimiş/tekrar kullanılan bağlantı reddi, ilk giriş/profil, şifre sıfırlama bağlantısı ve doğru hesaba dönüş ayrı kaydedilir. Yalnız sentetik Flutter/widget testleri çalıştı; bu alıcılara ileti gönderilmedi ve PROD signup kapalıdır.

## D. Play release Auth/Sync

Mevcut callback, kontrollü PKCE, owner runtime, cloud sync ve hesap silme kod yolları/testleri var. Bununla birlikte `SupabaseBootstrap.playAuthEnabled == false`; `tool/build_play_aab.ps1` owner aktivasyonu, otomatik sync, hesap silme ve Group Drive’ı `false` tanımlıyor; Gradle da kapıları açık build’i reddedecek biçimde korunmuş. Auth/Sync kapıları bu görevde açılmadı: e-posta teslimi, onaylı HTTPS/redirect, dış silme sayfası ve yasal bildirimler hazır olmadan kapıyı açmak çalışan fakat hesap oluşturma/iyileştirme/silme yolu eksik bir release üretirdi. Group Drive kapalı.

Release teknik envanteri ve mevcut in-app silme davranışı hedefli test edildi. Play Data Safety beyanı, yalnız son release binary/SDK kapsamı ile eşleştirildikten sonra doldurulmalı; bu rapor onaylı hukuki beyan veya Play Console girişi değildir. [Play Data Safety](https://support.google.com/googleplay/answer/11416267?hl=en)

Planet bağımlılığı kaynak/test seviyesinde hazır: owner lease'li okuma, onaylı schema2 yayın, kaynak/fingerprint doğrulaması ve Group Drive'dan ayrı güvenlik kapısı var. Release AAB'nin etkin bayraklarıyla gerçek PROD owner yayını bu görevde denenmedi; yeni release açılmadan önce auth/sync AAB konfigürasyonu ve gerçek hesap kabulü ayrıca yapılmalı. Mevcut SDK / map/Planet listesi ve veri akışı hukuki envanterde tutuluyor; Play Data Safety teknik taslağı kesin gönderim cevabı değil.

## E. Değişiklikler ve testler

Bu görevde eklenen/yerel olarak güncellenen başlıca dosyalar:

- `web/src/auth.ts`, `web/src/DeletionRequest.tsx`, `web/src/LegalPages.tsx`, `web/src/main.tsx`, `web/src/style.css`
- `web/public/_headers`, `web/public/_redirects`, `web/.env.example`, `web/README.md`
- `supabase/functions/delete-account/index.ts`, yeni `web_cors.ts`, `web_cors_test.ts`, ve `supabase/prod/preparation_manifest.json`
- `web/tests/release-readiness.test.mjs`
- Flutter analyzer düzeltmeleri: `integration_test/device_archive_home_revoke_android_test.dart`, `integration_test/device_archive_lock_revoke_android_test.dart`, `lib/screens/home_screen.dart`, `lib/screens/map_screen.dart`, `lib/widgets/route_preview.dart`.

Test sonuçları:

- `npm --prefix web test`: **PASS, 9/9**.
- `npm --prefix web run build`: **PASS** (TypeScript + Vite, 87 modül).
- `deno test supabase/functions/delete-account/web_cors_test.ts`: **PASS, 4/4**.
- `pwsh -NoProfile -File tool/prepare_prod.ps1 -SelfTest`: **PASS, 13 offline kontrol**.
- `flutter analyze --no-pub`: **PASS, No issues found**. Üç gereksiz assertion, iki string interpolation, deprecated `WillPopScope` ve `withOpacity` düzeltildi; PopScope geçişi sürüş sırasında geri tuşu korumasını koruyor.
- Callback/PKCE/Play policy/Planet map testleri: **PASS, 17 test**.
- Hesap silme/receipt/Auth callback/PKCE/Play policy/Planet map testleri: **PASS, 35 test**.
- Signup confirmation/owner sync/environment policy testleri: **PASS, 70 test**.
- Edge Function `deno check supabase/functions/delete-account/index.ts`: **PASS** (host izinli registry access). Kısıtlı sandbox'taki ilk `os error 11001` npm/DNS arızasıydı, TypeScript/function hatası değildi. Deploy yapılmadı.
- `tool/test_play_release_guards.ps1`: **PASS**: normal debug applicationId/lokasyon izinleri, isolated-test applicationId, imzasız release ret, eksik signing ret, DEV Supabase ret ve debug Play mode ret. İki yerel APK build edildi, hiçbir cihaza kurulmadı; Flutter KGP plugin uyumluluk uyarısı verdi.
- ADB sandbox içindeyken Windows ADB server `fdevent_poll.cpp:64 failed to create fdevent interrupt socketpair: Invalid argument` döndürüyordu. Host erişimiyle ADB daemon 5038 portunda başladı; `adb devices -l` listesi boş. Bu yüzden Android cihaz callback kabulü çalıştırılmadı.
- Kaynak ön kontrolü Play `applicationId=com.osaracx.driveit`, `version=1.0.1+2` (`versionCode=2`), `targetSdk=36` ve mevcut harici upload keystore dosyasını doğruladı. AAB imzası, alias/parola erişimi, Play Console versionCode kullanılabilirliği ve 16 KB kabulü doğrulanmadı; yeni AAB üretilmedi.
- Docker sandbox içindeyken yerel named pipe isteği `permission denied` ile reddediliyordu; host erişimiyle Docker Engine 29.8.2'e read-only erişim doğrulandı. Mevcut local containers listelendi, başlatılmadı/durdurulmadı/değiştirilmedi. Bu görevde gerçek Auth/Storage silme E2E testi yapılmadı.
- Browser deletion request/receipt için otomatik kapsam CORS ve kaynak incelemesidir; gerçek Sunucu A/B silme testi değildir. Web receipt'i aynı sekmenin `sessionStorage` alanındadır ve kapalı sekme/başka cihaz kurtarma kabulü yoktur. Flutter in-app receipt testi secure store ve process restart davranışını doğrular; web için aynı kalıcılık varsayılmamalıdır.
- `profile_onboarding_page_test.dart` içindeki signup confirmation senaryosu 70 testlik grupta **PASS**; gerçek 14 alıcıya e-posta gönderilmedi.
- `git -c core.fsmonitor=false diff --check`: **PASS**; yalnız mevcut CRLF/LF uyarıları görüldü.

İlk toplu test komutunda var olmayan iki map test yolu belirtildi; bu komut **FAIL** oldu. Bunlar başarı sayılmadı; mevcut callback, PKCE, Play policy ve Planet map dosyaları ayrı komutlarla geçti.

## F. Hukuk ve ürün onay paketi

Mevcut taslakları sıfırdan çoğaltmadan şu inceleme dosyaları tek onay paketi olarak ele alınmalı: [`legal_decisions_pending.md`](privacy_review/legal_decisions_pending.md), [`pgr6g_data_inventory.md`](privacy_review/pgr6g_data_inventory.md), [`retention_destruction_matrix.md`](privacy_review/retention_destruction_matrix.md), [`google_play_data_safety_inventory.md`](privacy_review/google_play_data_safety_inventory.md), [`privacy_policy_draft_tr.md`](privacy_review/privacy_policy_draft_tr.md), [`kvkk_information_notice_draft_tr.md`](privacy_review/kvkk_information_notice_draft_tr.md), [`account_deletion_and_retention_draft_tr.md`](privacy_review/account_deletion_and_retention_draft_tr.md), [`pgr7h_play_legal_drafts.md`](privacy_review/pgr7h_play_legal_drafts.md). Tüm belgeler taslaktır ve hukuk danışmanı onayı bekler.

Karar bekleyen kullanıcı/hukuk girdileri:

1. Veri sorumlusunun gerçek/tüzel kişi kimliği, kayıtlı adresi, yetkili temsilcisi ve VERBİS yükümlülüğü.
2. Aktif destek adresi/portal/KEP ve KVKK başvuru kanalı; 30 günlük yasal süreyi karşılayan erişim, kimlik kontrolü, yanıt ve saklama prosedürü.
3. Ham GPS, yerel sürüş, profil, Auth, cloud drive/telemetri, Planet kaynağı/türevi, güvenlik logu, backup ve silme audit kayıtları için kategori bazlı saklama/imha süreleri; teknik imha ve backup expiry sorumlusu.
4. Supabase Frankfurt, Mapbox, Google Maps, SMTP ve olası Google Play veri akışları için alt işleyen/ülke listesi, KVKK yurt dışına aktarım dayanağı ve gerekli sözleşmeler.
5. Her veri kategorisi/amaç için hukuki işleme sebebi; GPS/arka plan konumu ve Planet yayını için gerekiyorsa açık rızanın hizmetten ayrıştırılmış, geri alınabilir biçimi.
6. Profil adı/kullanıcı adı/avatar'ın diğer doğrulanmış hesaplara görünürlüğü; Planet'te kimlik gösterimi, yayın geri alma ve ortak türetilmiş yolun yeniden kurma/silme kararı.
7. Arka plan konumunun ürün için zorunluluğu, Android açıklama/foreground notification ve Play izin beyanı. Yeni telefona cihaz arşivi backup ile taşınmıyor; bu etkinin kullanıcıya nasıl anlatılacağı.
8. Play Data Safety ve Store Listing'de kullanılacak veri toplama/paylaşma/şifreleme/silme cevapları, son AAB ve SDK envanteriyle hukuk/ürün sorumlusu tarafından imzalanmalı.

Bu maddelerde varsayılan hukuki karar verilmedi; form veya sayfa “onaylandı” olarak işaretlenmedi.

## G. 4 Kasım güncel kapama durumu

- Cloudflare Pages + Resend tek prosedürü: [`p2_cloudflare_resend_setup.md`](p2_cloudflare_resend_setup.md). Pages'in Direct Upload `pages.dev` adresi web için domain alımını gerektirmez; Resend doğrulaması gönderen domaini ve DNS sahipliği gerektirir.
- Dış e-posta silme bağlantısı yalnız `VITE_ACCOUNT_DELETION_EMAIL` verilince açılır; adres henüz verilmediği ve sayfalar yayımlanmadığı için başvuru kanalı henüz çalışır durumda değil.
- Play release guard testleri geçse de yeni signed AAB üretilmedi. Harici keystore dosyası ve bundletool mevcut; parola/alias/certificate zinciri doğrulanmadı, `versionCode=2` Play Console'da kullanılabilirliği teyit edilmedi ve 16 KB kabulü AAB üzerinde yapılmadı. Bu release ön kontrolü PASS değil.
- ADB sandbox root-cause host izniyle aşıldı, ancak bağlı cihaz görünmüyor. Docker named-pipe sorunu aynı izin farkıydı ve host erişimiyle çözüldü. Deno npm/DNS sorunu host registry erişimiyle çözüldü.

## Sonraki kullanıcı adımları

Yayımlanabilir hukuk metinlerini ve veri sorumlusu/başvuru kanalını kesinleştirin; izlenen hesap silme e-posta kutusunu ve Resend'in doğrulayacağı gönderen domain/DNS erişimini belirleyin. Pages yayını, PROD Auth/SMTP/CORS değişikliği, Auth/Sync aktivasyonu ve Play yüklemesi için ayrı yetki gerekir. AAB imzalamadan önce key alias/parolaları güvenli yerel prompt'ta girilecek; bunları sohbete veya repoya koymayın.
