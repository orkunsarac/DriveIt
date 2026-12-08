# DriveIt P2 — canlı SMTP ve Auth hazırlığı

Tarih: 4 Kasım 2026. Sonuç: **yerel hazırlık PASS; canlı SMTP/Auth kabulü BLOCKED — ayrı değişiklik izni ve operatör girdileri bekleniyor.** Yeni PROD kurulmaz. Mevcut 52 migration / 10 Function ve önceki DEV Test 1–5 kabulleri yeniden açılmadı. Bu görevde PROD'a yazma, e-posta gönderme, signup açma, web yayını veya commit/push yapılmadı.

## Hazır değişiklik paketi

`supabase/prod/p2_auth_email_proposal.json` bağımsız, secret içermeyen öneridir; mevcut deployment manifestlerini ve canlı ayarları değiştirmez.

| Alan | Önerilen değer |
|---|---|
| Hedef | yalnız `arwnbogcswisfesayosy` |
| SMTP | `smtp.resend.com:465`, implicit TLS, user `resend` |
| Gönderici | `DriveIt <noreply@driveit.com.tr>` |
| Secret | yalnız güvenli yerel giriş / Supabase Dashboard secret alanı |
| Resend key | `sending_access`, yalnız `driveit.com.tr` domainine sınırlı |
| Site URL | `https://driveit.com.tr` |
| Redirect allowlist | yalnız `com.osaracx.driveit://auth/callback`, wildcard yok |
| Signup | kapalı; e-posta doğrulama zorunlu |
| E-posta bütçesi | öneri 30/saat; aynı kullanıcı cooldown en az 60 saniye |
| Diğer kapılar | Group Drive, Play Auth/Sync ve worker scheduling kapalı |

SMTP kurmak signup'ı açmaz. SMTP key'in kapsamı AUTH başarısından anlaşılamaz; Resend Dashboard'da **Sending access / driveit.com.tr** seçimi ayrıca görülmeli. Full-access key veya key listeleme/yönetim yetkisi gerekmez. Sending-only key ile teslimat kayıtlarını okumak için ek yetki istenmez; operatör Dashboard veya yetkili posta kutusu üzerinden teslimatı doğrular. Anahtar sohbete, komut argümanına, dosyaya veya Git'e girmez. Domain VERIFIED ve support mailbox teslim PASS bilgileri kullanıcının kabulüdür; bu görev bunları yeniden test etmedi.

Resend 465'te implicit TLS, 587'de STARTTLS destekliyor. Node runner 465 bağlantısında sistem CA, hostname ve en az TLS 1.2 doğruluyor; sertifika kontrolünü atlamıyor. Supabase resmi SMTP entegrasyonu ve Resend'in SMTP ayarları bu seçimi destekler. Canlı Supabase→Resend teslimatı henüz yapılmadığı için sağlayıcılar arası nihai uyumluluk ayrıca bekliyor.

## Android callback ve şablonlar

`DriveItAuthCallback` applicationId üzerinden scheme seçiyor. Android manifest `auth` host + `/callback` path kullanıyor ve Flutter otomatik deep-link routing kapalı. Play bootstrap PKCE kullanıyor; otomatik SDK callback, persistence ve refresh kapalı. Kontrollü owner/vault/refresh mekanizmaları korunuyor. `supabase_account_service.dart` signup için `emailRedirectTo`, recovery için `redirectTo` olarak aynı callback'i veriyor.

`email-templates/confirmation.html` ve `recovery.html` Supabase Go-template önerileridir. Bağlantı **`.ConfirmationURL`** olmalı: bu URL önce Supabase doğrulamasını, ardından allowlist içindeki Android dönüşünü kullanır. Doğrudan `.RedirectTo` linki doğrulamayı atlayacağı için kullanılmaz. `.SiteURL` ile token/hash birleştirilmez. Şablon yalnız `.RedirectTo` tam Android callback ise doğrulama linkini gösterir; eksik/yanlış redirect durumunda kullanıcıya uygulamadan yeniden başlatma ve `support@driveit.com.tr` yönergesi verir. Böylece fallback olarak tanıtım sayfasına işlevsiz Auth linki gönderilmez. Site URL yine web kimliği olarak kalır.

Şablonların mevcut PROD sürümleri bu görevde okunmadı; öneriler sunucuda render edilmedi veya kaydedilmedi. Canlı audit ve örnek gönderim bu iki doğrulamayı tamamlamalı. Başka Auth şablonları (invite, magic link, email change) ilk kapsamda değiştirilmez/aktif ilan edilmez; sonradan kullanılacaklarsa aynı redirect incelemesi gerekir. Link/open tracking kapalı olmalı; e-posta tarayıcılarının tek kullanımlık linki tüketme riski teslim testinde izlenmeli.

