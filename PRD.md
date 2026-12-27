# Clipboard | macOS pano geçmişi

**Durum** — Gereksinim taslağı, sürüm 0.1

## Ürün kararları

Kişisel kullanım için yalnızca macOS üzerinde çalışan bir pano yöneticisi. Kullanıcı, başka bir uygulamada yazarken elini klavyeden kaldırmadan daha önce kopyaladığı içeriği bulup yeniden kullanabilmeli.

| Konu | Seçim |
| --- | --- |
| Arayüz | Raycast benzeri, ekranın ortasında açılan minimal arama paneli |
| İçerik | Düz metin, zengin metin, bağlantı, görsel ve dosya |
| Geçmiş | Son 100 kayıt |
| Eşitleme | Metin, bağlantı ve görseller iCloud üzerinden eşitlenir. Dosya kayıtları yalnızca kopyalandıkları Mac’te kalır. |
| Şifreler | Uygulama içinde ayrı ve yerel kasa. Touch ID veya Mac parolasıyla açılır. |
| Maliyet | Ücretli Apple Developer Program üyeliği gerektirmemeli. |

Aşağıdaki kısayollar, süreler, teknik tercihler ve ayrıntılı davranışlar ilk sürüm için öneridir.

## İlk sürüm için önerilen kullanım

1. Uygulama menü çubuğunda çalışır. İlk açılışta hangi verilerin saklanacağını ve nasıl duraklatılacağını açıklar.
2. Kullanıcı bir içerik kopyalar. Yeni kayıt listenin başına gelir. Uygulama yeniden açıldığında geçmiş korunur.
3. `⌘⇧V` paneli açar. İmleç arama alanındadır ve ilk satır seçilidir. Kısayol çakışırsa kullanıcı değiştirebilir.
4. Yazdıkça liste metin, bağlantı adresi veya dosya adına göre süzülür. Satırlarda tür, kısa önizleme ve kopyalama zamanı görünür. Görseller küçük resimle gösterilir.
5. Tek tıklama, `↑` ve `↓` seçimi değiştirir. `↩` veya alt çubuktaki yapıştırma düğmesi paneli kapatır ve önceki uygulamaya önizlemede seçilen metni yapıştırır. Seçim yoksa kaydın tamamı yapıştırılır. Satıra çift tıklamak her zaman o kaydın tamamını yapıştırır. Hedef uygulama değişirse veya otomatik yapıştırma izni yoksa içerik yalnızca panoya alınır ve kullanıcıya `⌘V` önerilir.
6. Her kaydın sağındaki kopyalama simgesi, seçimi değiştirmeden ve paneli kapatmadan kaydın tamamını panoya alır. Simge kısa süreliğine onay işaretine dönüşür. Önizlemede metin seçildiğinde **Seçimi kopyala** veya `⌘C` yalnızca seçilen bölümü düz metin olarak kopyalar. Seçim yoksa `⌘C` kaydın tamamını kopyalar. Alt çubukta yalnızca **Yapıştır** eylemi bulunur. `Esc` panoyu değiştirmeden paneli kapatır.

7. Bağlantı satırlarında kopyalama simgesinin solundaki **↗** doğrudan o satırın HTTP veya HTTPS adresini açar. Seçili bağlantı için sağ paneldeki **Tarayıcıda aç** düğmesi veya `⌘O` aynı işlemi yapar. Pano içeriği korunur. Açılış başarılıysa panel kapanır. Açma başarısız olursa panel açık kalır ve hata mesajı gösterilir.

## Kayıt kuralları

