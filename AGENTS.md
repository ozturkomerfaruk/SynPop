# AGENTS.md — SynPop Geliştirme ve Ajan Kuralları

Bu dosya, **SynPop** deposunda çalışan tüm yapay zeka ajanları ve geliştiriciler için bağlayıcı çalışma kurallarını tanımlar.

---

## 1. Zorunlu Kural: `PRODUCT.md` Senkronizasyonu

> **KESİN KURAL:** Kodla ilgili herhangi bir değişiklik yapılacağı zaman **`PRODUCT.md` de mutlaka güncellenecektir.**

Bu kural **istisnasız** geçerlidir. Yeni özellik ekleme, mevcut davranışı değiştirme, hata düzeltme, refactoring, mimari güncelleme, performans/termal optimizasyonu, tasarım/renk token değişikliği, `synonyms.csv` veri seti güncellemesi, yeni dosya ekleme/silme, sabit veya zamanlama değeri değiştirme ya da kalıcılık (`UserDefaults`) şeması değiştirme gibi **kod tabanını veya uygulama davranışını etkileyen her işlemde**, değişiklik tamamlanmadan önce `PRODUCT.md` eşzamanlı olarak güncellenmelidir.

### Değişiklik → `PRODUCT.md` Güncelleme Haritası

| Yapılan Değişiklik | `PRODUCT.md` İçinde Güncellenecek Bölümler |
|---|---|
| Oyun mekaniği, etap/faz akışı, puanlama, yıldız eşikleri, zamanlayıcı sabitleri (`LevelSessionModel`, `EtapPhase`, `GameMode`) | Bölüm 2 (Kullanıcı Yolculuğu), Bölüm 5.4 (FSM ve Sabitler Tablosu) |
| Yeni/silinen/yeniden adlandırılan `.swift` dosyası veya büyük sorumluluk değişikliği | Bölüm 5.2 (Mimari Şema), Bölüm 7 (Kod Tabanı Envanteri ve toplam dosya/satır sayıları) |
| `SynPop/synonyms.csv` / `SynPop/daily_synonyms.csv` ekleme/düzenleme veya `WordLibrary` / `SynonymTerm` ayrıştırma değişikliği | Bölüm 2.1 (Üst kelime sayacı), Bölüm 2.3 (Bölüm/Etap dağılım örnekleri), Bölüm 3 (Veri Seti İstatistikleri, Bölüm/Etap/Adım Hesapları), Bölüm 6.1 (Çakışma Grafı), Bölüm 8.2–8.3 (Karmaşıklık tablosu pratik maliyet rakamları) |
| Renkler, temalar, ikonlar, tipografi, animasyonlar, erişilebilirlik (`ForestColor`, `LevelTheme`, `Assets.xcassets`, `AppAppearance`) | Bölüm 4 (Tasarım Sistemi, Renk/Tema Tabloları, Erişilebilirlik) |
| Dağınık tahta yerleşimi veya özel layout değişikliği (`ScatteredPlacementEngine`, `MatchBoardView`, `WordFlowLayout`) | Bölüm 6.2 (Yerleştirme Motoru), Bölüm 8 (Performans ve Karmaşıklık) |
| Cihaz içi AI asistan, prompt, hata kurtarma, termal limit, çeviri yedeği (`WordAssistantModel`, `WordAssistantView`) | Bölüm 2.5 (Kelime Asistanı), Bölüm 5.4 (Sabitler), Bölüm 6.3 (AI Motoru), Bölüm 8.1 (Termal/Bellek) |
| Telaffuz / ses oturumu değişikliği (`WordSpeaker`) | Bölüm 2.6 (Telaffuz), Bölüm 8.1 (Tembel Ses Motoru) |
| `UserDefaults` anahtarları veya `Codable` modeller (`ProgressStore`, `LevelRecord`, `LevelCheckpoint`) | Bölüm 5.5 (Kalıcılık Şeması) |
| Performans iyileştirmesi, yeni darboğaz keşfi veya teknik borcun giderilmesi | Bölüm 8 (Performans Analizi), Bölüm 9 (Teknik Borç ve Bilinen Sınırlar) |
| `SynPop.xcodeproj/project.xcproj` ayar, hedef veya test hedefi değişikliği | Bölüm 1.1 (Genel Bakış), Bölüm 5.1 (Proje Yapılandırması), Bölüm 9 (Test Durumu) |

