# P3 — PLAY_CLOSED_BETA

## D4-20261104-01 — ürün kararı

**Ürün sahibi tarafından ONAYLANMIŞ — 04.11.2026.** İlk kapalı beta yalnız 18+ kullanıcıları hedefler; profiller varsayılan olarak dar görünürlükte olur; owner'a ait hesap ve kişisel bulut verileri diğer kullanıcılarca okunamaz. Planet yayını ayrı, kullanıcı tarafından başlatılan eylemdir; Grup Sürüşü kapalı kalır. Bu kayıt teknik uygulamanın, canlı ortamın veya hukuki uygunluğun tamamlandığı anlamına gelmez; hukuki belgeler onaylı değildir.

18+ hedefi, kullanıcıya sunulabilecek yaş beyanı ve gerçek yaş doğrulaması ayrı konulardır. Beyan yaşı doğrulamaz; mevcut kararda doğrulama yöntemi seçilmemiştir ve kimlik belgesi toplanacağı varsayılmaz. Uygulama davranışı ve çocuk başvurularının ele alınması ayrıca değerlendirilecektir.

### Kaynak incelemesi ve asgari sonraki çalışma — uygulanmadı

- `supabase/prod/bootstrap/202609220001_canonical_planet_base.sql:275,325` authenticated kullanıcıların tüm `profiles` satırlarını SELECT ile okuyabildiğini gösterir. En küçük aday değişiklik, mevcut geniş SELECT politikasını kaldırıp owner `auth.uid() = id` ile sınırlayan bir migration'dır; mevcut tüm ek SELECT politikaları ve grant'ler de değerlendirilmeli. `lib/services/supabase_account_service.dart` kendi profilini okur ve günceller; owner SELECT'in bu akışları koruması gerekir. Bu yalnız aday tasarımdır; migration oluşturulmadı veya uygulanmadı.
- Yalnız profil RLS değişikliği yeterli değildir: `supabase/migrations/202610070001_planet_trace_detail_read.sql` service-role'a açık `SECURITY DEFINER` context fonksiyonunda yayın sahibinin `display_name` ve `username` alanlarını birleştirir; `supabase/functions/planet-trace-detail/index.ts` çağıran tokenını doğrulayıp admin RPC çağırır, `detail.ts` bu alanları yanıta koyar. `lib/screens/planet_trace_detail_screen.dart` kullanıcı adını gösterebilir. Bu yolun RLS daraltmasından etkilenmesi varsayılmamalı. En küçük mahrem varsayılan aday: diğer kullanıcıya dönen profil kimlik alanlarını kaldırmak/null yapmak ve istemcinin boş alanları güvenle karşılamasını doğrulamak; daha geniş yayın kimliği için ayrıca ürün/hukuk kararı gerekir. Planet'in seçilerek yayımlanan türetilmiş yol ve özetleri, kişisel hesap/bulut verisinden ayrı değerlendirilir; yayın kapsamı ve yeniden tanımlanabilirlik ayrıca incelenmelidir.
- `supabase/migrations/202610060003_planet_map_read.sql` authenticated viewport RPC'sini; `docs/pgr7i4f1_planet_read_acceptance.md` istemcinin viewport ve detay yollarını gösterir. Görünür geometri/özet ve detay alanları yayından önce alan bazında gözden geçirilmeli; ham kaynak, owner kimliği, özel sürüş ve bulut kayıtları dolaylı endpoint veya servis yetkisiyle açılmamalı. `is_username_available` SECURITY DEFINER fonksiyonunun boolean sonucu kullanıcı adı varlığı hakkında çıkarım sağlayabilir; bunun ayrı risk ve erişim sınırı değerlendirilmelidir.
- `supabase/phase8-dev/supabase/migrations/202610120001_phase8_drive_sync.sql` owner sınırları ve private Storage yaklaşımını gösterir; bu, her güncel endpoint'in veya canlı dağıtımın izolasyonunu kanıtlamaz. Sonraki uygulamada sentetik A/B hesaplarıyla profil SELECT/update, RPC/Edge, Storage ve kişisel sync için çapraz-owner ret; Planet harita/detay ve yayın, anonim/kimliksiz davranış, owner değişimi/cache ve kullanıcı adı uygunluğu regresyonları izole ortamda test edilmeli. PROD mevcut durumuna ilişkin iddia veya işlem yapılmadı.
- Grup için `lib/config/play_release_profile.dart` ve `supabase/phase8-dev/supabase/migrations/202610310001_phase8_m4_server_gate.sql` mevcut istemci/sunucu kapılarına bakılarak yayın öncesi yeniden doğrulanmalı; bu kayıt canlı sunucu değerini doğrulamaz.