- Tek bir kopyalama işleminin farklı biçimleri tek kayıtta tutulur. Örneğin kalın yazı hem RTF hem düz metin sunuyorsa hedef uygulama uygun biçimi kullanabilir.
- Aynı içerik aynı biçimlerle tekrar kopyalanırsa mevcut kayıt en üste taşınır. Arka plan takibi uygulamanın kendi pano yazımlarını atlar. Çizim modunda `⌘C`, `Enter` ve **Görseli kopyala** aynı PNG’yi sistem panosuna ve geçmişe yazar, ardından paneli kapatır.
- Finder’da birlikte kopyalanan dosyalar tek kayıt sayılır. Erişilemeyen dosya açıkça gösterilir. Geçmişten silme işlemi özgün dosyaya dokunmaz.
- Her Mac’te yerel dosyalar dahil en fazla 100 kayıt tutulur. 101. farklı kayıt eklendiğinde en eski kayıt kaldırılır. Kasa ayrı tutulur ve bu sınıra dahil edilmez.
- Uzak bir kayıt geldiğinde yalnızca geçmiş güncellenir. Sistem panosu ancak kullanıcı bir kayıt seçtiğinde değişir.

## Gizlilik

- Kullanıcı kaydı duraklatabilir ve uygulamaları hariç tutabilir. Takip yeniden başladığında duraklama sırasında kopyalanmış içerik atlanır.
- Kaynak uygulamanın gizli veya geçici olarak işaretlediği içerikler saklanmaz ve eşitlenmez. İşaretlenmemiş parolaların otomatik ayıklanması garanti edilemez.
- Pano erişimi engellenirse uygulama menüde durumu gösterir ve sürekli izin istemez. İçerik, dosya yolu ve önizlemeler tanılama günlüklerine yazılmaz.
- iCloud aktarımı kullanıcı etkinleştirdiğinde başlar. Etkinleştirmeden önce hangi kayıtların aktarılacağı gösterilir. İnternet yokken arama ve yeniden kullanım çalışır.

## Yerel şifre kasası

1. Paneldeki **Kasa** düğmesi veya varsayılan `⌥⇧K` kısayolu kilitli kasa için macOS kimlik doğrulamasını açar. Kullanıcı ayarlardan kısayolu değiştirebilir veya kapatabilir. Touch ID kullanılamıyorsa kullanıcı Mac parolasını sistem penceresine girer. Doğrulama iptal edilirse kasa kilitli kalır.
2. Kullanıcı **Yeni giriş** ile başlık, kullanıcı adı ve şifre ekler. Şifre alanı maskelidir. Yalnızca açıkça kaydedilen girişler kasaya alınır. Kasa, normal pano geçmişini taramaz.
3. Kullanıcı kilidi açtıktan sonra başlık veya kullanıcı adıyla arar, girişleri düzenler ya da onayla siler. Kasa içeriği genel aramada, bildirimlerde, önizlemelerde, geçmiş veritabanında ve iCloud Drive klasöründe yer almaz.
4. Kilidi açılmış kasada her girişin sağındaki **Şifreyi kopyala** simgesi şifreyi yalnızca bu Mac’in panosuna geçici olarak yazar. Kullanıcı hedef alanı seçip `⌘V` ile yapıştırır. Girişe çift tıklamak şifreyi önceki uygulamaya otomatik yapıştırır.
5. Uygulama 15 saniye sonra, ekran kilitlendiğinde veya normal çıkışta yalnızca kendi yazdığı şifre hâlâ panodaysa panoyu temizler. Arada kopyalanmış yeni içeriğe dokunmaz.
6. Panel kapandığında, odak kaybolduğunda, ekran kilitlendiğinde veya 60 saniye işlem yapılmadığında kasa kilitlenir. Geçmişi temizlemek kasayı etkilemez.

**Güvenlik sınırları** — Geçici kopyalama sırasında pano erişimi olan başka bir uygulama şifreyi okuyabilir. Uygulama beklenmedik şekilde kapanırsa zamanlı temizleme çalışmayabilir. Kasaya eklemeden önce başka bir uygulamadan normal metin olarak kopyalanmış şifre geçmişe girmiş olabilir. İlk kayıt ekranı doğrudan yazmayı önerir. Yerel kasanın cihazlar arası kurtarma özelliği yoktur.

## iCloud Drive üzerinden eşitleme

