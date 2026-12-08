# P2 PROD uygulama / rollback incelemesi — 4 Kasım 2026

Sonuç: **BLOCKED — ilk uygulama hatası eski kayıtta korunmamış, canlı read-only karşılaştırma mevcut süreç kimliğiyle 403 alıyor.** Bu incelemede PROD'a PATCH, rollback, SMTP AUTH veya e-posta gönderimi yapılmadı.

## İlk başarısız işlem

Orijinal sonuç `tmp/p2-prod-auth-apply-result.json`: `apply_failed_rollback_verified`, son stage `rollback_readback`, son GET HTTP 200. Bu HTTP 200 yalnız geri alma sonrası GET'e aittir; ilk PATCH'in veya uygulama readback'inin HTTP kodu değildir. Sonuç dosyası değiştirilmedi; SHA-256 `891DA3BC9606EC35B95ED471D9E8CA4E5C64E88DD57B6C908FD68AA886C588E8`.

Eski kod `$failure` değerini alıp rollback sonunda genel bir hata atıyor; request trace de sonraki çağrılarla eziliyor. Dolayısıyla ilk hatanın `PATCH /v1/projects/arwnbogcswisfesayosy/config/auth` cevabı mı, aynı endpoint'teki GET readback mi, `readback_mismatch` mı veya `unapproved_field_changed` kontrolü mü olduğu bu dosyadan kesin çıkarılamaz. İlk HTTP kodu ve alan farkı kaydedilmedi. Mevcut şifreli yedek yalnız **before** snapshot'tır; ilk hata anındaki **after** snapshot veya immutable hata kaydı yoktur. Belirli bir SMTP/template/normalizasyon sebebini kök neden diye ilan etmek kanıtsız olur.

## Yazma kapsamı ve geri alma kanıtı

Eski runner tek uygulama PATCH'inde ve ardından rollback PATCH'inde bu 10 alanı gönderir:

`smtp_host`, `smtp_port`, `smtp_user`, `smtp_pass`, `smtp_admin_email`, `smtp_sender_name`, `site_url`, `uri_allow_list`, `mailer_templates_confirmation_content`, `mailer_templates_recovery_content`.

İlk PATCH'in HTTP sonucu saklanmadığı için bu alanların hangisinin geçici olarak değiştiği kesin belirlenemiyor. Rollback koduna göre eski değerlerle ikinci PATCH gönderilmiş, HTTP başarısı alınmış ve GET sonrası string karşılaştırmaları geçmiştir. Bu, eski aracın kaydıdır; güncel, bağımsız server audit'i değildir. `smtp_pass` temsillerini ve `null`/boş değerleri string'e dönüştürerek eşit sayması tam restorasyon iddiasını zayıflatır.

İlgili yedek `C:\Users\PC\AppData\Local\DriveIt\ProdAuthBackup\2b108356e67846fca0dc6ddaa93c7039\before-auth.dpapi.clixml`; DPAPI decrypt PASS. Oluşturulma 4 Kasım 12:52:21 +03, sonuç dosyası 12:52:26 +03. Yalnız bir aday yedek bulundu; zaman ve akış uyumlu. SHA-256 `2F84E03D5A42431B262A3BE61EC360C8B151F714AADAB0C05CD0536165B700FE`. Orijinal sonuç backup hash'ini tutmadığından bu hash geçmişte kaydedilmiş bir hash'le karşılaştırılamadı. Yedek değiştirilmedi veya repo içine kopyalanmadı. Önceki signup kapalı ve e-posta doğrulama zorunlu. Yedekte SMTP alanları boş olmayan değerler içeriyor; hiçbir credential/alan içeriği raporlanmadı. Bu string'lerin gerçek, tekrar kullanılabilir SMTP parolası olduğunu doğrulamıyoruz.

## Salt okunur canlı durum

`tool/audit_p2_rollback.ps1 -UseProcessCredential`: backup decrypt başarılı; `GET /v1/projects/arwnbogcswisfesayosy` HTTP 403, BLOCKED. PATCH yapılmadı. Kullanıcının son başarılı erişen terminal token'ı saklanmadığından ona bu süreçten erişilemiyor; süreç environment kimliğiyle aynı olduğu varsayılmıyor. `tmp/p2-rollback-readonly-audit.json` yalnız güvenli bulguları içerir. Canlı Auth config, parola ve şimdiki signup durumu bağımsız doğrulanamadı.

Yerel Play Auth `SupabaseBootstrap.playAuthEnabled=false`. Release builder owner activation / sync / delete / Group Drive define'larını false verir. Bunlar değiştirilmedi. Auth PATCH kapsamı Play derleme kapılarını veya veritabanındaki Group Drive gate'ini içermez. Önceki kapalı kabul korunuyor; bu incelemede sunucu Group gate'i yeniden ölçülmedi.

## Yerel düzeltme ve testler

- İlk hata stage/service/method/endpoint/HTTP kodu ve yalnız uyuşmayan alan adıyla, rollback trace'inden ayrı tutulur. Ham HTTP body, auth header ve secret kaydedilmez.
- Gelecek hatalarda backup path/hash kaybolmaz.
- Maskeli/boş/eksik SMTP password readback'i PASS üretmez; nonsecret ayarlar eşleşiyorsa sonuç PARTIAL olur. Rollback yalnız nonsecret alanlar için doğrulanabilir; yeni kod `apply_failed_rollback_nonsecret_verified` üretir ve SMTP parola restorasyonunu UNVERIFIED bırakır.
- Secret'ın güncel hali okunamıyorsa üzerine körlemesine rollback yazımı yapılmaz. Bu durum açık risk olarak kaydedilir; concurrency kontrolü okunabilen değerlerde korunur.
- Nonsecret rollback karşılaştırmasında null/boş ayrılır. Önceki tam restorasyon iddiası tekrarlanmaz.
- Yeni GET-only audit; 9 hedef nonsecret alanı ve diğer nonsecret Auth ayarlarını yedekle karşılaştırır, sadece alan adları ve MATCH/DIFFERENT verir. Parola/secret alanlarını doğrulamadan dışlar. Canlı audit başarılı olsa dahi tam secret restorasyonu için PASS vermez.
- İşlem testleri **18/18 PASS**; comparison testleri **4/4 PASS**. PATCH 400 ilk hata korunması, readback alan farkı, yan etkili korunan alan farkı, masked/omitted secret ve kör secret rollback'in engellenmesi kapsanır. Bunlar izole mock testleridir; PROD kabulü değildir. PowerShell parser kontrolleri PASS.

## Sonraki tek işlem

Uygulamada kullanılan mevcut, yetkili management token'ı yeniden yalnız gizli yerel prompt'a vererek şu salt okunur audit'i çalıştır:

```powershell
pwsh -NoProfile -File .\tool\audit_p2_rollback.ps1
```

Resend anahtarı veya yeni token istemez; yalnız GET kullanır. Yeni PROD yazması/tekrar uygulama izni verilmiş sayılmaz. Çıktı `tmp/p2-rollback-readonly-audit.json` olur. İlk kayıp hata bu audit ile geriye dönük canlandırılamaz; ama mevcut nonsecret restorasyon ve signup durumu ölçülür. Secret restorasyonu ve gerçek SMTP teslimatı ayrı doğrulama gerektirir; bu görevde gönderim yapılmaz.
