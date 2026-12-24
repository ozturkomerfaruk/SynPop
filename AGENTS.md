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

> **OTOMATİK TETİKLEYİCİ (VARSAYILAN DAVRANIŞ):** Kullanıcı yeni İngilizce kelimeler veya eş anlamlı çiftler/gruplar gönderdiğinde — *"daily'i boşalt"*, *"normal bölümlere de ekle"*, *"mevcutta varsa yeni ekliyormuş gibi taşı"*, *"YDS/YÖKDİL odağında birbirinin yerine geçebilir olsun"*, *"typo ve anlam düzelt"*, *"fiillerde birinci hâl"*, *"çok anlamlılara ve geniş kelimelere parantez ipucu ekle"*, *"AGENTS.md'yi oku"* veya *"PRODUCT.md'yi güncelle"* gibi açıklamaları **tekrar etmese bile** (yalnızca ham kelime listesini yapıştırsa bile) — aksi açıkça belirtilmedikçe aşağıdaki tüm iş akışı **otomatik ve eksiksiz** yürütülür.

1. **Zorunlu Otomatik Ön Okuma:**
   - Hiçbir CSV veya doküman düzenlemesine başlamadan önce şu dosya ve bölümler otomatik okunur:
     - `AGENTS.md` (Bölüm 1 ve Bölüm 4)
     - `PRODUCT.md` (Bölüm 2.1, Bölüm 2.3, Bölüm 3, Bölüm 6.1 ve Bölüm 8.2–8.3)
     - `SynPop/synonyms.csv` (mevcut ana havuz) ve `SynPop/daily_synonyms.csv` (mevcut günlük deste)
2. **YDS/YÖKDİL Yerine Geçebilirlik, Yazım/Anlam Doğrulaması ve Fiillerde 1. Hâl (V1) Kuralı:**
   - **Ana Odak (YDS/YÖKDİL Birbirinin Yerine Geçebilirlik):** Her satırdaki terimler YDS/YÖKDİL cümlelerinde (kelime sorusu, cloze test, restatement) **birbirinin yerine doğrudan geçebilen gerçek eş anlamlılar** olmalıdır.
   - **Sözcük Türü (POS), Edat/Yapı ve Kavram Denkliği:** Alt-üst kavram hataları (`insecticide` ≠ `pesticide`), eylem-nesne uyuşmazlıkları (`smuggling` ≠ `contraband`), sözcük türü uyumsuzlukları (`respiratory` sıfat ≠ `breathing` isim → `respiration,breathing`), false friend / yanlış deyimler (`syndicate` yerine `trade union`, `be strapped with` yerine `be saddled with`) ve eksik edat/parçacıklar (`impose on,force upon`, `sponge up,absorb`) otomatik yakalanıp düzeltilir. Mümkün olduğunda gevşek sözlük tanımı veya belirsiz gündelik kelime yerine keskin YDS/YÖKDİL eş anlamlısı seçilir (ör. `gradually,progressively`, `crack down on,clamp down on`).
   - **Fiillerde Birinci Hâl (V1 / Yalın Hâl):** Tüm fiiller ve deyimsel fiiller (*phrasal verbs*) her zaman **birinci (yalın/infinitive) hâlde** kaydedilir (ör. `fostered` → `foster`, `eliminating` → `eliminate`, `morphed into` → `morph into`). Kullanıcı çekimli (V2/V3/`-s`/`-ing`) fiil gönderse bile V1 hâline çevrilir. Edilgen/kalıp fiil ifadelerinde (`be composed of`, `be correlated with`, `be dotted with`, `be saddled with`) yardımcı fiil olan `be` yalın hâlde (`be + V3`) tutulur.
   - **Yazım, Biçim ve Eksik Eş Anlamlı Düzeltme:** Yazım hatası (ör. `dange` → `danger`, `pletiful` → `plentiful`, `obsolaete` → `obsolete`), eksik ayırıcı, gereksiz büyük harf/boşluk, tür kısaltması (`-v`) veya anlam/sözcük türü kayması (ör. `in essence - essential` → `in essence,essentially`) tespit edilirse düzeltilir. Kullanıcı bir kelimenin karşısını `?` ile boş bıraktığında (ör. `bruh off - ?`) yazımı düzeltilip en uygun akademik/YDS eş anlamlısı eklenir. Tüm düzeltmeler kullanıcıya açıkça bildirilir.
