# DriveIt — PROD hedefi uzlaştırması

Tarih: 3 Kasım 2026. Kaynak çalışma ağacı HEAD: `329d26a` (yerel değişiklikler
korunmuştur). Bu rapor `docs/prod_p0_preparation.md` içindeki “yeni proje henüz
yok / eski PROD hedefi” varsayımını geçersiz kılar. DEV Test 1–5 tekrar açılmadı.

## Karar

**PROD hedef kimliği ve mevcut altyapı: PASS, salt okunur kanıtlandı.**
`arwnbogcswisfesayosy` yeni veya bilinmeyen hedef değildir; Supabase
Management API'de `DriveIt-PROD`, `ACTIVE_HEALTHY`, `eu-central-1` olarak
doğrulandı. Bu, önceki P0 hedef denylist'inin yanlış varsayımını düzeltir.

**Canlı değişiklik / beta aktivasyonu: bu görev kapsamında yapılmadı.**
Hiçbir migration, Function deploy, Auth ayarı, secret, hesap/veri silme veya
Play yayını uygulanmadı. Mevcut sunucu envanteri, eski “yeni PROD kur” yolunun
tekrar edilmesini gerektirmiyor. Play Auth/owner/sync ve diğer release
aktivasyon kapıları ayrıca kapalı tutulmalıdır.

## Salt okunur kanıt

Kimlik doğrulaması, daha önce onaylanmış yerel DPAPI kimlik bilgisi ve
salt-okunur audit akışıyla yapıldı; anahtar değeri rapora veya çıktıya
yazılmadı. İstekler Management API GET ve yalnız SELECT/`pg_catalog` içeren
`read_only=true` SQL sorgularıyla sınırlıydı.

| Kontrol | Gerçek sonuç |
|---|---|
| Proje | ref `arwnbogcswisfesayosy`; ad `DriveIt-PROD`; `ACTIVE_HEALTHY`; bölge `eu-central-1`; organization ID `kadjorpqgeccngwxxpwg` |
| Plan / organization slug | Management API yanıtında yok; Free plan kullanıcı tarafından belirtilmiş, bağımsız doğrulanmadı |
| Migration | 52; kaynak manifestindeki SQL hash'leriyle eşleşme PASS |
| Katalog | Referansla 22 tablo, 16 policy, 74 public function karşılaştırıldı; 0 fark |
| Trigger | 29/29; 0 fark |
| Edge Functions | 10/10 ACTIVE; endpoint JWT ayarları mevcut envanterle uyumlu |
| Grup Sürüşü | Sunucu gate FALSE; grup publish endpoint'i mevcut ama kapalı gate altında |
| Auth | Signup kapalı; anonymous signup kapalı; email confirmation gerekli; callback allowlist girdisi mevcut; SMTP metadata yapılandırılmış |
| Auth URL | Site URL `localhost`; gerçek public HTTPS URL ve e-posta teslim kabulü yok |
| Storage | `phase8-drive-staging` ve `world-drive-sources` private; nesne sayısı 0 |
| Uygulama/veri sayımları | Auth user 0; profile 0; uygulama Storage object 0; manifests/upload intents 0; world publish/road/section/trace 0; groups/memberships 0 |
| Silme kayıtları | Deletion jobs 4, events 13, erasure audits 13. Yalnız sayımlar okundu; satırlar/kimlikler incelenmedi veya silinmedi |
| Worker | Aktif deletion schedule/cron 0 |

Function management endpoint'i etkinlik/JWT ayarını gösteriyor; dağıtılmış
Function kaynak baytlarının güncel hash'ini sağlamıyor. Tarihsel R3/hosted
kabul raporları hash denetimli deploy kaydı içeriyor. Mevcut işlevler ACTIVE ve
katalog/manifest uyumlu olduğundan bu görevde yeniden dağıtım yapılmadı.

Anonim `GET /auth/v1/health` anahtarsız çağrıda 401 döndü; bu, endpoint'in
anahtarsız erişimi reddettiğini gösterir, proje sağlıksızlığını değil.
Proje sağlık kararı Management API `ACTIVE_HEALTHY` ve salt-okunur katalog
kanıtına dayanır.

## Düzeltmeler

- `tool/prod_p0_target.ts` ve `supabase/prod/target.json` hedefi doğrulanmış
  mevcut PROD'a bağlar. DEV ref'leri yasaklı kalır; yayın/deployment,
  uygulama aktivasyonu, signup ve worker kapıları kapalıdır.
- `tool/prepare_prod.ps1` gerçek PROD ref/URL'yi kabul eder, DEV ref'lerini ve
  kapıların açılmasını reddeder. Dry-run uzaktaki kimliği doğrulanmış saymaz.
- `lib/config/supabase_environment_policy.dart` Play uygulamasında yalnız
  compile-time açıkça bağlanan proje URL'sini kabul eder; debug uygulaması
  PROD'a gidemez, strict DEV davranışı korunur.