- Kullanıcı her Mac’te aynı Apple hesabına bağlı, paylaşılmayan bir iCloud Drive klasörü seçer. Uygulama yalnızca kendi oluşturduğu kayıtları yönetir. Klasöre erişim kesilirse yerel kullanım devam eder ve menüde durum gösterilir.
- Düz metin, bağlantı, doğrudan kopyalanan görsel ve yerel dosya içermeyen zengin metin eşitlenir. Dosya içeren seçim bütünüyle yerel kalır. Dosya adı, yolu, içeriği, erişim bilgisi ve küçük resmi aktarılmaz. Örneğin Finder’dan kopyalanan PNG dosyası yerel kalır, görüntü düzenleyiciden kopyalanan pikseller eşitlenir.
- Eşitleme klasöründe içerik okunabilir biçimde tutulmamalı. Öneri, ilk Mac’te üretilen rastgele anahtarı diğer Mac’e bir kez elle aktarmak ve her cihazda yerel Anahtar Zinciri’nde tutmak. Anahtar eşitleme klasörüne yazılmaz. Anahtar yoksa mevcut verilerin üzerine yazılmaz.
- Ortak geçmiş en fazla 100 eşitlenebilir kayıt içerir. Yerel dosyalar bir Mac’in listesinde eski bir ortak kaydın yerini aldığında diğer Mac’lerden silme işlemi tetiklenmez. Aynı eski kaydın yeniden içe alınmasını önlemek için o Mac’te zaman ve kayıt kimliği saklanır.
- Kullanıcının sildiği ortak kayıt diğer Mac’lerden de kaldırılır. **Geçmişi temizle** onayı, bu Mac’teki dosya kayıtları ile tüm eşitlenen kayıtların silineceğini belirtir. Diğer Mac’lerin yerel dosya kayıtları korunur. Çevrimdışı değişiklikler bağlantı gelince birleştirilir. Eşitleme anlık olmayabilir.

## Önerilen teknik mimari

| Bileşen | Görev |
| --- | --- |
| Swift, SwiftUI ve AppKit | Menü çubuğu, ayarlar, ortalanmış panel, klavye odağı ve önceki uygulamaya dönüş |
| NSPasteboard | Değişiklikleri izleme, gizli ve geçici türleri eleme, biçimleri koruma ve uygulamanın kendi yazımlarını atlama |
| Yerel SQLite ve uygulama veri dizini | Geçmişi ve görselleri saklama, süreklilik ve kayıt sınırı. SQLite dosyası iCloud Drive’a konmaz. |
| Foundation ve CryptoKit | Seçilen klasörde her ortak kaydı ayrı, kimliği doğrulanmış şifreli dosya olarak yazma. Silme bilgisini ve çevrimdışı değişiklikleri birleştirme |
| Security ve LocalAuthentication | Kasa verisini yerel Anahtar Zinciri’nde tutma, kullanıcı varlığını doğrulama ve eşitlemeyi kapalı tutma |

Kasa için ilk teknik deneme, ücretsiz imzalanmış uygulamada Anahtar Zinciri erişim denetimini gerçek Mac üzerinde sınamalı. Uygulamayı yeniden derledikten sonra kilit açma ve eski kayda erişim de doğrulanmalı. Gerekli imzalama profili sağlanamazsa kasa kapalı kalmalı. Şifreler düz metne veya korumasız bir depoya taşınmamalı.

## İlk sürümün kabul testleri

| Senaryo | Beklenen sonuç |
| --- | --- |
| Beş içerik türünü kopyala, uygulamayı kapatıp aç | Tüm kayıtlar bulunur ve desteklenen biçimlerle yeniden kullanılır. |
| 101 farklı kayıt ekle, ardından en yeni kaydı tekrar kopyala | Listede 100 kayıt vardır. İlk kayıt ve tekrarlar görünmez. |
| İki Mac’te çevrimdışı kayıt ekle, bir ortak kaydı sil, yeniden bağlan | Yeni ortak kayıtlar görünür, silinen kayıt geri gelmez ve panolar değişmez. |
| Finder’dan bir görsel dosyası, ardından düzenleyiciden aynı görselin içeriğini kopyala | Diğer Mac’e yalnızca görsel içeriği ulaşır. |
| Kimlik doğrulamayı iptal et, ardından kasayı açıp ekranı kilitle | İki durumda da yeniden doğrulama olmadan girişler okunamaz. |
| Test şifresini kopyala ve 15 saniye bekle | Pano temizlenir. Geçmişte, günlüklerde ve eşitleme verisinde kasa kaydı bulunmaz. |
| Şifreyi kopyaladıktan sonra normal metin kopyala | Zamanlayıcı yeni metni silmez. |
| Geçmişi temizle ve uygulamayı yeniden aç | Kasa girişleri ve özgün dosyalar korunur. |