PKCE isteği hangi cihaz/SDK'da başladıysa verifier orada kalır. Terminalden raw recovery veya Dashboard invite gönderip başka Android istemcisinde kodu exchange etmeyi başarı testi sayma. `.isolated_test` kendi scheme'ini kullanır ve PROD callback allowlist'ine eklenmez; aynı PROD scheme'ini izole APK'ya ekleyerek normal DriveIt uygulamasıyla çakıştırma. Gerçek Play callback testi ancak ayrıca onaylanan, kontrollü Auth etkin test sürümünde yapılabilir. Mevcut Play kapısı bu görevde açılmaz.

## Hazır otomasyon ve sonuçlar

- `node --test tool/p2_smtp_preflight_test.mjs`: **5/5 PASS**. Yanlış DEV hedefi, yanlış Site URL, wildcard, signup/Group/Play aktivasyonu, yanlış TLS/izin, doğrulamayı atlayan şablonlar ve SMTP ret/disconnect/timeout sınanır. Mock SMTP'de yalnız EHLO, isteğe bağlı AUTH ve QUIT gönderildiği doğrulanır; DATA/MAIL yoktur.
- `node tool/p2_smtp_preflight.mjs --tls`: **gerçek Resend TLS/EHLO PASS**, e-posta/key kullanılmadı. Sandbox ilk denemesi `smtp_transport_ENOTFOUND`; aynı komut host erişimiyle geçti. Supabase SMTP ayarlarının doğrulandığı anlamına gelmez.
- `pwsh -NoProfile -File tool/run_p2_smtp_auth.ps1`: hazır, **çalıştırılmadı**; secure prompt'tan key alır, child stdin üzerinden yalnız bellekte iletir. AUTH sonucu, scope veya teslimat kanıtı değildir.
- `pwsh -NoProfile -File tool/audit_p2_auth_settings.ps1`: hazır, **çalıştırılmadı**; operatörün açıkça verdiği management token ile yalnız `GET /config/auth` çağırır. API key endpoint'ini çağırmaz, cache okumaz; raw cevap/SMTP secret yazdırmaz. Yalnız expected-value boolean sonuçları verir. SMTP şifresi alanı incelenmez; HTTP cevabında secret gelebileceği için response asla dosyalanmaz. CAPTCHA durumu ayrı bulgudur, otomatik enable yapılmaz.
- Flutter hedefli komut: `flutter test --no-pub test/driveit_auth_callback_test.dart test/password_recovery_owner_test.dart test/owner_session_restore_test.dart test/sdk_owner_session_order_test.dart test/play_auth_runtime_policy_test.dart`: **21/21 PASS**. Gerçek SDK + izole/mock HTTP kullanıldı; canlı PROD e-posta veya yeni fiziksel Android kabulü değildir. Süresi dolan/farklı owner refresh, GPS fence, sabitlenmiş recovery oturumu ve logout kapsanır.
- Her iki PowerShell runner'ının parser kontrolü PASS. Kaynak/çıktı kontrolleri yeni dosyalarda credential içermiyor. Signing veya A55 uygulamalarına müdahale edilmedi.

Bu makinedeki Windows Store `python` alias'ı executable erişim hatası verdi; yeni bağımlılık kurmak yerine mevcut Node runtime kullanıldı. Kalan Python bağımlılığı yoktur.

## Limitler ve kötüye kullanım

Resend Free resmi fiyatı $0, 3.000 ileti/ay, 100/gün. 14 kullanıcı için birer confirmation ve recovery 28 ileti eder; yeniden gönderimler/güvenlik bildirimleri de bütçeden düşer. Supabase built-in SMTP 2/saat ve takım adresleriyle sınırlı; custom SMTP kurulunca dokümana göre başlangıç e-posta limiti 30/saat. Gerçek PROD değeri okunmadı: bu sayılar mevcut ayar kabulü değil, öneri ve sağlayıcı sınırlarıdır. 14 confirmation ve 14 recovery'yi kontrollü zamanda, SMTP kabulü bittikten sonra yap; 429'da otomatik tekrar gönderme, cooldown'a uy. İlk canlı smoke test için en fazla 4 ileti ve tek ayrılmış hesap önerilir.

