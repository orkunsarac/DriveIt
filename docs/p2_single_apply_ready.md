# P2 — tek kontrollü SMTP/Auth uygulaması hazır

4 Kasım 2026. Bu çalışma yerel hazırlıktır: PROD yazması ve e-posta gönderimi yapılmadı. Kullanıcının doğru PROD kimliği, 9 nonsecret rollback MATCH ve signup kapalı audit kabulü temel alındı; tekrar canlı audit yapılmadı. İlk eski hatanın kesin nedeni kaybolan kayıtlardan saptanamıyor; yeni bir kök neden varsayılmadı.

## Tek komut — sonraki canlı uygulama onayından sonra

Repository kökünde:

```powershell
pwsh -NoProfile -File .\tool\run_p2_prod_auth_apply.ps1 -Console -ApplyApproved
```

Mevcut management token ve mevcut domain-scoped Resend sending anahtarı gizli yerel alanlara girilir. Yeni token/key oluşturma veya yetki genişletme gerekmez. Resend scope, kullanıcının Dashboard doğrulamasıdır; otomatik introspection iddiası yoktur. Token'ın 24 saatlik süresi tahmin edilmez: güncel kimlik/Auth GET ve PATCH öncesi tekrar GET ile erişim kontrol edilir. 401/403'te durulur, credential yenileme veya otomatik tekrar yoktur.

## Sözleşme ve payload

Resmi public `https://api.supabase.com/api/v1-json` şeması okunarak `supabase/prod/p2_auth_contract_snapshot.json` üretildi. Kaynak digest'i dosyada bulunur. **10 alanın PATCH ve GET sözleşmesi string/null**; SMTP sender e-posta formatına tabidir. Secret'ın plaintext dönmesi veya geri yüklenebilirliği şemada garanti edilmez. Snapshot doğrulaması offline yapılabilir: `node tool/verify_p2_auth_contract.mjs`. Bu hazırlıkta yalnız public şema ağına erişildi; canlı proje endpoint'i çağrılmadı.

Payload yalnız şu alanlardan oluşur; hepsi dolu string olarak gönderilir, `smtp_port="465"` dahil:

`smtp_host`, `smtp_port`, `smtp_user`, `smtp_pass`, `smtp_admin_email`, `smtp_sender_name`, `site_url`, `uri_allow_list`, `mailer_templates_confirmation_content`, `mailer_templates_recovery_content`.

Signup, CAPTCHA, rate limit, diğer güvenlik alanları, Group Drive/worker ve Play derleme kapıları payload'da yoktur. Transport ayrıca key sayısı/isimleri, tipler ve hedef değerleri doğrular; ikinci PATCH'i reddeder. Template guard ve `.ConfirmationURL` zinciri korunur. Diğer gerekli exact üretim redirect'leri korunur; bilinmeyen veya wildcard mevcut redirect görülürse silmek yerine durulur.

## Denetim ve secret politikası

1. Doğru proje kimliği, signup kapalı ve e-posta doğrulama zorunlu koşulları okunur.
2. Anahtarın scope attestation'ı alındıktan sonra yalnız SMTP TLS/AUTH kontrol edilir; MAIL/RCPT/DATA veya gerçek e-posta yoktur.
3. Güncel before snapshot dışarıda, kullanıcı ACL'li Windows DPAPI yedeğine alınır; decrypt eşitliği ve SHA-256 ölçülür. Bu yedek, API'nin secret temsilini saklayabilir; parola restorasyon garantisi değildir.
4. PATCH öncesi protected nonsecret config yeniden karşılaştırılır. Nested dictionary key sırası farkı sahte drift sayılmaz; null/boş/missing farkı drift sayılır.
5. Tek PATCH gönderilir. Kalıcı `tmp/p2-prod-auth-single-write-intent.json` marker'ı istekten önce atomik CreateNew ile kaydedilir. Marker mevcutsa aynı komut yeni yazma yapamaz. Otomatik marker silme veya ikinci uygulama yoktur; daha sonraki bir deneme ancak kanıt incelenip ayrıca yetkilendirildikten sonra ele alınabilir.
6. GET ile 9 nonsecret hedef ve kapsam dışı nonsecret alanlar kontrol edilir. Allowlist set sırası, yalnız template CRLF/LF ve yalnız Site URL kök `/` farkı semantik eşit sayılır. İçerik, port tipi, ek URL, query veya farklı path normalizasyon adı altında kabul edilmez.

