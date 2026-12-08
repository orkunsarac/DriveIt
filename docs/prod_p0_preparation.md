# DriveIt — Yeni PROD P0 hazırlığı

> **Superseded on 3 November 2026:** The premise that PROD was a new, unbound
> project was incorrect. See `docs/prod_target_reconciliation_20261103.md` for
> the read-only verification and current P1 decision. This document records the
> original P0 checkpoint and must not be used as the current project inventory.

Tarih: 3 Kasım 2026. Dayanak: `docs/release_readiness_2026_11.md`.

**P0 teknik hazırlığı: PASS. P1 canlı kurulumuna geçiş: BLOCKED.**
Engel beklenen onay sınırıdır: yeni proje henüz yok, kimlik/ortam bilgileri ve
ayrı açık P1 onayı verilmedi. P0 tamamlandı ve burada duruldu. Bu rapor proje
oluşturma veya deploy izni değildir. DEV Test 1–5 yeniden açılmadı.

## Yapılan güvenli hazırlıklar

| Alan | Sonuç |
|---|---|
| Yeni hedef | PASS — `target.json` projectRef/URL/organization/region/plan alanları null. Eski projeye ait creation onayı kaldırıldı. `p0PreparationOnly=true`, deployment/application approval=false. Varsayılan canlı hedef yok. |
| Hedef doğrulama | PASS — Eksik/bozuk/mismatched ref, yanıltıcı HTTPS URL, eski PROD `arwnbogcswisfesayosy` ve iki bilinen DEV ref'i reddediliyor. Sözdizimi geçerliliği proje sahipliği/boşluğu kanıtı sayılmıyor. |
| Tek hedef kaynağı | PASS — Offline builder'lar `supabase/prod/target.json` politikasını kullanıyor. Upgrade/correction/email manifest ref'leri null; eski PROD'a sabitlenmiş bir onay taşımıyor. Upgrade/correction manifest'ine elle hedef eklemek de reddediliyor. |
| Eski canlı araçlar | PASS — Legacy deploy/upgrade/audit/hosted test/e-posta/cleanup girişleri P0 kilidiyle secret okuma ve ağ işleminden önce duruyor. Eski gövdeler tarihsel olarak korunmuş, yürütülemez durumdadır. Bunları P1'de yeniden kullanmak için ayrı inceleme gerekir; eski onay switch'leri kilidi açmaz. |
| İstemci ortam ayrımı | PASS — Flutter Play politikası `DRIVEIT_APPROVED_PROD_PROJECT_REF` olmadan hedef kabul etmiyor; eski PROD her zaman reddediliyor. Owner gateway ve receipt transport aynı explicit hedefi taşıyor. Mevcut Play Auth/Sync/owner/Group release kapıları açılmadı. |
| Web'deki eski hedef | PASS — Aynı eski hedefe bağlı web Auth da boş ref ile kapalı olacak şekilde parametrelendi (`VITE_APPROVED_PROD_PROJECT_REF`); ayrıca source-level P0 Auth kilidi var. Yeni web özelliği veya yayın yok. |
| Signup / seed | PASS — Offline config'te Auth, email ve SMS signup kapalı; anonymous giriş kapalı; email confirmation açık; seed kapalı. Hosted Auth konfigürasyonu bu dosya ile uygulanmış sayılmaz; P1'de ayrı kabul gerekir. |
| SQL çalışma sınırı | PASS — Üç SQL artefaktının tamamı yalnız `driveit_p0_%` adlı veritabanında ve explicit `driveit.p0_local_rehearsal=enabled` ayarıyla çalışır. P0 SQL canlı kurulum için kullanılamaz; P1 için yeni onaylı artefakt üretimi gerekir. Bu yerel koruma bir uzaktaki projenin kimliğini doğrulamaz. |
| Veri/güvenlik şartları | PASS — Boş başlangıç kontrolü taban SQL'de mevcut. DEV veri import'u yasak. Group false; private Storage/RLS/ACL sözleşmeleri değiştirilmedi. Cron/worker scheduling=false; worker veya cleanup endpoint'i çağrılmadı. |

## Offline paket ve yerel migration provası

Son paket: `tmp/prod_p0_final_20261103/`. Repo dışı backup veya secret içermez.
`atomic.sql` 25, `upgrade.sql` 25, `road-version-correction.sql` 2 migration
üretir. Manifest hash'leri ve tam sıralama doğrulandı; Drive Score 0–1000
düzeltmesi korunur. Güncel target/config/builder politika bağımlılıkları da
kaynak hash envanterine eklendi. Deployment-ready bayrakları false kaldı.

