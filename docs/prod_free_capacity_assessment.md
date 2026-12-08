# DriveIt PROD — Free Plan kapasite ve sürdürülebilirlik değerlendirmesi

**Denetim tarihi:** 31 Ekim 2026  
**Kapsam:** Salt okunur repo incelemesi ve yerel, sentetik JSON payload ölçümü. Canlı Supabase hesabı/projeleri sorgulanmadı; proje açılmadı; gerçek sürüş/rota verisi kullanılmadı. Uygulama kodu, DEV verisi ve R1/R1.1 yerel değişiklikleri korunmuştur.

> Bu rapor bir SLA veya kesin kullanıcı kapasitesi vaadi değildir. Kota bilgileri resmi fiyat/dokümantasyon sayfalarından 31.10.2026 tarihinde alınmıştır; yayın kararı öncesi yeniden kontrol edilmelidir. Kullanıcı ve kullanım tablosu açıkça belirtilen sentetik varsayımlarla hesaplanmıştır.

## 1. Free plan güncel limitleri ve kaynakları

Supabase’in resmi Free kotası: iki aktif ücretsiz proje (Owner/Admin olduğunuz organizasyonların tümünde), 500 MB database-size kotası/proje, 1 GB Storage, 5 GB uncached egress + 5 GB cached egress, 50.000 MAU, ayda 500.000 Edge Function çağrısı, 2 milyon Realtime mesajı ve 200 tepe bağlantı. Kota ve ücret aşımı organizasyon bazında toplanır; her proje için ayrı 5/1 GB havuz varsayılmamalı. API isteklerinde “unlimited” ifadesi yoğunluk, CPU ve platformun kötüye kullanım sınırlamalarını ortadan kaldırmaz. [Supabase plan ve kullanım kotaları](https://supabase.com/docs/guides/platform/billing-on-supabase)

| Kaynak | Free | Kapasite anlamı |
|---|---:|---|
| Aktif Free proje | Hesapta 2 | Tüm Owner/Admin olduğunuz organizasyonlarda toplam; duraklatılmış proje kota hesabına girmez. |
| Database size | 500 MB/proje | Kullanım/kota metriği; Postgres disk alanıyla aynı şey değildir. |
| Postgres disk | 2 GB sabit | Otomatik genişlemez; disk %95 civarında read-only olabilir, dolarsa Postgres durabilir. WAL da bu diski tüketir. |
| Storage | 1 GB | Route envelope, Planet kaynak görselleri ve başka nesneler aynı proje havuzuna katkı yapar. |
| Uncached / cached egress | 5 GB + 5 GB | İstemciye giden DB, Storage ve Function verileri egress’e katkı yapar. |
| MAU | 50.000 | Auth MAU sayısal açıdan ilk darboğaz değildir; e-posta/operasyon limiti daha erken gelir. |
| Edge Function | 500.000 çağrı/ay | Başlangıç/finalizasyon/sayfa/silme/grup HTTP çağrıları bu kaynağı kullanır. |
| Realtime | 2 milyon mesaj/ay; 100 mesaj/sn; 200 tepe bağlantı | Broadcast gönderisi + her alıcı ayrı faturalanır. Grup konumu bu limiti hızla tüketebilir. |
| Proje yaşam döngüsü | Düşük etkinlikte 7 gün sonra duraklatılabilir | Uygulamaya güvenen PROD için kullanılabilirlik riski. |
| Günlük DB yedeği | Free’de yok | CLI ile dışarıya düzenli export ve ayrı Storage yedeği gerekir. |

Free Postgres’in 2 GB diski sabittir; %95 dolulukta read-only koruması devreye girebilir ve WAL da diski doldurabilir. Bu, 500 MB database-size kotasından ayrı bir limittir. Yeni Supabase projesi yaklaşık 40–60 MB başlangıç DB alanı kullanır. [Database ve disk boyutu](https://supabase.com/docs/guides/platform/database-size)

Free projeler 7 günlük düşük DB etkinliğinden sonra otomatik duraklatılabilir. Resmî belgeye göre duraklatılan proje panelden yeniden başlatılabilir; ancak müşterilerin kullandığı canlı uygulamada bunu operasyonel kabul edemeyiz. [Free proje duraklatma](https://supabase.com/docs/guides/platform/free-project-pausing)

### Repo belgelerinden proje envanteri

| Proje | Repo kanıtı | Bu denetimde doğrulanamayan |
|---|---|---|
| Planet DEV | Raporlarda mevcut Auth/Profile, Gezegen ve Phase 8 M1/M2; M4 server/client DEV çalışmaları bu hedefe bağlanmış. M1 DEV sentetik kabulü ve M2 fencing kabulü raporlanmış. Örn. [M1 Planet DEV raporu](phase8_m1_planet_dev_deployment.md), [M2 fencing kabulü](phase8_m2_fencing_repair_acceptance.md), [M4 uygulama kabulü](phase8_m4_normal_app_delivery.md). | Bugünkü aktif/duraklatılmış durumu, organizasyonu, billing planı, Owner/Admin üyelikleri ve gerçek anlık kullanım. Canlı projeye bağlanılmadı. |
| Phase 8 DEV | Repo belgeleri ayrı test projesi ve `supabase/phase8-dev/` izole migration/function ağacı olduğunu kaydediyor. [DEV hazırlık belgesi](phase8_dev_readiness.md). | Bugünkü proje durumu, Planet DEV ile aynı organizasyonda olup olmadığı ve Free proje kontenjanında sayılıp sayılmadığı. |
| PROD | Bu çalışma başında karar: sıfırdan boş kurulum; DEV kullanıcı/verileri taşınmayacak. | Hesap veya proje yok; bu görevde oluşturulmadı. |

İki DEV projesinin de aktif Free olduğu ve aynı kullanıcı(lar)ın Owner/Admin olduğu **kanıtlanmış değil**. Bu nedenle yeni PROD için Free proje yeri olduğu söylenemez. Eğer ikisi de mevcut hesapta aktif ve sayılıyorsa iki proje sınırı doludur; duraklatılmış proje kota dışı sayılabilir. Resmî limit tüm sahip/yönetici olunan organizasyonlara uygulanır. [Free proje sayısı](https://supabase.com/docs/guides/platform/billing-on-supabase#free-plan)

## 2. Ölçülen payload değerleri / varsayımlar

### Sentetik ölçüm

Ölçümde yalnız üretilmiş koordinat/saat/hız sayıları ve sentetik UUID’lerle; `LocalSourceBundle` benzeri rota manifest’i, ham telemetri noktaları, metadata, skor alanları, source provenance ve sync mutation zarfı kullanıldı. Rota ve telemetri noktaları ayrı dizilerde olduğu için aynı koordinat bilgisi iki kez temsil edildi; bu, gerçek upload envelope yapısına yakındır. Dosya veya gerçek rota okunmadı. UTF‑8 kompakt JSON boyutu PowerShell ile ölçüldü; Flutter/JCS production serializer’ı çalıştırılmadığından değerler sentetik model ölçümüdür, wire-format için yaklaşık değer olarak kullanılmalıdır. İstek başlığı, TLS/HTTP framing ve tekrar denemeler dahil değildir.

| Sentetik sürüş | Süre / nokta varsayımı | JSON payload (upload) | Tam bir download |
|---|---:|---:|---:|
| Kısa | 15 dk, 900 nokta, 1 Hz | 274.853 B (~0,26 MiB) | ~0,26 MiB |
| Orta | 60 dk, 3.600 nokta, 1 Hz | 1.094.291 B (~1,04 MiB) | ~1,04 MiB |
| Uzun | 120 dk, 7.200 nokta, 1 Hz | 2.186.871 B (~2,09 MiB) | ~2,09 MiB |
| GPS kesintili | 1.800 nokta; her 180 örnekte sentetik break/gap metadata (yalnız byte hacmi ölçülmüştür; örnekler gerçek süre/örnekleme sıklığı iddiası taşımaz) | 548.437 B (~0,52 MiB) | ~0,52 MiB |

Upload Storage staging objesine bir kez; ikinci cihazın tam restore’u aynı byte’ları client’a bir kez daha taşır. Tekil sürüş için bu senaryolar M1 10 MiB nesne limitinin altındadır ([M1 sync migration: nesne boyutu](../supabase/phase8-dev/supabase/migrations/202610120001_phase8_drive_sync.sql)). Ancak 10 MiB sınırı her kayıt için üst sınır; dört kayıtlık download batch’inin toplam yanıt sınırı da vardır. Bu sentetik uzun örnekte 4 kayıt ~8,35 MiB’dir; 5 adet orta örnek ~5,22 MiB, 5 uzun örnek ~10,45 MiB olup sunucu sayfa sınırına takılabilir. Gerçek dağılımı ve en büyük dört kaydı birlikte içeren envelope’u ayrıca test etmek gerekir. Dört kayıtlık mevcut otomatik sayfa davranışı büyüklük sınırını ortadan kaldırmaz.

### Kullanıcı kapasite tablosu varsayımları

Kararlaştırılmış aylık sürüş sayısı verilmediği için kıyaslama profili olarak **aktif kullanıcı başına ayda 4 orta sürüş** (1,04 MiB/sürüş) seçildi. Saklama süresi boyunca hiç veri silinmediği, her sürüşün bir kez özel buluta yüklendiği, Postgres metadata/index toplamının **yaklaşık 4 KiB/sürüş** olduğu varsayıldı. 4 KiB değeri sentetik üretim DB ölçümü değildir; kapasite planlama katsayısıdır. Tablodaki DB rakamları yalnız artımlı sync metadata’sıdır; Supabase başlangıç alanına (~40–60 MB), auth/profile, Planet seed, sorgu indexleri ve WAL’a eklenir. Planet verisinin boyutu ölçülmedi.

| Aktif kullanıcı | Aylık yeni payload | 6 ayda Storage | 12 ayda Storage | 6 ayda Postgres metadata* | 12 ayda Postgres metadata* | Her kullanıcı ikinci cihazda 12 aylık geçmişi geri yüklerse egress |
|---:|---:|---:|---:|---:|---:|---:|
| 1 | 4,2 MiB | 25,0 MiB | 50,1 MiB | 0,09 MiB | 0,19 MiB | 50,1 MiB |
| 10 | 41,7 MiB | 250,3 MiB | 500,6 MiB | 0,94 MiB | 1,88 MiB | 500,6 MiB |
| 100 | 417,2 MiB | 2.503 MiB (~2,44 GiB) | 5.006 MiB (~4,89 GiB) | 9,4 MiB | 18,8 MiB | 5.006 MiB (~5,25 GB) |
| 1.000 | 4.172 MiB (~4,07 GiB) | 25.032 MiB (~24,45 GiB) | 50.064 MiB (~48,89 GiB) | 93,8 MiB | 187,5 MiB | 50.064 MiB (~48,89 GiB) |

\* DB metadata tahminine başlangıç DB’si ve Gezegen tabloları dahil değildir. 4 KiB/sürüş varsayımının yarısı/iki katı DB sonuçlarını yaklaşık yarıya/ikiye katlar; DB’yi 500 MB’ye kadar dolduracak ana unsur bu örnekte rota byte’ları değil Storage’dır.

Restore egress tablosu, 12 aylık tüm bulut geçmişinin **bir kez** ikinci cihaza indirilmesini sayar. Ay içindeki yeni sürüşlerin ikinci cihaza bir kez indirilmesi de yaklaşık o ayın yeni payload’ı kadardır. Uygulama resume, tekrar giriş, tekrar indirilen sayfa ve Planet harita/Edge cevapları bu hesaba eklenmemiştir. 1.000 kullanıcının 12 aylık full restore’u tek başına ~49 GiB transfer eder ve Free uncached egress kotasının çok üzerindedir. 100 kullanıcının tek seferlik 12 aylık restore’u da 5 GB uncached sınıra yaklaşır/aşar.

### Kapsamın sınırladığı aktif kullanıcı sayısı

Örnek varsayımla yalnız 1 GB Storage kotası, uzun saklama ve Planet içeriği yokken yaklaşık **245 kullanıcı-ay** veriye eşittir: 100 kullanıcı için yaklaşık 2,5 ay, 1.000 kullanıcı için ilk ay içinde dolar. Bu sayı “245 kullanıcı desteklenir” anlamına gelmez; saklama ayı ve kullanıcı başına sürüş sayısı çarpımını gösterir. 1.000 kullanıcı 1. ayda zaten ~4,1 GiB yeni sürüş payload’ı üretir. Uzun sürüş ağırlıklı senaryoda aylık değer orta sürüş varsayımının yaklaşık iki katıdır.

## 3. Grup Sürüşü Realtime kapasitesi

Ürün kurallarını değiştirmeden hesap:

- Hareketli her katılımcı: 3 saniyede 1 yayın = 1.200 mesaj/saat.
- Duran her katılımcı: 8 saniyede 1 yayın = 450 mesaj/saat.
- Grup içinde her mesaj için 1 gönderi + bağlı diğer `N−1` alıcı; toplam faturalandırılan mesaj = gönderi × `N`. Bu, Supabase’in “bir broadcast + her alıcı” faturalandırma tanımıdır; sender self-send kapalı varsayılmıştır. [Realtime mesaj hesabı](https://supabase.com/docs/guides/platform/manage-your-usage/realtime-messages)
- Bütün üyelerin hareketli tablosu yüksek kullanım; bütün üyelerin durduğu tablo düşük kullanım örneğidir. Gerçek karma grup, her kişinin o andaki 3/8 saniye durumuna bağlıdır.
- Aylık oturum sayısı teorik olarak tüm 2 milyon Free Realtime mesaj kotasını DriveIt gruplarına ayırır. Auth/Planet/Realtime başka mesajlar, güvenlik payı ve burst yokmuş gibi davranır; gerçek kullanılabilir oturum sayısı bundan azdır.

| Üye | Süre | Hareketli: gönderilen | Hareketli: alıcılara teslim | Hareketli toplam faturalı | Sadece bu senaryoda teorik grup/ay | Duran: gönderilen | Duran: teslim | Duran toplam faturalı | Sadece bu senaryoda teorik grup/ay |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 2 | 1 sa | 2.400 | 2.400 | 4.800 | 416 | 900 | 900 | 1.800 | 1.111 |
| 2 | 12 sa | 28.800 | 28.800 | 57.600 | 34 | 10.800 | 10.800 | 21.600 | 92 |
| 2 | 24 sa | 57.600 | 57.600 | 115.200 | 17 | 21.600 | 21.600 | 43.200 | 46 |
| 5 | 1 sa | 6.000 | 24.000 | 30.000 | 66 | 2.250 | 9.000 | 11.250 | 177 |
| 5 | 12 sa | 72.000 | 288.000 | 360.000 | 5 | 27.000 | 108.000 | 135.000 | 14 |
| 5 | 24 sa | 144.000 | 576.000 | 720.000 | 2 | 54.000 | 216.000 | 270.000 | 7 |
| 10 | 1 sa | 12.000 | 108.000 | 120.000 | 16 | 4.500 | 40.500 | 45.000 | 44 |
| 10 | 12 sa | 144.000 | 1.296.000 | 1.440.000 | 1 | 54.000 | 486.000 | 540.000 | 3 |
| 10 | 24 sa | 288.000 | 2.592.000 | 2.880.000 | 0 | 108.000 | 972.000 | 1.080.000 | 1 |

| Üye | Hareketli tepe: gönderi/sn | Hareketli alıcı teslimi/sn | Hareketli faturalı/sn | Duran faturalı/sn | Tek grup WebSocket bağlantısı |
|---:|---:|---:|---:|---:|---:|
| 2 | 0,67 | 0,67 | 1,33 | 0,50 | 2 |
| 5 | 1,67 | 6,67 | 8,33 | 3,13 | 5 |
| 10 | 3,33 | 30,00 | 33,33 | 12,50 | 10 |

Free 100 mesaj/sn limiti teorik olarak 3 tam 10 kişilik hareketli grupta zaten sınıra gelir; burst/Presence/başka kanallar eklendiğinde 3 grup güvenli hedef değildir. 4 grup yaklaşık 133,3 mesaj/sn ile sınırı aşar. 200 bağlantı kotası tek başına en fazla 20 adet 10 üyeli grup socket’i gibi görünse de mesaj/sn ve aylık 2M kota çok daha önce darboğaz olur. Tek bir 10 kişilik 24 saat hareketli oturum 2M aylık mesaj kotasını tek başına aşar; 12 saat oturum 1,44M ile kotanın %72’sini kullanır. [Realtime plan limitleri ve faturalama](https://supabase.com/docs/guides/platform/billing-on-supabase), [Realtime hız/bağlantı limitleri](https://supabase.com/docs/guides/realtime/limits)

**Kurallar değişmeden seçenekler:** yeni grup başlatmayı kapasiteye göre reddetmek; mevcut grubu doğal bitişine kadar sürdürmek; Broadcast gönderimini yalnızca gerçekten alıcı olan oturumlara açmak; presence ve periyodik üyelik yenilemesini gereksiz tetiklememek; yazılımda Realtime usage ve 50/75/90% uyarılarını izlemek. Mesaj sıklığını 3/8 saniyenin altına düşürmek veya 10 kişi sınırını değiştirmek bu raporda önerilmiyor. Free kotasını aşacak gruplar, Pro onayı olmadan başlatılmamalı.

## 4. Diğer kaynaklar ve harici servis maliyeti

| Kaynak | Repo kullanımı / Free görünümü | Belirsizlik veya aksiyon |
|---|---|---|
| Auth/e-posta | Uygulama gerçek Auth kullanıyor. Free MAU 50.000; fakat Supabase’in yerleşik e-posta gönderimi yalnız ekipte yetkili adreslere, şu an saatte 2 mesajla ve SLA olmadan çalışıyor. | Üretim sign-up/reset için harici SMTP gerekir; yeni kurulumda başlangıç sınırı 30 e-posta/saat olarak belgelenmiş. SMTP sağlayıcı maliyeti hacim/teslimat planına göre ayrıca hesaplanmalı; sahte signup veya onaysız e-posta servisi yok. [Supabase SMTP](https://supabase.com/docs/guides/auth/auth-smtp) |
| Edge Functions | M1 upload begin/finalize, download sayfası, cleanup; M2 deletion/lease; Planet ve group endpoint’leri. Free 500k/ay. | Sürüş başına yaklaşık en az iki upload çağrısı (begin/finalize); download sayfası ve lifecycle tekrarları ilave. 250k upload sürüşü teorik 500k çağrıya ulaşır ama Storage/Reatime çok daha önce sınırlar. Gözlem ölçümü olmadan kesin aktif kullanıcı kotası yok. |
| Google Maps | `google_maps_flutter` kullanımı var. Resmî SKU tablosunda Maps SDK kullanım kotası “unlimited”; Dynamic Maps 10.000 ücretsiz etkinlik ve ilk ücretli kademede $7/1.000. | Hangi SDK/SKU’nun gerçek A55/Play kullanımını oluşturduğu ve Google Cloud billing projesinin anahtar kısıtları ayrıca doğrulanmalı. Kota/harcama uyarıları ayarlanmalı. [Google Maps SKU fiyatı](https://developers.google.com/maps/billing-and-pricing/pricing) |
| Mapbox | Repo Mapbox Map Matching v5 HTTP API’yi yol eşleme için kullanıyor ([mapbox provider](../lib/features/my_world/providers/mapbox/mapbox_road_matching_provider.dart)). Güncel fiyat sayfasında Map Matching 100k request/ay ücretsiz, sonraki kademelerde ücretli; Maps Mobile 25k MAU’ya kadar ücretsiz. | Her sürüş tek istek olmayabilir: rota chunk’lara bölünür, retry/başarısız deneme sayıyı artırır. Hesap kullanım/limit ve token scope kısıtları repo’dan doğrulanamaz. Canlı GPS izlerinin Mapbox’a gidebileceği gizlilik/Data Safety beyanına dahil edilmeli. [Mapbox fiyatı](https://www.mapbox.com/pricing) |
| Planet yayınları | Kullanıcı onaylı ayrı Planet yayın akışı; kaynak JSON/rota/telemetri upload ve server işlemi. | Planet public source bucket, poster/metadata ve public map reads özel sync’in 1GB kotasına ek yük getirir. Source object/Planet dataset boyutu ve okuma hacmi bu sentetik ölçümde ölçülmedi. |
| Profil fotoğrafı | Profil servisi `avatar_url` alanını okuyup gösteriyor; repo taramasında Supabase Storage’a profil fotoğrafı upload akışı bulunmadı. | İleride fotoğraf eklenirse 1GB genel Storage ve egress’e eklenir; image transformation Free’de yok. |
| Postgres | M1 sürüş manifest/feed metadata route JSON’u Postgres’e koymak yerine Storage envelope objesinde tutuyor; sync idempotency/index/sequence tabloları DB’de. Planet şehir/road/publication tabloları aynı DB projesini paylaşır. | DB size, index/WAL, Planet geometri, yayın ve RPC maliyeti sadece kullanıcı başına 4KiB tahmin edilemez; PROD-like veriyle query plan/load test şart. |

## 5. Yedekleme ve operasyon gereksinimleri

Supabase Free’de otomatik günlük DB backup yok. Supabase Free kullanıcılarına düzenli `supabase db dump` ve off-site saklama öneriyor. DB backup’ı **Storage API nesne byte’larını içermez**; sürüş envelope ve Planet kaynak dosyalarının ikinci, ayrı yedek akışı gerekir. [Supabase backup dokümanı](https://supabase.com/docs/guides/platform/backups), [Free backup SSS](https://supabase.com/kb/faqs/platform/free-plan-backups)

### Önerilen, henüz kurulmayacak yedek politikası

1. Her gece şema + data logical dump, ayrıca migration listesi ve role/grant envanteri; haftalık ikinci doğrulanmış şifreli dış kopya. Gerçek rota verisi çok hassas olduğundan client cihazına, repo’ya veya aynı Supabase Storage projesine tek yedek olarak bırakma.
2. Storage API üzerinden bucket/path manifest’i çıkar; her object’i indirirken SHA‑256 hesapla; object bytes ve manifest’i DB dump’ından ayrı, ayrı yetki/anahtar kullanan şifreli off-site depoda sakla. Public Planet kaynağını ve private sürüş bucket’ını ayrı erişim/retention kurallarıyla ayır.
3. Dedicated minimum-privilege backup identity; service-role key CI secret’ında sınırsız paylaşılmamalı. Anahtar yönetimi Secret Manager/KMS ile; yedek şifreleme anahtarı yedeklerden ayrı konumda; MFA/erişim denetimi; loglara rota, UID, token veya dump içeriği yazmama.
4. Günlük otomasyon başarısızlık bildirimi, retention rotation ve depolama kota alarmı. Operasyon sahibi her iş gününde başarısız işlere bakmalı; yeni PROD açıldığında ilk hafta günlük, sonra haftalık audit.
5. Ayda en az bir kere izole, erişim kontrollü restore projesine **DB dump + object setini birlikte** geri yükle; schema, foreign key, profile/owner sayımları, object hash’leri, Auth login akışı ve sentetik A/B RLS testini doğrula. Test projesini müşteri projesine değil; teardown öncesi kanıt manifest’ini sakla.

### Maliyet varsayımı

Free Supabase yedek otomasyonu sağlamaz. Ayrı object storage’ın maliyeti sağlayıcı, bölge, saklama ayı, günlük değişiklik miktarı ve indirme/işlem sayısına bağlı; bu girdiler bilinmediği için fiyat uydurulmadı. Baseline kapasite, her 1 aylık aktif sürüş için müşteri başına ~4,2 MiB; 12 ayda 1.000 kullanıcı için sadece private drive objeleri ~49 GiB yedek kopyasıdır. Şifreli off-site saklama, günlük incremental/full dump işlemleri ve restore testi için insan/CI operasyon maliyeti gerekir. Supabase Pro günlük DB backup’ı sağlar (7 günlük erişim), ama Storage object byte’ları yine ayrı korunmalıdır; PITR ayrıca ücretli add-on/compute gerektirir. [Plan/backup özellikleri](https://supabase.com/pricing), [backup ile Storage ayrımı](https://supabase.com/docs/guides/platform/backups)

## 6. Karar eşikleri ve kapasite uyarıları

Uyarılar gerçek limitin oranıyla ölçülmeli; Free limitlerini hesaplamada şu eşikler kullanılsın:

| Seviye | Kriter | Eylem |
|---|---|---|
| %50 uyarı | Her aylık havuzun yarısı (Storage 0,5GB; uncached/cached egress ayrı 2,5GB; Realtime 1M; Edge 250k; DB-size 250MB; bağlantı 100) | Haftalık trend ve 30 günlük projeksiyon raporu; en çok büyüyen özellik/kullanıcı cohort’u belirle. |
| %75 inceleme | Herhangi bir kaynak | Yeni beta cohort’u ve 30 günlük tahmin gözden geçir; object/page boyutu, Planet query ve grup oturumu metrikleri analiz edilir; yükseltme seçeneği kullanıcıya karara sunulur. |
| %90 kritik | Herhangi bir kaynak veya Postgres disk kullanımında | Yeni grup oturumu başlatmayı güvenli biçimde kısıtla; yeni beta kayıtlarını durdur; mevcut grubu kuralları ihlal etmeden bitir; sürüşleri yerelde tutup upload’ı “bekliyor” göster, veriyi silme/başarılı ACK uydurma; proje owner’ına acil bildirim. |
| Her an | Realtime 100 mesaj/sn veya 200 peak connection yaklaşımı | Yeni grup başlatmayı reddet; canlı yayın aralığını/sınırı sessizce değiştirme; faturalı limit aşıldığında realtime kesilme riskini göster. |
| Her an | DB %95 disk/read-only, project pause, 402, Storage write limit | Sync ve Planet yazı işlemlerini başarı sayma; local GPS/save devam etsin; retry flood’u engelle; kullanıcı ve operasyon sahibine hata göster. |

Storage quota dolduğunda Supabase Storage upload başarısız olabilir; client local outbox’ı silmemeli. Egress dolduğunda kullanıcı yeni cihazda restore’u tamamlayamayabilir. Bu koşullar “normal servis” sayılmaz; account cloud/sync beklenen bir beta açılmadan önce Pro onayı alınması veya beta cohort’unu yeterince küçük tutmanın doğrulanması gerekir. Pro otomatik seçilmez; ayrı kullanıcı onayı kuralı korunur.

## 7. En kötü durum senaryoları

1. **1.000 kullanıcı, 4 orta sürüş/ay:** ~4,1 GiB yeni Storage/ay; Free 1 GB kotası yaklaşık dörtte bir ayda aşılır. 12 aylık saklama ~49 GiB; ikinci cihaz full restore egress’i Free kotasını katlarca aşar.
2. **1.000 kullanıcı, uzun sürüş ağırlığı:** 4 × 2,09 MiB ≈ 8,36 MiB/kişi/ay; ~8,16 GiB/ay. Storage çok hızlı aşılır.
3. **10 kişi, 12 saat, herkes hareketli:** 1,44M faturalı Realtime mesajı; 2M kotanın %72’si, tek grup. 10 kişi 24 saat: 2,88M ile Free aylık kotayı tek başına aşar.
4. **10 kişilik aynı anda hareketli gruplar:** 3 grup ~100 faturalı mesaj/sn; Free 100/s limitini tüketir. Dördüncü grup bunu aşar. Diğer Realtime/Presence tüketimi payı daha da azaltır.
5. **Planet seed ve geo indeksleri:** boş proje başlangıcı ~40–60MB; büyük dünya/road geometry import ve indeks inşası DB/WAL diskini hızla büyütebilir. Free diski otomatik genişlemez; büyük import’u tek transaction/batch yapmak read-only/disk-full riski oluşturur.
6. **Kayıp/başarısız yedek:** DB dump tek başına Storage’daki sürüş içeriklerini kurtarmaz. Gizli route backup sızıntısı kullanıcı geçmişini açığa çıkarır; yedek rol ve şifreleme production dataya eşdeğer güvenlik gerektirir.
7. **Auth e-posta dalgası:** Free default e-posta yalnız ekip adresleri ve 2/sa; beta daveti, doğrulama veya password reset gerçek test kullanıcılarına teslim olmaz. Özel SMTP sağlayıcısı ve sender domain hazır değilse onboarding aksar.
8. **Düşük trafik/pause:** Kapalı beta başlangıcında trafik bir hafta düşük kalırsa Free proje duraklatılabilir; kullanıcıların login/sync/Planet erişimi kesilir.

## 8. Free ile yapılabilir / yapılamaz özellikler

| Özellik | Free kararı | Gerekçe |
|---|---|---|
| Misafir sürüş (cihazda yerel) | Uygun, Supabase kotasından bağımsız | Kodun guest owner davranışı yerel ve Auth olmadan da çalışacak şekilde tanımlı. |
| Hesap/profile, sınırlı beta | Teknik olarak mümkün, operasyonel hazırlık gerekir | MAU bol; ama hosted Auth e-posta varsayılanı üretime uygun değil, SMTP şart. Profile schema ve RLS boş PROD’da kurulmalı. |
| Otomatik kişisel sürüş upload/download | Küçük, izole sentetik/kapalı cohort ile denenebilir; kalıcı ve büyüyen PROD kullanımında Free sürdürülebilir değil | Sürüş başına ~0,26–2,09MiB örnek; 1GB Storage/5GB egress ana engel. R1 Play lane şu anda cloud/sync kapalı. |
| Gezegen harita okuma/yayın | Küçük seed ve düşük kullanımda teknik olarak yapılabilir; mevcut Free bütçesi ölçülmeden genel kullanıcıya açık başlatılmamalı | Public Planet data, Mapbox/Google API istekleri, source object ve DB index maliyeti ayrı. Hukuki silme/saklama kararı bekliyor. |
| Grup Sürüşü | Function/Realtime mimarisi çalışabilir; Free kullanım güvenli kullanıcı garantisi vermez | 2M mesaj/ay ve 100 msg/s sınırları 10 üyeli 12/24 saat kullanımda çok düşük headroom bırakır. |
| Günlük otomatik backup/SLA/garantili uptime | Free ile yok | Free günlük DB yedeği ve pause etmeme garantisi sunmuyor; dış backup işletimi gerekir. |
| 100–1.000 aktif kullanıcı, 4 sürüş/ay ve uzun saklama | Free’de uygun değil | Storage ve restore egress ilk aydan/yakın dönemden itibaren Free kotasını aşar. |

Karar: Free; şema, güvenlik, yedek ve feature kabulünü küçük sentetik/ekip hesaplarında yapmak için kullanılabilir. Bütün kararlaştırılmış özellikler kabul edilmeden beta başlatılmayacak kararı korunmalıdır. Üretim kapalı beta için Free ancak ölçülmüş küçük cohort, kısıtlı grup açılışı, dış yedekleme ve çok yakından kota takibiyle geçici olabilir. Kalıcı kullanım kapasitesi olarak sunulamaz.

## 9. Pro yükseltme tetikleyicileri

Pro’ya otomatik geçiş önerilmez; her yükseltme ayrı onay gerektirir. Onay için somut tetikleyiciler:

- Storage/egress/Realtime herhangi birinde %75 trendi ve 30 gün içinde %90 projeksiyonu.
- Hesap başına sürüş başına 10MiB envelope sınırına yaklaşan gerçek testler veya download page’in 10MiB bütçesine takılması.
- 10 kişilik 12 saatli grup kullanımının aylık 1,44M mesajı tüketmesi; 10 kişi/24 saatin Free’yi aşması.
- Yeni PROD kullanıcılarının e-posta onayı/reset için herkese teslimat ihtiyacı; özel SMTP zaten harici servis ücreti gerektirir.
- Free pause riski, günlük backup eksikliği veya restore RPO’sunun kabul edilememesi.
- Planet seed/query geometri boyutu, Postgres disk/WAL, CPU/connection/latency hedefleri Free testinde sorun oluşturması.

Güncel Supabase fiyat sayfası Pro başlangıcını yaklaşık $25/ay olarak gösteriyor; ek proje, kullanım, özel domain, backup/PITR ve diğer add-on maliyetleri farklıdır. Bu rakam karar/teklif değildir; bölge, vergi, compute ve plan fiyatı yükseltme anında yeniden hesaplanmalı. Pro günlük DB backup’ı sağlar ama Storage payload’ı için ayrıca yedek gerekir. [Güncel Supabase fiyatı](https://supabase.com/pricing)

## 10. Bir sonraki en küçük teknik aşama

**P-00B — sentetik kapasite ve kota ölçüm doğrulaması.** Canlıya bağlanmayan, disposable local Supabase stack üzerinde 900/3.600/7.200 noktalı envelope’ları gerçek Dart canonical serializer ile ölç; 4’lü download page’lerde cumulative 10MiB davranışını test et; sentetik Realtime Broadcast fixture’ı ile gönderim/alıcı/faturalama sayacını formülle karşılaştır; DB disk/WAL başlangıç/son ölçümünü kaydet. Kabul: payload hashes/byte sizes Flutter testleriyle tekrarlanabilir, büyük page fail-safe şekilde cursor ilerletmiyor, RLS synthetic A/B testleri geçiyor ve hiçbir remote proje hedeflenmiyor. Bu aşama kapasite modelini doğrular; PROD oluşturma, Pro seçimi veya beta onayı değildir.

---

## Hesap ve uygulama durumu kanıtları

- Supabase config olmadan bootstrap yerel DriveIt özellikleriyle devam ediyor; gerçek cloud yapılandırması yalnız URL + publishable key ile başlıyor ([supabase_bootstrap.dart](../lib/config/supabase_bootstrap.dart)).
- Owner runtime sync/delete/group özellikleri ayrı compile-time flag’leriyle kapalı varsayılan; sync adapter’ı yalnız açık flag ve onaylı Auth projesinde veriliyor ([production_owner_runtime_factory.dart](../lib/services/production_owner_runtime_factory.dart)).
- R1 Play build script owner sync, delete ve group flag’lerini `false` geçiriyor ([build_play_aab.ps1](../tool/build_play_aab.ps1)); R1 guard Supabase URL/key ile bulut feature opt-in’lerini reddediyor ([build.gradle.kts](../android/app/build.gradle.kts)). Bu yüzden Free kapasite hesabı mevcut Play AAB’nin bulut erişimi olduğu iddiası değildir.
- Kullanıcı ürün kuralları misafir sürüşünü yerelde tutuyor, hesap sürüşleri için otomatik özel bulut sync’i, Gezegen için ayrı açık onayı ve hesaplar arası izolasyonu istiyor ([driveit_requirements.md](driveit_requirements.md)).

## Kaynaklar

Supabase (31.10.2026’da kontrol edildi):

- [Free/Pro kullanım kotası ve proje sayısı](https://supabase.com/docs/guides/platform/billing-on-supabase)
- [Database/disk/WAL ve Free read-only riski](https://supabase.com/docs/guides/platform/database-size)
- [Free proje pause politikası](https://supabase.com/docs/guides/platform/free-project-pausing)
- [Realtime mesaj formülü](https://supabase.com/docs/guides/platform/manage-your-usage/realtime-messages)
- [Realtime bağlantı ve throughput limitleri](https://supabase.com/docs/guides/realtime/limits)
- [DB backup, Free önerisi ve Storage ayrımı](https://supabase.com/docs/guides/platform/backups)
- [Hosted Auth custom SMTP](https://supabase.com/docs/guides/auth/auth-smtp)
- [Free backup SSS](https://supabase.com/kb/faqs/platform/free-plan-backups)

Harici harita sağlayıcıları (31.10.2026’da kontrol edildi):

- [Google Maps Core SKU fiyatları](https://developers.google.com/maps/billing-and-pricing/pricing)
- [Google Maps Android kullanım/faturalama](https://developers.google.com/maps/documentation/android-sdk/usage-and-billing)
- [Mapbox fiyatları: Maps Mobile ve Map Matching](https://www.mapbox.com/pricing)
