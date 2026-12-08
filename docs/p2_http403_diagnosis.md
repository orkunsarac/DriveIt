# P2 HTTP 403 teşhisi — 4 Kasım 2026

Orijinal `tmp/p2-prod-auth-apply-result.json` değiştirilmedi: BLOCKED / http_403 / emailSent=false.

## Kesin kanıt

Runner'ın API transport'u yalnız Supabase Management API çağırır. Resend SMTP hataları ayrı `smtp_auth_failed` koduna çevrilir. Orijinal ham `http_403`, işlem çekirdeğinde PATCH try/rollback bloğundan önceki GET çağrılarından çıkabilir: proje kimliği, ilk Auth config okuması veya prewrite config okuması. PATCH/rollback hataları `apply_failed_rollback_*` kodlarına çevrilir. Bu nedenle bu çalıştırma PATCH'e ulaşmamıştır. Canlı ayarların başka aktörlerce değişmediği iddia edilmez; yeniden okuma erişim nedeniyle mümkün olmadı.

Eski sonuçta endpoint/aşama yoktur. Kullanıcının gizli terminal girişleri tutulmadığı için orijinal isteğin üç GET'ten hangisi olduğu geriye dönük kesin belirlenemez. Bu yerel tanılama eksikliği giderildi; eski kayda hayali endpoint atanmadı.

## Mevcut süreç kimliğiyle gerçek salt okunur tanı

| İşlem | Sonuç |
|---|---|
| GET /v1/projects | 200; hedef PROD listede yok |
| GET /v1/projects/arwnbogcswisfesayosy | 403 authorization_denied |
| GET /v1/projects/arwnbogcswisfesayosy/config/auth | 403 authorization_denied |

Kimlik türü personal management token; değer, prefix, header, raw cevap veya başka proje kimliği raporlanmadı. Bu credential mevcut süreç environment'ından sağlanmıştır; kullanıcının terminalde girdiği ve saklanmayan credential ile aynı olduğu kanıtlanmadı. Token genel proje listeleme için kabul ediliyor, hedef projeye erişim yetkisi bulunmuyor. Yanlış hesap/kuruluş veya token proje kapsamı ayrımı bu cevaplarla tek başına yapılamaz. Resend anahtarı bu 403'ün kaynağı değildir; yeniden AUTH yapılmadı.

Supabase'in canlı **public API şeması** (proje config değil) gerekli izinleri şöyle bildiriyor:

- Proje GET: `projects:read` / `project_admin_read`.
- Auth config GET: `auth:read` / `auth_config_read`.
- Sonraki, bu görevde denenmeyen PATCH: `auth:write` / `auth_config_write` + `project_admin_write`.

Bu etiketler OAuth scope ve sunucu izin isimleridir; PAT'a otomatik scope eklenmez. Rol değiştirme veya yeni token gerekliliği kanıtlanmadı, istenmedi.

## Yerel düzeltme ve kabul

- İşlem çekirdeği stage bilgisi verir; API transport'u yalnız service, method, sabit endpoint, HTTP status ve prodWriteAttempted kaydeder. Header, body, kullanıcı veya credential kaydedilmez.
- Bilinen Supabase proje API key / Resend key türleri management credential alanında erken reddedilir.
- `tool/diagnose_p2_management_access.ps1` GET-only tanı sağlar. Varsayılanı mevcut token'ı hidden prompt'tan alır; `-UseProcessCredential` yalnız önceden sağlanan environment token'ını kullanır. Secret cache veya API key endpoint'i okunmaz. Config 200 olursa raw config yerine yalnız signupClosed boolean çıktılanır. PATCH, SMTP veya e-posta yolu içermez.
- İşlem testi **13/13 PASS**: proje/ilk Auth/prewrite GET 403 ayrı aşamalarda ölçüldü ve sıfır PATCH doğrulandı. Resend ret ayrı servis olarak işaretlenir. PowerShell parser ve hedefli diff kontrolü PASS.

Sonraki tek işlem, kullanıcının uygulamada kullandığı mevcut token'la `pwsh -NoProfile -File .\tool\diagnose_p2_management_access.ps1` çalıştırmak. Bu bir PROD uygulama tekrarı değildir. Sonucu kullanmadan token oluşturma, yetki genişletme veya PATCH yapılmaz. Bu görevde PROD yazma, Resend AUTH/gönderim ve commit/push yapılmadı.