10 Function: process-world-publish, planet-trace-detail, phase8-drive-begin,
phase8-drive-cleanup, phase8-drive-delete, phase8-drive-download,
phase8-drive-finalize, phase8-drive-lease, phase8-group-publish, delete-account.
Kaynakların ve JWT policy envanterinin paketlemesi doğrulandı; worker/receipt
endpoint'lerindeki mevcut sunucu içi kimlik/receipt/secret denetimleri korunur.
Paketlenmiş Group Function grubu etkinleştirmez. Hiçbiri deploy edilmedi.

**Gerçek yerel prova: PASS.** Yeni container `driveit-p0-empty-20261103`,
etiket `driveit.test=p0-empty`, Docker network=`none`. Var olan image kullanıldı:
`public.ecr.aws/supabase/postgres:17.11.0.004`. Başarılı yeni veritabanı
`driveit_p0_rehearsal_b`. Mevcut stack'ler ve R6-B3 yedeği korunmuştur.

- Yeni platform tabanı sıfır kullanıcı/Storage nesnesi/public uygulama tablosu
  ile başladı. Local hazır Supabase stack'inden yalnız Storage/Realtime
  **schema-only** platform önkoşulları alındı; veri, application policy veya
  trigger taşınmadı. RLS kapatılmadı; replica/trigger/FK bypass kullanılmadı.
- İlk image'da Realtime topic/messages önkoşulları eksikti; base transaction
  hata verip tüm uygulama tablolarını/ledger'ı geri aldı (`public tables=0`,
  ledger yok). Sonraki migration'a geçilmedi. Platform baseline restore'unda
  eksik NOLOGIN Realtime rolü yüzünden duran ara DB de korunarak yeni boş DB
  kullanıldı. Eksik standart platform önkoşulları tamamlandı; bu, uygulama
  migration'larını veya güvenlik kontrollerini gevşetmedi.
- Base **25 PASS**, upgrade **50 PASS**, correction **52 PASS**. Dosya transferi
  eksiği sonrası yalnız doğrulanmış 25 checkpoint'inden kalan zincir sürdürüldü;
  committed base migration tekrar uygulanmadı.
- Son doğrulama: `52|f|0|0|f|t` = ledger52, Group=false, Auth users0,
  Storage objects0, authenticated deletion-jobs SELECT=false, Storage RLS=true.
- Mevcut `r6b2_group_gate_test.sql` yalnız bu yeni DB'de çalıştırıldı:
  authenticated create ve service-role publisher `42501 group_feature_disabled`
  ile reddedildi, fixture transaction rollback edildi. Group açılmadı.
- Explicit yerel opt-in yokken SQL fence gerçekten hata verdi. Canlı herhangi
  bir sunucuda olumsuz test yapılmadı.

Container ve ara DB'ler teşhis için yerel olarak korunuyor; reset/drop yok.
Bu prova PostgreSQL migration/katalog kabulüdür; çalışan Auth/Storage/Edge
servisleriyle HTTP kabulü veya yeni hosted Supabase sürümünün kabulü değildir.
Yeniden kontrol: `pwsh -NoProfile -File tool/test_prod_p0_local.ps1`.
Bu script mevcut owned offline kimliğini doğrular; başka stack'e yönelmez.

## Otomatik test sonuçları

| Komut/kapsam | Sonuç |
|---|---|
| `deno test --allow-read tool/prod_p0_target_test.ts tool/build_prod_transaction_test.ts tool/build_prod_upgrade_test.ts` | PASS — 8 test; üç artefaktın local fence'i, toplam52 ledger INSERT'i, boş/yanlış/eski/DEV hedefler, güvenlik şartları ve atomic SQL parsing. |
| `prepare_prod.ps1 -SelfTest` | PASS — 12 kontrol; kaynak hash'leri ve 10 Function JWT envanteri. |
| `prepare_prod_release.ps1 -OutputDirectory tmp/prod_p0_final_20261103` | PASS — offline paket; network/link/deploy yok. |
| `test_prod_p0_legacy_locks.ps1` | PASS — 11 kontrol; iki eski write tool gerçekten çağrılarak ağ/secret öncesi ret doğrulandı; diğer girişlerin sırası incelendi. |
| Flutter hedef/Play/owner/receipt/Planet/Sync yerel regresyonları | PASS — 61 test. Gerçek DEV Test1–5 yeniden çalıştırılmadı; HTTP sentetik. |
| Hedef policy + gateway + deletion transport analyze | PASS — no issues. Tam repo analizinin önceki rapordaki ilgisiz bildirimleri bu P0 görevinin temizlendiği iddia edilmiyor. |
| Web `npm --prefix web test` / `npm --prefix web run build` | PASS — mevcut4 test ve TypeScript/Vite build. Auth kilidi korunuyor; yayımlama yok. |
| Yerel gerçek 52 migration + Group create/publish reddi + negatif SQL fence | PASS — yukarıdaki owned network-none DB. |

