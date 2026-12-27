# Pano

Kişisel kullanım için macOS 14 ve üzerinde çalışan bir menü çubuğu uygulaması. SwiftUI, AppKit, SQLite, CryptoKit ve Security kullanır. Üçüncü taraf bağımlılığı yoktur.

## Çalıştırma

Proje dizininde Pano.app dosyasını aç veya Terminal’de aşağıdaki komutu çalıştır.

```sh
make run
```

Derleme için macOS 15.4 veya daha yeni bir SDK içeren Xcode Command Line Tools gerekir. Paket bu Mac’in işlemci mimarisi için üretilir. Dağıtım amacıyla noter onayından geçirilmez. Yeni derlemeyi kurmadan önce menü çubuğundan eski sürümden çık.

## Güncellemelerde izinleri koruma

Bu Mac’te derlemeler giriş Anahtar Zinciri’ndeki **Pano Local Code Signing** kimliğini kullanır. Proje kökündeki `.signing-identity` yalnızca sertifikanın parmak izini içerir ve Git’e eklenmez. Özel anahtar proje içinde bulunmaz. Sertifika 18 Aralık 2036’ya kadar geçerlidir. Uygulama kimliği `local.sametdemir.Pano` ve imzalama sertifikası sabit kalmalı.

Normal güncellemeler için `make run` yeterlidir. İmzalama başarısız olursa derleme geçici imzaya dönmez ve çalışan paket değiştirilmez. Farklı bir Mac’te derlemek için o cihazda mevcut bir kod imzalama kimliğini `SIGN_IDENTITY` ile belirtebilirsin. Yeni sertifikaya geçişte izinleri yeniden vermen gerekebilir.

İzin durumunu kayıt başlatmadan ve yeni izin istemeden proje dizininden kontrol edebilirsin.

```sh
mkdir -p .build
: > .build/permissions.txt
open -g -n -W --stdout "$PWD/.build/permissions.txt" "$PWD/Pano.app" --args --check-paste-access
cat .build/permissions.txt
```

Otomatik yapıştırma için beklenen çıktı `Accessibility=true PostEvent=true`. Bu kontrol yalnızca macOS izinlerini okur. Başka bir uygulamaya tuş göndermez.

21 Aralık 2026’da bu Mac’te yapılan güncelleme testinde önce `-Onone` derlemesine izin verildi. Uygulama kapatıldı ve aynı konuma `-O` derlemesi kuruldu. Kod özetleri farklıydı (`4f8b6129` ve `3d290f1b` ile başlıyor). İki sürüm de aynı sertifika ve paket kimliğini kullandı. İki izin de ikinci derlemede tekrar onay gerektirmeden açık kaldı.

## Panel kapanıyor ama yapıştırmıyorsa

Panelde turuncu izin uyarısı varsa tıkla. Sistem Ayarları → Gizlilik ve Güvenlik → Erişilebilirlik bölümünde Pano’yu etkinleştir. İzin açık görünmesine rağmen uyarı sürüyorsa listeden eski Pano kaydını kaldır, bu proje içindeki Pano.app’i yeniden ekle ve etkinleştir. Paneli hedef metin alanındayken yeniden açıp dene.

## Kullanım