Date: 2026-11-04. Local release profile preparation PASS; live activation and signed Play candidate acceptance remain pending. No server configuration, signup, SMTP, migrations, Functions, or Play uploads were changed. No A55 package was installed or changed. No commit/push.

## One explicit profile

`DRIVEIT_RELEASE_PROFILE=PLAY_CLOSED_BETA` selects the existing production owner composition. It is not a server activation switch. The builder requires an explicit `-Profile`; unknown/missing profile, conflicting feature defines, wrong project/package, debug/profile builds, secret keys and missing Play signing fail closed.

| Effective capability | Value |
| --- | --- |
| SupabaseBootstrap.playAuthEnabled | true |
| LocalOwnershipGate.production.enabled / localProductionActivation | true |
| ProductionOwnerRuntimeFactory.accountSyncEnabled | true |
| ProductionOwnerRuntimeFactory.accountDeletionEnabled (cloud drive deletion) | true |
| AccountDeletionRuntime configured capability (account deletion UI) | true; actual requests require ready authenticated owner lease |
| ProductionOwnerRuntimeFactory.accountGroupDriveEnabled | **false** |
| LocalOwnershipGate.syntheticRuntimeAvailable | **false**, including isolated profile builds |
| SDK automatic callback / persistence / refresh | **false / false / false**; existing controlled callback, Android vault and owner-coordinated restore/refresh are used |

These are derived values, not additional feature flags. Legacy individual feature overrides are refused for this profile. Without this profile the existing default closed configuration is preserved.

The profile does not disable existing profile, history, GPS, Drive Score, career, posters or personal world/Planet routes. Cloud actions still require their existing server, owner and consent checks. Automatic sync covers newly finalized, eligible account drives; it does not silently migrate Guest/archive records. Receipt recovery remains a separate scoped capability; it cannot authorize another owner's deletion request. Group Drive has no runtime service in the selected profile. Existing server gate was not changed or re-certified in this task.

## Environment binding and builds

Real Play mode is exclusively `com.osaracx.driveit` + `https://arwnbogcswisfesayosy.supabase.co`. Isolated DEV mode is exclusively `com.example.driveit_project.isolated_test` + `https://viqngnjfgknpxtoapzcg.supabase.co`. Both require the approved PROD reference binding. Native profile/owner metadata, Dart validation and Gradle checks agree. The isolated package keeps its own callback identity and does not impersonate the real Play package.

The public JSON config must contain exactly `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY`. Never supply service-role keys or signing secrets through it. Existing ignored DEV public config was reused without printing its key.

Isolated normal-app release APK:

```powershell
pwsh -NoProfile -File tool/build_play_aab.ps1 -Profile PLAY_CLOSED_BETA -PublicConfigPath config/supabase.auth.dev.json -IsolatedDev
```

Future signed Play AAB (local build only; no install or upload):

```powershell
pwsh -NoProfile -File tool/build_play_aab.ps1 -Profile PLAY_CLOSED_BETA -PublicConfigPath <local-PROD-public-config.json>
```

The existing external R1 keystore and alias are preserved. Signing passwords use secure prompts/process environment and are restored/cleared after execution. Candidate verification requires the expected upload-certificate SHA-256 and expected version separately; a merely valid self-signed certificate is not proof of the Play Console upload identity.

## Executed evidence