**Görev Tamamlama Şartı:** `PRODUCT.md` kodla birebir uyumlu hale getirilmeden hiçbir kod değişikliği "tamamlandı" sayılmaz.

---

## 2. Proje Yapısı ve Derleme Kuralları

- **Bağlam Kaynağı:** Herhangi bir değişikliğe başlamadan önce ilgili bölümleri anlamak için [`PRODUCT.md`](PRODUCT.md) dosyasını oku.
- **Sıfır Üçüncü Parti Bağımlılık:** Yalnızca yerleşik Apple çerçeveleri (`SwiftUI`, `Observation`, `Foundation`, `CoreGraphics`, `AVFoundation`, `FoundationModels`, `Translation`) kullanılır. Kullanıcı açıkça istemedikçe harici SPM paketi ekleme.
- **Klasör Senkronizasyonlu Xcode Projesi:** Proje modern JSON formatındaki `SynPop.xcodeproj/project.xcproj` dosyasını kullanır (`SynPop/` klasörü doğrudan hedefe bağlıdır).
  - Yeni `.swift` veya kaynak dosyalarını uygun alt klasöre ekle (`SynPop/Models/`, `SynPop/Views/`, `SynPop/Views/Layout/`, `SynPop/Views/Components/`).
  - Zorunlu derleme ayarı gerekmedikçe `project.xcproj` dosyasını elle kurcalama.
- **Derleme Ayarlarına Uyum:**
  - `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` aktiftir. Varsayılan olarak her şey `@MainActor` üzerindedir; yalnızca saf hesaplama/yerleştirme tipleri (`ScatteredPlacementEngine`, `ScatteredTileItem`), arka plan sorguları (`readAvailabilitySnapshot`) ve sistem delegate köprüleri (`AVSpeechSynthesizerDelegate`) açıkça `nonisolated` işaretlenmelidir.
  - `SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY = YES` aktiftir. Her dosyada kullanılan modüller (`Foundation`, `SwiftUI`, `Observation`, `CoreGraphics`, `AVFoundation`, `FoundationModels`, `Translation`) açıkça `import` edilmelidir.
  - `GENERATE_INFOPLIST_FILE = YES` kullanıldığı için ayrı bir `Info.plist` oluşturma; gerekli Info.plist anahtarlarını `project.xcproj` build settings üzerinden yönet.
- **Gerçek Cihazda Build Alma Kuralı (Doğrudan Komut / Varsayılan Davranış):**
  - Kullanıcı **`"build al bırak"`**, *"gerçek cihazda build al"* veya *"telefonda build al"* dediğinde bunu **doğrudan çalıştırılacak emir/komut** olarak algıla ve ek onay beklemeden uygula (varsayılan fiziksel cihaz: **Omer Faruk Ozturk**, `xcrun devicectl list devices --timeout 5` ile doğrulanır):
    1. Uygulamayı `xcodebuild -project SynPop.xcodeproj -scheme SynPop -configuration Debug -destination 'id=<UDID>' -allowProvisioningUpdates build` ile derle ve `xcrun devicectl device install app --device <UDID> "<SynPop.app>"` ile cihaza yükle.
    2. Uygulamayı `xcrun devicectl device process launch --device <UDID> --terminate-existing "<BUNDLE_ID>"` ile bir kez aç; Splash ekranının geçmesi için **yaklaşık 2 saniye bekle**, ardından çalışan sürecin PID'sini (çıktıda yoksa `xcrun devicectl device info processes --device <UDID>` ile) bulup `xcrun devicectl device process terminate --device <UDID> --pid <PID>` ile cihazda sonlandır.
    3. Uygulamayı telefonda açık veya debugger/build oturumuna bağlı bırakma; `SynPop` sürecinin sonlandığını doğrulayıp kullanıcıya kısaca bildir.

---

## 3. Mimari ve Kod Standartları

