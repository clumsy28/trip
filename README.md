# Trip 🗺️

Gezdiğin yerleri haritada boyayan, her şehre tarihli geziler, fotoğraflar, videolar ve notlar iliştirebildiğin bir iOS uygulaması. SwiftUI + SwiftData, tamamen cihaz üzerinde çalışır.

<p>
  <img src="docs/screenshots/welcome.png" width="200" alt="Hoş geldin ekranı">
  <img src="docs/screenshots/map.png" width="200" alt="Türkiye haritası">
  <img src="docs/screenshots/trip.png" width="200" alt="Gezi detayı">
  <img src="docs/screenshots/trips.png" width="200" alt="Geziler">
</p>
<p>
  <img src="docs/screenshots/wishlist.png" width="200" alt="Hedeflerim">
  <img src="docs/screenshots/stats.png" width="200" alt="İstatistikler">
  <img src="docs/screenshots/calendar.png" width="200" alt="Gezi takvimi">
  <img src="docs/screenshots/dark.png" width="200" alt="Karanlık mod">
</p>

## Özellikler

- **Saniyeler içinde hesap:** Ad ve avatar seç, memleketini işaretle, istersen fotoğraflarını tarat. Şifre ve e-posta yok; hesap cihazda tutulur. Profil resmini sonra emoji ya da fotoğraf olarak değiştirebilirsin; fotoğrafı daire içinde kaydırıp yakınlaştırarak yerleştirirsin.
- **Harita seç:** Türkiye (81 il) veya Dünya (BM'nin 195 ülkesi). Gezdikçe harita boyanır; renk koyuluğu gezi sayısını gösterir (1 / 2 / 3+), memleketin mavi görünür. Türkiye'de bir il gezince dünya haritasında Türkiye de boyanır.
- **İşaretle ve gezi aç:** Bir ile/ülkeye dokun (ya da ara), "gittim" diye işaretle, aynı yere farklı tarihlerde istediğin kadar gezi ekle.
- **Fotoğraf, video, not:** Galeriden medya ekle, notlar yaz, kapak fotoğrafı seç. Önce fotoğraf seçersen yer ve tarihler fotoğraflardan otomatik dolar. Tam ekranda iki parmakla parmaklarının olduğu yere, çift dokunuşla dokunduğun yere yakınlaşırsın; büyütülmüş fotoğrafı parmakla gezersin, fotoğrafın kenarında hafifçe esneyip geri döner.
- **Hedeflerim:** Gitmek istediğin il ve ülkeleri ekle; haritada çizgili görünürler, gidince "Gittiklerin" bölümüne geçerler.
- **İlerleme ve grafikler:** İl/ülke sayısına veya yüzölçümüne göre yüzde, 7 coğrafi bölge / kıta bazında ilerleme, yıl × ay gezi takvimi (kartta son 3 yıl, "Tüm yılları gör" ile bütün geçmiş), öne çıkanlar (en çok gidilen, en uzun gezi, son keşif…).
- **Fotoğraflardan otomatik gezi bulma:** Galerideki konum + tarih bilgisinden gezileri çıkarır, sen onaylarsın.
- **Geçişler:** Bir şey eklenince, kalkınca ya da yer değiştirince kısa ve yarıda kesilebilir bir geçişle olur: listeden kalkan satırın boşluğunu yanındakiler kayarak kapatır, fotoğraf ızgaradaki küçük resminden büyüyerek açılır, gösterdiğin fotoğrafa küçülerek kapanır ve normal boyuttayken aşağı çekince kapanır (büyütülmüşken parmakla kaydırılır; Hareketi Azalt açıkken fotoğraf yerinde solarak açılır ve Kapat düğmesiyle kapanır). Aramada yazarken, tarama sayacında ve haritayı parmakla kaydırırken bilerek animasyon yoktur.
- **Erişilebilirlik:** Karanlık mod; büyük yazı boyutları (en büyük erişilebilirlik boyutlarında düzen tek sütuna geçer, başlıklar kelime bölünmesin diye Erişilebilirlik 1 boyutunda durur); Kontrastı Artır açıkken ana butonlar koyulaşır; Hareketi Azalt açıkken ekran ve fotoğraf geçişleri, kayan adımlar, büyüyen düğmeler, dolan halkalar ve zıplayan simgeler yerini sade bir solmaya bırakır ya da hiç oynamaz (listede bir satır kalkınca alttakilerin boşluğu kapatması, Apple'ın kendi uygulamalarındaki gibi 0,2 saniyelik kısa bir kayma olarak kalır); VoiceOver etiketleri.

## Otomatik gezi bulma nasıl çalışır?

Her şey cihazda, internetsiz yapılır (`Packages/TripCore/Sources/TripCore/AutoImport/TripClusterer.swift`):

1. Konumu olan tüm fotoğraf/videolar okunur (PhotoKit, arka planda).
2. Her konum, uygulamaya gömülü il/ülke sınırlarıyla **çevrimdışı** eşleştirilir: grid indeks + point-in-polygon, kıyıda/teknede çekilen fotoğraflar için ~12 km tolerans, ~1 km'lik önbellek. Türkiye önce il düzeyinde, değilse dünya ülkesi olarak çözülür.
3. Fotoğraflar **bölge bölge** zamana göre sıralanır; ardışık iki fotoğraf arası 48 saatten fazlaysa yeni gezi başlar. (Bölge bazında yapıldığı için İzmir tatilinin ortasındaki bir Manisa günübirliği İzmir gezisini bölmez.)
4. 3'ten az fotoğraflı kümeler "yoldan geçiş" sayılıp elenir; 30 günden uzun kesintisiz kümeler "muhtemelen burada yaşıyorsun" diye memleket önerisine dönüşür; memleketin varsayılan olarak hariç tutulur.
5. Mevcut bir geziyle (±1 gün) çakışan kümeler yeni gezi yerine "mevcut geziye N fotoğraf ekle" olarak önerilir; zaten eklenmiş fotoğraflar tekrar önerilmez.

## Mimari

```
Trip/                     iOS uygulaması (SwiftUI, SwiftData, Swift Charts, PhotoKit)
  App/                    giriş noktası, AppState (tercihler), sekmeler
  Models/                 VisitedRegion · Trip · TripMedia (CloudKit uyumlu şema), demo verisi
  Services/               MapPackStore (harita paketleri + çizim geometrisi), PhotoLibrary (PhotoKit)
  Features/               Map · Trips · Stats · AutoImport · Settings
  DesignSystem/           tema (açık/koyu), ortak bileşenler, Türkçe biçimlendirme/arama
  Resources/MapPacks/     turkey.json, world.json (üretilmiş)
Packages/TripCore/        UI'dan bağımsız saf Swift: geometri, Mercator/Equal Earth projeksiyonları,
                          hit testing, çevrimdışı ters geokodlama, istatistikler, kümeleme algoritması
Tools/geodata/            Natural Earth → sadeleştirilmiş harita paketleri (build.sh + pack.py)
Tools/make_test_photos.swift   simülatör için GPS/tarihli test fotoğrafları
TripUITests/              uçtan uca UI testleri
```

- Harita `Canvas` ile çizilir; geometri bir kez "birim uzaya" projekte edilir, yakınlaştırma/kaydırma yalnızca dönüşümü değiştirir (her zoomda keskin çizgiler). Yakınlaşınca ekran dışında kalan il/ülkeler ve adları hiç çizilmez.
- Fotoğraflar kopyalanmaz: `PHAsset` kimliği + küçük bir önizleme saklanır. Galeriye referans verilemezse (ör. erişim kapalı) küçültülmüş kopya saklanır.
- Yeni harita eklemek = `Tools/geodata` ile yeni bir paket JSON'u üretip `MapPackStore.bundledPackIDs`'e eklemek.

## Geliştirme

Gereksinimler: Xcode 26+ (iOS 18+ hedef), [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
xcodegen generate        # project.yml → Trip.xcodeproj
open Trip.xcodeproj
```

`Trip.xcodeproj` repoda olduğu için XcodeGen olmadan da açılır; dosya ekleyip çıkardıktan sonra `xcodegen generate` çalıştır. Gerçek cihaz için Xcode'da *Signing & Capabilities* altından kendi takımını seç.

### Testler

```bash
# Çekirdek mantık (macOS'ta saniyeler içinde)
cd Packages/TripCore && swift test

# Tüm testler (birim + UI) simülatörde
xcodebuild test -project Trip.xcodeproj -scheme Trip -destination 'platform=iOS Simulator,name=iPhone 18 Pro'
```

Otomatik içe aktarma UI testi için simülatör galerisine test fotoğrafları ekle:

```bash
swift Tools/make_test_photos.swift /tmp/trip-photos
xcrun simctl addmedia booted /tmp/trip-photos/*.jpg
xcrun simctl privacy booted grant photos com.clumsy28.trip
```

### Debug başlatma argümanları

`-seedDemoData` (örnek geziler), `-uiTesting` (bellek içi veri, hazır test profili), `-showWelcome` (hesap oluşturma akışı), `-initialTab map|trips|stats|settings`, `-tripsMode wishlist`, `-appearance dark|light` (simülatör ayarından bağımsız koyu/açık mod), `-initialPack turkey|world`, `-openRegion turkey:TR-35`, `-openTrip`, `-autoImport`, `-mapZoom 3`, `-seedYears 20` (takvim için 20 yıla yayılmış geziler, ortada boş yıllarla), `-reduceMotion` (Hareketi Azalt açıkmış gibi davranır; uygulamanın kendi geçişleri için), `-seedPhotos` (`-seedDemoData` ile: Mardin gezisine üç çizilmiş test fotoğrafı; fotoğraf görüntüleyici galeri olmadan da denenir).

### Ekran ekran gezinti (UX denetimi)

`TripUITests/AuditWalkthrough.swift` uygulamayı gerçek dokunuş ve yazmayla baştan sona gezer, her durumun ekran görüntüsünü alır ve her ekranda Apple'ın erişilebilirlik denetimini çalıştırır. Normal test koşusunda atlanır:

```bash
TEST_RUNNER_TRIP_AUDIT=1 xcodebuild test -project Trip.xcodeproj -scheme Trip \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -only-testing:TripUITests/AuditWalkthrough
# Koyu mod için: TEST_RUNNER_TRIP_AUDIT_ARGS="-appearance dark"
# Büyük yazı için: TEST_RUNNER_TRIP_AUDIT_ARGS="-UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityL"
```

T9 zorlar: Türkçe harfsiz arama, emojili uzun başlık, form ortasında ana ekrana çıkış, Kaydet'e çift dokunma. T10 galeri izni kapalıyken çalışır; önce `xcrun simctl privacy <udid> revoke photos com.clumsy28.trip`, sonra `grant`. T11 ve T12 silinen gezinin açık sayfasını, boş listede açıklamaya dokunmayı, yeniden girişte profil adını, kopyalanmış fotoğraflarda kapak değişimini ve tarama sonuçlarını aşağı çekmeyi dener. T13 hoş geldin akışında memleketi seçip "Fotoğraflarımı tara"ya basar; en büyük yazı boyutunda il seçeneklerine kaydırarak ulaşılabildiğini de kontrol eder.

### Geçiş kontrolü

`TripUITests/MotionWalkthrough.swift` her animasyonlu değişikliği bir kez tetikler ve her adımdan önce `MOTION-MARK|ad|zaman` yazar. Ekran kaydıyla (`xcrun simctl io <udid> recordVideo`) birlikte çalıştırınca kare farklarından her geçişin kaç karede bittiği görülür: tek karede biten değişiklik "zıplıyor" demektir. Normal test koşusunda atlanır:

```bash
TEST_RUNNER_TRIP_MOTION=1 xcodebuild test -project Trip.xcodeproj -scheme Trip \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -only-testing:TripUITests/MotionWalkthrough
# Hareketi Azalt ile: TEST_RUNNER_TRIP_MOTION_ARGS="-reduceMotion"
```

M6 ve M8 simülatörün galerisindeki test fotoğraflarını (`Tools/make_test_photos.swift`) ister. M9 fotoğraf görüntüleyicinin hareketlerini (pinch, çift dokunuş, büyütülmüşken kaydırma, kenarda esneme) `-seedPhotos` ile çizilmiş fotoğraflarda dener, her simülatörde çalışır; M10 haritayı iki pakette de yakınlaştırıp kaydırır.

### Harita verisini yeniden üretmek

```bash
./Tools/geodata/build.sh   # curl + npx mapshaper + python3
```

Dünya haritasında her ada ayrı sadeleştirilir (`-explode` … `-dissolve`), 10.000 km²'den küçük parçalar daha çok nokta tutar. Yoksa Kos ve Sisam gibi adalar kayboluyor, oralarda çekilen fotoğraflar karşı kıyıdaki ile düşüyordu. Leros, Patmos ve Meis 1:50m kaynakta yok: Meis'te çekilen fotoğraf Antalya'ya düşer, Leros ve Patmos'takiler hiçbir yere düşmez.

## Yol haritası

- İlçe haritaları ("İstanbul'un %40'ını gezdin") ve diğer ülkelerin eyalet haritaları
- iCloud senkronu (şema hazır)
- Birden fazla şehri kapsayan geziler, paylaşılabilir harita görselleri, widget

## Veri

Harita sınırları [Natural Earth](https://www.naturalearthdata.com/) verisinden üretilmiştir (public domain).