**SMTP password her koşulda `UNVERIFIED_API_OPAQUE`.** Maskeli, boş, eksik, opaque veya tesadüfen plaintext'e benzeyen GET değeri uygulamayı yanlışlıkla başarısız veya doğrulanmış saydırmaz. Yeni key'e SMTP AUTH başarısı ayrı kanıttır; Supabase'in gerçekten onu sakladığının veya e-posta tesliminin kanıtı değildir. Diğer secret alanlar da raw GET temsili eşit diye doğrulanmış sayılmaz.

9 alan + protected nonsecret kontrolleri geçerse komut **PARTIAL / applied_nonsecret_verified_secret_unverified** üretir. Bu normal durma noktasıdır: tekrar çalıştırılmaz. Canlı SMTP/Auth uçtan uca PASS için daha sonra ayrıca onaylanan teslim/kabul testi gerekir.

## Hangi durumda durur?

- Yanlış proje/credential, 401/403, açık signup, confirmation kapalı, template/payload sorunu, incelenmemiş redirect, başarısız SMTP AUTH, yedek/günlük hatası veya prewrite config drift: PATCH öncesi durur.
- Önceki write-intent marker'ı: yeni PATCH'e izin vermez.
- PATCH 4xx/5xx, timeout veya bağlantı kopması, readback hatası, hedef/protected alan farkı: **ilk hata değişmeden korunur**; mümkünse yalnız bir GET reconciliation yapılır; otomatik retry veya rollback PATCH'i yoktur. Özellikle maskeli SMTP parolasıyla eski değer körlemesine geri yazılmaz.
- Başarılı nonsecret readback: PARTIAL ile durur; e-posta göndermez ve signup/Play kapılarını açmaz.

İlk hata; stage, sabit endpoint, method, HTTP kodu ve yalnız tanınan validasyon alan adlarıyla saklanır. API error body/prose, authorization header, token ve SMTP key rapora girmez. Hata reconciliation'ı ilk hatayı ezmez. Her deneme `tmp/p2-prod-auth-run-<runId>.json` günlüğüne atomik checkpoint yazar; son özet `tmp/p2-prod-auth-apply-result.json` olur. Eski benzersiz günlükler korunur. İlk hata diske yazılamazsa bu da ayrı işaretlenir ve yazma tekrar edilmez. İstek gönderimi ile sunucu commit'i arasında kesinti olursa marker belirsiz sonucu otomatik tekrar etmez.

Management API için bu araç server-side CAS/ETag garantisi iddia etmez. Son GET ile PATCH arasındaki dış yönetici müdahalesini atomik engelleyemez. Kapsam dışı nonsecret farklar son GET'te yakalanır; secret değişiklikleri bağımsız doğrulanamaz. Bu dar uygulama sırasında başka bir yönetici Auth ayarlarını değiştirmemelidir.

## Yerel kanıtlar

- `tool/test_p2_prod_auth_transaction.ps1`: **34 işlem senaryosu + payload ve kalıcı yazma guard kontrolleri PASS**. Maskeli/null/boş/eksik/opaque secret, 401/403, timeout, 400/503, alan eksikliği, tip farkı, signup/rate drift, normalizasyon, nested key sırası ve checkpoint arızaları kapsandı. Hiçbir hata yolunda ikinci PATCH yok.
- `tool/test_p2_apply_transport.ps1`: **5/5 PASS**. Runner dosyasındaki gerçek transport/checkpoint scriptblock'ları mock HTTP istemcisiyle çalıştırıldı; tek PATCH, önceki marker, extra payload ve gizli hata gövdesinin günlüğe girmemesi doğrulandı.
- `node tool/verify_p2_auth_contract.mjs`: **10 alan offline sözleşme kontrolü PASS**.
- PowerShell parser ve hedefli diff kontrolü PASS. Eski onaysız/flagsiz komut artık credentials almadan `explicit_apply_switch_required_no_write` ile durur.

Testler sahte hesap/tokenlarla yerelde çalıştı; canlı uygulama veya e-posta kabulü değildir. Önceki yedek ve kabul sonuçları değiştirilmedi. Commit/push yapılmadı.