İlk regresyonda retired hedefi pozitif kabul eden eski test fixture'ları ve
receipt transport'un hedef parametresi eksikliği görüldü. Fixture'lar sentetik
yeni ref kullanacak şekilde güncellendi; explicit ref receipt transport'a da
iletildi. Politika eski PROD'a izin verecek şekilde geri alınmadı. Son61 test
geçmeden hazırlık PASS verilmedi.

## Değiştirilen / eklenen dosyalar

- Kimlik/config/manifest: `supabase/prod/target.json`, `email_plan.json`,
  `upgrade_manifest.json`, `correction_manifest.json`, `preparation_manifest.json`,
  `config.toml`.
- Offline doğrulama/build: `tool/prod_p0_target.ts`, `prod_p0_target_test.ts`,
  `prepare_prod.ps1`, `build_prod_transaction.ts`, `build_prod_upgrade.ts`,
  `test_prod_p0_local.ps1`, `test_prod_p0_legacy_locks.ps1`.
- Retired operasyon giriş kilitleri: `tool/apply_prod_upgrade.ps1`,
  `deploy_prod_functions.ps1`, `audit_prod_policies.ps1`, `audit_prod_upgrade.ps1`,
  `prod_readiness_audit.ps1`, `r4_email_delivery.ps1`, `run_hosted_acceptance.ps1`,
  `test_prod_unauthenticated.ps1`, `verify_hosted_cleanup.ps1` ve
  `supabase/prod/tests/hosted_acceptance_test.ts`.
- İstemci hedef sınırı: `lib/config/supabase_environment_policy.dart`,
  `lib/services/owner_profile_gateway.dart`, `account_deletion_runtime.dart`,
  `web/src/auth.ts`.
- Negatif ve fixture regresyonları: `test/supabase_environment_policy_test.dart`,
  `owner_profile_gateway_test.dart`, `owner_profile_real_lifecycle_test.dart`,
  `owner_upload_real_lifecycle_test.dart`, `owner_download_real_lifecycle_test.dart`,
  `owner_password_scope_test.dart`, `world_publish_owner_real_lifecycle_test.dart`,
  `planet_owner_read_integration_test.dart`, `account_deletion_owner_runtime_test.dart`.
- Bu tek P0 raporu. Önceden kirli dosyalar ve backup'lar silinmedi. HEAD hâlâ
  `329d26a`; stage/commit/push yapılmadı. A55'e işlem yapılmadı.

Eski ref yalnız denylist/negatif testlerde ve kilitlenmiş tarihsel script
gövdelerinde kalabilir. Aktif bir varsayılan PROD rotası olarak kullanılmaz.
Bu korumalar repository araçlarına aittir; kullanıcının repo dışında elle
çalıştıracağı bağımsız Supabase CLI komutlarını engelleyen bir OS firewall değildir.

## Kalan teknik engeller ve kullanıcı girdileri

**P0 kapsamında giderilmemiş teknik hata yok. P1 BLOCKED:**

1. Kullanıcı ayrı onayla yeni **boş** Supabase projesini oluştururken proje
   ref'i, exact HTTPS URL, organization ID/slug, region, Free plan ve sahiplik
   doğrulamasını sağlamalı. Proje ismi ref yerine geçmez. DEV verisi import edilmez.
2. Yeni projenin boşluğu, signup kapalı durumu, private Storage, RLS/ACL,
   Group=false ve scheduler yokluğu P1'in bağımsız canlı preflight'ı olacaktır.
   Local TOML hosted config uygulanmış demek değildir.
3. Yeni kimlik config'e bağlandıktan sonra P1 için ayrıca incelenmiş araçlar
   ve artefaktlar üretilecek. P0 local SQL fence'i veya retired tool throw'ları
   bir switch ile açılmayacak; doğrudan canlıya kopyalama yapılmayacak.
4. Yetkili management/deployment erişimi ve sunucu secret'ları güvenli yerel
   girişle sağlanmalı. Service-role, worker token, DB parolası Git/rapor/chat'e
   yazılmamalı. SMTP/domain/redirect ve release Auth/Sync aktivasyonu ayrı onay
   konularıdır; bu aşamada bunların değerleri istenmedi.
5. Free proje kontenjanı ve işletim/yedek sorumluluğu kullanıcı tarafından
   teyit edilmeli. Bu görev ücretli kaynak veya canlı proje oluşturmadı.

**Durdurma noktası:** P0 tamamlandı. Yeni hedef bilgileri ve açık PROD P1 kurulum
onayı gelmeden hiçbir canlı bağlantı, migration, deploy, secret kurma veya
aktivasyon yapılmayacak. DEV Test1–5 kabulleri kapalı ve PASS olarak kalır.
