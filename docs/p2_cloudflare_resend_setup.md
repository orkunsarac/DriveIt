# DriveIt closed beta — Cloudflare Pages + Resend SMTP kurulum adımları

Bu runbook yerel hazırlıktır. Yayınlama, Supabase PROD değişikliği, SMTP secret girişi ve signup açılması ayrı onay gerektirir. Hukuki sayfalar hâlâ taslaktır.

## 1. Domain ve hesaplar

- Web için satın alınmış domain gerekmez. Cloudflare hesabında **Pages Direct Upload** projesi seçilirse site `https://<benzersiz-proje-adı>.pages.dev` adresinde sunulur. Direct Upload ile Git entegrasyonu arasında proje sonradan dönüştürülemediği için ilk projeyi bu yöntemle seç.
- Gönderici e-postası için Resend'in doğrulayacağı bir domain gerekir. Varsa kullanıcıya ait domainin `auth.<domain>` alt alanını kullan; yoksa domain satın alma kullanıcı kararıdır. Bir Pages `pages.dev` adresi Resend gönderici domaininin sahibi olduğumuzu kanıtlamaz.
- Bir adet doğrulanmış ve günlük kontrol edilen hesap silme/destek posta kutusu belirle. Eski devre dışı Gmail hesabını kullanma. Bu posta kutusu kişisel mail, parola, doğrulama kodu veya GPS/rota eki istememeli.

## 2. Yerel build

Repository kökünden:

```powershell
npm ci --prefix web
npm --prefix web test
npm --prefix web run build
```

Cloudflare'a yüklenecek klasör `web/dist` olur. `web/public/_headers` CSP ve tarayıcı başlıklarını; `web/public/_redirects` React SPA geri dönüşünü içerir. Doğrudan yükleme için Cloudflare Dashboard > Workers & Pages > Create application > Pages > Direct Upload yoluyla önce yalnız hukukça onaylanmış build'i seç. Git/otomatik deployment bağlama.

## 3. Public yapılandırma

İlk public build'de `.env.local` (repo dışı veya yerel, gizli dosya) kullan; hiçbir Vite değişkenini secret sanma, hepsi build çıktısında herkese açık olur:

```text
VITE_APPROVED_PROD_PROJECT_REF=arwnbogcswisfesayosy
VITE_SUPABASE_URL=https://arwnbogcswisfesayosy.supabase.co
VITE_SUPABASE_PUBLISHABLE_KEY=<Dashboard'dan kullanıcı tarafından alınan publishable key>
VITE_AUTH_ENABLED=false
VITE_PASSWORD_RESET_ENABLED=false
VITE_AUTH_REDIRECT_URL=https://<proje>.pages.dev/sifre-sifirlama
VITE_ACCOUNT_DELETION_ENABLED=false
VITE_ACCOUNT_DELETION_EMAIL=<yalnız doğrulanmış ve izlenen destek kutusu>
```

`VITE_ACCOUNT_DELETION_EMAIL` boşsa dış formda e-posta bağlantısı görünmez; hesap silme sayfası başvuru kanalı olduğunu iddia etmez. Doluysa yalnız konu satırı içeren mailto bağlantısı çıkar, kullanıcı hesabına kayıtlı e-postadan yollar; parola, kod, receipt ve GPS istenmez. Gelen talep manuel kimlik doğrulama ve mevcut resmi silme akışıyla tamamlanır. İleti almak tek başına silme tamamlandı demek değildir. Hukuki metinler onaylanmadan bu sayfaları yayımlama.

Vite build bütün Supabase Auth/Web silme bayraklarını varsayılan olarak kapalı tutmalı. Test için publishable key'i hiçbir zaman repoya, ekran görüntüsüne veya loga yazma.

## 4. Resend domain/DNS

Resend hesabında yalnız gönderim için ayrılmış `auth.<domain>` alanını ekle. Dashboard'ın o alan için ürettiği DNS değerlerini aynen uygula; TXT/CNAME değerlerini elle türetme. Var olan SPF TXT kaydını çoğaltma: sağlayıcı kaydını mevcut SPF politikasıyla birleştir. DKIM doğrulaması tamamla; DMARC için başlangıç politikası/rapor posta kutusu veri sorumlusu ve hukuk danışmanıyla seçilsin. E-posta click/open tracking kapalı olsun.

DNS yayıldıktan sonra Resend domain durumunun verified olduğunu Dashboard'dan doğrula. `pages.dev` site DNS'ine e-posta SPF/DKIM/DMARC kaydı ekleme; gönderici domaini ayrıdır.

## 5. Supabase Auth e-posta ayarı

Bu adım yalnız ayrı PROD değişiklik izni geldikten sonra Supabase Dashboard'da yapılır; bu görevde yapılmadı:

- SMTP host `smtp.resend.com`, port `465` SSL veya `587` STARTTLS, username `resend`, password = Resend API key.
- API key'i yalnız Supabase Dashboard secret alanına gir; repoya, PowerShell komut satırına, `.env.local` veya web build'e koyma.
- From adresi doğrulanmış `auth.<domain>` alanından olsun; gönderici görünen adı DriveIt.
- E-posta doğrulamasını açık tut. Signup, recovery, email change ve güvenlik şablonları için link hedefini `{{ .RedirectTo }}` üzerinden kur ve tracking kapalı tut.
- Site URL `https://<proje>.pages.dev`; redirect allowlist'e yalnız gereken tam adresler eklenir: web recovery `https://<proje>.pages.dev/sifre-sifirlama` ve Android `com.osaracx.driveit://auth/callback`. Android yönlendirmesini Site URL ile değiştirme; wildcard kullanma.

## 6. Kabul sırası

Önce Auth kapıları kapalıyken public sayfaların HTTPS yüklenmesini, CSP/SPA route'larını ve Pages build hash'ini kontrol et. Sonra ayrı aktivasyon onayıyla onaylı PROD üzerinde, 14 kullanıcının her biri için signup confirmation teslimi/callback, ilk giriş/profil, reset, expired/replayed link ve account deletion başvuru e-postası test edilir. SMTP teslim/redirect kabulü bitmeden signup açılmaz; web otomatik deletion CORS/Function istenirse onun için ayrıca deploy onayı gerekir. Bu runbook kendi başına yayına veya PROD değişikliğine izin vermez.