- Play AAB builder yalnız onaylı hedef ref define'ını bağlar. Auth, owner,
  sync, silme, Grup Sürüşü kapıları false kalır; Supabase URL/publishable key
  bu değişiklikle AAB'ye eklenmez.
- `web/src/auth.ts` içindeki eski hedef denylist'i kaldırıldı ancak P0 web Auth
  kilidi hâlâ kapalıdır.
- Eski P0 raporuna superseded notu eklendi; geçmiş checkpoint'in içeriği
  yeniden yazılmadı.

## Doğrulama

| Komut | Sonuç |
|---|---|
| Yerel Deno P0 target + transaction/upgrade builder testleri | PASS — 9 test |
| `tool/prepare_prod.ps1 -SelfTest` | PASS — 13 sentetik kontrol, ağ yok |
| `tool/prepare_prod.ps1 -ProjectRef arwnbogcswisfesayosy -ExpectedProjectRef arwnbogcswisfesayosy -SupabaseUrl https://arwnbogcswisfesayosy.supabase.co` | Beklenen fail-closed dry-run: `targetSyntaxVerified=true`, `remoteIdentityVerified=false`, `deploymentReady=false`; canlı istek yok |
| Flutter Supabase environment policy | PASS — 4 test |
| Flutter manual DEV session/restore hedefli regresyonları | PASS — 15 test |
| Flutter hedefli analyze | PASS — no issues |
| Web tests | PASS — 4 test |
| Web TypeScript/Vite build | PASS |

`deno` PATH'te yoktu; repo dışına kurulum yapılmadan çalışma ağacındaki mevcut
Supabase CLI npm cache içindeki Deno executable'ı kullanıldı. İlk deneme bu
nedenle başarısızdı; mevcut yerel executable ile 9 test başarılı oldu.

## P1 ve yayın yolu

P0'daki **yeni proje oluşturma** öncülü yanlıştı. P1 için gereken PROD kimliği
artık biliniyor ve mevcut altyapı 52 migration/10 Function ile kurulmuş. Bu
kanıtlarla yeni proje kurulumuna, aynı migration'ları tekrar uygulamaya veya
Function'ları tekrar dağıtmaya gerek yok. P1'in sunucu kurulum kabulü mevcut
kanıtlar kapsamında PASS; yeni bir canlı yazma bu görev için gerekli değildi.

Kapalı beta'ya geçiş hâlâ **BLOCKED**. İlk somut dış girdi: sahibi tarafından
onaylanmış, herkese açık HTTPS domain ve onun Site URL, callback, gizlilik ve
hesap silme/support adresleri. Şu an Site URL localhost, hukuki sayfalar
onaylanmış/yayımlanmış değil, e-posta teslimi test edilmemiştir. Bu değerler
sağlanıp hukuki metinler onaylanmadan signup, SMTP/callback değişikliği veya
release Auth/Sync/owner kapısı açılmamalıdır. Signing girdileri, Play Console
certificate/version, Data Safety ve fiziksel GPS/foreground-service kabulü de
ayrı P2–P5 işleri olarak kalır.

**Bir sonraki kullanıcı kararı:** onaylanmış public HTTPS domain'i ve canlı
Site URL/callback yapılandırmasına ilişkin ayrı kapsamlı onayı sağlamak.
Onay gelene kadar hiçbir canlı ayar değişikliği yapılmayacaktır.

Hiçbir commit/push yapılmadı. Rapor ve kod değişiklikleri yerel/incelemeye
açıktır; önceki kirli veya untracked dosyalar korunmuştur.

## 8 Aralık 2026 — PROD referansı ve D4/D5 checkpoint kapsamı

Hazırlık manifesti deploymentReady=false durumundaki offline P0 paketine aittir. planet-trace-detail/detail.ts ve delete-account/index.ts girdileri 3 Kasım GitHub checkpoint’i 329d26a üzerinden doğrulanabilen hazırlık referansına sabittir. Bu Git referansı dağıtılmış işlev baytlarının güncel doğrulaması değildir. 2 Kasım kontrollü hosted kabulü ve 3 Kasım katalog uzlaştırması ayrı kanıtlardır.

D4, Planet detayından görünen ad alanını kaldırır. D5, silme işlevine web CORS sınırı ekler ve istek akışındaki makbuz budama çağrılarını kaldırır. Bu geliştirme kaynakları ve yeni web_cors.ts P0 PROD envanterine alınmaz. Çalışma ağacı doğrulayıcısı bu kaynakları eski paket girdileriyle karşılaştırdığında durur. Yeni PROD envanteri ayrı bir kabulden sonra hazırlanmalıdır.

DEV kökünde sürüm numarası başına tek migration dosyası vardır. Aynı sürümlerin supabase/prod/bootstrap, supabase/phase8-dev ve supabase/account-deletion altındaki kaynakları ayrı paketleme yollarına aittir. Kök dosyalar dosya konumlarıyla birlikte korunur. 5 ve 6 Kasım D4/D5 migration’ları DEV checkpoint kapsamındadır. 52 migration’lı PROD kabulü genişletilmemiştir.