- İlk açılışta kaydı başlat. Menü çubuğundaki pano simgesiyle kaydı duraklat, sürdür veya uygulamadan çık.
- Ayarlar’daki **Oturum açıldığında Pano’yu başlat** anahtarı bu Mac’teki kullanıcı hesabının giriş öğesini yönetir. Açıkken Pano sonraki oturumda menü çubuğunda başlar. Uygulamadan çıkmak bu tercihi değiştirmez.
- ⌘⇧V paneli açar. Ayarlardan ⌘⌥V veya ⌃⌥V de seçebilirsin. Aramak için yaz, ↑ ve ↓ ile seçim yap, Esc ile kapat.
- ⌘⇧G seçili görseli doğrudan **Çizim** modunda açar. Panel kapalıysa veya seçili kayıt görsel değilse geçmişteki en yeni görseli açar. Ayarlar’daki **Görsel düzenleme kısayolu** ile ⌘⌥G veya ⌃⌥G seçebilir ya da kısayolu kapatabilirsin.
- ⌥⇧G ile ekranda istediğin alanı sürükleyerek seç. Fareyi bıraktığında görüntü seçtiğin yerde **Çizim** modunda açılır. Panel, araçlar ekrana sığacak şekilde boyutunu ve konumunu ayarlar. Seçimi Esc ile iptal edebilirsin. Görüntü, kopyalayana veya kaydedene kadar geçicidir. Kısayolu Ayarlar’daki **Ekran görüntüsü kısayolu** bölümünden kapatabilirsin.
- ⌥⇧T ile bir alan seç. Pano, görüntüdeki metni cihazda okuyup doğrudan panoya kopyalar. ⌘V ile yapıştırabilirsin. Esc ile iptal edersen veya metin bulunamazsa pano değişmez. Ayarlar’da **Ekrandan metin kopyala** için ⌃⌥T seçebilir ya da kısayolu kapatabilirsin.
- ⌥⇧K varsayılan olarak kasayı açar ve kilitliyse Touch ID veya Mac parolasıyla doğrulamayı başlatır. Ayarlar’daki **Kasa kısayolu** ile ⌘⇧K, ⌘⌥K veya ⌃⌥K seçebilir ya da kısayolu kapatabilirsin.
- Önizlemede metin seçip Enter’a bas veya **Seçimi yapıştır** düğmesine tıkla. Panel kapanır ve seçtiğin bölüm önceki uygulamaya düz metin olarak yapıştırılır. Metin seçili değilse Enter kaydın tamamını yapıştırır. Satıra çift tıklamak her zaman o kaydın tamamını yapıştırır.
- macOS Erişilebilirlik izni yoksa ilk otomatik yapıştırma denemesinde izin istenir. İzin verene kadar hedefte ⌘V kullan.
- Sağdaki önizlemede metnin veya bağlantının istediğin bölümünü sürükleyerek seç. **Seçimi kopyala** ya da ⌘C ile yalnızca o bölümü düz metin olarak kopyala. Seçim yoksa ⌘C kaydın tamamını kopyalar.
- Bağlantı satırında kopyalama simgesinin solundaki **↗** ile o adresi doğrudan açabilirsin. Seçili bağlantıyı açmak için sağ paneldeki **Tarayıcıda aç** düğmesini veya ⌘O kısayolunu da kullanabilirsin. Adres açıldığında panel kapanır, pano içeriği korunur.
- Kaydın sağındaki simge, önizlemedeki seçimi değiştirmeden kaydın tamamını özgün biçimleriyle kopyalar. Panel açık kalır. Kasadaki girişe çift tıklamak şifreyi önceki uygulamaya yapıştırır.
- Sağ tıkla tek kaydı sil. Ayarlardan geçmişi temizle veya uygulamaları hariç tut. Eşitleme açıkken silme işlemleri ortak geçmişe de yansır.
- Pano erişimi engellenirse Sistem Ayarları’nda uygulamanın diğer uygulamalardan yapıştırma iznini kontrol et. Sürekli kayıt için izin verilmeli.

## Görsellerde metin arama

Pano, geçmişteki ve yeni görselleri Apple Vision ile bu Mac’te arka planda tarar. Türkçe ve İngilizce metinler normal arama alanından bulunabilir. Eşleşen satır görselin adının altında görünür. İlk tarama bitene kadar sonuçlar aşamalı olarak gelir.

Excel’den kopyaladığın hücrelerin hem metni hem de görseli varsa Pano **Metin** sekmesini açar. **Metni kopyala** özgün hücre değerlerini satır ve sütun ayrımlarıyla birlikte kopyalar. **Görsel** sekmesinden tablo görüntüsüne geçebilirsin. Yalnızca görüntü içeren kayıtlarda metni tanımak için OCR kullanılır.

**Görsel** sekmesinde çapraz ok simgesine tıklayarak önizlemeyi büyüt. **Metin seç** ile özgün görselde istediğin yazının üzerinde sürükle ve **⌘C** veya **Seçimi kopyala** ile seçtiğin kısmı al. **Metni göster** ile tanınan metni düz yazı olarak da seçebilirsin. **Çizim** moduna döndüğünde işaretlemelerin korunur. Görsele yeni yazı koymak için **Yazı ekle** aracını kullan.

**Çizim** modunda **⌘Z** son düzenlemeyi geri alır, **⇧⌘Z** geri aldığın düzenlemeyi yineler. **⌘C**, **Enter** veya **Görseli kopyala** ile görselin son hâli hem sistem panosuna kopyalanır hem de Pano geçmişine kaydedilir. Ardından pencere kapanır. Arka planda kayıt duraklatılmışken de bu işlem çalışır. **Geçmişe kaydet** ise sistem panosunu değiştirmeden düzenlemeyi kaydeder.

