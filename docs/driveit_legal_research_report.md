# DriveIt / OSaracX — hukuki araştırma ve kanıt raporu

**Durum: araştırma taslağı, yayın veya onay değildir.** Erişim tarihi: 4 Kasım 2026 (aşağıdaki tüm dış bağlantılar). Temel: `docs/legal_approval_decision.md`, `assets/legal/legal_documents.json`, mevcut çalışma ağacı; yapılandırma, sözleşme kabulü ve canlı hizmetler bu incelemede sorgulanmadı. Kaynak kodu, canlı dağıtımın veya hukuki işlemin kanıtı değildir. D1–D7 açık kalır. Nihai yayın kapsamı, sözleşmeler ve kanıtlar değişirse yeniden inceleyin.

## Kaynaklar ve kurallar

Türkiye hukuku için [KVKK m.9 ve Kurul standart sözleşmeleri](https://www.kvkk.gov.tr/Icerik/2053/Yurtdisina-Aktarim), [standart sözleşme duyurusu, imza ve beş iş günü bildirimi](https://www.kvkk.gov.tr/Icerik/8170/Yurt-Disina-Kisisel-Veri-Aktariminda-Kullanilacak-Standart-Sozlesmelerde-Dikkat-Edilmesi-Gereken-Hususlara-Iliskin-Kamuoyu-Duyurusu), [aydınlatma](https://www.kvkk.gov.tr/Icerik/2033/Aydinlatma-Yukumlulugu-), [imha yönetmeliği m.7, 11 ve 12](https://www.kvkk.gov.tr/Icerik/5441/KISISEL-VERILERIN-SILINMESI-YOK-EDILMESI-VEYA-ANONIM-HALE-GETIRILMESI-HAKKINDA-YONETMELIK), [başvuru yanıtı](https://www.kvkk.gov.tr/Icerik/9024/ilgili-kisilerin-basvurularina-verilecek-cevabin-bildirim-usulune-iliskin-kamuoyu-duyurusu). Kanun m.5 işleme şartları, m.10 aydınlatma, m.11 haklar, m.13 başvuru ve m.9 aktarım için esas alınır; uygulanacak güncel kanun metni ve somut koşullar yayın öncesi tekrar kontrol edilmeli. Özellikle standart sözleşmenin kullanılması halinde imza yetkisi, uygun taraf tipi, ekler ve süresinde bildirim ayrıca kanıtlanır. AB SCC veya bir teknik bağlantı testi Türk standart sözleşmesi yerine geçmez. İstisnai aktarım hükümlerinin arızi işlem şartı sürekli hizmete otomatik uymaz.

Play için [kullanıcı verileri](https://support.google.com/googleplay/android-developer/answer/10144311), [Data Safety](https://support.google.com/googleplay/android-developer/answer/10787469), [hesap silme](https://support.google.com/googleplay/android-developer/answer/13327111) ve [izinler](https://support.google.com/googleplay/android-developer/answer/16558241) esas alınır. Hesap oluşturuluyorsa uygulama içi ve uygulama dışı silme talep yolu, erişilebilir politika ve doğru Data Safety beyanı gerçek dağıtıma göre değerlendirilir. GDPR/ABD metinleri Türkiye kanunu gibi kullanılmaz.

## Araç incelemesi

| Kaynak | Lisans ve gözlem | Karar ve güvenlik |
|---|---|---|
| [General Legal](https://github.com/General-Legal/legal-templates) | CC0-1.0; ABD odaklı örnekler; kuruluş sayfasında 22.09.2026 güncellemesi görünüyordu | Sadece yapı/fikir; Türk hukukuna otomatik aktarılmaz. |
| [Privacy generator](https://github.com/nisrulz/app-privacy-policy-generator) | AGPL-3.0; depo aktif görünüyor, kesin son commit tarihi doğrulanmadı | Kontrol listesi olarak incelenebilir; dağıtım/değişiklikten önce AGPL yükümlülükleri incelenir; gerçek veri girilmez. |
| [UROPA](https://github.com/uropa-project/uropa) | README MIT; kesin son commit tarihi doğrulanmadı | İşleme envanteri alanları için fikir; GDPR şeması KVKK uyumu kanıtı değil. |
| [OpenTermsArchive engine](https://github.com/OpenTermsArchive/engine) | EUPL-1.2; npm paketi yakın zamanda yayımlanmış | Şart değişikliği izleme için ileride değerlendirilebilir; bugün kurulum ve sunucu gereksiz. Lisans koşulları ayrıca değerlendirilir. |
| [GitHub MCP](https://github.com/github/github-mcp-server) | MIT; son commit tarihi doğrulanmadı | Bu oturumda GitHub connector okuma araçları mevcut; aynı sunucunun kurulu olduğu kanıtlanmadı, yeniden kurulmadı. Connector yazma araçları da sunuyor: bu işte kullanılmadı. |
| [Playwright MCP](https://github.com/microsoft/playwright-mcp) | Apache-2.0; GitHub metadata son push 03.11.2026 | Bu oturumda ayrı Playwright MCP tespit edilmedi; araştırma için gerekmedi, kurulmadı. Proje güvenlik sınırı olmadığını belirtiyor. |

Bu değerlendirme bağımlılık/CVE veya kod güvenliği denetimi değildir; lisans ve etkinlik güvenlik garantisi sağlamaz. Gerekirse sürüm ve bağımlılıkları sabitle, advisory ve kaynak kodu incele, izole profilsiz tarayıcı kullan; GitHub için salt okunur kapsam seç. Gizli anahtar, gerçek kullanıcı verisi ve özel hesap oturumu üçüncü taraf araca verilmez. Bilinmeyen MCP kurulmadı.

## D1–D7 karar ve kanıt matrisi

| Karar | Kanıt ve önerilen yön | Kapanış için eksik |
|---|---|---|
| D1 | OSaracX geliştirici markası; ilk işletici gerçek kişi. Marka tüzel kişi değildir. `legal_approval_decision.md` D1. | Kişinin yasal adı, iletişim/tebligat adresi ve başvuru yolları; şirketleşirse yeni sorumlu ve geçişi ayrı belirle. VERBİS yükümlülüğü/istisnası varsayılmadan değerlendir. |
| D2 | Aşağıdaki amaç matrisi alternatifleri kaydeder; hiçbiri kesin hukuki karar değildir. | Her işlem için zorunluluk/orantılılık, gerçek işlev ve m.5 şartı sahibi tarafından kabul edilmeli. |
| D3 | Aşağıdaki sağlayıcı matrisi olası akışları ve sözleşme boşluklarını ayırır. | Gerçek sözleşme tarafı, imzalar, bölge, alt işleyen, erişim, sonraki aktarım ve m.9 mekanizması/bildirim kanıtı. |
| D4 | `supabase/prod/bootstrap/202609220001_canonical_planet_base.sql:275,325` authenticated profil SELECT; Planet ayrı eylem. | Profil alanları/grant ve gerçek dağıtım denetimi; yayın alıcıları, katkının geri alınması ve yeniden hesaplama kararı. 18+ ürün hedefi seçilebilir; yaş kontrolü/yanlış beyan/çocuk başvurusu akışı henüz kanıtlanmadı. |
| D5 | `docs/privacy_review/retention_destruction_matrix.md`, `supabase/functions/delete-account/index.ts`, `supabase/account-deletion/migrations/202611010025_account_deletion_retention_audit.sql`. Yerel kayıtlar sunucu silmesiyle otomatik silinmez; Planet güvenle yeniden kurulamazsa blocked. | Prod silme/restore kabulü, plan bazlı log ve yedek, operatör e-postası süreleri ve tetikleyicileri. 1096 gün sadece aday imha audit parametresi; üç yılın her veriye uygulanması veya otomatik silme değildir. Yönetmelik m.7/3 ve koşullarını incele. |
| D6 | support@driveit.com.tr hedef kanaldır; mevcut karar P2 teslimat kanıtına dayanır ancak operatör hizmeti kabulü değildir. | Operatör, MFA ve erişim, hesap kurtarma doğrulaması, vaka kaydı, yanıt ve eskalasyonun işletim kanıtı. |
| D7 | Katalogda her body için SHA-256, status pending ve boş onay/sürüm var. `tool/prepare_legal_content.mjs:21` işaretli metni trim edip UTF-8 body hash'i üretir. | Aşağıdaki yayın protokolü, sürüm, içerik hash'i ve gerçek sahip onayı. Hiçbir değer bu raporla onaylanmaz. |

### D2 — amaç/veri/hukuki şart adayları

| Amaç | Kategori ve kaynak | Değerlendirilecek şart; belirsizlik |
|---|---|---|
| Kullanıcının başlattığı sürüş ve kurtarma | GPS koordinatı, zaman, hız, yön, doğruluk; `lib/services/gps_session_store.dart`, Android manifest | m.5/2-c sözleşmenin ifası için doğrudan ilgili ve zorunlu olma incelenecek; arka plan konumu kapsam ve alternatifler ayrıca. OS izni hukuki şart değildir. |
| Hesap, profil ve gerekli Auth e-postası | e-posta, UID, kullanıcı adı, oturum | m.5/2-c aday; hangi alan zorunlu, hangi özellik açık ve doğrulama e-postasının akışı teyit edilmeli. |
| Kişisel bulut senkronizasyonu | rota, telemetri, skor, kaynak bilgisi | m.5/2-c aday; otomatik yüklemenin sözleşme açısından zorunluluğu ve alternatifleri değerlendirilmeli; m.9 ayrı. |
| Harita ve Mapbox eşleme | koordinat ve teknik bağlantı verisi | Seçili işlev için m.5/2-c veya koşulları varsa m.5/2-f aday; sağlayıcı rolü ve gereklilik/denge incelemesi gerekir. |
| Planet yayın | seçilen rota, türetilen yol ve olası profil | Kullanıcının yayın eylemi ürün tercihi; m.5 şartı ayrıca seçilir, otomatik açık rıza sayılmaz; kamusal görünürlük ve geri çekme kararı açık. |
| Destek, güvenlik, silme | ileti, talep, asgari güvenlik ve işlem kaydı | m.5/2-c, ç veya f işlem bazında aday; imha kaydı için somut yasal yükümlülük ve kapsam incelenir. |

### D3 — sağlayıcı ve aktarım envanteri

| Sağlayıcı | Yerel kanıt / olası veri | Sözleşme ve eksik kanıt |
|---|---|---|
| Supabase | Auth, DB, private Storage, Edge; `supabase/functions`, `lib/config/supabase_bootstrap.dart`. Frankfurt önceki kararda belirtilen yapılandırma, bugünkü prod teyidi değil. | [DPA](https://supabase.com/legal/dpa), [alt işleyenler](https://supabase.com/legal/sub-processors), [bölge ve erişim FAQ](https://supabase.com/legal/privacy-resources/data-residency-and-transfers-faq). Hesaba uygulanan sözleşme, bölge, destek erişimi ve m.9 düzeni doğrulanmadı. |
| Resend | P2 kararında Auth mail: adres, mesaj, iletim meta verisi; etkin dağıtım bu incelemede doğrulanmadı. | [DPA bölüm 4 ve 6](https://resend.com/legal/dpa), [alt işleyenler](https://resend.com/legal/subprocessors); kabul eden taraf, işleme bölgeleri ve Türk m.9 mekanizması açık. |
| Cloudflare | Önceki karar: Pages ve Email Routing; IP, erişim/güvenlik ve posta yönlendirme meta verisi/içeriği olası. | [DPA](https://www.cloudflare.com/cloudflare-customer-dpa/), [alt işleyenler](https://www.cloudflare.com/subprocessors/); seçili ürün, erişim ülkesi, kabul ve yönlendirme kanıtı doğrulanmalı. |
| Google | Maps SDK ve önceki kararda Gmail destek kutusu; SDK teknik veri ve posta içeriği mümkün. | [Maps Platform koşulları](https://cloud.google.com/maps-platform/terms), [Cloud veri işleme eki](https://cloud.google.com/terms/data-processing-addendum), [alt işleyenler](https://cloud.google.com/terms/subprocessors). Gmail tüketici hesabı ise Cloud eki otomatik uygulanmaz; hesap türü, SDK amaçları, rol ve gerçek koşullar ayrı belirlenir. |
| Mapbox | `lib/features/my_world/providers/mapbox/mapbox_road_matching_provider.dart` eşleme isteğinde koordinatlar; yalnız ilgili işlev çalışırsa. | [Mapbox DPA](https://www.mapbox.com/legal/dpa), [alt işleyenler](https://www.mapbox.com/legal/subprocessors); sözleşme kapsamı, bölgeler, loglar ve m.9 düzeni doğrulanmalı. |

Bağlantılar sağlayıcıların genel belgeleridir; hesapla sözleşme kurulduğunu, belirli alt işleyenlerin bu hizmete katıldığını veya bildirim yapıldığını kanıtlamaz. Link erişilemez/değişmişse sağlayıcının hukuk merkezinden yeniden teyit edin. Sağlayıcı rolü hizmet ve amaç bazında belirlenir; hepsi otomatik veri işleyen sayılmaz.

### D5–D7 işletim tasarımı

1. **Saklama:** her kategori için konum, sorumlu, başlangıç/bitiş tetikleyicisi, hukuki gerekçe, seçilen süre, teknik uygulama ve kanıt kaydı tut. SQLite/Hive TTL, canlı Storage/log, eski cihaz yedekleri, destek kutusu, sağlayıcı logları ve DB/Storage yedekleri için süreler bilinmiyor. DB yedeğinin Storage nesne baytlarını kapsadığını varsayma. Restore sonrası silme kayıtlarının tekrar uygulanması ve test delili gerekir. `docs/r6b3_dev_backup_restore_acceptance.md` DEV testidir, PROD vaadi değildir.
2. **Vaka:** alınma tarihi ve kanalı, rastgele vaka ID, talep türü, asgari iletişim bilgisi, doğrulama aşaması, son tarih, sorumlu, alınan aksiyon, engel ve yanıt kanıtı kaydedilir. Sınırlı yetki ve MFA olan operatör ataması, erişim gözden geçirme, şifreli saklama ve olay eskalasyonu kabul edilmeden işleyen süreç iddia edilmez. Kimlik için mevcut güvenli oturum/yeniden doğrulama tercih edilir; gönderen adresi tek başına kanıt değildir; hesap erişimi olmayan kişi için orantılı alternatif belirlenir. Parola, OTP, token ve receipt e-postayla istenmez. Kanuni başvuru usulü ve 30 günlük yanıt ayrı; her yedeğin 30 günde fiziksel imhası vaadi değildir.
3. **Sürüm ve onay:** her belge ID/sürüm, Türkçe UTF-8 body hash'i, kod ve sağlayıcı kanıtı tarihi, açık kararlar, onaylayan gerçek kişi, onay zamanı ve referansı içeren değişmez aday kaydıyla hazırlanır. `prepare_legal_content.mjs` ile işaretli kaynaklardan katalog üretim kuralını kullan; önce diff/hash ve tutarlılığı kontrol et. Her değişiklik yeni hash ve yeni onay gerektirir. Yayından hemen önce gerçek build/URL ve tüm kararlar doğrulanır; mevcut `pending_legal_review` ancak ayrıca yetkilendirilmiş yayın sürecinde değiştirilebilir. Bu rapor hiçbir yayın yetkisi vermez.

## Belge bazında kalite kontrolü ve somut düzeltmeler

| Belge | Teknik uyum ve belgeler arası tutarlılık | Mevzuat / Play ve eksik karar |
|---|---|---|
| KVKK aydınlatma (`kvkk`) | Katalogdaki kesin hesap, Resend, Cloudflare ve silme dili önce gerçek release ve P2 dağıtımı ile karşılaştırılmalı; profil alanları sütun grant'leri doğrulanmalı. | m.10, m.11, m.5 ve m.9; D1–D6 boşlukları doldurulmadan yayınlanmaz. |
| Gizlilik (`privacy`) | “çalışır”, “kullanabilirsiniz”, “ulaşır” ifadelerini kanıtlanmamış hizmetlerde koşullu taslak olarak düzelt; `pgr7h_play_legal_drafts.md` eski R1 kapsamıyla güncel karar arasındaki sürüm farkını açıkla. | Play privacy URL ve SDK/Data Safety nihai artefakt ile eşleşmeli; D2–D5. |
| Koşullar (`terms`) | Kapalı hesap/Planet ve grup için gerçek kapsamı seç; içerik izni ve geri çekme davranışını belirt. | D1/D4/D7, yaş, tüketici hakları ve sorumluluk hükümleri çözülmeli; 18+ hedef tek başına yaş doğrulaması değildir. |
| Açık rıza (`consent`) | Koşullu şablon; henüz seçim ya da toplama kanıtı yok. | m.5 ve m.9 için ayrı değerlendirme; özgür ve belirli seçim, geri alma ve sonuçları işlem bazında tasarlanmalı. |
| Silme (`deletion`) | “doğrulanmış resmi işlem” ve uygulama içi yol canlı kabul edilmeden vaade dönüşmemeli; blocked ve yerel veriler açık kalmalı. | Play uygulama içi ve web talebi, hesap özelliği açılırsa çalışır ve erişilebilir olmalı; D5/D6. |
| Destek (`support`) | Yönlendirme ve operatör cümlesi yalnız geçerli P2 kanıtına dayandırılmalı; MFA ve vaka sistemi kurulmuş gösterilmemeli. | m.13 ve başvuru usulü; D1/D5/D6. |
| Play Data Safety / background location | `docs/privacy_review/google_play_data_safety_inventory.md`, `play_data_safety_draft.md` taslak; build bayrakları, SDK ağı ve izin deneyimi ayrı doğrulanmalı. | Play formu gerçek SDK ve kapalı test kapsamına göre doldurulur; yalnız yerel kod incelemesi yeterli değil. |

Kritik açıklar: gerçek kişinin kimliği/adresi; her işleme dayanağı; sağlayıcı sözleşme ve Türkiye aktarım işlemleri; profil/Planet/yaş seçimi; PROD silme/backup/log süreleri; destek operatörü ve kimlik doğrulama; belge onayı ve Play yayın kanıtı. Bu rapor mevcut metinleri onaylamaz ve eksik hukuki aktarım işlemini tamamlanmış saymaz.