- **Durum Sahipliği ve Veri Akışı:**
  - Uygulama genelindeki depolar (`WordLibrary`, `ProgressStore`) `SynPopApp` içinde, oturumlar arası korunan `WordAssistantModel` `ContentView` içinde, tek oyunluk durumlar (`LevelSessionModel`, `WordSpeaker`) ise `LevelPlayView` içinde `@State` ile tutulur.
  - Global singleton kullanma; bağımlılıkları initializer üzerinden açıkça enjekte et (`init(groups:)`, `init(previewRecords:)`, `thermalStateProvider` gibi test edilebilir imzaları koru).
  - Alt görünümler üst katmanla closure callback'leri üzerinden haberleşir.
- **Görünüm ve Tasarım Disiplini:**
  - Kullanıcı arayüzündeki tüm metinler ve VoiceOver etiketleri **Türkçe**, hedef kelime seti **İngilizce** olmalıdır.
  - Sabit hex/RGB renkler yerine `ForestColor` tokenlarını ve `LevelTheme` renklerini kullan; hem **Gündüz (Light)** hem **Gece (Dark)** modunda kontrastı koru.
  - Sayısal sayaç ve metriklerde `.monospacedDigit()` kullan.
  - Her yeni hareketli/sarsılmalı/parçacıklı görsel efektte `@Environment(\.accessibilityReduceMotion)` kontrolü uygula.
- **Kelime Asistanı Spoyler Yasağı:**
  - `WordAssistantModel` sistem talimatlarında ve prompt üretiminde **İngilizce eş anlamlı kelime verilmemesi** kuralını kesinlikle koru.
  - Eşleştirme fazında asistan bağlamına gönderilen `visibleTerms` listesini alfabetik sıralamaya devam et (eş anlamlı çiftlerin yan yana dizilmesini engellemek için).
  - Apple Intelligence kullanılamadığında veya hata verdiğinde Apple `Translation` (`.translationPresentation`) çevrimdışı yedeğini bozma.
- **Kalıcılık (Persistence) Uyumluluğu:**
  - `ProgressStore` (`"SynPop.LevelProgress.v3"`, `"SynPop.LevelCheckpoints.v1"`, `"SynPop.DailyDeckSignature.v1"`) ve `@AppStorage("SynPop.AppAppearance")` anahtarlarında geriye dönük uyumluluğu bozma.
  - `Codable` modellerde (`LevelRecord`, `LevelCheckpoint`, `SynonymTerm`) kırıcı şema değişikliği gerekiyorsa depolama anahtarı sürümünü artır veya güvenli varsayılan/migrasyon ekle.

---

## 4. Kelime Ekleme, Güncelleme ve CSV Kuralları (Otomatik İş Akışı)

> **OTOMATİK TETİKLEYİCİ (VARSAYILAN DAVRANIŞ):** Kullanıcı yeni İngilizce kelimeler (tekil kelimeler veya eş anlamlı çiftler/gruplar) gönderdiğinde — *"mevcut daily'nin üzerine ekle"*, *"her iki CSV'yi de gruptaki kelime sayısına göre büyükten küçüğe sırala"*, *"normal bölümlere de ekle"*, *"yakın anlamlıları birleştir"*, *"tek kelimeyse uygun gruba ekle, yoksa en yakın tek eş anlamlısıyla eşle"*, *"typo ve anlam düzelt"*, *"fiillerde birinci hâl"*, *"gerçek çok anlamlılara parantez ipucu ekle"*, *"AGENTS.md'yi oku"*, *"PRODUCT.md'yi güncelle"* veya *"push'la"* gibi açıklamaları **tekrar etmese bile** (yalnızca ham kelime listesini yapıştırsa bile) — aksi açıkça belirtilmedikçe aşağıdaki tüm iş akışı **otomatik ve eksiksiz** yürütülür. **ÖNEMLİ:** Kullanıcı açıkça *"daily'i boşalt"*, *"daily'i sil"* veya *"daily'i sıfırla"* demedikçe `daily_synonyms.csv` **asla** silinmez/sıfırlanmaz; yeni kelimeler mevcut `daily_synonyms.csv`'nin üzerine biriktirilerek eklenir.

1. **Zorunlu Otomatik Ön Okuma:**
   - Hiçbir CSV veya doküman düzenlemesine başlamadan önce şu dosya ve bölümler otomatik okunur:
     - `AGENTS.md` (Bölüm 1 ve Bölüm 4)
     - `PRODUCT.md` (Bölüm 2.1, Bölüm 2.3, Bölüm 3, Bölüm 6.1 ve Bölüm 8.2–8.3)
     - `SynPop/synonyms.csv` (mevcut ana havuz) ve `SynPop/daily_synonyms.csv` (mevcut günlük deste)