**Metin seç** modunda büyüteç düğmeleri, ⌘+ ve ⌘− veya izleme dörtgeninde iki parmakla açma ve kıstırma hareketiyle yakınlaştırmayı ayarla. **Sığdır** veya ⌘0 görselin tamamını gösterir. **Geri** veya Esc ile aynı kayda dönersin.

Seçim yokken **Metni kopyala** tüm yazıyı düz metin olarak panoya alır. Bu durumda **⌘C** genişletilmiş **Metin seç** modunda tüm yazıyı, küçük önizlemede görseli kopyalar. Satırdaki simge her zaman özgün görseli kopyalar. Tarama hatası durumunda **Tekrar tara** düğmesini kullan.

Tanınan metin görselle birlikte yerel geçmişten silinir. Bu arama verisi iCloud dosyasına eklenmez. Eşitlenen görselleri her Mac kendisi tarar. Finder’dan dosya olarak kopyalanan görsellerin içeriği taranmaz.

## Veri ve gizlilik

- En fazla 100 kayıt yerel kullanıcı dizininde, ~/Library/Application Support/local.sametdemir.Pano/history.sqlite içinde tutulur. Normal geçmiş veritabanı ayrıca şifrelenmez. Finder kayıtları yerel dosya URL’leridir. Özgün dosya taşınırsa veya silinirse erişilemeyebilir.
- Pano yaklaşık 450 ms aralıklarla izlenir. Çok hızlı ardışık kopyalamalarda ara kayıtlar atlanabilir. Kaynak uygulama aktif pencereden tahmin edilir. Gizli olarak işaretlenmeyen hassas metinler geçmişe girebilir. Hassas içerik kopyalamadan önce kaydı duraklat.
- Kasa, macOS kullanıcı doğrulamasıyla açılır. İçerik Secure Enclave anahtarına bağlı olarak şifrelenir ve yerel giriş Anahtar Zinciri’nde tutulur. Cihazlar arası kurtarma yoktur. Gerçek şifrelerini taşımadan önce örnek girişle kilitleme, yeniden açma ve yeniden derleme sonrası erişimi dene. Mevcut şifre yedeğini koru.
- Şifre kopyalandığında bu Mac’in panosuna gizli olarak işaretlenerek yazılır. Pano erişimi olan diğer uygulamalar okuyabilir. Uygulama çalışırken 15 saniye sonra yalnızca aynı içerik hâlâ panodaysa temizlenir. Beklenmedik kapanışta zamanlı temizleme gerçekleşmeyebilir.
- Kasa ve ayarlar birbirinden ayrıdır. Ayarlar ve kasa düzenleyicisi açıkken yeni pano kaydı alınmaz. Kasa panelden ayrılınca, oturum kilitlenince veya 60 saniye hareketsizlikte kilitlenir.

## İsteğe bağlı eşitleme

İlk Mac’te iCloud Drive içinde boş ve paylaşılmayan bir klasör seç. Üretilen anahtarı güvenli bir yerde sakla. Aktarılacak kayıtları inceleyip eşitlemeyi etkinleştir. Diğer Mac’te klasörün tamamen indirilmesini bekle, aynı klasörü seçip anahtarı gir. Uygulama yerel klasör de kabul eder. Klasörün iCloud tarafından eşitlendiğini Finder’dan doğrula.

Kayıtlar ve silme işaretleri ayrı ayrı AES-GCM ile şifrelenir. Anahtar yerel Anahtar Zinciri’nde saklanır. Dosya kayıtları ve kasa aktarılmaz. Silinen kayıtların geri gelmesini önlemek için küçük kimlik işaretleri saklanır. Eşitlemeyi kapatmak klasörün içeriğini silmez. Uygulama yaklaşık 12 saniyede bir klasörü denetler, cihazlar arası teslim süresi iCloud’a bağlıdır.

## Test

```sh
make test
```

Testler geçici iki veritabanı, yerel bir test klasörü ve özel bir macOS panosu kullanır. Grafik oturumu olmadan yalnızca depolama testleri için aşağıdaki komutları çalıştır.

```sh
make .build/checks
.build/checks --storage-only
```

Gerçek Touch ID veya Mac parolasıyla kasa erişimi, yeniden imzalama sonrası kalıcılık, Erişilebilirlik izniyle başka uygulamaya yapıştırma ve iki fiziksel Mac arasında iCloud aktarımı ayrıca doğrulanmalıdır.