| Check | Result and scope |
| --- | --- |
| Targeted Flutter suite | **72/72 PASS**: profile/environment/SDK policy, real owner profile/upload/download lifecycle, Planet publish/read, deletion owner runtime, session restore and recovery. Real SDK with isolated/local test transports; not live PROD acceptance. |
| Selected-profile compilation test | **2/2 PASS**, with `DRIVEIT_RELEASE_PROFILE=PLAY_CLOSED_BETA` and isolated define. Confirms effective constants, synthetic rejection and SDK automatic hooks disabled. |
| Gradle negative guards | **12/12 PASS**, `tool/test_play_release_guards.ps1`: missing/unknown profile, wrong target/binding, Group/owner override, secret key, missing signing, isolated PROD, non-release, package collision and duplicate define. |
| Full Flutter analyze | **PASS**, no issues found. |
| Normal application isolated release APK | **PASS**, built through `tool/build_play_aab.ps1`, actual `lib/main.dart` entry point. Package isolated, versionName `1.0.1`, versionCode `2`, target SDK `36`, not debuggable. |
| Native alignment | **PASS**, 8 checked 64-bit ELF libraries, zero failures; APK `zipalign -c -P 16` PASS. Not physical 16 KB device execution or signed AAB certification. |
| Android release instrumentation | **1 test, 0 failed, 0 ignored**, existing `DriveIt_API36` emulator (`emulator-5554`). `play_closed_beta_profile_android_test.dart` calls real `startDriveIt()` without injected Auth/owner/GPS dependencies; checks native owner authorization, exact package/project, controlled Auth and SDK policy. Real DEV `/auth/v1/settings` read-only GET returned 200. No account, email or database mutation. Legal onboarding is not bypassed; this test does not establish authenticated owner/GPS device acceptance. |
| Whitespace check | PASS for the profile's changed tracked source/tool files. |

Release build initially exposed duplicate `IntegrationTestPlugin`: the non-test release stub and real isolated-test plugin were both included. The stub now lives in `src/releaseBridge` and is registered only for non-isolated builds. The isolated release and Android instrumentation builds then passed. Flutter's `test --release` is unsupported in this installed tool; acceptance used the actual release APK plus AndroidJUnitRunner, not a debug substitute.

Normal application APK preserved independently of subsequent test-entry builds:

- `build/release-candidates/PLAY_CLOSED_BETA-dev-isolated.apk`
- Bytes: `107172370`
- SHA-256: `35db76dda0dde183ad3d85b51927787ec6af0707b544fc81630860cc78a51b0c`

`build/app/outputs/flutter-apk/app-release.apk` was subsequently overwritten by the instrumentation Dart entry build. Use the preserved candidate above for future normal-app isolated testing. Neither APK was installed on A55 in this task.

## Changed implementation

- Profile and runtime: `lib/config/play_release_profile.dart`, `local_ownership_gate.dart`, `supabase_bootstrap.dart`, `play_auth_runtime_policy.dart`; `lib/main.dart`; existing production owner factory, account service, owner sync adapter and deletion runtime.
- Android: application Gradle, manifest metadata, MainActivity native owner authorization; release IntegrationTestPlugin moved to conditional `releaseBridge` source directory.
- Tools: AAB builder, negative Gradle guards, APK/AAB ELF alignment checker and Play candidate validator.
- Tests: `test/play_closed_beta_profile_test.dart`, `integration_test/play_closed_beta_profile_android_test.dart`.

Pre-existing dirty files and unrelated changes were preserved. This document lists this task's implementation, not every working-tree modification.

## Remaining acceptance and single activation checkpoint

1. First A55 acceptance: after explicit isolated deployment approval, use the preserved normal-app APK and a dedicated DEV account. Complete normal onboarding; test controlled login/callback, process death/restart and refresh, then active/recoverable GPS account-switch rejection and owner-scoped sync. Preserve all normal package data. Emulator startup and SDK lifecycle tests do not replace this physical acceptance or real Play callback/signing acceptance.
2. Signed PROD AAB is **not produced** here: local PROD public config and secure signing credentials were not available to this build invocation. Supply them locally, preserve the existing keystore, verify the known upload certificate, bundletool metadata/alignment and generated APKs. Current code `2` must be checked against Play Console's highest uploaded versionCode before release; offline checks cannot establish availability.
3. Live activation remains **pending explicit approval** after legal onboarding, approved/published privacy and support/deletion channel, working owner-scoped deletion and release-device acceptance. That single checkpoint must separately authorize signup and actual rollout of Auth/Sync-enabled artifacts. Group Drive remains false. Preparing enabled code in an uninstalled local artifact does not grant live activation or Play upload permission.