CAPTCHA sağlayıcıları hCaptcha/Turnstile Supabase tarafından desteklenir. Mevcut Flutter gateway signup/reset çağrılarında `captchaToken` yok; sunucuda tek başına CAPTCHA açmak bu akışları kırabilir. CAPTCHA aktifleştirilmedi. Açık signup onayından önce istemci token sunumu + gerçek CAPTCHA kabulü veya ayrı onaylı davetli beta modeli seçilmeli. Mevcut signup-kapalı durum korundu; anti-abuse, IP/email cooldown, güvenli email change ve refresh-token rotation ayarları düşürülmemeli. Bu ayarların canlı değerleri audit bekler. SMTP URL allowlist'i tek başına kötüye kullanım koruması değildir.

## Canlı kabul sırası ve eksik girdiler

1. Operatör domain-scoped sending key'i oluşturur; gizli yerel AUTH runner'ı ile transport AUTH kontrolü yapılır. Gerekirse Dashboard'da mevcut Auth ayarları incelenir veya read-only audit'e token gizli girilir. Key/PAT sohbete gönderilmez.
2. **Ayrı izinle** yalnız SMTP alanları, Site URL, tam Android redirect ve iki öneri e-posta şablonu kaydedilir. Signup/Play/Group/worker ve diğer güvenlik ayarları korunur. Mevcut değerlerin geri dönüş kopyası yalnız operatörün güvenli secret kasasında tutulur; repoya alınmaz. Hata halinde signup kapalı kalır, gönderim durur; otomatik rollback veya tekrar yoktur.
3. Kullanıcı tarafından ayrılmış test hesabının adresi ve bu hesapta izin verilen confirmation/resend + recovery + test parolası güncelleme işlemleri ayrıca onaylanır. Signup kapalıyken yeni kullanıcı signup confirmation akışı test edilemez. Varsa mevcut unconfirmed test hesabına uygulamadan resend seçeneği ayrı hazırlanır; yoksa yalnız bu ayrılmış hesap için admin hazırlık açıkça onaylanmalıdır. Bu görev admin hesap oluşturmadı. SMTP için herkese açık signup açılmaz.
4. Onaylı Android SDK akışından confirmation isteği başlatılır; Auth kabulü tek başına teslim PASS değildir. Resend delivered kaydı ve alıcı posta kutusundaki ileti ayrı doğrulanır; raw mail, link ve token kanıt dosyasına yazılmaz. Onaylı mailbox API bağlantısı olmadığı için teslimatın otomatik doğrulaması henüz çalıştırılamaz; operatör Dashboard/mailbox gözlemi gerekir. Sending key'i full-access yaparak bu açık kapatılmaz.
5. Aynı cihazda link açılır, owner hazır oluşu ve sunucu `/user` doğrulaması ölçülür. Aynı oturumun controlled refresh'i ve recovery akışı denenir. Farklı hesapta açık oturum varken eski recovery linki parola değiştirmemeli; replay/expiry yanlış owner erişimi açmamalı. Bu negatifler yerelde PASS, canlıda NOT RUN.
6. Group Drive kapısı mevcut kabulüne göre kapalı kalır; onaylı salt okunur test erişimi verilirse canlı false/ret kontrolü yapılır. Play Auth/Sync ve signup bu kabul ve hukuki onboarding/silme kanalı onayları bitmeden açılmaz.

**Dar onay talebi:** Yalnız doğrulanmış PROD'da yukarıdaki SMTP alanları + Site URL + tek Android redirect + iki guarded Auth şablonunu kaydetme. Signup, Play Auth/Sync, CAPTCHA/rate-limit değişikliği, kullanıcı/veri işlemleri ve canlı e-posta testleri bu izne dahil değildir. Sonraki canlı smoke test için ayrılmış hesap ve işlemler ayrıca adlandırılmalıdır. Yapılandırma uygulaması için Resend key yerel gizli girişe veya Dashboard'a verilir; management token yalnız API üzerinden uygulama seçilirse gerekir.

## Resmi kaynaklar

- [Resend SMTP: port/TLS](https://resend.com/docs/send-with-smtp)
- [Resend key yetki ve domain sınırlaması](https://resend.com/docs/api-reference/api-keys/create-api-key)
- [Resend fiyatları](https://resend.com/pricing)
- [Supabase SMTP ve başlangıç limitleri](https://supabase.com/docs/guides/auth/auth-smtp)
- [Supabase rate limit tablosu](https://supabase.com/docs/guides/auth/rate-limits)
- [E-posta şablonları ve link tarama/tracking riskleri](https://supabase.com/docs/guides/auth/auth-email-templates)
- [Redirect URL](https://supabase.com/docs/guides/auth/redirect-urls)
- [CAPTCHA](https://supabase.com/docs/guides/auth/auth-captcha)