3. **Mevcut Havuz Kontrolü, Sıkı Birleştirme ve En Sona Taşıma (Aynı Anlam):**
   - Eklenen her kelime önce mevcut `SynPop/synonyms.csv` satırlarında taranır.
   - Kelime mevcutta **aynı anlamdaki ve tüm üyeleri birbiriyle doğrudan yerine geçebilen** bir eş anlamlı grubunda geçiyorsa (ör. mevcutta `A,B` satırı varken kullanıcı `A,C` eklediğinde ve `B` ↔ `C` de YDS/YÖKDİL'de birebir örtüşüyorsa):
     - Eski satır bulunduğu yerden kaldırılır, yeni terim mevcut gruba birleştirilir (`A,B,C`) ve güncellenen satır **yeni ekleniyormuş gibi `synonyms.csv` dosyasının en sonuna** taşınır.
   - **Çoklu Grup Sıkılığı:** SynPop aynı satırdaki her ikiliyi eşleştirme/sınav çifti olarak sorabildiğinden, zincirleme anlam kayması yaratacak gevşek birleştirmeler yapılmaz (ör. `nurture` ↔ `stimulate`, `enhance` ↔ `polish`, `intensify` ↔ `strengthen` aynı satırda toplanmaz; keskin ayrı satırlara bölünür).
   - Mevcut satırla **birebir aynı** eş anlamlı grup tekrar geldiyse de `synonyms.csv` içinde mükerrer satır oluşturulmaz; mevcut satır eski konumundan kaldırılıp **yeni ekleniyormuş gibi `synonyms.csv` dosyasının en sonuna** taşınır ve günlük çalışmaya dahil edilmek üzere `daily_synonyms.csv`'ye de yazılır (durum kullanıcıya bildirilir).
   - Aynı oturumda gelen yeni satırlar kendi aralarında aynı anlamda kesişiyorsa ve tüm üyeler birbiriyle tam örtüşüyorsa (ör. `prosperity - wealth` ve `prosperity - affluence`), bunlar da tek çoklu eş anlamlı grubunda (`prosperity,wealth,affluence`) birleştirilir.
4. **Çok Anlamlılık (Polysemy), Geniş Kelimeleri Parantezle Kilitleme ve Bağlam İpuçları:**
   - Bir kelimenin birden fazla anlamı varsa veya gündelik ilk anlamı hedeflenen YDS/YÖKDİL akademik anlamından farklıysa, hangi anlam/kategori kastedildiği kullanıcı tarafından kartta anında hissedilmelidir.
   - **Geniş / Şemsiye Kelimelerde Otomatik Parantez Kilitleme:** Tek başına başka bir yaygın/gündelik anlam çağrıştıran veya isim/fiil ikiliği barındıran her terim — başka bir satırda tekrar etmese bile — kısa İngilizce parantez ipucuyla tam hedef anlama otomatik kilitlenir (ör. `encourage (growth)`, `promote (growth)`, `stimulate (growth)`, `consistency (sameness)`, `after all (in the end)`, `state (a fact)`, `grave (problem)`, `malign (influence)`, `work out (a problem)`, `come off (physically)`, `narrow (get thinner)`, `polish (a work)`).
   - Mevcutta bulunan bir kelimeye **farklı bir anlamından** yeni bir eş anlamlı gelirse (ör. `strain,tension` varken `strain - variety` veya `put in,insert` varken `put in - devote` geldiğinde), birbiriyle eş anlamlı olmayan terimler (`tension` ile `variety`, `insert` ile `devote`) **kesinlikle aynı satırda birleştirilmez**.
   - Bunun yerine her anlam ayrı satırda tutulur ve her iki tarafa parantez içi kısa İngilizce kategori/bağlam ipucu eklenir (ör. `strain (pressure),tension` ve `strain (biology),variety`; `put in (an object),insert` ve `put in (effort),devote`). Bu sayede `WordLibrary.relatedWords` çakışma grafı aynı kökün farklı anlamlarını aynı tahtada/soruda karıştırmaz.
   - Kullanıcı tek satırda çok anlamlı bir kelimenin birbiriyle eş anlamlı olmayan farklı anlamlarını birlikte verdiyse (ör. `glimmer - hint ; gleam`), bu anlamlar da ayrı satırlara bölünüp parantezli bağlam ipucuyla ayrıştırılır (`glimmer (light),gleam` ve `glimmer (of hope),faint sign`).
   - **Spoylersiz ve Güvenli İpucu Biçimi:** Parantez içi ipuçlarında aynı satırdaki diğer eş anlamlı kelimenin kendisi tekrar edilmez ve CSV ayrıştırmasını bozmamak için virgül (`,`) veya noktalı virgül (`;`) kullanılmaz.
5. **Varsayılan Çift CSV Yazımı (Günlüğü Boşaltıp Yenileme + Normal Bölümler):**
   - Kullanıcı aksi bir kısıtlama belirtmedikçe (ör. *"sadece normal bölümlere ekle"*, *"sadece günlüğe ekle"*, *"mevcut günlüğe ekle/devam et"*):
     - **`SynPop/daily_synonyms.csv` (Günlük Deste):** Önceki günlük liste boşaltılır ve gönderilen yeni kelime partisi (mevcut grupla birleştiyse birleşmiş kanonik hâliyle) bugünkü Günlük deste olarak `daily_synonyms.csv` dosyasının **üzerine yazılır** (böylece `ProgressStore.syncDailyDeck` eski günlük ilerlemesini otomatik sıfırlar). Kullanıcı mevcut günlüğün devamı olduğunu belirtirse eski satırlar korunup üzerine eklenir.
     - **`SynPop/synonyms.csv` (Normal Bölümler):** Aynı işlenmiş gruplar eşzamanlı olarak normal bölümler havuzuna (`synonyms.csv`) eklenir; mevcut grupla birleşen veya birebir tekrar gelen satırlar eski konumundan çıkarılıp en sona taşınır.
   - Ana sayfadaki toplam kelime, bölüm ve yıldız sayaçları her zaman yalnızca ana `synonyms.csv` havuzunu esas alır; günlük kelimeler çift sayılmaz.
6. **Otomatik `PRODUCT.md` Senkronizasyonu, Doğrulama ve Rapor:**
   - CSV güncellemesinin ardından `PRODUCT.md` içindeki tüm veri seti sayıları otomatik yeniden hesaplanıp güncellenir: **Bölüm 2.1** (üst kelime ve yıldız sayacı), **Bölüm 2.3** (ana ve günlük bölüm/etap dağılımı; 100 grup sınırını aşan yeni normal bölümler dahil), **Bölüm 3.1–3.2** (veri seti standartları, Ana ve Günlük CSV tablolarındaki toplam grup, terim, ikili/çoklu grup, çok kelimeli ifade, parantezli ipucu, ortak kök, bölüm/etap dağılımı ve `totalSteps`), **Bölüm 6.1** (yeni çok anlamlı ortak kök varsa çakışma grafı örnekleri) ve **Bölüm 8.2–8.3** (karmaşıklık tablosu pratik maliyet rakamları).
   - Her iki CSV dosyasının `WordLibrary.parseCSV` kurallarına uygunluğu (satır başı ≥ 2 benzersiz terim, fiillerin V1 biçimi, parantez içinde `,`/`;` olmaması, mükerrer satır olmaması) kontrol edilir.
   - İşlem sonunda kullanıcıya kısa ve net özet verilir: yazım/anlam/fiil düzeltmeleri, birleştirilip veya birebir tekrar olarak en sona taşınan gruplar, eklenen çok anlamlılık bağlam ipuçları, güncel Günlük/Ana havuz sayıları ve `PRODUCT.md` değişiklikleri.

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