2. **YDS/YÖKDİL Yakın Anlamlı Kelime Ailesi (Genel Şablon), Temel Dil Denetimi ve Fiillerde 1. Hâl (V1) Kuralı:**
   - **Ana Odak (Genel Anlam Şablonu & Yakın Anlamlı Gruplama):** Ana amaç, öğrencinin zihninde her YDS/YÖKDİL kelimesi için güçlü bir **genel anlam şablonu** oluşturmaktır. Aynı sözcük türüne (POS) ve aynı çekirdek anlam alanına sahip **yakın anlamlı kelimeler**, her cümlede %100 birebir yer değiştirmek zorunda olmadan doğal çoklu ailelerde birleştirilir (ör. `exceed,surpass,outstrip,go beyond,outdo,outperform,outweigh`; `foster,nurture,encourage,promote,stimulate,spur (progress)`; `adequate,sufficient,satisfactory`; `prevalent,widespread,rampant,uncontrolled (spread)`; `praise,commend,acclaim,rave about`; `engender,give rise to,induce,bring about,spark (a crisis),trigger (a reaction)`). Küçük nüans veya derece farkları yüzünden aynı anlam ailesindeki kelimeler yapay ikili satırlara bölünmez.
   - **Korunan Temel Sınırlar (Gerçek Hata Koruması):** Yakın anlamlı gruplama esnek tutulurken şu açık dil hataları yine düzeltilir:
     - *Ters yönlü / zıt yapı tuzakları:* `constitute` (parçalar → bütünü oluşturur: `make up (a whole)`) ≠ `comprise` (bütün → parçaları içerir: `consist of`, `be composed of`).
     - *Sözcük türü (POS) ve temel yapı uyumu:* Fiiller fiillerle, isimler isimlerle, sıfatlar sıfatlarla, zarflar zarflarla gruplanır (`respiratory` sıfat ≠ `breathing` isim → `respiration,breathing`); eksik edat/kalıplar (`culminate into` → `culminate in`, `rave` → `rave about`, `impose on,force upon`), gereksiz artikeller (`an influx` → `influx`) ve false friend/yanlış deyimler (`be strapped with` → `be saddled with`) düzeltilir. İngilizcede birebir sözcüksel eş anlamlısı bulunmayan somut/özel terimlerde uzun cümle yazılmaz; en fazla 2–3 kelimelik kısa tamlama (`horizon,earth-sky line`, `palm (body),inner hand`, `linen,flax fabric`, `insecticide,bug killer`) kullanılır.
   - **Fiillerde Birinci Hâl (V1 / Yalın Hâl):** Tüm fiiller ve deyimsel fiiller (*phrasal verbs*) istisnasız **birinci (yalın/infinitive) hâlde** kaydedilir (ör. `fostered` → `foster`, `eliminating` → `eliminate`, `embracing` → `embrace`, `praised` → `praise`, `morphed into` → `morph into`). Yerleşik sıfat olmayan çıplak V2/V3 fiil biçimleri kullanılmaz; edilgen/kalıp fiil ifadelerinde (`be composed of`, `be correlated with`, `be dotted with`, `be saddled with`, `be engulfed in`) yardımcı fiil olan `be` yalın hâlde (`be + V3`) tutulur.
   - **Yazım, Biçim ve Tür İşaretleri (`-v`) Düzeltme:** Yazım hatası (ör. `dange` → `danger`, `pletiful` → `plentiful`, `subsidise` → Amerikan İngilizcesi `subsidize`), eksik ayırıcı, gereksiz büyük harf/boşluk veya sözcük türü kayması düzeltilir. Kullanıcı hem isim hem fiil anlamı olabilen bir kelimenin yanına `-v` veya `(v)` (ya da `-n`, `-adj`, `-adv`) koyarsa bu ek **CSV'ye kaydedilmeden temizlenir**, ancak özellikle ilgili sözcük türünün (ör. `-v` ise **fiil** anlamının V1 hâli ve fiil eş anlamlılarının) seçileceği açık talimat olarak uygulanır; gerekirse parantez ipucuyla fiil anlamı netleştirilir. Tüm düzeltmeler kullanıcıya açıkça bildirilir.
   - **Tek Terimli (Eş Anlamsız) Girdi Kuralı:** Kullanıcı virgül/tire/noktalı virgül ile eş anlamlı vermeden satırda yalnızca **tek bir kelime veya ifade** verdiğinde (ya da karşısını `?` ile boş bıraktığında):
     1. Önce yazımı, V1 fiil biçimi ve varsa `-v`/`-n`/`-adj`/`-adv` tür işareti uygulanır.
     2. Mevcut `SynPop/synonyms.csv` havuzu (ve aynı oturumda gelen diğer satırlar) taranır: aynı sözcük türü ve aynı yakın anlam ailesine uyan **mevcut bir grup varsa**, kelime ekstra yeni eş anlamlı üretilmeden **doğrudan o mevcut gruba eklenir** (birleşmiş kanonik grup hem `synonyms.csv`'de güncellenir hem `daily_synonyms.csv`'ye yazılır; zaten aynı grupta varsa mükerrer açılmadan mevcut grup `daily_synonyms.csv`'ye alınır).
     3. Mevcut havuzda uyan **hiçbir grup yoksa**, kelimenin **en yakın tek bir YDS/YÖKDİL eş anlamlısı** belirlenip ikili satır (`kelime,en yakın eş anlamlı`) olarak kaydedilir ve yapılan eşleştirme kullanıcıya özetlenir.
3. **Mevcut Havuz Taraması ve Yakın Anlamlı Aile Birleştirme:**
   - Eklenen her kelime önce mevcut `SynPop/synonyms.csv` satırlarının tamamında taranır.
   - Kelime mevcutta aynı sözcük türü ve aynı anlam ailesinde yer alan bir grupla örtüşüyorsa (tam eş anlamlı veya yakın anlamlı), ayrı bir satır açmak yerine mevcut grupla tek satırda birleştirilir (ör. `A,B` + `B,C` → `A,B,C`). Mevcut iki ayrı satır yeni gelen kelime üzerinden aynı anlam ailesinde buluşuyorsa onlar da tek ailede birleştirilebilir.
   - Mevcut satırla **birebir aynı** grup tekrar geldiyse `synonyms.csv` içinde mükerrer satır oluşturulmaz; mevcut kanonik grup korunur ve günlük çalışmaya dahil edilmek üzere `daily_synonyms.csv` dosyasına yazılır (durum kullanıcıya bildirilir).
   - Aynı oturumda gelen yeni satırlar kendi aralarında aynı anlam ailesinde kesişiyorsa tek çoklu grupta birleştirilir.
4. **Gerçek Çok Anlamlılık (Polysemy) ve Parantez İpuçları:**
   - Bir kelimenin birbirinden **gerçekten farklı** iki anlamı veya sözcük türü havuzda ayrı satırlarda bulunuyorsa (ör. `employ (a method)` vs `employ (staff)`, `strain (pressure)` vs `strain (biology)`, `put in (an object)` vs `put in (effort)`, `glimmer (light)` vs `glimmer (of hope)`, `spur (progress)` [fiil] vs `spur (for action)` [isim], `endeavor (work hard)` [fiil] vs `endeavor (an attempt)` [isim]), bu anlamlar **birleştirilmez**; her biri ayrı satırda tutulur ve her iki tarafa parantez içi kısa İngilizce bağlam ipucu eklenir. Böylece `WordLibrary.relatedWords` çakışma grafı farklı anlamların aynı tahtada karışmasını engeller.
   - Gündelik ilk anlamı hedeflenen akademik anlamdan tamamen farklı olan veya isim/fiil ikiliği kafa karıştırabilecek tekil terimlerde kısa bağlam ipucu kullanılabilir (ör. `dwarf (by comparison)`, `decline (in strength)`, `turn down (an offer)`, `polish (a work)`). Buna karşılık yakın anlamlı aileler birleştirildiğinde gereksiz kalan yapay ipuçları (ör. eskiden kalan `surpass (in amount)` / `adequate (in quality)` gibi) temizlenir.
   - **Spoylersiz ve Güvenli İpucu Biçimi:** Parantez içi ipuçlarında aynı satırdaki diğer eş anlamlı kelimenin kendisi veya türevi tekrar edilmez; CSV ayrıştırmasını bozmamak için parantez içinde virgül (`,`) veya noktalı virgül (`;`) kullanılmaz.
5. **Varsayılan Çift CSV Yazımı (Daily'de Biriktirerek Ekleme + Her İki CSV'de Kelime Sayısına Göre Sıralama):**
   - Kullanıcı aksi bir kısıtlama belirtmedikçe (ör. *"sadece normal bölümlere ekle"*, *"sadece günlüğe ekle"*, *"daily'i boşalt / sil / sıfırla"*):
     - **`SynPop/daily_synonyms.csv` (Günlük Deste — Varsayılan: Üzerine Biriktirme):** Mevcut günlük liste **korunur**; yeni gönderilen kelimeler/gruplar (mevcut bir grupla birleştiyse o grubun güncel kanonik hâliyle, mükerrer oluşturmadan) mevcut `daily_synonyms.csv` içeriğinin **üzerine eklenir**. `daily_synonyms.csv` **yalnızca** kullanıcı manuel ve açık olarak *"daily'i boşalt"*, *"daily'i sil"* veya *"daily'i sıfırla"* dediğinde sıfırlanır.
     - **`SynPop/synonyms.csv` (Normal Bölümler):** Aynı işlenmiş/birleşmiş gruplar eşzamanlı olarak ana havuza (`synonyms.csv`) işlenir; mükerrer satır oluşturulmaz.
     - **ZORUNLU SIRALAMA KURALI — Her İki CSV'de de Grup Kelime Sayısına Göre Büyükten Küçüğe Sıralama:** Hem **`SynPop/synonyms.csv`** hem **`SynPop/daily_synonyms.csv`** dosyalarında her güncellemede tüm satırlar gruptaki terim/kelime sayısına (`terms.count`) göre **çoktan aza doğru (`N → ... → 5 → 4 → 3 → 2`, eşit kelime sayılı satırlarda göreli sırayı koruyarak)** kararlı biçimde sıralanarak yazılır. Çalışma zamanında da `WordLibrary.orderGroupsByTermCount(_:)` bu sıralamayı her iki deste için otomatik garanti eder.
   - Ana sayfadaki toplam kelime, bölüm ve yıldız sayaçları her zaman yalnızca ana `synonyms.csv` havuzunu esas alır; günlük kelimeler çift sayılmaz.
6. **Zorunlu Otomatik Doğrulama Kapısı, `PRODUCT.md` Senkronizasyonu ve Rapor:**
   - **Otomatik Doğrulama Kapısı (Zero-Typo & Parse Gate):** Her CSV değişikliğinden sonra betik çalıştırılarak şunlar istisnasız doğrulanır:
     1. `/usr/share/dict/words` + manuel inceleme ile **sıfır yazım hatası (typo)** kontrolü,
     2. `WordLibrary.parseCSV` uyumu (boş satır yok, satır başı ≥ 2 benzersiz terim, dengeli parantez, parantez içinde `,`/`;` yok, mükerrer kanonik grup yok, tüm `daily_synonyms.csv` satırları `synonyms.csv` içinde birebir mevcut),
     3. Spoyler ipucu kontrolü (parantez ipucu aynı satırdaki diğer terimi veya türevini tekrar etmez),
     4. Çekimli fiil (`-ed`/`-ing`/`-s`) taraması ile V1 uyumu ve birden fazla satırda geçen ortak köklerin hepsinde bağlam ipucu bulunması kontrolü,
     5. **Her iki CSV için sıralama kontrolü:** Hem `synonyms.csv` hem `daily_synonyms.csv` satırlarının terim sayısının baştan sona azalan sırada olduğu doğrulaması.
   - **Otomatik `PRODUCT.md` Senkronizasyonu:** CSV güncellemesinin ardından `PRODUCT.md` içindeki tüm veri seti sayıları otomatik yeniden hesaplanıp güncellenir: **Bölüm 2.1** (üst kelime ve yıldız sayacı), **Bölüm 2.3** (ana ve günlük bölüm/etap dağılımı), **Bölüm 3.1–3.3** (veri seti standartları, Ana ve Günlük CSV tablolarındaki toplam grup, terim, ikili/çoklu grup, çok kelimeli ifade, parantezli ipucu, ortak kök, bölüm/etap dağılımı ve `totalSteps`), **Bölüm 6.1** (ortak kök çakışma grafı örnekleri) ve **Bölüm 8.2–8.3** (karmaşıklık tablosu pratik maliyet rakamları).
   - **Otomatik Git Commit & Push (Yalnızca CSV Güncellemelerinde):** Kullanıcı yalnızca kelime/CSV güncellemesi istediğinde (uygulama Swift kodu/mimarisi değiştirilmeden yalnızca CSV'ler ve eşzamanlı `PRODUCT.md` güncellendiğinde), doğrulama kapısı sıfır hatayla geçer geçmez kullanıcıdan ayrıca *"push"* onayı beklemeden ilgili dosyalar (`SynPop/synonyms.csv`, `SynPop/daily_synonyms.csv`, `PRODUCT.md`) otomatik olarak `git commit` ve `git push` ile uzak depoya gönderilir; commit özeti rapora eklenir. (Kullanıcı açıkça *"push'lama"* derse veya Swift kodu değişikliği yapılıyorsa otomatik push yapılmaz.)
   - İşlem sonunda kullanıcıya kısa ve net özet verilir: yazım/anlam/fiil düzeltmeleri, birleştirilen yakın anlamlı aileler, gerçek çok anlamlılık bağlam ipuçları, güncel Günlük/Ana havuz sayıları, `PRODUCT.md` değişiklikleri ve (otomatik push yapıldıysa) commit bilgisi.

---

## 5. Performans ve Termal Güvenlik Kuralları

Bu projedeki mevcut performans kazanımlarını koru ve geriletme:

1. **Termal Duyarlılık:** `WordAssistantModel` (`.serious` token/retry kısma, `.critical` duraklatma) ve `PopBurstView` (`.critical` çizim iptali) içindeki `ProcessInfo.ThermalState` korumalarını kaldırma.
2. **LLM Bellek & Akış Hijyeni:**
   - Streaming UI güncellemelerini (`80 ms`) ve otomatik kaydırmayı (`180 ms`) throttle olmadan her token'da çalıştırma.
   - `WordAssistantView` kapanışında (`onDisappear`) ve arka plana geçişte (`scenePhase == .background`) `assistant.releaseSession()` çağrısını koru.
   - KV-cache şişmesini önleyen oturum sıfırlama kurallarını (`matchedTerm != nil || sessionTurnCount >= maxTurnsPerSession`) koru.
3. **Render Verimliliği:**
   - `SynPopBackground` üzerinde ağır `.blur()` / `Material` geçişleri ekleme; `RadialGradient` yaklaşımını koru.
   - `TimelineView(.animation)` kullanan görünümleri boşta iken ağaçtan kaldır (`PopBurstView` deseni).
   - `MatchBoardView` içindeki hafif gizli ölçüm katmanına pahalı gölge/animatör ekleme; `pruneStaleMeasurements()` ve `> 4pt` boyut histerezisini koru.
   - `LevelSessionModel` içindeki statik/tembel havuzlarda (`levelTermPool`, `globalTermPool`) `@ObservationIgnored` kullanmaya devam et.
4. **Ses Kaynakları:** `WordSpeaker` üzerinde `AVSpeechSynthesizer` tembel kurulumunu ve konuşma bitiminde `AVAudioSession` deaktivasyonunu (`.notifyOthersOnDeactivation`) koru.

---

## 6. Değişiklik Sonrası Kontrol Listesi

Her kod değişikliğinden sonra aşağıdakileri doğrula:

1. Kodun Xcode / Swift derleyicisiyle hatasız derlendiğini kontrol et (mümkünse simülatör hedefiyle `xcodebuild`).
2. Değiştirilen görünümlerde Light/Dark `#Preview` ve `accessibilityReduceMotion` davranışlarını gözden geçir.
3. **`PRODUCT.md` dosyasını yapılan tüm kod, mimari, veri seti, dosya envanteri ve performans değişiklikleriyle eşzamanlı olarak güncelle.**
4. Yanıtında hem kod değişikliklerini hem de `PRODUCT.md` üzerinde yapılan güncellemeleri özetle.