## Ekran görüntüsü alma

`⌥⇧G` Pano panelini gizler ve macOS alan seçimini başlatır. Kullanıcı sürüklemeyi bitirdiğinde seçilen alan doğrudan **Çizim** modunda açılır. Seçim sırasında `Esc` işlemi iptal eder. Görüntü, kullanıcı kopyalayana veya geçmişe kaydedene kadar geçicidir. Bu kısayol, geçmişteki görseli düzenleyen `⌘⇧G` kısayolundan bağımsızdır.

`⌥⇧T` ile seçilen alandaki metin cihazda tanınır ve düzenleyici açılmadan düz metin olarak panoya kopyalanır. Pano geçmişine kayıt eklenmez. Seçim iptal edilirse, metin bulunamazsa veya okuma sırasında kullanıcı başka bir şey kopyalarsa pano korunur.

Çizim alanı mümkün olduğunca seçimin ekrandaki konumunu ve boyutunu korur. Panel, küçük seçimlerde araçlara yer açar ve ekran kenarlarında görünür alana kayar. Büyük seçimlerde panelin genişliği ve yüksekliği kullanılabilir ekran boyutlarının %90’ını aşmaz. Önizleme orantılı küçülür ve çıktı özgün piksel çözünürlüğünü korur.

## Görsellerde metin tanıma

Apple Vision, pano geçmişindeki mevcut ve yeni görselleri Türkçe ve İngilizce olarak yerel cihazda tarar. Arama sonuçlarında eşleşen satır görünür. Kullanıcı **Görsel** sekmesinde Canlı Metin ile veya **Metin** sekmesinde tanınan yazıdan bir bölüm seçebilir. **Seçimi kopyala** ve ⌘C yalnızca seçilen kısmı kopyalar. Seçim yoksa **Metni kopyala** tüm yazıyı, ⌘C görseli kopyalar. Satırdaki simge her zaman özgün görseli kopyalar. Tanınan metin yalnızca yerel geçmişte tutulur.

Geniş önizlemede kullanıcı özgün görseli pencereye sığan boyutun 8 katına kadar büyütebilir. Yakınlaştırma ve kaydırma sırasında metin seçimi korunur. Esc ile önceki panel boyutuna ve aynı kayda dönülür.

İlk sürümün dışında kalanlar arasında tarayıcı eklentisi, otomatik form doldurma, şifre eşitleme ve sabitlenmiş kayıtlar bulunur.

## Teknik dayanaklar

- Apple’ın [CloudKit kurulum koşulları](https://developer.apple.com/documentation/cloudkit/enabling-cloudkit-in-your-app) nedeniyle kişisel sürümde [iCloud Drive](https://support.apple.com/tr-tr/118443) ve [kullanıcının seçtiği klasöre erişim](https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox) öneriliyor.
- [Mac Anahtar Zinciri ve imzalama profilleri](https://developer.apple.com/documentation/technotes/tn3137-on-mac-keychains) ile [kullanıcı doğrulaması](https://developer.apple.com/documentation/security/secaccesscontrolcreateflags/userpresence) kasa denemesinin temelini oluşturur.
- [Pano erişimi](https://developer.apple.com/documentation/appkit/nspasteboard) ve [currentHostOnly](https://developer.apple.com/documentation/appkit/nspasteboard/contentsoptions/currenthostonly) geçici kopyalama davranışını belirler.
