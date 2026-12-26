# SynPop — Kapsamlı Ürün, Mimari, Kod ve Performans Dokümantasyonu

> **Yaşayan Doküman:** Bu dosya, **SynPop** uygulamasının tek doğruluk kaynağıdır (*single source of truth*). Kod tabanında yapılan her değişiklikte `AGENTS.md` kuralı gereği eşzamanlı olarak güncellenir.

---

## İçindekiler

1. [Ürün Vizyonu ve Genel Bakış](#1-ürün-vizyonu-ve-genel-bakış)
2. [Kullanıcı Yolculuğu ve Ürün Mekanikleri](#2-kullanıcı-yolculuğu-ve-ürün-mekanikleri)
3. [Veri Seti ve Kelime İşleme Sistemi](#3-veri-seti-ve-kelime-işleme-sistemi)
4. [Tasarım Sistemi, Görsel Kimlik ve Erişilebilirlik](#4-tasarım-sistemi-görsel-kimlik-ve-erişilebilirlik)
5. [Sistem Mimarisi ve Teknik Tasarım](#5-sistem-mimarisi-ve-teknik-tasarım)
6. [Kritik Algoritmalar ve Alt Sistemler](#6-kritik-algoritmalar-ve-alt-sistemler)
7. [Kod Tabanı Envanteri (Dosya Bazlı Referans)](#7-kod-tabanı-envanteri-dosya-bazlı-referans)
8. [Performans, Bellek, Termal ve Ölçeklenme Analizi](#8-performans-bellek-termal-ve-ölçeklenme-analizi)
9. [Teknik Borç, Bilinen Sınırlar ve Gelişim Alanları](#9-teknik-borç-bilinen-sınırlar-ve-gelişim-alanları)

---

## 1. Ürün Vizyonu ve Genel Bakış

### 1.1 Ürün Kimliği
- **Uygulama Adı:** SynPop (Alt başlık: **EŞ ANLAM ORMANI**)
- **Sürüm:** `1.0.0` (Build `1`)
- **Platform:** iOS & iPadOS (`TARGETED_DEVICE_FAMILY: 1,2`, iPhone ve iPad uyumlu, `IPHONEOS_DEPLOYMENT_TARGET: 27.3`)
- **Dil Yapısı:** Türkçe kullanıcı arayüzü ve Türkçe yapay zeka açıklamaları ile **İngilizce eş anlamlı kelime (synonym) öğrenme** deneyimi.
- **Bağımlılık Politikası:** **%100 yerel (first-party) Apple çerçeveleri**, sıfır üçüncü parti kütüphane, tamamen çevrimdışı çalışabilir yapı.

### 1.2 Hedef Kitle ve Öğrenme Problemi
SynPop, özellikle akademik ve sınav odaklı (YDS, YÖKDİL, TOEFL, IELTS, GRE vb.) İngilizce kelime dağarcığını derinleştirmek isteyen Türkçe konuşan kullanıcılar için tasarlanmıştır. Mevcut kelime havuzunda `indispensable`, `engender`, `endemic`, `censure`, `ratify`, `meager`, `impotent`, `elusive`, `disparity`, `counterpart`, `sustainability`, `give and take` gibi yüksek değerlikli akademik kelimeler ve deyimsel fiiller (*phrasal verbs*) bulunur.

### 1.3 Pedagojik Temel İlkeler
1. **Hızlı Flashcard Elemesi + Üç Modaliteli Aktif Hatırlama (Flashcard Screening & Three-Stage Active Recall):** Normal bölümlerde (`Bölüm 1..N`) her 25 grupluk etabın başında kelime bazlı **Flashcard Hızlı Tarama** (`Kartlar` → `Özet`) açılır: kullanıcı zaten bildiği kelimeleri sağa kaydırarak eler, bilmediği tek bir kelimeye bile sola kaydırdığında o kelimenin tüm grubu **Çalışılacaklar** listesine alınır ve mevcut üç oyun (**Eşleştir**, **Çoktan Seçmeli Sınav / Seç**, **Farklıyı At**) yalnızca bilmediği kelime grupları üzerinden dinamik fazlara bölünerek oynanır (0 bilmediği varsa etap anında geçilir; 1–2 grupta `Eşleştir` atlanıp `Seç → Farklıyı At` oynanır). **Günlük (`daily_synonyms.csv`)** deste ise yeni çalışılan kelimelere doğrudan yoğunlaşmak için Flashcard elemesi olmadan doğrudan 3 oyunla açılır.
2. **Mekânsal Ezberi Kıran Dinamik Tahta:** Eşleştirme tahtasında her doğru eşleşmeden sonra kalan karolar rastgele ve merkeze eğilimli biçimde yeniden konumlanır (`ScatteredPlacementEngine`). Kullanıcı kelimenin yerini değil, doğrudan anlam ilişkisini öğrenir.
3. **Aşama İçi Anında Hata Telafisi (Stage-Local Mistake Review):** Hata yapılan kelimeler bölüm sonuna ertelenmez; Eşleştirme, Sınav ve Farklıyı At fazlarının her birinin hemen ardından kısa ve odaklı bir **Yanlış Tekrarı** turu açılarak pekiştirme anında yapılır.
4. **Bağlam Ayrıştırması (Disambiguation):** Birden fazla anlama sahip kelimeler parantezli bağlam ipuçlarıyla ayrılır (ör. `employ (a method)` → `use`, `employ (staff)` → `hire`) ve çakışma grafı sayesinde aynı anda ekranda kafa karıştırmaz.
5. **Spoylersiz Cihaz İçi Yapay Zeka (Anti-Spoiler On-Device AI):** Kullanıcı takıldığı kelimenin anlamını Apple Intelligence (`FoundationModels`) tabanlı **Kelime Asistanı** üzerinden sorabilir; asistan kelimenin Türkçe anlamını ve örnek cümlesini verir ancak oyunu bozmamak için **İngilizce eş anlamlılarını kesinlikle söylemez**.
6. **İşitsel Pekiştirme:** Flashcard ön yüzü (`FlashcardStageView`, `110ms` / Reduce Motion `60ms`) ve çoktan seçmeli soru kartı (`QuizStageView`, `240ms` / Reduce Motion `150ms`) açıldığında hedef kelimenin İngilizce telaffuzu (`0.9×` hız) çevrimdışı olarak otomatik dinletilir; Flashcard arka yüzündeki her eş anlamlı, seçilen her şık (yanlış veya doğru), eşleştirme tahtasında (`MatchBoardView`) dokunulan her karo, **Farklıyı At (`OddOneOutStageView`) fazında dokunulan her kart** (otomatik okuma olmadan, titreşimsiz) ve **Kelime Asistanında (`WordAssistantView`) seçilen her hızlı kelime çipi** anında seslendirilir. **Flashcard kaydırmada, eşleştirme tahtasında, aktif soru seçiminde, Farklıyı At kartlarında ve Kelime Asistanı çiplerinde konuşma sırasında etkileşim kilidi uygulanmaz** — bir ses çalarken kart kaydırıldığında ya da başka bir karoya, şıkka, karta, çipe veya hoparlöre dokunulduğunda mevcut ses anında kesilir ve yeni kelime çalınır. Çoktan seçmeli sınavda doğru şık seçildiğinde ise seçilen doğru kelimenin telaffuzu yarıda kesilmeden tamamlanana kadar beklenir (`speakAndWait` + `55ms` nefes payı ve minimum görsel onay tabanı) ve ardından sıradaki soruya veya aşamaya geçilir. Ses motoru, kelime havuzu, ilerleme ve asistan önbelleği uygulama açılışındaki Splash ekranında (`SplashView`) önceden ısıtılarak ilk kelimede soğuk başlatma gecikmesi ortadan kaldırılır.

---

## 2. Kullanıcı Yolculuğu ve Ürün Mekanikleri

### 2.1 Açılış Ekranı (`SplashView`) ve Bölüm Haritası (`LevelMapView` & `LevelCardView`)
- **Açılış / Ön Yükleme Ekranı (`SplashView`):** Uygulama açıldığında önce aktif kayıtlı uygulama temasına (`progress.activeTheme`) sahip `SplashView` (amblem, `SynPop` / `EŞ ANLAM ORMANI`, gerçek ilerleme çubuğu ve genel durum metinleri: `"Hazırlanıyor..."` → `"Neredeyse hazır..."` → `"Hazır!"`) gösterilir; kullanıcının kayıtlı Gündüz/Gece tercihi ve kayıtlı global tema rengi (`"SynPop.ActiveThemeIndex.v1"`) ilk kareden itibaren uygulanır. `ContentView.runAppBootstrap()` başlangıçta `CardLongPressGesture.warmUpHaptics()` ile Taptic Engine / CoreHaptics bağlantısını sessizce önceden hazırlar ve arka planda paralel `withTaskGroup` ile tüm başlangıç yüklemelerini tamamlar:
  1. `WordLibrary.loadBundleIfNeeded()` (`synonyms.csv` + `daily_synonyms.csv` arka planda okunur) ve `ProgressStore.loadIfNeeded()` (`UserDefaults` verisi okunur) → ikisi de bittikten sonra `progress.syncDailyDeck(signature: library.dailyDeckSignature)` çalıştırılır.
  2. `WordAssistantModel.prepareSession()` (1.000 terimlik kalıcı önbellek ön yüklenir, Apple Intelligence kullanılabilirliği ve Türkçe dil desteği kontrol edilir).
  3. `WordSpeaker.warmUp()` (VoiceOver kapalıyken İngilizce ses kimliği ve `audioFileSettings[AVSampleRateKey]` örnekleme hızı arka planda bulunur; `AVSpeechSynthesizer.write(_:toBufferCallback:)` ile `"hello"` kelimesi gerçek `0.9×` hızında sentezlenirken **aynı anda paralel olarak** arka plan müziğini kısmayan `.mixWithOthers` oturumuyla `AVAudioEngine` / `AVAudioPlayerNode` kurulup 32 örneklik sıfır genlikli sessiz tamponla CoreAudio HAL ön ısıtması tamamlanır; bitiminde `AVAudioEngine` durdurulur ancak `.mixWithOthers` ses oturumu `AVAudioEngineConfigurationChange` ve HAL uykusunu tetiklememek için `8.0 s` boşta kalma penceresi boyunca sıcak tutulur; tampon üretmeyen nadir seslerde `.mixWithOthers` + `volume = 0.0` doğrudan `speak(_:)` yedeğine düşülür).
  - Tüm yüklemeler tamamlanıp en az `550ms` (Reduce Motion açıkken `0ms`) dolduğunda yumuşak opaklık geçişiyle (`0.30s easeOut`) doğrudan hazır durumdaki `LevelMapView` ekrana gelir (navigasyon çubuğu gizlidir: `.toolbarVisibility(.hidden, for: .navigationBar)`).

- **Üst Bilgi (Header):**
  - Sol: Kalıcı aktif uygulama temasının (`progress.activeTheme`) renk gradyanı ile boyalı yaprak ikonu (`leaf.fill`), `SynPop` başlığı ve `EŞ ANLAM ORMANI` alt etiketi.
  - Sağ: Gündüz/Gece tema geçiş düğmesi (`sun.max.fill` / `moon.fill`) ve toplam yıldız göstergesi (`kazanılan / maksimum`, ör. `0/12`).
  - İkinci Satır Hapları: Tamamlanan bölüm sayacı (`X/Y Bölüm`) ve toplam kelime grubu sayacı (`310 Kelime`). Bu sayaçlar ile üst yıldız sayacı **yalnızca ana `synonyms.csv` havuzunu** esas alır; günlük deste kelimeleri çift sayılmaz.
- **Kalıcı Global Uygulama Teması (`progress.activeTheme`):** Haritanın arka planı, kart yüzeyleri, kenarlıklar, düğmeler ve normal sınır bölümünün (`frontierLevelNumber`, kilidi açık tamamlanmamış ilk bölüm) vurgu renkleri doğrudan kayıtlı global uygulama temasına uyum sağlar. Tema bir bölüme yeni girildiğinde veya haritaya dönüldüğünde rastgele değişmez; yalnızca bir alt faz, oyun veya etap tamamlanıp geçildiğinde 10 renkli tekrarsız torbadan sıradaki temaya geçer ve tüm uygulamaya yansır. Günlük kartı kendi `sun.horizon.fill` ikonu ve sıcak altın vurgusuyla ayrışırken yüzeyleri aktif temayla uyumludur.
- **Bölüm Izgarası (`LazyVGrid`) ve Kart Sıralaması:** `GridItem(.adaptive(minimum: 104, maximum: 136), spacing: 12)` ile telefon ve tablet genişliğine göre akışkan yerleşir (`maxWidth: 680` merkezlenmiş kapsayıcı):
  1. **1. Sıra — Günlük Çalışma Kartı (`daily_synonyms.csv`):** `library.dailyLevel` doluysa listenin doğrudan ilk sırasında yer alır (`GameLevel.dailyNumber = 0`, `LevelTheme.daily`, `sun.horizon.fill`). Her zaman kilidi açıktır; ortada bölüm numarası yerine `"Günlük"` başlığını gösterir (gizli `31pt` referans metni ile normal kartlarla birebir aynı yüksekliği korur). Kendi kelime sayısı, faz bazlı checkpoint (`DEVAM` / `resumeBadgeText`), tamamlanma doğruluk/yıldızları ve uzun basarak sıfırlama (`Resetle`) desteğine sahiptir.
  2. **2. Sıradan İtibaren — Normal Bölümler (`synonyms.csv`):** `Bölüm 1`, `Bölüm 2`, … sıralı olarak listelenir.
- **Bölüm Kartı (`LevelCardView`) 4 Görsel Durumu:**
  1. **Kilitli (`!isUnlocked`):** Soluk zemin (`ForestColor.surfaceMuted`), kilit ikonu (`lock.fill`), kelime sayısı. Dokunulduğunda açılmaz; `ShakeModifier` ile yatay sarsılma animasyonu tetikler.
  2. **Kayıtlı Checkpoint (`checkpoint != nil && isUnlocked`):** Yükseltilmiş yüzey, kehribar çerçeve (`ForestColor.warning`), `bookmark.fill` + `DEVAM` etiketi ve `checkpoint.resumeBadgeText` bilgisi (etap başındaysa `Etap X/Y`, etap ortasındaysa `Etap X • Kart`, `Etap X • Özet`, `Etap X • Faz Z`, `Etap X • Eşleştir`, `Etap X • Seç Z`, `Etap X • Farklı Z` veya tek etaplı destede `Kart M/N`, `Özet`, `Eşleştir 2/3` vb.).
  3. **Tamamlanmış (`isCompleted`):** Yeşil onay ikonu (`checkmark.circle.fill`), en iyi doğruluk (`%XX`) ve kazanılan 1–3 altın yıldız (`ForestColor.gold`).
  4. **Sıradaki Açık Bölüm / Aktif Günlük (`isCurrentFrontier`):** Bölüm temasına uygun vurgu çerçevesi ve gölge, temaya özel doğa/gündoğumu ikonu + `OYNA` etiketi ve kelime sayısı.
- **Bölüm & Etap Yönetimi (Kart Odaklı Uzun Basma Menüsü — `CardLongPressGesture` & `LevelResetMenuOverlay`):** Kilidi açık herhangi bir karta (Günlük kartı dahil) `380ms` boyunca uzun basıldığında, sistem `.contextMenu` (`UIContextMenuInteraction` / Liquid Glass / arka plan blur soğuk başlatma takılması) yerine doğrudan saf SwiftUI tabanlı **`LevelResetMenuOverlay`** katmanı açılır: arka plan blur'süz karartılır, basılan kart yerinde hafifçe yükselir (`1.04×` ölçek + yükseltilmiş gölge), `.sensoryFeedback(.impact(weight: .medium))` tetiklenir ve kartın hemen altında (ekranın alt kenarına yakınsa üstünde) duruma uyarlı aksiyon menüsü açılır:
  1. **`ETAP SEÇ` (Çok etaplı ve en az Etap 2'ye ulaşılmış veya tamamlanmış bölümlerde):** `1...N` etap hapları (en fazla 4 sütun) gösterilir. Aktif etap tema gradyanıyla vurgulanır, daha önce ulaşılmış etaplar (`<= highestReachedEtapIndex`, bölüm tamamlandıysa tüm etaplar) tıklanabilir, henüz ulaşılmamış sonraki etaplar ise soluk + `lock.fill` ile kilitli görünür. Açık herhangi bir etaba dokunulduğunda `LevelCheckpoint.startingAtEtap(...)` ile `highestReachedEtapIndex` korunarak doğrudan o etabın başından oyun açılır (ör. Etap 3'teyken Etap 1'e dönüldüğünde Etap 2 ve 3'ün kilidi kapanmaz).
  2. **`Etap X’i/’yi/’ü Sıfırla` (Aktif etabın ortasındayken ve birden fazla etaba ulaşılmışsa):** Yalnızca aktif etabın Flashcard/oyun ilerlemesini `ProgressStore.resetCurrentEtap(for:)` ile temizler, önceki etapların ilerlemesini ve `highestReachedEtapIndex` bilgisini korur, haritada kalır ve kartın rozetini `Etap X/Y` olarak günceller.
  3. **`Bölümü Resetle` / `Günlüğü Resetle` / `Resetle`:** Kırmızı destructive aksiyon; `progress.resetLevel(levelNumber)` çağrılarak hem `LevelRecord` hem `LevelCheckpoint` tamamen silinir ve `.sensoryFeedback(.warning)` tetiklenir.
  - `CardLongPressGesture` (`UILongPressGestureRecognizer` köprüsü) yalnızca kilidi açık kartlarda dokunmayı kabul eder, kaydırma (`UIScrollView.isDragging`/`isDecelerating`, `10pt` hareket eşiği) ve hızlı dokunmayla çakışmaz ve parmak bırakıldıktan sonra `120ms` boyunca yanlışlıkla bölüm açılmasını engeller; karartılmış alana veya yükseltilmiş karta dokunmak menüyü kapatır. Günlük kartı sıfırlamak normal bölümlerin kilitlerini veya istatistiklerini etkilemez.
  - *Önemli ürün davranışı:* `isUnlocked(levelNumber: N)` fonksiyonu `N <= 1` için her zaman `true` (`0` = Günlük ve `1` = Bölüm 1), `N > 1` için `records[N - 1]?.isCompleted == true` koşuluna bakar. Bu nedenle tamamlanmış önceki bir normal bölümü sıfırlamak sonraki normal bölümün kilidini tekrar kapatır (kayıt silinmez, yalnızca `N-1` tekrar bitene kadar erişilemez olur).

### 2.2 Bölüm Başlatma, Devam Etme ve Yeniden Oynama (`ContentView`)
- **Günlük Deste Senkronizasyonu:** Açılış önyüklemesi sırasında `WordLibrary.loadBundleIfNeeded()` ve `ProgressStore.loadIfNeeded()` tamamlandıktan hemen sonra `progress.syncDailyDeck(signature: library.dailyDeckSignature)` çağrılır (kütüphane boşken yanlışlıkla günlük ilerlemenin silinmesi önlenir). `daily_synonyms.csv` içeriği değiştiğinde yalnızca Günlük kartının (`levelNumber == 0`) eski rekoru ve checkpoint'i otomatik sıfırlanır; normal bölümlerin ilerlemesi korunur.
- **Yeni Başlangıç:**
  - Normal bir bölüm veya **Günlük** kartı seçildiğinde `library.level(numbered:)` üzerinden o bölümün/destenin CSV sırasına göre sabit kelime dilimi alınır (`Bölüm 1`: satır 1–100, `Bölüm 2`: satır 101–200, …). Bölümler arasında kelime karışması veya mükerrer çekim yapılmaz; rastgeleleştirme her etabın kendi 25'lik havuzu içinde o etaba girilirken yapılır.
- **Faz Bazlı Checkpoint'ten Devam:** Kayıtlı bir `LevelCheckpoint` varsa (`checkpoint.hasProgress == true`, tek etaplı desteler dahil `completedEtapCount >= 0`) `library.level(from:)` / `resolveRounds(from:)` ile kayıtlı `roundGroupIDs` (her zaman etapların orijinal 25'lik `allGroups` dilimleri) mevcut bölümle doğrulanır (tamamlanan etaplar ile aktif etabın kimlik kümeleri ve toplam etap sayısı birebir kontrol edilir; Günlük checkpoint'lerde tüm grupların `dailyGroupIDs` ile örtüşmesi de doğrulanır). `LevelSessionModel.startFromCheckpoint(_:)` tam kayıtlı `(completedEtapCount, resumeStage, resumeSubPhaseIndex)` konumundan devam eder: normal bölümlerde Flashcard ortasında bırakıldıysa kalan kart kuyruğu (`flashcardRemainingCards`) ve çalışılacak gruplar (`flashcardUnknownGroupIDs`) birebir geri yüklenir; Özet ekranında bırakıldıysa `.flashcardSummary` açılır; oyun aşamasına geçildiyse `activeEtapPracticeGroupIDs` ile yalnızca çalışılacak gruplar geri yüklenirken çeldirici havuzu için orijinal `allGroups` korunur ve önceki etapların bilinen/çalışılan grup sayaçları (`levelKnownGroupCount`, `levelPracticedGroupCount`) taşınır (güncelleme öncesi eski normal bölüm etap-başı checkpoint'leri geriye dönük uyumlu biçimde yeni etabın `.flashcard` aşamasıyla açılır). Etap ortasında bir alt fazdan (`resumeSubPhaseIndex > 0`, ör. `Eşleştir Faz 2`, `Seç Faz 2`, `Farklıyı At Faz 2`) dönülüyorsa `savedStagePhases` içindeki kesin alt-faz çift dilimleri geri yüklenir — böylece önceki fazlarda çözülen çiftler tekrar sorulmaz ve kalan çiftler eksiksiz oynanır. Etap başından veya yeni bir oyun başından (`resumeSubPhaseIndex == 0`) dönülüyorsa o aşama taze rastgele karıştırılır. CSV değişikliği nedeniyle uyumsuz/eski checkpoint varsa otomatik silinir (`clearCheckpoint`) ve taze bölüm açılır.
- **Tekrar Oyna (`replayLevel`):** Bölümün (veya Günlük destenin) varsa eski checkpoint'i temizlenir, taze bir `ActiveLevelSession` ile oyun 1. etaptan yeniden başlatılır (her etaba girildikçe o etabın kelimeleri taze rastgele sırayla gelir).
- **Haritaya Dönüş:** `navigationPath.isEmpty` olduğunda Kelime Asistanı sohbet geçmişi temizlenir (`assistant.clearMessages(resettingContext: true)`). Bölümler sabit dilimlerde tutulduğu için haritaya dönüşte ek yeniden karıştırma maliyeti oluşmaz.

### 2.3 Oyun İçi Deneyim: Normal Bölüm Flashcard Elemesi ve Etap Döngüsü (`LevelPlayView` & `LevelSessionModel`)

#### Bölüm → Etap Bölünmesi (Sabit Dilim + Etap İçi Rastgelelik)
- Her normal bölüm `synonyms.csv` sırasını koruyarak sabit `WordLibrary.maxGroupsPerLevel = 100` kelime grubu diliminden oluşur (`Bölüm 1`: satır 1–100, `Bölüm 2`: satır 101–200, …); Günlük deste ise `daily_synonyms.csv` içindeki tüm grupları CSV sırasıyla tek destede toplar.
- Her bölüm (ve günlük deste) kendi içinde `WordLibrary.partitionIntoEtaps` ile `WordLibrary.maxGroupsPerEtap = 25` üst sınırıyla **sıralı ve sabit 25 satırlık (`SynonymGroup`) etaplara** bölünür (`1–25`, `26–50`, `51–75`, `76–100`):
  - Tam 100 satırlık bir bölüm daima **4 etap × 25 satır** (`25, 25, 25, 25`) olur; eksik/kalan bölümde son etap kalan satırları alır.
  - **Grup Başına Tekrar Yok Kuralı ve Oyun İçi Çoklu Faz Planlaması (`EtapPhasePlanner`):** Bir CSV satırında 2'den fazla eş anlamlı terim bulunduğunda (ör. 3 terimli `a, b, c` için **3 çift**, 4 terimli `a, b, c, d` için **6 çift**, 5 terimli için **10 çift**, 6 terimli için **15 çift**, 10 terimli için **45 çift**), tüm $\binom{n}{2}$ ikili kombinasyonlar her 3 oyunda da oynanır. **Şıklı Sorularda (`Seç`)** ise 2 terimli satırlar da **çift yönlü (`A → B` ve `B → A`, 2 soru)** üretilir (`SynonymGroup.quizQuestionCount`) — böylece CSV'deki **her tekil İngilizce kelime mutlaka en az bir kez soru kartı (`prompt`) ve en az bir kez doğru cevap** olarak karşına çıkar. Hiçbir alt fazda aynı kelime grubundan 2 çift/soru gelmemesi ve faz uzunluklarının `maxPairsPerPhase = 15` tavanı içinde akıcı kalması için:
    - **Simetrik oyunlar (`Eşleştir`, `Farklıyı At`):** `pairPhaseCount = max(maxGroupPairs, ceil(totalPairs / 15))` alt faza bölünür.
    - **Asimetrik sınav (`Seç`):** `quizPhaseCount = max(maxGroupQuizQuestions, ceil(totalQuizQuestions / 15))` alt faza bölünür ve 2 terimli grupların ters yönleri **aralıklı dalga kuralıyla (`secondIndex - firstIndex >= quizPhaseCount / 2`)** birbirinden ayrılır.
    - Bu garanti sayesinde **2'li, 3'lü, 4'lü, 5'li, 6'lı veya 10'lu grup fark etmeksizin hiçbir oyunun hiçbir alt fazında aynı kelime grubundan 2 çift/soru bir arada yer almaz**.
  - **Oyun İçi Tam Faz Kuralı:** Bir etabın 3 farklı oyunu (`Eşleştir` → `Seç` → `Farklıyı At`) sırasıyla çalışır. Aktif oyunun **tüm fazları** (ve varsa her fazın kendi yanlış tekrarı) bitmeden bir sonraki oyuna geçilmez.
  - **Oyun ve Faz İçi Taze Rastgelelik:** Etapların 25 satırlık kelime kümeleri sabittir; ancak her oyuna girilirken (`prepareCurrentEtap()`, `enterQuizPhase()`, `enterOddOneOutPhase()`) `EtapPhasePlanner.buildPairPhaseBuckets` / `buildQuizPhaseBuckets` faz dağılımını, yönleri ve soru sıralamasını o oyun için yeniden rastgele üretir.
  - **Mevcut 310 gruplu ana CSV (`synonyms.csv`) için:** **4 Bölüm** oluşur:
    - **`Bölüm 1` (100 grup, satır 1–100):** `ceil(100 / 25) = 4` etap → **Etap 1–4: 25, 25, 25, 25 satır** (`1–25`, `26–50`, `51–75`, `76–100`):
      - **Etap 1:** `Eşleştir / Farklıyı At` 30 → **6 faz** `[5, 5, 5, 5, 5, 5]` (4'lü grup nedeniyle), `Seç` 54 → **6 faz** `[9, 9, 9, 9, 9, 9]`
      - **Etap 2:** `Eşleştir / Farklıyı At` 25 → **2 faz** `[13, 12]`, `Seç` 50 → **4 faz** `[13, 12, 13, 12]`
      - **Etap 3:** `Eşleştir / Farklıyı At` 27 → **3 faz** `[9, 9, 9]`, `Seç` 51 → **4 faz** `[13, 13, 13, 12]`
      - **Etap 4:** `Eşleştir / Farklıyı At` 25 → **2 faz** `[13, 12]`, `Seç` 50 → **4 faz** `[13, 12, 13, 12]`
    - **`Bölüm 2` (100 grup, satır 101–200):** `ceil(100 / 25) = 4` etap → **Etap 1–4: 25, 25, 25, 25 satır** (`101–125`, `126–150`, `151–175`, `176–200`):
      - **Etap 1:** `Eşleştir / Farklıyı At` 27 → **3 faz** `[9, 9, 9]`, `Seç` 51 → **4 faz** `[13, 13, 13, 12]`
      - **Etap 2:** `Eşleştir / Farklıyı At` 27 → **3 faz** `[9, 9, 9]`, `Seç` 51 → **4 faz** `[13, 13, 13, 12]`
      - **Etap 3:** `Eşleştir / Farklıyı At` 25 → **2 faz** `[13, 12]`, `Seç` 50 → **4 faz** `[13, 12, 13, 12]`
      - **Etap 4:** `Eşleştir / Farklıyı At` 35 → **3 faz** `[12, 12, 11]`, `Seç` 55 → **4 faz** `[14, 14, 14, 13]`
    - **`Bölüm 3` (100 grup, satır 201–300):** `ceil(100 / 25) = 4` etap → **Etap 1–4: 25, 25, 25, 25 satır** (`201–225`, `226–250`, `251–275`, `276–300`):
      - **Etap 1:** `Eşleştir / Farklıyı At` 27 → **3 faz** `[9, 9, 9]`, `Seç` 51 → **4 faz** `[13, 13, 13, 12]`
      - **Etap 2:** `Eşleştir / Farklıyı At` 27 → **3 faz** `[9, 9, 9]`, `Seç` 51 → **4 faz** `[13, 13, 13, 12]`
      - **Etap 3:** `Eşleştir / Farklıyı At` 31 → **3 faz** `[11, 10, 10]`, `Seç` 53 → **4 faz** `[14, 13, 13, 13]`
      - **Etap 4:** `Eşleştir / Farklıyı At` 30 → **6 faz** `[5, 5, 5, 5, 5, 5]` (4'lü grup nedeniyle), `Seç` 54 → **6 faz** `[9, 9, 9, 9, 9, 9]`
    - **`Bölüm 4` (10 grup, satır 301–310):** `ceil(10 / 25) = 1` etap → **Etap 1: 10 satır** (`301–310`):
      - **Etap 1:** `Eşleştir / Farklıyı At` 10 → **1 faz** `[10]`, `Seç` 20 → **2 faz** `[10, 10]`
  - **Mevcut 63 gruplu günlük CSV (`daily_synonyms.csv`) için:** `ceil(63 / 25) = 3` etap → **Etap 1–3: 25, 25, 13 satır** (`1–25`, `26–50`, `51–63`):
    - **Etap 1:** `Eşleştir / Farklıyı At` 30 → **6 faz** `[5, 5, 5, 5, 5, 5]` (4'lü grup nedeniyle), `Seç` 54 → **6 faz** `[9, 9, 9, 9, 9, 9]`
    - **Etap 2:** `Eşleştir / Farklıyı At` 31 → **3 faz** `[11, 10, 10]`, `Seç` 53 → **4 faz** `[14, 13, 13, 13]`
    - **Etap 3:** `Eşleştir / Farklıyı At` 13 → **1 faz** `[13]`, `Seç` 26 → **2 faz** `[13, 13]`

#### Üst HUD (Heads-Up Display) ve Faz/Oyun/Etap Geçişinde Değişen Global Uygulama Teması
- **Kalıcı Global Tema (10 Renkli Tekrarsız Rastgele Torba — `LevelTheme.etapPalette` & `ProgressStore`):** Uygulamanın tamamı (`SplashView`, `LevelMapView`, `LevelPlayView`, `WordAssistantView`, `LevelVictoryView`) tek bir kalıcı aktif tema (`progress.activeTheme`, `UserDefaults`: `"SynPop.ActiveThemeIndex.v1"`) kullanır. Bir bölüme veya etaba yeni girildiğinde, yanlış tekrarına düşüldüğünde ya da uygulamadan çıkıp dönüldüğünde tema değişmez; **her alt faz, oyun veya etap tamamlanıp geçildiğinde (`onAdvanceTheme()` → `progress.advanceAppTheme()`)** 10 farklı renk grubundan (Çam Yeşili, Okyanus Mavisi, Ardıç Moru, Yaban Gülü, Okaliptüs Turkuazı, Orman Çiviti, Zeytin, Orkide, Arduvaz, Ceviz) sıradaki tekrarsız tema çekilir, `UserDefaults`'a kaydedilir (`"SynPop.ActiveThemeIndex.v1"` + `"SynPop.EtapThemeBag.v1"`) ve tüm uygulamaya anında yansır. 10 temanın tamamı görülmeden hiçbiri tekrar etmez; 10. tema tüketildiğinde torba yeniden karıştırılır ve döngü sınırında son temanın hemen tekrar gelmesi engellenir. Arka plan gradyanı ve 3 orb'u (`SynPopBackground`), kelime karolarının yüzeyi/3D dudağı/kenarlığı/bağlam ipucu (`MatchTileButton`), `"Eş anlamlı çiftleri eşleştir"` başlığı ve arena (`MatchBoardView`), Sınav soru kartı ve A–D şıkları (`QuizStageView`, `QuizOptionButton`), Farklıyı At yönerge ve 3 kartı (`OddOneOutStageView`, `OddOneOutCardButton`), üst ilerleme çubuğu, `Etap M/N` hapı, faz noktaları (`GamePhaseDotsView`), `Eşleştir` / `Seç` / `Farklıyı At` mod rozeti, Kelime Asistanı çekmecesi ve zafer ekranı komple tek aktif temaya uyum sağlar.
- **Üst Satır:** Kapat (`xmark`), animasyonlu ilerleme çubuğu (`scaleEffect` ile `progressFraction`, minimum görünür genişlik `0.03`, aktif temanın gradyanı ve ince kenarlığıyla boyanır; **Günlük** destede `completedPhaseCount / totalPhaseCount` faz bazlı, **Normal** bölümlerde ise her etabın eşit `1 / etapSayısı` diliminde ilk `%40` Flashcard kart ilerlemesi + kalan `%60` o etabın dinamik oyun fazları şeklinde geri sıçramadan kademeli ilerler ve bölüm sonunda `1.0`'a ulaşır; VoiceOver: `"Bölüm ilerlemesi"`, normalde `"%XX"`, günlükte `"X / Y faz"`) ve Kelime Asistanı düğmesi (`AssistantButton`). *(Üst HUD'da seri/alev kapsülü yer almaz; en yüksek seri `MAX SERİ` olarak zafer ekranında gösterilir.)*
- **İkinci Satır (bölüm bitmediyse):** Sol tarafta `Bölüm X` / `Günlük` başlığı + aktif temayla renklendirilmiş `Etap M/N` hapı; sağ tarafta aktif oyunun `> 1` alt fazı varsa **Faz Göstergesi (`GamePhaseDotsView`)** (`2...6` fazda dairesel noktalar `● ○ ○`, `● ○ ○ ○ ○ ○`; 6 fazda sıkı `4pt` aralık; `> 6` fazda — ör. 5/6/10 terimli gruplarda 10, 15 veya 45 faz — taşmayı önlemek için aynı temalı kapsül içinde kompakt aktif nokta + monospaced `X/Y` sayacı `● 2/10`; aktif temanın yüzey kapsülü içinde aktif gösterge, tamamlanan faz halkaları ve kapsül kenarlığı tamamen `theme.primary` rengindedir, yanlış tekrarında aktif gösterge ve kapsül kenarlığı kehribara `ForestColor.warning` döner; Flashcard/Özet fazlarında gizlidir) ve hemen yanında aktif mod rozeti (`.fixedSize(horizontal: true, vertical: false)` ile satır kırmadan):
  - `.flashcard` (`Kartlar`, `rectangle.stack.fill`), `.basket` (`Özet`, `checklist`), `.match` (`Eşleştir`, `square.grid.2x2.fill`), `.quiz` (`Seç`, `bolt.circle.fill`) ve `.oddOneOut` (`Farklıyı At`, `scope`) rozetleri aktif uygulama temasının gradyanıyla (`activeTheme.gradient`) boyanır ve tema/mod geçişlerinde (`modeBadgeAnimationID`, `reduceMotion` uyumlu) yumuşak animasyonla renk değiştirir.
  - `.review` → `Tekrar` (`arrow.trianglehead.2.clockwise`, her durumda `ForestWarning → ForestError` gradyanı).

#### Ön Aşama (Yalnızca Normal Bölümler) — Flashcard Hızlı Tarama (`.flashcard`) ve Etap Özeti (`.flashcardSummary`)
- **Kapsam:** Yalnızca normal bölümlerde (`!level.isDaily`, `usesFlashcardScreening == true`) her 25 grupluk etabın başında çalışır. **Günlük (`daily_synonyms.csv`)** deste bu aşamayı atlayıp doğrudan Oyun 1 (`Eşleştir`) ile başlar.
- **Kelime Bazlı Deste ve Çakışma Aralıklı Sıralama (`makeFlashcardDeck` & `orderFlashcardCards`):** Etaptaki 25 `SynonymGroup` içindeki **her tekil `SynonymTerm`** ayrı bir `FlashcardCard` olarak desteye eklenir (~50–55 kart). Kartlar son 3 kartlık çakışmasız pencere (`library.groupsConflict`) ve yüksek kalan yük önceliğiyle rastgele sıralanır; böylece aynı grubun veya ortak köklü çok anlamlı grupların kartları art arda gelmez.
- **Minimal Fiziksel Deste Tasarımı ve Kart Etkileşimi (`FlashcardStageView` & `FlashcardDeckCardView`):**
  - **Büyük Dikey 4 Katmanlı Kimlik-Kararlı Fiziksel Deste:** Ekranın ortasında cömert dikey kart oranıyla (`maxWidth: 356`, `minHeight: 330`, `idealHeight: 456`, `maxHeight: 468`, `layoutPriority(1)`) `visibleFlashcards` (`prefix(4)`) üzerinden tek bir kimlik-kararlı `ForEach` ile en fazla **3 basamaklı deste kartı** (`offset y: 13 / 26 / 39pt`, yatay ölçek `0.94 / 0.88 / 0.82`) görünür; üst kart çekildikçe tüm deste uyumlu biçimde bir adım öne yükselir ve kart değişiminde `Transaction(disablesAnimations: true)` ile sıfır sıçrama ve sıfır yeniden kurulum sağlanır. Kartın hemen üstünde (`14pt` yakınlıkta) belirgin monospaced kalan kart kapsülü (`17pt heavy`, `52`) bulunur; sağ/sol yön okları veya fazlalık açıklamalar yer almaz.
  - **Temiz Ön/Arka Yüz, Büyük Tipografi ve Otomatik Telaffuz:** Kart üzerinde açıklama metni veya etiket gürültüsü bulunmaz. Ön yüzde merkeze oturan uyarlanabilir büyük tipografi (`44pt / 38pt / 32pt black rounded` + varsa bağlam ipucu) ve sağ üstte hoparlör düğmesi yer alır; kart açılır açılmaz (ilk kart dahil, `SpeechTaskOwner` izolasyonuyla Quiz `.onChange` çakışması olmadan; VoiceOver kapalı, uygulama aktif ve asistan kapalıyken `110ms` / Reduce Motion `60ms` sonrası) ön yüz kelimesi **otomatik seslendirilir** ve hoparlör ikonu animasyonlanır (etkileşim kilidi olmadan; hızlı kaydırmada önceki ses anında kesilir). Karta dokunulduğunda 3D Y ekseni dönmesiyle (`CardFlipFaceModifier`, `90°` tam değişim; Reduce Motion'da fade) arka yüz açılır ve üstte silik referans kelime ile ortada dokunulunca seslendirilen büyük eş anlamlı satırları (`> 3` eş anlamlıda `ScrollView`) görünür; arka yüz ve gölge yalnızca en üstteki aktif kart (`isTopCard`) için oluşturulur.
  - **Sola Kaydır (`✕`) — Bilmiyorum (`FlashcardSwipeDirection.unknown`):** Kart çevrilmiş olsun ya da olmasın sola kaydırıldığında (veya kartın hemen altındaki `✕ N` hapına dokunulduğunda) o kelimenin **tüm `SynonymGroup`'u anında çalışılacaklar listesine eklenir** ve o grubun destede bekleyen diğer kardeş kartları **otomatik kuyruktan düşürülür** (grup zaten listeye girdiği için boşa tekrar sorulmaz).
  - **Sağa Kaydır (`✓`) — Biliyorum (`FlashcardSwipeDirection.known` — Ekstra Sıkı Kelime Bazlı Doğrulama):** Kart çevrilmiş olsun ya da olmasın sağa kaydırıldığında (veya `✓ N` hapına dokunulduğunda) **yalnızca o tekil kelime kartı** geçilir; aynı gruptaki diğer kardeş kelimeler kuyrukta kalır ve rastgele karşına çıkmaya devam eder. Böylece 3'lü bir grupta 2 kelimeyi bilip 1'ini bilmediğin durumda o kelime gümbürtüye gitmez; bir grup yalnızca tüm kelimeleri sağa geçildiğinde `✓` sayacına eklenir.
  - **Manyetik Alt Kontroller (`✕ N` — `↩` — `✓ N`), Geri Al ve 120Hz Kaydırma Hijyeni:** Kartın hemen altında kompakt **`✕ N`** (çalışılacak grup sayısı), dairesel **`↩`** (`undoLastFlashcard`, `FlashcardHistorySnapshot` yığınından düşen kardeş kartlar dahil önceki hamleyi geri getirir) ve **`✓ N`** (tüm kelimeleri onaylanan grup sayısı) yer alır; kart sola/sağa sürüklendikçe ilgili `✕`/`✓` hapı büyüyüp parlayarak hedefi vurgular ve kart köşesinde dairesel `✕`/`✓` simgesi belirir. Kaydırma akışını hiç takmamak için Flashcard checkpoint'i her kartta değil; deste bittiğinde, kapatıldığında (`closeLevel`), arka plana geçildiğinde (`scenePhase != .active`) veya ekran kalktığında (`onDisappear`) `persistFlashcardProgressIfNeeded()` ile diske yazılır. `.flashcard` fazında sağ kenar asistan çekmecesi sürüklemesi (`isEdgeOpenEnabled = false`) devre dışı bırakılarak kart kaydırmasıyla çakışma önlenir (`AssistantButton` aktif kalır).
- **Etap Özeti (`.flashcardSummary` — `FlashcardSummaryView` & `FlashcardBasketGroupRow`):**
  - Destede kart kalmadığında açılır. Gereksiz üst özet kartı olmadan doğrudan sade `Çalışılacak` / `Bildiğim` sekme çubuğu yer alır; her kelime grubu **kendi ayrı kartında** (`cornerRadius: 18`, `spacing: 10`), gruptaki her kelime ise yumuşak çerçevesiz kapsül içinde (`theme.surfaceMuted`, dokunulunca seslendirilebilir) sunulur ve sağdaki sakin `xmark` / `plus` dairesel düğmesiyle gruplar listeler arasında tek dokunuşla taşınabilir.
  - **Dinamik Oyun Dağıtımı (`startPracticeFromFlashcardSummary`):**
    - **`0` bilmediğin grup:** Oyun fazları atlanır, etap doğrudan tamamlanır (`Etap X+1’e Geç` veya son etapsa `Bölümü Tamamla`); tüm bölüm 0 hata ve 0 çalışma adımıyla biterse `%100` doğruluk ve `3★` kazanılır.
    - **`1–2` bilmediğin grup (`< minimumMatchGroupCount = 3`):** 2–4 karoluk boş tahtayı önlemek için `Eşleştir` fazı atlanır; doğrudan **`Seç → Farklıyı At`** oyunları oynanır.
    - **`3+` bilmediğin grup:** Mevcut **`Eşleştir → Seç → Farklıyı At`** döngüsünün tamamı yalnızca çalışılacak gruplar üzerinden `EtapPhasePlanner` ile dinamik alt fazlara bölünerek oynanır (`Çalışmaya Başla (N)`).
  - **Tam Çeldirici Havuzu Koruması (`LevelEtap.allGroups`):** Çalışılacak listede yalnızca birkaç kelime kalsa bile `Seç` çeldiricileri (`levelTermPool`) ve `Farklıyı At` yabancı kelimeleri (`etap.allGroups` → `levelTermPool` → `globalTermPool`) etabın bildiğin kelimeleri dahil orijinal 25'lik havuzundan çekilmeye devam eder.

#### Oyun 1 — Faz 1: Akışlı Dağınık Eşleştirme (`.match`, Çoklu Alt Fazlı)
- **Görünür Çift Kapasitesi:** `targetVisiblePairs = 7` (aynı anda en fazla **14 karo**).
- **Grup-Ayrık Alt Fazlara Bölme (`makeMatchPhases` & `EtapPhasePlanner.buildPairPhaseBuckets`):** Etaptaki her `SynonymGroup` içindeki $n$ terimin tüm $\binom{n}{2}$ ikili kombinasyonu ayrı alt fazlara dağıtılır (`pairPhaseCount = max(maxGroupPairs, ceil(totalPairs / 15))`). Böylece **2'li, 3'lü, 4'lü, 5'li, 6'lı veya 10'lu grup fark etmeksizin hiçbir alt fazda aynı kelime grubundan 2 çift bulunmaz**, 25 satırlık 2'li etaplar `[13, 12]` şeklinde 2 kısa faza bölünür ve ortak köklü çok anlamlı gruplar çakışma en aza indirilecek şekilde ayrı alt fazlara yerleşir.
- **Kesin Çakışmasız Sıralı Akış (`popNextConflictFreePair`):** Tahtadaki çift sayısı (`activeMatchTiles.count / 2`) 7'nin altına düştüğünde `popNextConflictFreePair()` yalnızca tahtadaki aktif gruplarla çakışmayan adayları kabul eder ve bunlar arasında bekleyen kuyrukta çakışma yoğunluğu yüksek olan çok anlamlı ailelere öncelik verir. Çakışmasız aday kalmadığında **aynı grup veya çakışan aileden ikinci çift kesinlikle tahtaya eklenmez (`return nil`)**; tahta faz sonuna doğru doğal olarak daralır ve ekrandaki engelleyici çift eşleştirildiği anda bekleyen çift sıraya girer. Bu garanti sayesinde **ekranda aynı anda aynı kelimeden iki kopya veya aynı gruptan iki çift asla görünmez**.
- **Etkileşim Kuralları:**
  - İlk karoya dokunma: Karo seçilir (`selectedTile`), yükselme/renk değişimi (`scaleEffect(1.04)`, tema gradyanı, düz açı `0°`) uygulanır ve VoiceOver kapalıyken kelimenin gövdesi (`tile.term.word`) anında seslendirilir (`speaker.speak(_:)`). Tahta kilitlenmez; ses bitmeden başka bir karoya basılırsa önceki ses anında iptal edilip yeni tıklanan karo okunur.
  - Aynı karoya tekrar dokunma: Seçim iptal edilir (tekrar seslendirilmez).
  - Doğru eşleşme (`currentSelection.groupID == tile.groupID && currentSelection.term.id != tile.term.id`): Seçilen iki karo tahtadan kaldırılır, `matchedPairsInEtap += 1`, `completedSteps += 1`, `streak += 1` işlenir, yeni çakışmasız çift akıtılır ve `matchLayoutRevision += 1` ile mevcut karolar yeni konumlarına kayarken (`easeInOut 0.24s`) yeni karolar doğrudan yerlerinde belirir (`opacity 0→1, 0.18s`). İkinci karonun kelimesi önceki sesi kesip anında seslendirilir; kullanıcı beklemeden sıradaki karoya dokunabilir.
  - Yanlış eşleşme: Seçim temizlenir, iki karo `wrongTileIDs` içine alınarak kırmızı hata stiline ve sarsılma animasyonuna (`ShakeModifier`) girer; 280ms sonra hata görünümü sıfırlanır. Her iki karonun tahtadaki aktif eş anlam çifti (`MatchPair.makePairKey`) `matchMistakePairs` sözlüğüne (ve karo kimlikleri `mistakeTileIDsInCurrentRound` kümesine) kaydedilir, `streak = 0`, `mistakes += 1`. İkinci karonun kelimesi önceki sesi kesip anında seslendirilir; tahta kilitlenmez.
- **Alt Faz ve Oyun Bitişi:** Aktif eşleştirme alt fazının tahtası ve bekleyen kuyruğu boşaldığında (`activeMatchTiles.isEmpty && remainingMatchPairs.isEmpty`), `180ms` sonra:
  - `matchMistakePairs` doluysa → **Faz 2 (`.matchMistakeReview`)** (aynı faz noktasında, o alt fazın hataları tekrarlanır)
  - Boşsa ve Eşleştirme oyununun sonraki alt fazı varsa → **sonraki Eşleştirme alt fazı** (`currentMatchPhaseIndex += 1`, yeni `MatchStageData`)
  - Tüm Eşleştirme alt fazları bittiyse → doğrudan **Oyun 2: Çoktan Seçmeli Sınav (`.quiz`)** Faz 1'e geçilir.

#### Oyun 1 — Faz 2: Eşleştirme Yanlış Tekrarı (`.matchMistakeReview`)
- Yalnızca aktif eşleştirme alt fazında hata yapılan spesifik eş anlam çiftlerinden (`matchMistakePairs`) taze çiftler oluşturulur.
- Üst başlık kehribar renkte `"Yanlış Tekrarı"`, tahta radyal gradyanı ile HUD aktif faz noktası ve kapsül kenarlığı uyarı tonuna (`ForestColor.warning`) döner; tamamlanan önceki faz noktaları aktif tema rengini korur ve aktif faz indeksi değişmez.
- **Tur Bazlı Tekrar Kuralı (`matchMistakePairs`):** Tekrar turu sırasında yanlış eşleştirilen karoların aktif çiftleri yeniden `matchMistakePairs` içine kaydedilir; ancak bu çiftler mevcut tur bitmeden tahtaya veya `remainingMatchPairs` kuyruğuna geri eklenmez. Tahta tamamen boşaldığında (`180ms` sonra):
  - `matchMistakePairs` doluysa → yalnızca o turda hata yapılan çiftlerden oluşan taze bir **`.matchMistakeReview`** turu başlatılır.
  - Boşsa (tüm çiftler temiz eşleştirildiyse) → varsa **sonraki Eşleştirme alt fazına**, tüm Eşleştirme alt fazları bittiyse **Oyun 2 (`.quiz`)** Faz 1'e geçilir.
- **Skor Etkisi:** Her eşleşme mevcut tur sayacını (`matchedPairsInEtap`) ilerletir ancak `completedSteps`'i artırmaz (`incrementCompletedSteps: false`). Yalnızca o turda hiç hata yapılmamış temiz karolarla yapılan eşleşmeler (`!mistakeTileIDsInCurrentRound.contains(...)`) `streak` ve `maxStreak`'i artırır. Tekrardaki yanlışlar `mistakes`'i artırır ve `streak`'i sıfırlar.

#### Oyun 2 — Faz 3: Çoktan Seçmeli Sınav (`.quiz`, Çift Yönlü & Çoklu Alt Fazlı)
- `buildQuizPhases` etabın tüm gruplarını `EtapPhasePlanner.buildQuizPhaseBuckets` üzerinden grup-ayrık ve dalga aralıklı alt fazlara ayırır (`quizPhaseCount = max(maxGroupQuizQuestions, ceil(totalQuizQuestions / 15))`); her alt fazdaki sorular `orderQuizQuestions` ile çakışma aralıklı sıralanır:
  - **2 terimli grup (`terms.count == 2`):** **Her iki yönde toplam 2 soru** (`A → B` ve `B → A`) üretilir ve `selectSpacedBucketPair` ile **en az `quizPhaseCount / 2` faz aralıklı** farklı alt fazlara yerleştirilir (ör. 4 fazda Faz 1↔3 veya Faz 2↔4, 6 fazda Faz 1↔4 / 2↔5 / 3↔6, 2 fazda Faz 1↔2). Böylece iki kelimenin her biri mutlaka soru kartına (ve otomatik sesli okumaya) çıkar; ters yön aynı fazda veya hemen ertesi fazda kopya oluşturmadan aralıklı hatırlamayla test edilir.
  - **3+ terimli grup (`terms.count > 2`):** Gruptaki **tüm $\binom{n}{2}$ eş anlam çifti** dengeli turnuva yönelimiyle (`makeBalancedPairs`) her terim hem soru hem cevap konumuna eşit yakınlıkta olacak biçimde **tamamen ayrı alt fazlara 1'er soru** olarak dağıtılır (ör. 3 terimli `a, b, c` → 3 ayrı fazda `a→b`, `b→c`, `c→a`; 4 terimli grup → 6 ayrı fazda 6 ikili; 5 terimli → 10 ayrı faz; 6 terimli → 15 ayrı faz; 10 terimli → 45 ayrı faz). Böylece **hiçbir Quiz alt fazında aynı kelime grubundan 2 soru asla gelmez**. `orderQuizQuestions` ayrıca her alt faz içinde 2 soruluk yakın pencereyle ortak köklü çok anlamlı grupların arka arkaya gelmesini engeller.
- **Soru Kartı (`QuizStageView`):** Üst satırda sol tarafta aktif alt fazın `M/N` soru sayacı kapsülü (`1/10`, `3/25` vb., `session.quizProgress`, `.monospacedDigit()`, VoiceOver: `"N sorudan M."`; yanlış tekrarında gizlenir), ortada `"Eş anlamlısını seç"`, sağ tarafta seslendirme düğmesi (`speaker.wave.2.fill`, yalnızca hedef kelime okunurken `.symbolEffect(.variableColor.iterative)`), altta ise büyük puntolu hedef kelime (`27pt`, varsa parantezli bağlam ipucu kapsülü) yer alır. Soru kartı açıldığında (VoiceOver kapalı ve uygulama aktifken) soru geçiş animasyonu (`220ms` yatay kayma / Reduce Motion'da `140ms` opaklık geçişi) tamamlandıktan hemen sonra (`240ms`, Reduce Motion açıkken `150ms`; eşleştirme fazının son kelimesi hâlâ okunuyorsa bitimi beklendikten sonra) hedef kelime otomatik olarak seslendirilir. **Şıklar ve hoparlör düğmesi ses sırasında kilitlenmez** — kullanıcı ses bitmeden doğrudan şık seçebilir veya hoparlöre tekrar dokunabilir.
- **Seçenekler (`QuizOptionButton`):** A, B, C, D etiketli 4 seçenek (en az 1 doğru + en fazla 3 çakışmasız çeldirici).
- **Etkileşim Kuralları:**
  - Yanlış seçenek seçildiğinde: Seçenek kırmızıya döner, sarsılır, soluklaşır (`opacity 0.65`) ve devre dışı kalır; sorunun spesifik eş anlam çifti (`{prompt, correctAnswer}`) `quizMistakePairs` sözlüğüne eklenir, `streak = 0`, `mistakes += 1`. Seçilen şıkkın kelimesi (`option.word`) mevcut sesi anında iptal ederek seslendirilir; kalan şıklar ve hoparlör düğmesi kilitlenmeden anında seçilebilir kalır.
  - Doğru seçenek seçildiğinde: Seçenek yeşile döner (`ForestColor.successSurface` + `checkmark.circle.fill`) ve çift tıklamayı önlemek için yalnızca bu soru geçişi boyunca `.allowsHitTesting(selectedCorrectID == nil)` uygulanır; `completedSteps += 1` ve ilk denemede bilindiyse (`cleanHit = selectedWrongOptionIDs.isEmpty`) `streak += 1` işlenir. VoiceOver kapalı ve uygulama aktifken seçilen doğru şıkkın kelimesi mevcut sesi keserek `speaker.speakAndWait(option.word)` ile **sonuna kadar okunur**; telaffuz tamamlandıktan (+ `55ms` nefes payı ve en az `240ms` temiz / `300ms` yanlış sonrası görsel onay tabanı dolduktan) sonra `session.advancePendingQuizQuestion()` ile sıradaki soruya, alt faza veya aşamaya geçilir (VoiceOver açıkken doğrudan `240/300ms` zamanlayıcıyla geçilir).
- **Alt Faz ve Oyun Bitişi:** Aktif sınav alt fazındaki tüm sorular bitince:
  - `quizMistakePairs` doluysa → **Faz 4 (`.quizMistakeReview`)** (o alt fazın hataları tekrarlanır)
  - Boşsa ve Sınav oyununun sonraki alt fazı varsa → **sonraki Sınav alt fazı** (`currentQuizPhaseIndex += 1`)
  - Tüm Sınav alt fazları bittiyse → **Oyun 3: Farklıyı At (`.oddOneOut`)** Faz 1'e geçilir.

#### Oyun 2 — Faz 4: Sınav Yanlış Tekrarı (`.quizMistakeReview`)
- Aktif sınav alt fazında hata yapılan her eş anlam çifti (`quizMistakePairs`) için bir `MistakeReviewItem` oluşturulur (`requiredCleanHits = quizReviewMasteryHits = 1`, `cleanHits = 0`).
- Üstte `MistakeReviewBannerView` görünür (`"Yanlış Tekrarı"` ve `"X kelime kaldı"`; `requiredCleanHits > 1` yapılandırılırsa otomatik olarak dolu/boş yeşil nokta göstergesine geçer) ve HUD aktif faz noktası ile kapsül kenarlığı kehribar tonuna döner.
- **Soru Seçimi (`pickNextReviewQuestion`):**
  - Henüz ustalaşılmamış (`!isMastered`) öğeler arasından, mümkünse bir önceki sorudan farklı ve çakışmayan grup (`lastReviewedItemID` / `lastReviewedGroupID`) seçilir.
  - İlk tekrarda kullanıcının hata yaptığı soru yönü (`preferredInitialPromptID`) sorulur; aynı çift tekrar sorulursa diğer terim yönüne (`lastPromptID` değişimi) geçilir.
- **Ustalık Kuralı:**
  - Tek seferde doğru (`cleanHit`): `cleanHits += 1`, `streak += 1` (`completedSteps` artmaz). Seçilen doğru şık `speakAndWait` ile telaffuzu tamamlanana kadar okunur (+ `55ms` nefes payı, minimum `200ms` görsel onay tabanı) ve ardından sıradaki soruya geçilir.
  - Yanlış seçim: `cleanHits = 0` sıfırlanır, `mistakes += 1`, `streak = 0`; seçilen yanlış şık önceki sesi keserek anında seslendirilir ve kalan şıklar kilitlenmeden seçilebilir kalır. Doğru şık bulununca telaffuzunun bitimi (+ `55ms`, minimum `280ms` taban) beklendikten sonra sıradaki soruya geçilir ancak bu çift ustalaşmamış olarak havuzda kalır.
- Tüm öğeler `isMastered` olduğunda varsa **sonraki Sınav alt fazına**, tüm Sınav alt fazları bittiyse **Oyun 3 (`.oddOneOut`)** Faz 1'e geçilir.

#### Oyun 3 — Faz 5: Farklıyı At — 3'lü Kart Hızlı Tekrarı (`.oddOneOut`, Çoklu Alt Fazlı)
- `buildOddOneOutPhases` etabın yabancı aday bulunabilen tüm gruplarındaki $\binom{n}{2}$ eş anlamlı kombinasyonları `EtapPhasePlanner.buildPairPhaseBuckets` üzerinden grup-ayrık alt fazlara (`pairPhaseCount = max(maxGroupPairs, ceil(totalPairs / 15))`) dağıtır ve her alt faz için 3 kartlık hızlı tarama soruları üretir (**2'si aynı eş anlam çiftinden, 1'i çakışmasız yabancı kelime `oddTerm`**; hiçbir alt fazda aynı kelime grubundan 2 soru yer almaz).
- **Dengeli Etap İçi Yabancı Seçimi (`pickOddTerm`):** Yabancı kelime öncelikle **mevcut etabın 25 satırlık tam terim havuzundan** (`etapPool`, yetmezse `levelTermPool` → `globalTermPool`) seçilir; `library.groupsConflict` ve `areRelated` ile eş anlamlı çiftle çakışmayan adaylar filtrelenir ve tüm alt fazlar boyunca paylaşılan `intruderUsageCounts` sayesinde etap içindeki kelimeler yabancı konumuna dengeli dağıtılır. `orderOddOneOutQuestions` her alt faz içinde 2 soruluk yakın pencereyle aynı grup/ortak kök ailesinin ve aynı yabancı kelimenin art arda gelmesini engeller.
- **Görünüm (`OddOneOutStageView` & `OddOneOutCardButton`):** Üstte kompakt `"Eş anlamlı olmayanı seç"` / `"2'si eş anlamlı, 1'i farklı"` yönerge kartı + aktif alt fazın `M/N` sayacı (`1/14`, `1/13` vb.), altında 3D alt dudaklı ve numaralı (`1`, `2`, `3`) 3 geniş kelime kartı yer alır. Bu fazda **titreşim (haptic) kullanılmaz** ve **otomatik soru seslendirmesi yapılmaz**.
- **Etkileşim Kuralları:**
  - **Yanlış karta (2 eş anlamlıdan birine) dokunma:** Kart kırmızı hata stiline (`ForestColor.errorSurface`, `Eş anlamlı` + `xmark.circle.fill`) girer, `ShakeModifier` ile sarsılır ve devre dışı kalır; çift `oddOneOutMistakePairs` içine kaydedilir, `streak = 0`, `mistakes += 1`. VoiceOver kapalıyken dokunulan kartın kelimesi (`term.word`) önceki sesi keserek anında seslendirilir (`speaker.speak(_:)`).
  - **Doğru karta (yabancı kelimeye) dokunma:** Dokunulan yabancı kart `"Farklı"` + `checkmark.circle.fill` (aktif etabın `theme.primary` rengi) etiketiyle geri çekilerek elenir (`scale 0.95`, `offset x: +10`, Reduce Motion'da yalnızca yumuşak opaklık), kalan 2 eş anlamlı kart ise yeşil vurguyla (`ForestColor.successSurface`, `link` ikonu, `"Eş anlam"` + `checkmark.circle.fill`, `scale 1.02`) parlayarak çifti pekiştirir. VoiceOver kapalıyken dokunulan kelimenin telaffuzu anında çalınır (`speaker.speak(_:)`). `completedSteps += 1` ve ilk denemede bilindiyse `streak += 1` işlenir; `480ms` (yanlış sonrası `560ms`) görsel onay penceresi ardından sıradaki 3'lü soruya geçilir.
- **Alt Faz ve Oyun Bitişi:** Aktif Farklıyı At alt fazındaki tüm sorular bitince:
  - `oddOneOutMistakePairs` doluysa → **Faz 6 (`.oddOneOutMistakeReview`)** (o alt fazın hataları tekrarlanır)
  - Boşsa ve Farklıyı At oyununun sonraki alt fazı varsa → **sonraki Farklıyı At alt fazı** (`currentOddOneOutPhaseIndex += 1`)
  - Tüm Farklıyı At alt fazları bittiyse → `completeCurrentEtap()` çağrılır.

#### Oyun 3 — Faz 6: Farklıyı At Yanlış Tekrarı (`.oddOneOutMistakeReview`)
- Aktif Farklıyı At alt fazında hata yapılan her eş anlam çifti (`oddOneOutMistakePairs`) için `MistakeReviewItem` (`requiredCleanHits = oddOneOutReviewMasteryHits = 1`) oluşturulur; üstte `MistakeReviewBannerView` görünür ve yönerge kartı ile HUD aktif faz noktası ve kapsül kenarlığı kehribara (`ForestColor.warning`) döner.
- `pickNextOddOneOutReviewQuestion()` henüz ustalaşılmamış çiftlerden çakışmasız birini seçer ve `oddOneOutLastIntruderByItemID` / `lastOddOneOutReviewIntruderWord` sayesinde mümkünse bir öncekinden **farklı** taze bir yabancı kelime atar.
- Tek seferde doğru (`cleanHit`): `cleanHits += 1`, `streak += 1` (`completedSteps` artmaz), `440ms` sonra sıradaki soruya geçilir. Yanlış dokunma `cleanHits = 0`, `mistakes += 1`, `streak = 0` işler; doğru bulununca `540ms` sonra geçilir ancak çift havuzda kalır. Dokunulan her kart yine titreşimsiz ve anında seslendirilir.
- Tüm öğeler `isMastered` olduğunda varsa **sonraki Farklıyı At alt fazına**, tüm Farklıyı At alt fazları bittiyse `completeCurrentEtap()` çağrılır.

#### Faz ve Etap Checkpoint Kaydı ile Zafer Ekranı
- **Her Faz Tamamlandığında Otomatik Sessiz Checkpoint ve Global Tema İlerlemesi:** Bir alt faz (varsa kendi yanlış tekrarıyla birlikte) temiz tamamlandığında üst ilerleme çubuğu (`completedPhaseCount`) bir adım ilerler, `onAdvanceTheme()` ile global uygulama teması 10'luk tekrarsız torbadan sıradaki temaya geçer ve `LevelCheckpoint` ekranda ek bir uyarı/toast balonu göstermeden anında `onSaveCheckpoint` → `ProgressStore.saveCheckpoint` ile diske yazılır:
  - **Aynı oyunda sonraki alt faza geçiş (`Eşleştir` / `Seç` / `Farklıyı At` Faz `k` → Faz `k+1`):** Aktif oyunun tüm alt-faz çift dilimleri (`savedStagePhases`) ile birlikte `resumeStage` ve `resumeSubPhaseIndex = k` sessizce kaydedilir, tema ilerler ve doğrudan Faz `k+1`'e geçilir. Kullanıcı uygulamadan çıkıp döndüğünde doğrudan Faz `k+1`'den, önceki fazdaki çiftleri tekrarlamadan devam eder.
  - **Oyun geçişi (`Eşleştir` → `Seç`, `Seç` → `Farklıyı At`):** Yeni oyunun `resumeSubPhaseIndex = 0` başlangıç konumu sessizce kaydedilir (`savedStagePhases = nil`), tema ilerler ve doğrudan sonraki oyuna geçilir.
  - **Ara Etap Bitişi (`currentEtapIndex + 1 < etaps.count`):** `onAdvanceTheme()` ile global uygulama teması ilerler, sonraki etabın başı (normal bölümlerde `resumeStage = .flashcard`, günlük destede `resumeStage = .match`, `completedEtapCount = finishedEtapNumber`, `resumeSubPhaseIndex = 0`) checkpoint olarak sessizce kaydedilir ve doğrudan sıradaki etaba geçilir.
- **Son Etap Bitişi (`finishLevel`):**
  - `onAdvanceTheme()` ile global tema ilerler, `isLevelComplete = true`, `popBurstTrigger += 1` (`PopBurstView` parçacık kutlaması).
  - `LevelPlayView.onChange(of: session.isLevelComplete)` tetiklenir ve `progress.recordCompletion(levelNumber:stars:accuracy:)` çağrılır (en iyi yıldız/doğruluk saklanır, bölümün checkpoint'i silinir).
  - `LevelVictoryView` açılır: 160ms aralıklarla 3 yıldız animasyonu (ortadaki yıldız `48pt` ve `-8pt` yükseltilmiş, yanlar `38pt`), normal bölümlerde `"Bölüm X Tamamlandı!"` + sonraki bölüm açıldı rozeti (veya `"Tüm bölümleri tamamladın!"`) + Flashcard özet hapı (`"100 gruptan X’ini biliyordun • Y grup pekiştirildi"` veya `"100 kelime grubunun tamamını biliyordun!"`), Günlük destede ise `"Günlük Çalışma Tamamlandı!"` + `"Bugünkü kelimeleri başarıyla pekiştirdin!"` (sonraki bölüm açma ve flashcard özet rozeti yok), 3 istatistik hapı (`DOĞRULUK`, `MAX SERİ`, `HATA`) ve aksiyon düğmeleri (`Bölüm X+1` / `Bölümlere Dön`, `Tekrar`, `Bölümler`).

### 2.4 Puanlama, İlerleme ve Yıldız Formülleri

| Metrik | Formül / Kural | Açıklama |
|---|---|---|
| `totalSteps` | `max(1, Σ etap.baseStepCount)` | `baseStepCount = etap.matchPairCount + quizQuestionCount + oddOneOutQuestionCount` (tüm oyun alt fazlarındaki toplam temel adımlar). Hata tekrarları `totalSteps`'e eklenmez. |
| `completedSteps` | Ana Eşleştirme çiftleri + Ana Sınav soruları + Ana Farklıyı At soruları | Yalnızca `.match`, `.quiz` ve `.oddOneOut` fazlarındaki tamamlamalarda artar; checkpoint'ten dönüşte kaldığı değerden devam eder. |
| `completedEtapCount` | `isLevelComplete ? etaps.count : currentEtapIndex` | Tamamlanan etap sayısı (`0...etaps.count`). |
| `totalPhaseCount` | `Σ (etap.matchPhaseCount + quizPhaseCount + oddOneOutPhaseCount)` | Bölümdeki tüm etap ve 3 oyun boyunca toplam alt faz sayısı. |
| `completedPhaseCount` | Önceki etapların faz toplamı + aktif etaptaki tamamlanan alt fazlar | Bölümdeki her alt faz (Eşleştir / Seç / Farklıyı At) bittiğinde `+1` artar (`0...totalPhaseCount`). |
| `progressFraction` | Günlük: `completedPhaseCount / totalPhaseCount`; Normal: etap başına eşit `1 / N` dilim (`%40` Flashcard + `%60` çalışma fazları) | Üst ilerleme çubuğu oranı; normal bölümlerde çalışılacak grup sayısından bağımsız geri sıçramadan kademeli ilerler ve bölüm sonunda `1.0` olur. |
| `accuracy` | `round(completedSteps / (completedSteps + mistakes) × 100)` | Hiç deneme yoksa (`0` bilmediği grupla geçildiyse dahil) `100`. **Tüm fazlardaki** (tekrar turları dahil) yanlışlar `mistakes`'i artırarak doğruluğu etkiler. |
| `earnedStars` | `≥ 92% → 3★`, `≥ 80% → 2★`, `< 80% → 1★` | Bölüm tamamlandığında en az 1 yıldız garanti edilir. |
| `bestStars` / `bestAccuracy` | `max(eski, yeni)` | `ProgressStore` her zaman bölüm başına en yüksek başarıyı korur. |
| `streak` / `maxStreak` | Temiz eşleşme/cevapta `+1`, herhangi bir yanlışta `0` | Hata tekrarı turlarındaki temiz cevaplar da seriyi artırır. |

### 2.5 Cihaz İçi Yapay Zeka Kelime Asistanı (`AssistantDrawerContainer`, `WordAssistantView` & `WordAssistantModel`)
- **Sağdan Açılan Çekmece (Trailing Slide-Over Drawer):** Asistan alt sayfa (`.sheet`) yerine ekranın sağından kayan bir yan çekmece (sağ taraftan açılan hamburger menü deseni) olarak açılır (`min(ekranGenişliği × 0.88, 420pt)`):
  - **İki Açılış Yolu:** (1) `LevelPlayView` üst barındaki `sparkles` (`AssistantButton`) düğmesine dokunmak veya (2) ekranın en sağ kenarından (`32pt` kenar bölgesi) sola doğru interaktif kaydırmak (`TrailingDrawerPanGesture`). Sağ kenarda sistem alt çubuğuna benzer ince bir dikey görsel ipucu hapı (`4 × 42pt`) yer alır ve çekmece açıldıkça solar. *(Normal bölümlerde `.flashcard` fazında kart sürüklemesiyle çakışmayı önlemek için sağ kenardan açma ve kenar ipucu hapı `isEdgeOpenEnabled = false` ile geçici olarak devre dışı bırakılır; üst `AssistantButton` ve açık çekmeceyi sağa kaydırarak kapatma aktif kalır.)*
  - **Üç Kapanış Yolu:** Çekmece başlığındaki `xmark` düğmesi, soldaki karartılmış arka plana dokunmak veya çekmece/arka plan üzerinde sağa doğru interaktif kaydırmak (sohbet `ScrollView` dikey kaydırmasını ve metin alanındaki yatay imleç düzenlemesini bozmaz). Çekmecenin sol kenarında kaydırma ipucu veren dikey tutamaç hapı (`4 × 38pt`) bulunur.
  - **Ses & Klavye İzolasyonu:** Açılış veya kenar sürüklemesi başladığı anda bekleyen otomatik seslendirme ve aktif oyun konuşması `cancelSpeech(deactivateAudioSession: false)` (`speaker.cancelCurrentSpeech()`) ile anında kesilir; sıcak ses oturumu kapatılmadığı için çekmece içindeki bir kelime çipine dokunulduğunda ses `< 10 ms` içinde soğuk başlatma olmadan çalar (dokunulmazsa `8.0 s` boşta kalma sonunda, arka plana geçişte, VoiceOver açıldığında veya bölüm kapanışında otomatik pasif edilir). Çekmece içinde klavye açıldığında `AssistantComposerBar` klavye üstüne yükselirken arkadaki oyun katmanı `.ignoresSafeArea(.keyboard)` sayesinde yeniden boyutlanmaz (eşleştirme karoları yerinden oynamaz).
- **Bağlam Farkındalığı (`AssistantContext` & `AssistantContextKey`):**
  - Flashcard fazında (`.flashcard`): Kart ön yüzdeyken (`!isCurrentFlashcardFlipped`) spoyler vermemek için **yalnızca ön yüzdeki kelime** (`[card.frontTerm]`) gönderilir; kart çevrildikten sonra (`isCurrentFlashcardFlipped`) ön yüz + arka yüzdeki tüm eş anlamlılar çip olarak sunulur.
  - Etap özeti fazında (`.flashcardSummary`): Çalışılacak listedeki tüm terimler tekilleştirilip **alfabetik sırada** gönderilir.
  - Eşleştirme fazında: Ekrandaki tüm aktif karoların terimleri tekilleştirilip **alfabetik sırada** gönderilir (böylece eş anlamlı çiftler yan yana gelip spoyler oluşturmaz!).
  - Sınav fazında: `[question.prompt] + question.options` tekilleştirilerek gönderilir.
  - Farklıyı At fazında: Ekrandaki 3 kart (`question.cards`) tekilleştirilip **alfabetik sırada** gönderilir (konum/çift ipucu vermeden spoylersiz bağlam).
  - Her bağlam, aktif oyun oturumu (`sessionID`), etap, faz, oyun içi alt faz indeksi (`gameSubPhaseIndex`), bölüm bitiş durumu, aktif tahta/soru kimliği ve eşleştirme karolarının kimliklerinden oluşan bir `AssistantContextKey` taşır.
- **Hızlı Kelime Çipleri (`AssistantWordGridView`):** `WordFlowLayout` ile sarılan kapsül çipler; tek dokunuşla `"<term.raw>" ne demek?` sorusunu gönderir (veya Apple Intelligence hazır değilse çevrimdışı çeviriyi açar) ve aynı anda `onSpeakTerm` → `LevelPlayView.speakAssistantTerm(_:)` üzerinden kelimenin ana gövdesini (`term.word`) İngilizce olarak seslendirir (VoiceOver kapalı ve uygulama aktifken, önceki sesi anında keserek).
- **Serbest Metin Çubuğu (`AssistantComposerBar`) ve Sorgu Normalizasyonu (`AssistantQueryNormalizer`):** Kullanıcı ekrandaki veya havuz dışındaki bir İngilizce kelimeyi/ifadeyi doğrudan yazabilir (ör. `ubiquitous`, `give up`, `"indispensable" ne demek?`, `employ` → ekrandaki `employ (staff)` ile bağlamsal eşleşme; iOS kıvrık kesme işaretleri `’` → `'` kanonikleştirilir) ya da mevcut kelime üzerine takip sorusu (`başka bir örnek ver`, `daha basit anlat`) sorabilir. Tekil kelime/ifade aramaları kalıcı önbellekten yararlanır; bağlama dayalı takip soruları önbelleklenmeden aktif LLM oturumunda yanıtlanır. Yanıt üretilirken gönder düğmesi kırmızı `Durdur` (`stop.fill`) düğmesine dönüşür.
- **Sohbet Geçmişi, Kalıcı Yerel Önbellek (`AssistantAnswerCache`) ve Yerinde Yeniden Oluşturma:**
  - `WordAssistantModel`, `ContentView` düzeyinde yaşar ve `LevelPlayView`'a enjekte edilir; aynı sayfada ve aynı kelimeler ekrandayken çekmece kapatılıp tekrar açıldığında mesaj geçmişi korunur.
  - **Kalıcı İki Katmanlı Önbellek (RAM + Atomik JSON):** Onaylanan tüm kelime açıklamaları (hem çipler hem serbest metin tekil kelime/ifade sorguları) dil ve bağlam anahtarıyla (`"tr|employ (staff)"` / `"en|..."`) RAM'de `O(1)` hızda ve arka planda `Application Support/SynPop/assistant-answer-cache-v1.json` dosyasında kalıcı olarak saklanır (**1.000 terim** kapasite, gerçek **LRU** tahliyesi, `promptVersion` doğrulaması, `isExcludedFromBackup = true`). Uygulama açılışında disk okuması yapılmaz; çekmece ilk açıldığında paralel olarak arka planda ön yüklenir (`preload()`).
  - **Önbellek Öncelikli Çevrimdışı/Termal Erişim:** Daha önce kaydedilmiş bir kelime tekrar sorulduğunda yapay zeka çıkarımı çalıştırılmadan `< 1 ms` içinde anında getirilir; bu akış Apple Intelligence geçici olarak hazır değilken (`!availability.isReady`) veya telefon `.critical` termal durumdayken dahi çalışır.
  - **Kayıtlı Etiketi ve Yerinde Yeniden Oluşturma:** Önbellekten getirilen balonlarda sade `"Kayıtlı"` (`bolt.fill`) etiketi görünür. Tamamlanan her kelime açıklamasının altında (Apple Intelligence hazırken) **`Yeniden oluştur`** düğmesi bulunur; dokunulduğunda mesaj balonu yerinde yenilenir ve yeni açıklama başarılı olursa disk önbelleğini günceller (iptal/hata/kritik sıcaklık durumunda eski geçerli yanıt ve disk kaydı korunur).
  - **Önbellek Sonrası Takip Sorusu Köprüsü:** Önbellekten getirilen bir kelimenin hemen ardından kullanıcı takip sorusu yazarsa (`başka bir örnek ver` gibi), son önbellek cevabı yeni `LanguageModelSession` ilk prompt'una spoylersiz biçimde köprülenir (`CachedExchangeContext`).
  - **Sayfa / Yeni Kelime Değişiminde Otomatik Temizleme:** Bölüm/günlük deste açma-kapama-tekrarlama, etap geçişi, faz değişimi, yeni çoktan seçmeli soru, zafer ekranı veya eşleştirme tahtasında görünür kelimelerin değişmesi (`AssistantContextKey` değişimi) durumunda `WordAssistantModel.syncContext(key:)` / `clearMessages(resettingContext:)` çağrılarak sohbetteki tüm yazılar ve aktif LLM oturumu otomatik silinir; kalıcı sözlük önbelleği (`AssistantAnswerCache`) korunur.
  - Üst bardaki `arrow.counterclockwise` düğmesi (`resetConversation`) yalnızca ekrandaki sohbet mesajlarını ve aktif LLM oturumunu temizler; kalıcı sözlük önbelleğini silmez.
- **Spoylersiz Yapılandırılmış Çıktı Formatı (`@Generable` + `@Guide`):**
  - Kelime aramalarında (`matchedTerm != nil`, çip, metin veya yeniden oluşturma) `FoundationModels` yönlendirmeli üretimi (`TurkishTermExplanation`: `turkishMeaning`, `englishExample`, `turkishTranslation`; İngilizce yedekte `EnglishTermExplanation`: `meaning`, `englishExample`) kullanılır; dolgu cümleleri, etiket tekrarları ve örnek cümlenin Türkçeye kayması yapısal olarak engellenir.
  - `**Anlamı:**` Yalnızca 1–5 kelimelik kısa ve net Türkçe karşılık (tam cümle ve dolgu ifadesiz).
  - `**Örnek:**` Sorulan İngilizce ifadeyi içeren 1 kısa doğal **İngilizce** cümle (`5–10 kelime`) ve altında Türkçe çevirisi.
  - Parantezli bağlam varsa yalnızca o anlam açıklanır.
  - **Kesin kural:** Cevapta İngilizce eş anlamlı kelimelere yer verilmez.
  - Takip soruları (`matchedTerm == nil`) en fazla 2 kısa cümleyle serbest metin akışından yanıtlanır.
- **Çok Katmanlı Çevrimdışı Yedekleme (`Translation` Framework):**
  1. **Apple Intelligence Hazır + Türkçe Destekli:** Doğrudan Türkçe cihaz içi yanıt.
  2. **Apple Intelligence Hazır + Türkçe Desteksiz (`usesEnglishFallbackMode`):** İngilizce sözlük açıklaması üretilir ve her asistan balonunun altında **`Türkçeye Çevir`** düğmesi çıkar → iOS sistem çevrimdışı çeviri sayfasını (`.translationPresentation`) açar.
  3. **Apple Intelligence Kullanılamıyor (`deviceNotEligible`, `appleIntelligenceNotEnabled`, `modelNotReady`):** Üstte uyarı şeridi ve yenileme düğmesi gösterilir; kelime çipine dokunmak veya metin göndermek doğrudan Apple'ın `.translationPresentation` çevrimdışı çeviri sheet'ini açar.
  4. **Hata veya Kritik Sıcaklık Durumu:** Hata mesaj balonunun altında **`Çevrimdışı Çevir`** düğmesi görünür ve doğrudan ilgili kelimeyi (`fallbackQuery`) çeviri sheet'ine aktarır.

### 2.6 İngilizce Telaffuz (`WordSpeaker`)
- **Uygulama Kökünde Paylaşımlı Örnek, Paralel Splash Ön Isıtması (`warmUp()`) ve Tahta Ön Hazırlığı (`prepareForPlayback(preheating:)`):** `WordSpeaker`, `SynPopApp` düzeyinde tek bir `@State` örneği olarak tutulur ve `ContentView` → `LevelPlayView` zincirine enjekte edilir. Tüm ses sentezleme, sessizlik kırpma, `AVAudioEngine` / `AVAudioPlayerNode`, `AVSpeechSynthesizer` ve `AVAudioSession` işlemleri ana iş parçacığını (MainActor) hiç bloklamadan özel seri arka plan kuyruğunda (`SynPop.WordSpeaker.Engine`) yürütülür. Açılış ekranında (`SplashView`) VoiceOver kapalıyken `speaker.warmUp()` çağrılır: İngilizce ses ve `audioFileSettings[AVSampleRateKey]` örnekleme hızı çözülür, `AVSpeechSynthesizer.write(_:toBufferCallback:)` ile `"hello"` kelimesi gerçek `0.9×` hızında sentezlenirken **paralel olarak** `.mixWithOthers` oturumuyla `AVAudioEngine` + `AVAudioPlayerNode` kurulup 32 örneklik sıfır genlikli sessiz tamponla CoreAudio HAL uyandırılır (`0.35 s` HAL tampon koruyucusu, `3.5 s` toplam üst sınır; gerçek sentez hızı farklı çıkarsa tek seferlik yeniden bağlanma yapılır; tampon üretmeyen nadir seslerde `.mixWithOthers` + `volume = 0.0` doğrudan `speak(_:)` yedeğine geçer). Ön ısıtma bittiğinde `AVAudioEngine` durdurulur ancak `.mixWithOthers` ses oturumu hemen kapatılmak yerine `8.0 s` boşta kalma penceresiyle sıcak tutulur (böylece `LevelMapView` üzerinden bölüme geçerken CoreAudio HAL uykuya geçmez ve `.AVAudioEngineConfigurationChange` tetiklenmez; arka plana geçişte `ContentView` `speaker.stop()` ile anında kapatır). Oyun ekranı (`LevelPlayView`) açıldığında ve görünür eşleştirme karoları/sınav kelimeleri değiştiğinde (VoiceOver kapalı, uygulama aktif ve termal durum `.serious`/`.critical` değilken) `speaker.prepareForPlayback(preheating:)` arka planda `AVAudioSession` + `AVAudioEngine`'i canlı tutup görünür kelimeleri (en fazla 16 tekil kelime) tek tek RAM PCM önbelleğine önceden sentezler. Önbellekte bulunan bir kelimeye dokunulduğunda devam eden arka plan ön sentezlemesi (`bufferSynthesizer.write`) senkron XPC `stopSpeaking` ile kesilmeden arka planda sessizce tamamlanır ve önbellekteki klip `< 2 ms` içinde doğrudan `AVAudioPlayerNode` üzerinden çalınır; dokunulan kelime tam o anda ön sentezleniyorsa baştan başlatılmak yerine doğrudan etkileşimli oynatmaya terfi ettirilir (`promotedPreheatTarget`); yalnızca farklı bir önbelleksiz kelime istendiğinde ön sentezleme kesilir. Doğrudan `directSynthesizer` yedeği aktifken (`activeDirectSpeakToken != 0` / `isSpeaking`) `isAudioIdleOnQueue` false dönerek `prepareForPlayback` kaynaklı `AVAudioEngine` veya `bufferSynthesizer` çakışmasını engeller.
- **Sessizlik Kırpmalı Düşük Gecikmeli Çalma Hattı (`AVSpeechSynthesizer.write` + `AVAudioEngine` / `AVAudioPlayerNode`):**
  - Standart `AVSpeechSynthesizer.speak(_:)` her kelimenin sonuna `~220–500 ms` sessizlik kuyruğu ve `speechsynthesisd` tampon/XPC boşaltma gecikmesi eklediği için, ses duyulabilir olarak bittikten sonra etkileşim kilidinde hissedilen gecikmeyi ortadan kaldırmak üzere birincil oynatma hattı `AVSpeechSynthesizer.write(_:toBufferCallback:)` + `AVAudioEngine`/`AVAudioPlayerNode` kullanır:
    1. Gelen `Float32` / `Int16` / `Int32` (interleaved veya non-interleaved) PCM parçaları mono `Float32`'ye normalize edilir (tek kanallı `Float32` için doğrudan `UnsafeBufferPointer` blok kopyalama ile Debug derlemelerinde dahi minimum CPU yükü). `bufferSynthesizer` üzerinde `AVSpeechSynthesizerDelegate` de bağlıdır; sıfır uzunluklu (`frameLength == 0`) kapanış tamponunu göndermeyen nadir iOS seslerinde `didFinish` + `15 ms` yedek tamamlayıcısı devralır.
    2. Başlangıç ve bitiş ölü sessizliği `withUnsafeBufferPointer` üzerinden `0.001` (`-60 dB`) eşiğiyle kırpılır (`-th`, `-f`, `-s`, `-sh`, `-t` gibi yumuşak son ünsüzler korunarak), kopyalama sırasında sonlu olmayan (`NaN`/`±∞`) örnekler `0.0`'a temizlenip `[-1.0, 1.0]` aralığına kırpılır; başta `5 ms` tampon + `3 ms` doğrusal fade-in (`startFrame > 0` iken), sonda `15 ms` tampon + `8 ms` doğrusal fade-out uygulanır (tıklama/çatlama ve CoreAudio mikser zehirlenmesi engellenir).
    3. Kırpılmış ve değiştirilemez `Sendable` `AVReadOnlyAudioPCMBuffer` sınırlı RAM LRU önbelleğinde (**en fazla 64 klip / 1.000.000 örnek ≈ 4 MB**) saklanır; tahta ön sentezlemesi sayesinde ilk dokunuşta ve etap içi tekrarlarda (Yanlış Tekrarı, Sınav) sentezleme gecikmesi `0 ms`'ye iner. Herhangi bir oynatma, yazım, ön ısıtma veya doğrudan yedek konuşma sürerken (`!isAudioIdleOnQueue`) `prepareForPlayback` canlı `AVAudioSession`/`AVAudioEngine`'e dokunmadan yalnızca yeni ön sentezleme kuyruğunu günceller; aktif ses veya önceki ön sentezleme tamamlandığında yeni tahta kuyruğu kesintisiz devam eder.
    4. Oynatma `AVAudioEngine.connectNode(_:to:format:)` (yeniden bağlamada önceki çıkış `disconnectNodeOutput` ile temizlenerek) + iOS 27 `AVAudioPlayerNode.scheduleBuffer(_:atTime:options:completionCallbackType:completionHandler:)` (`AVReadOnlyAudioPCMBuffer`, `.dataPlayedBack`, `@Sendable () -> Void`) + `playAudio()` ile yürütülür; yeni bir kelime istendiğinde `playerNode.stop()` önceki sesi `< 2 ms` içinde kesip anında yenisini çalar, oynatma (veya soğuk HAL sessiz ön tamponu) tamamlandığında `playerNode.stop()` ile düğüm boşta dönmeden temizce durdurulur. Güvenlik zaman aşımı kesin klip süresi + `AVAudioSession.outputLatency + 0.45 s` olarak daraltılır.
  - **Otomatik `AVSpeechSynthesizer.speak(_:)` Yedeği ve Sentezleyici İzolasyonu:** Önbellekte olmayan bir kelimede önce `AVAudioSession` ve `AVAudioEngine` (gerekirse yeniden bağlanarak) sentezlemeyle örtüşecek şekilde başlatılır, ardından `write` yedek zamanlayıcısı kurulur (sıcak `0.75 s` / soğuk `1.15 s`; PCM parçaları gelmeye başlamışsa kesmek yerine `+ 0.60 s` tek ek süre tanınır). Devam eden bir `write(_:toBufferCallback:)` iptal edildiğinde veya zaman aşımına uğradığında (`stopBufferSynthesizerIfBusyOnQueue`) aynı `AVSpeechSynthesizer` üzerinde `stopSpeaking` ardından hemen `write` çağırmak yerine örnek sıfırlanır (`delegate = nil`, `stopSpeaking(at: .immediate)`, `bufferSynthesizer = nil`). `write(_:toBufferCallback:)` gerçekten takılırsa, boş tampon üretirse veya `AVAudioEngine` hata verirse `startDirectSpeakOnQueue` önce **`AVAudioEngine`'i tamamen durdurur (`stopAudioEngineOnQueue()`)** ve ardından istek kesintisiz biçimde doğrudan `AVSpeechSynthesizer.speak(_:)` (ayrı `directSynthesizer` örneği) hattına düşer; böylece `AVAudioEngine` ve `directSynthesizer` aynı `AVAudioSession` üzerinde asla çakışmaz. Art arda 2 `write` başarısızlığında medya sıfırlanana kadar doğrudan `speak` tercih edilir.
- **Kilitsiz Anında Kesme (Instant-Interrupt) Etkileşimi:** Eşleştirme tahtasında (`MatchBoardView`), çoktan seçmeli sınavda (`QuizStageView`), Farklıyı At kartlarında (`OddOneOutStageView`) ve Kelime Asistanı kelime çiplerinde (`WordAssistantView`) konuşma sırasında etkileşim kilidi uygulanmaz (sınavda yalnızca doğru şık sonrası ve Farklıyı At'ta yalnızca yabancı kelime bulunduktan sonraki kısa geçiş penceresinde `.allowsHitTesting(...)` ile çift dokunma engellenir; önceden yanlış işaretlenen kırmızı şık/kartlarda `.disabled(...)` bulunur). Herhangi bir ses çalarken yeni bir karoya, şıkka, karta, asistan kelime çipine veya hoparlör düğmesine basıldığında `speaker.speak(_:)` / `speakAndWait(_:)` mevcut sesi anında iptal edip yeni tıklanan kelimeyi çalar.
- **Çoktan Seçmeli Soru Açılışı ve Şık Seçimi:** Çoktan seçmeli soru kartı açıldığında (`240ms`, Reduce Motion açıkken `150ms` geçiş animasyonu sonrası; eşleştirme fazından geçilirken son karonun telaffuzu sürüyorsa bitimi beklendikten sonra) hedef kelimenin ana gövdesi (`question.prompt.word`) otomatik seslendirilir ve okunurken hoparlörde `.symbolEffect(.variableColor.iterative)` çalışır; kullanıcı sesin bitmesini beklemeden istediği anda şık seçebilir. Yanlış şık seçildiğinde bekleyen otomatik okuma iptal edilir ve yanlış şıkkın kelimesi (`option.word`) mevcut sesi keserek anında okunur. Doğru şık seçildiğinde ise seçilen doğru kelime `speaker.speakAndWait(option.word)` ile sonuna kadar okunur ve ses tamamlandıktan (`+ 55ms` nefes payı ve minimum `240/300ms` sınav, `200/280ms` tekrar görsel onay tabanı dolduktan) sonra `session.advancePendingQuizQuestion()` ile sıradaki soruya/aşamaya geçilir (okuma sırasında asistan çekmecesi açılır veya uygulama arka plana alınırsa ses kesilir ve ayrı tutulan `quizAdvanceTask` soruyu kilitlenmeden ilerletir). `lastAutoSpokenQuestionID` okuma bittiğinde, kullanıcı şık seçtiğinde, manuel hoparlöre bastığında veya asistan çekmecesi açıldığında (`isAssistantOpen == true`) işaretlenir; yanlışlıkla sağ kenara dokunup çekmeceyi açmadan bırakmak otomatik okumayı atlamaz.
- **Eşleştirme Karosu, Farklıyı At Kartı ve Kelime Asistanı Çip Telaffuzu:** Eşleştirme fazlarında (`.match` ve `.matchMistakeReview`) seçilen/eşleştirilen/yanlış eşleşen her karonun ana kelimesi (`MatchTileTapOutcome.spokenTerm?.word`), Farklıyı At fazlarında (`.oddOneOut` ve `.oddOneOutMistakeReview`) dokunulan her kartın ana kelimesi (`OddOneOutSelectionOutcome`) ve **Kelime Asistanı çekmecesinde (`WordAssistantView`) seçilen her hızlı kelime çipinin ana kelimesi (`onSpeakTerm` → `LevelPlayView.speakAssistantTerm(_:)` → `term.word`)** otomatik okuma olmadan `speaker.speak(_:)` ile önceki sesi anında keserek okunur; eşleştirmede seçili karoya tekrar basıp iptal ederken (`.deselected`) tekrar seslendirilmez. Asistan çipleri mevcut tahtadaki/sorudaki görünür kelimelerle birebir örtüştüğünden `audioPreheatWords` ile RAM PCM önbelleğinde halihazırda sıcak tutulur ve anında çalar. Tahta boşaldığında `180ms` sonra sonraki faza geçilir.
- **Flashcard & Özet Telaffuzu:** Flashcard (`.flashcard`) ön yüzü açıldığında (`110 ms`, Reduce Motion `60 ms`) ön yüz kelimesi VoiceOver kapalı ve uygulama aktifken otomatik seslendirilir ve hoparlör ikonu animasyonlanır; hızlı kaydırmada veya Geri Al'da aktif ses `deactivateAudioSession: false` ile anında kesilip yeni kartın kelimesi okunur (etkileşim kilidi yoktur). Kart ön yüzündeki hoparlör düğmesine, kart arka yüzündeki herhangi bir eş anlamlı satırına veya özet listesindeki herhangi bir kelime çipine dokunulduğunda da kelime anında seslendirilir (`audioPreheatWords` aktif + sonraki 2 kartın kelimelerini ve özetin ilk 12 kelimesini arka planda önceden önbelleğe alır).
- **Manuel Tekrar:** Sınav kartındaki hoparlör simgesine (doğru şık henüz seçilmemişken) her an dokunulabilir; mevcut sesi anında kesip hedef kelimeyi tekrar okur.
- **VoiceOver Koruması:** VoiceOver etkinken (`accessibilityVoiceOverEnabled`) ekran okuyucuyla ses çakışmasını önlemek için açılış ön ısıtması, tahta ön sentezlemesi (`prepareForPlayback`) ve tüm otomatik seslendirmeler (soru açılışı, şık seçimi, eşleştirme karosu, Farklıyı At kartı ve Kelime Asistanı çip seçimi) atlanır; oyun sırasında VoiceOver açılırsa aktif okuma anında durdurulur, hoparlör düğmesiyle manuel dinleme aktif kalır.
- Ses seçim sırası: `en-US` → `en-GB` → sistemdeki ilk `en*` sesi.
- Konuşma hızı ve ses dengesi: `AVSpeechUtteranceDefaultSpeechRate * 0.9` (`speechRateMultiplier = 0.9`, öğrenme için net telaffuz), `pitchMultiplier = 1.0`, sıfır ön/arka gecikme. Arka plan müziğini veya YouTube sesini kısmamak için hem ön ısıtma hem oynatma oturumu `AVAudioSession` üzerinde `.playback`, `mode: .default` ve `[.mixWithOthers]` ile açılır; `AVSpeechSynthesizer` örneklerinde `usesApplicationAudioSession = true` açıkça atanır. Arkada başka bir ses çalmadığında (`!isOtherAudioPlaying`) ses seviyesi `1.0` olarak kalır; YouTube/müzik çalarken (`isOtherAudioPlaying == true`) hem `AVAudioPlayerNode.volume` hem doğrudan yedek `AVSpeechUtterance.volume` dinamik olarak **`0.75`** (`mixedPlaybackVolume`) düzeyine dengelenir (önbellekteki PCM klipleri tam genlikte kalır, yalnızca oynatma kazancı ayarlanır; ön ısıtma tamponunda `playerNode.volume = 0.0` tutulur).
- **Kesinti, Rota Değişimi ve Zaman Aşımı Koruması:** Konuşulacak metindeki tipografik kesme işaretleri (`’`/`‘`) ASCII `'` biçimine normalize edilir. `OSAllocatedUnfairLock` ile korunan monoton token, istek kimliği (`activeRequestID`) ve güçlü `AVSpeechUtterance` kimlik haritası sayesinde bayat kuyruk görevleri ve durdurulmuş oynatıcı geri çağrıları engellenir. `AVAudioEngineConfigurationChange` (yalnızca motor gerçekten durduğunda `!currentEngine.isRunning`), `AVAudioSession.didBecomeInactiveNotification` (yalnızca `DeactivationContext.source == .system` kesintilerinde) ve `mediaServicesWereResetNotification` bildirimleri dinlenerek donanım değişiminde motor temizce sıfırlanır. Doğrudan `speak(_:)` yedeğinde `0.85 s` `didStart` bekçisi (1 kez taze synthesizer ile tekrar deneme) ve son kelime `willSpeakRange` daraltması (`0.85–2.2 s`) korunur.
- **Ana İş Parçacığı Dışı Seri Motor & Sıcak Ses Oturumu Yönetimi:** Tüm `AVAudioSession`, `AVAudioEngine` ve `AVSpeechSynthesizer` çağrıları `SynPop.WordSpeaker.Engine` seri arka plan kuyruğunda asenkron çalışır (`MainActor` üzerinde `.sync` çağrısı yapılmaz). Ön ısıtma ve oynatma aynı `.mixWithOthers` ses oturumu yapılandırmasını paylaştığından geçişte gereksiz CoreAudio yeniden yapılandırması yapılmaz; Splash sonrasında, tahta ön hazırlığında ve art arda karo/soru geçişlerinde ses oturumu sıcak tutulur ve **`8.0 s`** boşta kalma sonunda (yeni okuma veya tahta hazırlığı başlamadıysa token + `prepareGeneration` doğrulamasıyla) ön sentezleme durdurulur, `AVAudioEngine.stop()` + `.notifyOthersOnDeactivation` ile pasif edilir.
- Otomatik durdurma: Kelime Asistanı çekmecesi açılırken `cancelSpeech(deactivateAudioSession: false)` (`speaker.cancelCurrentSpeech()`) ile aktif oyun konuşması kesilip ses oturumu çip seçimleri için sıcak tutulur (kullanılmazsa `8.0 s` sonra otomatik pasif edilir). Bölüm tamamlandığında, uygulama aktif olmaktan çıktığında (`scenePhase != .active` — hem `ContentView` hem `LevelPlayView` düzeyinde), VoiceOver açıldığında veya `LevelPlayView` kapatıldığında/ekrandan kalktığında ise `cancelSpeech(deactivateAudioSession: true)` (`speaker.stop()`) ile okuma, arka plan ön sentezleme ve `AVAudioEngine` durdurulur, `AVAudioSession` arka kuyrukta hemen pasif edilir.

---

## 3. Veri Seti ve Kelime İşleme Sistemi

### 3.1 Kaynak Dosyalar ve Format (`SynPop/synonyms.csv` & `SynPop/daily_synonyms.csv`)
- Bundle içine gömülü iki UTF-8 CSV dosyası kullanılır:
  - **`SynPop/synonyms.csv` (`WordLibrary.mainCSVName`):** Uygulamanın ana kelime arşivi; normal bölümler (`Bölüm 1..N`), üst sayaçlar ve çeldirici havuzu (`globalTermPool`) buradan üretilir.
  - **`SynPop/daily_synonyms.csv` (`WordLibrary.dailyCSVName`):** Kullanıcının gün içinde çalıştığı kelimelere odaklanan özel Günlük deste (`library.dailyLevel`, ana sayfada 1. sıra). Aynı gruplar ana `synonyms.csv` içine de eklenir.
- **Ayrıştırıcı (`WordLibrary.parseCSV`) Özellikleri:**
  - Satır bazlı ayırıcı tespiti: Satır `;` içeriyor ve `,` içermiyorsa `;`, aksi halde `,` kullanılır.
  - İlk satır bilinen başlık kelimelerinden (`word`, `worda`, `word_a`, `a`, `synonym`, `wordb`, `word_b`, `b`, `kelime`, `es anlamli`) oluşuyorsa otomatik atlanır.
  - Her satırda en az 2 benzersiz geçerli terim olması şarttır (`terms.count >= 2`).
  - Grup kimliği (`SynonymGroup.id`): Terimlerin `normalizedFull` (küçük harf, kırpılmış ham metin) değerlerinin alfabetik sıralanıp `|` ile birleştirilmesiyle üretilir (deterministik ve veri sırasından bağımsız).
  - `WordLibrary.configure(with:dailyRawGroups:)`: `groups` yalnızca ana CSV'den oluşur; `groupsByID` ve `relatedWords` ise hem ana hem günlük grupları kapsar.
- **Bağlam İpucu Ayrıştırma (`SynonymTerm.init(raw:)`):**
  - Satır sonu `)` ile bitiyor ve başlangıçtan sonra bir `(` içeriyorsa, son `(` öncesi `word`, parantez içi `hint` olarak ayrılır. Her iki parça da boş olmamalıdır; aksi halde tüm metin `word`, `hint = nil` olur.
- **Veri Seti Yazım ve Normalizasyon Standartları (`AGENTS.md` Bölüm 4):**
  - **YDS/YÖKDİL Yerine Geçebilirlik ve Sıkı Gruplama:** Her satırdaki terimler YDS/YÖKDİL cümlelerinde aynı sözcük türü (POS) ve edat/yapı dengesiyle doğrudan birbirinin yerine geçebilir olmalıdır. Alt-üst kavramlar, eylem-nesne farkları, false friend kalıpları veya çoklu gruplarda uç terimler arasında anlam kayması yaratacak gevşek birleştirmeler engellenir.
  - **Fiillerde 1. Hâl (V1):** Tüm fiiller ve deyimsel fiiller yalın (infinitive) hâlde yazılır; edilgen/kalıp fiil ifadelerinde `be` yardımcı fiili yalın hâlde tutulur (`be composed of`, `be correlated with`, `be dotted with`).
  - **Çok Anlamlılık (Polysemy), Geniş Kelime Kilitleme ve Spoylersiz İpuçları:** Farklı anlamlardaki eş anlamlılar aynı satırda birleştirilmez; her anlam ayrı satırda spoylersiz parantez içi İngilizce bağlam ipucuyla ayrılır (ör. `strain (pressure), tension` ve `strain (biology), variety`). Gündelik ilk anlamı hedeflenen akademik YDS/YÖKDİL anlamından ayrışan geniş (şemsiye) kelimeler de tek satırda bile otomatik parantezli bağlam ipucuyla kilitlenir (ör. `encourage (growth)`, `consistency (sameness)`). İpuçlarında `,` veya `;` kullanılmaz.
  - **Mükerrer Yasağı ve Güncel Sona Taşıma:** Yeni kelime partisi eklendiğinde `daily_synonyms.csv` varsayılan olarak boşaltılıp yeni listeyle güncellenir; aynı işlenmiş gruplar `synonyms.csv`'nin sonuna eklenir ve mevcutta aynı anlamda veya birebir bulunan satırlar eski yerinden kaldırılarak yeni ekleniyormuş gibi en sona taşınır.

### 3.2 Mevcut Veri Seti Analizi

#### Ana Veri Seti (`SynPop/synonyms.csv`)
| Özellik | Değer |
|---|---|
| Toplam Eş Anlamlı Grubu | **310** |
| Toplam Terim Sayısı | **637** |
| İkili Grup (2 terim) | **295** |
| Çoklu Grup (>2 terim) | **15** (`cope with, deal with, handle (an issue), manage (a difficulty)` — 4 terim; `debunk, refute, disprove` — 3 terim; `engender, induce, bring about` — 3 terim; `peril, jeopardy, danger` — 3 terim; `prosperity, wealth, affluence` — 3 terim; `censure, condemn, denounce` — 3 terim; `formidable (challenge), daunting, intimidating` — 3 terim; `gloomy, bleak, dismal` — 3 terim; `offspring, descendant, progeny` — 3 terim; `beyond dispute, undeniable, indisputable` — 3 terim; `sponge up, soak up, absorb` — 3 terim; `confrontation, clash, conflict` — 3 terim; `grave (problem), severe (critical), dire` — 3 terim; `stimulate (growth), boost, spur (progress)` — 3 terim; `intensify, amplify, fuel (tensions), escalate` — 4 terim) |
| Çok Kelimeli İfade Sayısı | **137** (ör. `in the course of`, `by means of`, `keep up with`, `keep pace with`, `put up with`, `make up for`, `compensate for`, `scare away`, `frighten off`, `after all`, `despite expectations`, `be composed of`, `take advantage of`, `crack down on`, `clamp down on`, `impose on`, `force upon`, `fall under`, `be classified under`, `within reach of`, `set one's sights on`, `take in stride`, `be correlated with`, `take for granted`, `pave the way for`, `make someone yield`, `beyond dispute`, `in the wake of`, `become established`, `sexual assault`, `opt for`, `labor union`, `trade union`, `tract housing`, `mass-produced homes`, `financially support`, `in essence`, `come off`, `road rage`, `aggressive driving`, `taper off`, `vicious cycle`, `downward spiral`, `work out`, `figure out`, `farm animals`, `bug killer`, `brush off`, `tradable product`, `banned items`, `illegal transport`, `illicit trade`, `beat down`, `wear down`, `put in`, `wipe out`, `faint sign`, `be dotted with`, `be scattered with`, `be saddled with`, `be burdened with`, `morph into`, `turn into`, `cradle song`, `sponge up`, `soak up`, `direct line`, `bank on`, `rely on`, `be engulfed in`, `be surrounded by`, `take place`, `conjugal visit`, `spousal visit`, `beyond recognition`, `death toll`, `fatality count`, `hold back`, `hand over`, `turn over`, `originate from`, `stem from`, `akin to`, `similar to`) |
| Parantezli Bağlam İpuçlu Terim | **130** (`demanding (task)`, `employ (a method)`, `employ (staff)`, `handle (an issue)`, `manage (a difficulty)`, `express (an idea)`, `passage (text)`, `accompany (to guide)`, `experience (a change)`, `eruption (volcano)`, `find (a place)`, `native (to one area)`, `subject to (an effect)`, `exploitation (resources)`, `contract (disease)`, `catch (an illness)`, `productive (soil)`, `consistency (sameness)`, `content (feeling)`, `required (by law)`, `appear (into view)`, `destroy (a building)`, `perform (a task)`, `hold back (details)`, `compromise (mutual)`, `title (official)`, `subtle (style)`, `blow away (impress)`, `approve (formally)`, `through (a method)`, `identify (illness)`, `desperate (situation)`, `admission (guilt)`, `pose (a risk)`, `present (a threat)`, `after all (in the end)`, `take off (flight)`, `yield (a result)`, `surpass (in importance)`, `motivation (external)`, `moisture (wetness)`, `melt (ice)`, `crop (gathered)`, `plot (secretly)`, `as such (on its own)`, `unclear (two meanings)`, `palm (body)`, `take for granted (as true)`, `assume (without proof)`, `bend (will)`, `strain (pressure)`, `awkward (in movement)`, `held (in custody)`, `face (a problem)`, `agree (opinion)`, `demonstrate (with evidence)`, `mental (thinking)`, `show (a sign)`, `agree (permission)`, `treasure (deeply)`, `deliberate (action)`, `put in (an object)`, `association (connection)`, `endure (last)`, `pass on (to others)`, `rate (occurrence)`, `slowly (low energy)`, `gas (from liquid)`, `liquefaction (of gas)`, `typhoon (Pacific)`, `spur (for action)`, `prominent (visually)`, `following (an event)`, `mounting (in intensity)`, `heavenly (from God)`, `moisture (in air)`, `uncontrolled (spread)`, `sexual assault (forced)`, `come off (physically)`, `spike (increase)`, `formidable (challenge)`, `narrow (get thinner)`, `work out (a problem)`, `strain (biology)`, `variety (subtype)`, `polish (a work)`, `cultivation (land)`, `state (a fact)`, `declare (clearly)`, `arrival (notable)`, `dismiss (casually)`, `prescribe (a rule)`, `counsel (from an expert)`, `malign (influence)`, `beat down (resistance)`, `put in (effort)`, `glimmer (light)`, `glimmer (of hope)`, `leafy (landscape)`, `encourage (development)`, `promote (growth)`, `so-called (ironic)`, `supposed (doubtful)`, `surpass (in results)`, `declare (publicly)`, `settlement (of a dispute)`, `agreement (shared view)`, `direct line (phone)`, `occupy (by force)`, `enact (a law)`, `grave (problem)`, `severe (critical)`, `stimulate (growth)`, `spur (progress)`, `deep (impact)`, `spark (a crisis)`, `trigger (a reaction)`, `blaze (fire)`, `hold back (someone)`, `severe (tough)`, `throw (forcefully)`, `following (next in time)`, `compelling (argument)`, `harness (a resource)`, `turn over (to someone)`, `comprise (form a whole)`, `fuel (tensions)`, `outbreak (conflict)`, `eruption (of violence)`, `plague (mass disease)`) |
| Birden Fazla Grupta Geçen Kök Kelime | **13** (`employ` — satır 4 ve 5; `eruption` — satır 14 ve 301; `hold back` — satır 50 ve 282; `surpass` — satır 93 ve 249; `moisture` — satır 108 ve 174; `strain` — satır 131 ve 202; `agree` — satır 137 ve 145; `put in` — satır 148 ve 233; `spur` — satır 161 ve 268; `following` — satır 164 ve 289; `declare` — satır 211 ve 250; `glimmer` — satır 235 ve 236; `severe` — satır 266 ve 283) |
| Mevcut Bölüm / Etap Dağılımı | **4 Bölüm** — `Bölüm 1` (100 grup → **4 Etap**: 25, 25, 25, 25 grup), `Bölüm 2` (100 grup → **4 Etap**: 25, 25, 25, 25 grup), `Bölüm 3` (100 grup → **4 Etap**: 25, 25, 25, 25 grup) ve `Bölüm 4` (10 grup → **1 Etap**: 10 grup) |
| Bölüm 1 Toplam Temel Adım (`totalSteps`) | **419** (107 Eşleştirme + 205 Sınav + 107 Farklıyı At; Eşleştir/Farklıyı At Etap 1–4: 30, 25, 27, 25; Sınav Etap 1–4: 54, 50, 51, 50) |
| Bölüm 2 Toplam Temel Adım (`totalSteps`) | **435** (114 Eşleştirme + 207 Sınav + 114 Farklıyı At; Eşleştir/Farklıyı At Etap 1–4: 27, 27, 25, 35; Sınav Etap 1–4: 51, 51, 50, 55) |
| Bölüm 3 Toplam Temel Adım (`totalSteps`) | **439** (115 Eşleştirme + 209 Sınav + 115 Farklıyı At; Eşleştir/Farklıyı At Etap 1–4: 27, 27, 31, 30; Sınav Etap 1–4: 51, 51, 53, 54) |
| Bölüm 4 Toplam Temel Adım (`totalSteps`) | **40** (10 Eşleştirme + 20 Sınav + 10 Farklıyı At; Eşleştir/Farklıyı At Etap 1: 10; Sınav Etap 1: 20) |

#### Günlük Veri Seti (`SynPop/daily_synonyms.csv`)
| Özellik | Değer |
|---|---|
| Toplam Eş Anlamlı Grubu | **63** |
| Toplam Terim Sayısı | **131** |
| İkili / Çoklu Grup | **59** / **4** (`intensify, amplify, fuel (tensions), escalate` — 4 terim; `confrontation, clash, conflict` — 3 terim; `grave (problem), severe (critical), dire` — 3 terim; `stimulate (growth), boost, spur (progress)` — 3 terim) |
| Çok Kelimeli İfade / Parantezli İpucu | **20** çok kelimeli ifade / **27** parantezli ipucu (`following (next in time)`, `compelling (argument)`, `harness (a resource)`, `turn over (to someone)`, `comprise (form a whole)`, `fuel (tensions)`, `outbreak (conflict)`, `eruption (of violence)`, `plague (mass disease)`, `surpass (in results)`, `declare (publicly)`, `settlement (of a dispute)`, `agreement (shared view)`, `direct line (phone)`, `occupy (by force)`, `enact (a law)`, `grave (problem)`, `severe (critical)`, `stimulate (growth)`, `spur (progress)`, `deep (impact)`, `spark (a crisis)`, `trigger (a reaction)`, `blaze (fire)`, `hold back (someone)`, `severe (tough)`, `throw (forcefully)`) |
| Birden Fazla Grupta Geçen Kök Kelime | **1** (`severe` — satır 43 ve 60) |
| Etap Dağılımı | **3 Etap** (25, 25, 13 grup; `library.dailyLevel != nil`, haritada 1. sırada görünür) |
| Günlük Toplam Temel Adım (`totalSteps`) | **281** (74 Eşleştirme + 133 Sınav + 74 Farklıyı At; Eşleştir/Farklıyı At Etap 1–3: 30, 31, 13; Sınav Etap 1–3: 54, 53, 26) |

### 3.3 Ölçeklenme Kuralı
`synonyms.csv` dosyasına yeni satırlar eklendiğinde kod değişikliği gerekmeden:
- CSV sırasına göre her 100 grup sabit bir `GameLevel` oluşturur (`WordLibrary.maxGroupsPerLevel = 100`: `1–100 → Bölüm 1`, `101–200 → Bölüm 2`, …). Yeni eklenen veya birleştirilip sona taşınan kelimeler doğal olarak en son bölümde ve en son etapta toplanır; önceki tamamlanmış bölümler ve dolu 25'lik etaplar değişmez.
- Her bölüm kendi içinde sıralı `25`'lik sabit etaplara bölünür (`WordLibrary.maxGroupsPerEtap = 25`: 100 gruplu bölümde `25, 25, 25, 25`); her etaba girilirken yalnızca o etabın kendi kelimeleri rastgele karıştırılır.
- 6 orman teması (`LevelTheme.palette`) bölüm numarasına göre modüler olarak (`(number - 1) % 6`) döner.

---

## 4. Tasarım Sistemi, Görsel Kimlik ve Erişilebilirlik

### 4.1 Görünüm Modları (`AppAppearance`)
- `.system` (varsayılan, sistem temasını izler), `.light` ("Gündüz"), `.dark` ("Gece").
- `@AppStorage("SynPop.AppAppearance")` ile kalıcıdır.
- `LevelMapView` üzerindeki düğme mevcut etkin moda göre `.light` ↔ `.dark` arasında geçiş yapar.
- Kök `NavigationStack` `.preferredColorScheme(appearance.colorScheme)` alır; `LevelPlayView` içindeki sağdan açılan Kelime Asistanı çekmecesi aynı renk şemasını otomatik devralır.
- Uygulama ikonu: Light (`AppIcon.png`, 1024×1024) ve Dark (`AppIcon-Dark.png`, 1024×1024) desteklidir.

### 4.2 Renk Token Sistemi (`ForestColor` & `Assets.xcassets/ForestColors`)

#### Temel ve Semantik Tokenlar (25 `ForestColor` Tokenı + `AccentColor`)
| Token (`ForestColor`) | Asset Adı | Gündüz (Light) | Gece (Dark) | Kullanım |
|---|---|---|---|---|
| `AccentColor` | `AccentColor` | `#2F6F4E` | `#5FA67B` | Global uygulama vurgusu |
| `bgTop` | `ForestBgTop` | `#F2F5EE` | `#101A15` | Arka plan üst gradyan |
| `bgBottom` | `ForestBgBottom` | `#E6EFE1` | `#17241D` | Arka plan alt gradyan / composer zemin |
| `orbPrimary` | `ForestOrbPrimary` | `#A8C9A4` | `#284F39` | Sol üst arka plan orb |
| `orbSecondary` | `ForestOrbSecondary` | `#CBD9B5` | `#1E4234` | Sağ alt arka plan orb |
| `surface` | `ForestSurface` | `#FAFBF7` | `#1C2B22` | Standart kart / kapsül zemin |
| `surfaceElevated` | `ForestSurfaceElevated` | `#FFFFFF` | `#23352B` | Yükseltilmiş kart, karo yüzeyi, soru kartı, asistan balonu |
| `surfaceMuted` | `ForestSurfaceMuted` | `#E4EDE0` | `#16221B` | Kilitli kart, ilerleme çubuğu rayı, ikincil butonlar |
| `border` | `ForestBorder` | `#C9D6C3` | `#2F4538` | Kart, buton, ayırıcı kenarlıkları |
| `textPrimary` | `ForestTextPrimary` | `#1B2B21` | `#E7EFE5` | Ana başlıklar ve kelimeler |
| `textSecondary` | `ForestTextSecondary` | `#4C6353` | `#A2B6A7` | İkincil açıklamalar ve etiketler |
| `textMuted` | `ForestTextMuted` | `#7A8E80` | `#6F8576` | Kilitli/pasif metin ve pasif ikonlar |
| `primary` | `ForestPrimary` | `#2F6F4E` | `#5FA67B` | Ana orman yeşili |
| `secondary` | `ForestSecondary` | `#4A8B63` | `#458660` | İkincil orman yeşili |
| `sage` | `ForestSage` | `#538464` | `#81BF99` | Bağlam ipucu metni ve parçacık rengi |
| `success` | `ForestSuccess` | `#2A7A4B` | `#64BA84` | Doğru cevap, tamamlandı rozeti |
| `successSurface` | `ForestSuccessSurface` | `#DEF0E4` | `#1D3C2B` | Doğru cevap kart dolgusu |
| `warning` | `ForestWarning` | `#B5741A` | `#E0A54B` | Yanlış tekrarı, checkpoint `DEVAM`, zafer `MAX SERİ` vurgusu |
| `warningSurface` | `ForestWarningSurface` | `#F6ECD8` | `#342919` | Yanlış tekrarı bandı, AI uyarı şeridi |
| `error` | `ForestError` | `#B8493D` | `#DF7B6F` | Hatalı eşleşme/seçim, durdur düğmesi, AI hata metni |
| `errorSurface` | `ForestErrorSurface` | `#F7E3DF` | `#3A211F` | Hata yüzeyi dolgusu |
| `gold` | `ForestGold` | `#C6881A` | `#E5B856` | Yıldızlar, gece modu güneş ikonu |
| `quizAccent` | `ForestQuizAccent` | `#2E6F67` | `#5AA197` | Tek fazlı sınav modu rozet gradyan başı |
| `quizAccentSecondary` | `ForestQuizAccentSecondary` | `#458A80` | `#43857C` | Tek fazlı sınav modu rozet gradyan sonu |
| `oddAccent` | `ForestOddAccent` | `#5E4B7E` | `#9A83C4` | Tek fazlı Farklıyı At modu rozet gradyan başı |
| `oddAccentSecondary` | `ForestOddAccentSecondary` | `#78639C` | `#705A99` | Tek fazlı Farklıyı At modu rozet gradyan sonu |

#### Bölüm Temaları (`LevelTheme.palette` — 6 Orman Teması + Günlük Tema)
| Sıra / Tür | Tema Adı | Primary (Light / Dark) | Secondary (Light / Dark) | SF Symbol |
|---|---|---|---|---|
| Günlük (`level == 0`, `LevelTheme.daily`) | Woodland Daily | `#A86418` / `#D69842` | `#C47F2A` / `#A86E24` | `sun.horizon.fill` |
| 0 (Bölüm 1, 7, …) | Woodland Pine | `#2F6F4E` / `#5FA67B` | `#4A8B63` / `#468660` | `leaf.fill` |
| 1 (Bölüm 2, 8, …) | Woodland Fern | `#3A7A4C` / `#6CB07D` | `#599667` / `#4D8E5E` | `tree.fill` |
| 2 (Bölüm 3, 9, …) | Woodland Eucalyptus | `#2B6F68` / `#5CA59D` | `#478D85` / `#438780` | `wind` |
| 3 (Bölüm 4, 10, …) | Woodland Moss | `#4B763F` / `#7FB06E` | `#6A945A` / `#5F8E51` | `camera.macro` |
| 4 (Bölüm 5, 11, …) | Woodland Cedar | `#356956` / `#64A08A` | `#538974` / `#4A826E` | `mountain.2.fill` |
| 5 (Bölüm 6, 12, …) | Woodland Olive | `#5C753F` / `#8EA96A` | `#7A935A` / `#6F894F` | `sun.max.fill` |

#### Global Uygulama Temaları (`LevelTheme.etapPalette` — 10 Farklı Renk Grubu, Tekrarsız Rastgele Torba)
`ProgressStore` üzerindeki kalıcı aktif tema (`"SynPop.ActiveThemeIndex.v1"`) ve `@ObservationIgnored` torbadan (`"SynPop.EtapThemeBag.v1"`) yönetilir; her alt faz, oyun veya etap tamamlanıp geçildiğinde (`advanceAppTheme()`) sıradaki tekrarsız temaya geçer ve 10 rengin tamamı görülmeden hiçbiri tekrar gelmez. 5 nötr temel yüzey rengi (`ThemeBaseTop`, `ThemeBaseBottom`, `ThemeBaseSurface`, `ThemeBaseElevated`, `ThemeBaseMuted`) + SwiftUI yerel `Color.mix(with:by:in: .perceptual)` yardımcılarıyla (`backgroundTop`, `backgroundBottom`, `surface`, `surfaceElevated`, `surfaceMuted`, `border`, `hintAccent`) Splash, Harita, Oyun Ekranı (arka plan, 3 orb, ilerleme çubuğu, faz noktaları, mod rozeti, kelime karoları, sınav kartları, Farklıyı At kartları), Kelime Asistanı çekmecesi ve Zafer ekranı komple tek aktif temaya uyum sağlar.

| İndeks | Etap Teması | Asset Adı (`Primary` / `Secondary`) | Primary (Light / Dark) | Secondary (Light / Dark) | SF Symbol |
|---|---|---|---|---|---|
| 0 | Woodland Pine | `WoodlandPinePrimary` / `WoodlandPineSecondary` | `#2F6F4E` / `#5FA67B` | `#4A8B63` / `#468660` | `leaf.fill` |
| 1 | Etap Ocean | `EtapOceanPrimary` / `EtapOceanSecondary` | `#236585` / `#59A4C9` | `#3A82A3` / `#3B7FA1` | `water.waves` |
| 2 | Etap Plum | `EtapPlumPrimary` / `EtapPlumSecondary` | `#65488A` / `#A082C7` | `#8062A6` / `#74579B` | `sparkles` |
| 3 | Etap Berry | `EtapBerryPrimary` / `EtapBerrySecondary` | `#8F4164` / `#CC799D` | `#A95A7D` / `#9A4D70` | `camera.macro` |
| 4 | Woodland Eucalyptus | `WoodlandEucalyptusPrimary` / `WoodlandEucalyptusSecondary` | `#2B6F68` / `#5CA59D` | `#478D85` / `#438780` | `wind` |
| 5 | Etap Indigo | `EtapIndigoPrimary` / `EtapIndigoSecondary` | `#3B5191` / `#7A90D4` | `#546BAC` / `#5167A8` | `mountain.2.fill` |
| 6 | Woodland Olive | `WoodlandOlivePrimary` / `WoodlandOliveSecondary` | `#5C753F` / `#8EA96A` | `#7A935A` / `#6F894F` | `sun.max.fill` |
| 7 | Etap Orchid | `EtapOrchidPrimary` / `EtapOrchidSecondary` | `#8A3B86` / `#CA7AC6` | `#A655A2` / `#964A92` | `sparkle` |
| 8 | Etap Slate | `EtapSlatePrimary` / `EtapSlateSecondary` | `#4C5C6E` / `#8EA0B5` | `#64768A` / `#607286` | `cloud.fill` |
| 9 | Etap Walnut | `EtapWalnutPrimary` / `EtapWalnutSecondary` | `#7C5238` / `#BE8E70` | `#986B4F` / `#8D6044` | `tree.fill` |

### 4.3 Tipografi ve Bileşen Dili
- Tüm tipografi `.rounded` sistem font tasarımı kullanır (`weight`: `.medium` → `.black`).
- Tüm sayısal göstergeler (yıldız, doğruluk, etap, çift sayacı, seri, bölüm numarası) layout sıçramasını önlemek için `.monospacedDigit()` uygular.
- **3D Dokunsal Karo (`MatchTileButton`):** Alt gölgeli taban dudağı (`bottomLipPadding: 4pt`, `offset(y: 3.5)` normalde / `1.5` seçiliyken), üst beyaz parlama çizgisi (`topHighlightGradient`), `20pt bold rounded` metin, seçildiğinde `1.04×` ölçek ve `zIndex: 10`. Her karo kendi UUID baytlarından türetilen deterministik `±2.4°` dinlenme açısına (`restingAngle`) sahiptir; seçildiğinde `0°`'ye düzleşir.
- **Hareket ve Dokunsal Geri Bildirim:**
  - `.sensoryFeedback(.impact(weight: .medium))` → kart uzun basma sıfırlama menüsü açılışı (`LevelMapView`; Taptic Engine açılışta `CardLongPressGesture.warmUpHaptics()` ve dokunma anında `.prepare()` ile önceden ısıtılır).
  - `.sensoryFeedback(.warning)` → bölüm sıfırlama (`LevelMapView`).
  - `.sensoryFeedback(.impact(weight: .light))` → asistan mesaj/çip gönderimi (`WordAssistantView`).
  - `ShakeModifier`: 6 adımlı kübik keyframe yatay sarsılma (`-10, +10, -8, +8, -4, 0`, toplam `360ms`).

### 4.4 Erişilebilirlik (Accessibility)
- **`accessibilityReduceMotion` Desteği:**
  - `ShakeModifier`: Reduce Motion açıksa sarsılma animasyonunu tamamen atlar.
  - `MatchBoardTileSlot`: Dinlenme açısını `.zero` yapar, pozisyon/seçim/belirme animasyonlarını kapatır.
  - `PopBurstView`: Parçacık ve halka kutlama çizimini tamamen devre dışı bırakır.
  - `LevelPlayView`: Reduce Motion açıksa çoktan seçmeli ve Farklıyı At soru geçişlerinde yatay kayma (`.move(edge:)`, `0.22s`) yerine sade opaklık geçişi (`0.14s`) kullanır, otomatik seslendirme gecikmesini `150ms`'ye kısaltır, ilerleme çubuğu, `Etap M/N` hapı ve mod/alt-faz rozeti geçişlerini yumuşak opaklık/renk eğrileriyle (`0.14s` / `0.16s`) oynatır ve etap/faz/alt-faz/zafer geçişlerini yumuşatır.
  - `SynPopBackground`: Reduce Motion açıksa etap/bölüm tema renk geçişini `0.55s` yerine `0.18s` yumuşak eğriyle oynatır.
  - `GamePhaseDotsView`: Reduce Motion açıksa aktif faz nokta geçişindeki yay animasyonunu, tema ve yanlış tekrarı renk geçişini kapatır; `2...6` fazda renk ayrımı olmadan da anlaşılabilmesi için aktif fazı büyük dolu yuvarlak (`8.5pt`), tamamlanan fazları aktif tema renginde hafif dolgulu halka (`7pt`) ve sıradaki fazları soluk içi boş halka (`7pt`) ile ayırır; `> 6` fazda (`maxVisibleDotCount = 6`, ör. 5/6/10 terimli gruplarda) aktif nokta + monospaced `X/Y` kompakt kapsülüne geçerek dar ekranlarda taşmayı önler.
  - `OddOneOutCardButton`: Reduce Motion açıksa elenen yabancı kartın kayma/ölçek (`offset x: +10`, `0.95×`) ve eş anlamlı kartların öne çıkma (`1.02×`) hareketlerini kapatarak yalnızca net opaklık/renk/ikon+etiket geçişi (`0.14s`) uygular; `accessibilityDifferentiateWithoutColor` uyumu için her durumda metinli rozet (`Eş anlamlı`, `Farklı`, `Eş anlam`) + ikon gösterir.
  - `LevelResetMenuOverlay`: Reduce Motion açıksa kart büyütme/yay hareketi yerine sade opaklık geçişi (`0.16s` açılış / `0.12s` kapanış) kullanır.
  - `AssistantDrawerContainer`: Reduce Motion açıksa yatay kayma hareketi yerine yumuşak opaklık geçişi (`0.2s` crossfade) kullanır.
  - `FlashcardDeckCardView` & `FlashcardStageView` & `FlashcardSummaryView`: Reduce Motion açıksa 3D Y-ekseni kart çevirme (`CardFlipFaceModifier`), yatay eğilme/uçma ve damga dönüşü yerine yumuşak opaklık geçişi (`0.11–0.16s`) uygulanır; VoiceOver için kart üzerinde doğrudan `"Kartı Çevir"`, `"Biliyorum"` ve `"Bilmiyorum"` erişilebilirlik aksiyonları, alt `✕`/`↩`/`✓` düğmeleri ve arka yüz/özet kelime seslendirme etiketleri sunulur.
  - `SplashView` & `ContentView`: Reduce Motion açıksa açılış ambleminin nefes alma/ölçek animasyonu ve `550ms` minimum bekleme süresi atlanır; önyükleme biter bitmez anında haritaya geçilir.
- **VoiceOver & Semantik Etiketler:**
  - `SplashView`: Amblem + marka başlığı (`"SynPop, Eş Anlam Ormanı"`) ve dinamik yükleme durum metni birleştirilmiş VoiceOver öğeleri olarak sunulur.
  - `LevelCardView` & `LevelResetMenuOverlay`: Duruma göre zenginleştirilmiş Türkçe `.accessibilityLabel` (kilitli, kayıtlı etap, tamamlandı + yıldız, oyna) ve kilidi açık kartlarda doğrudan VoiceOver rotor `.accessibilityActions` (`"Resetle"`). Sıfırlama menüsü açıkken harita `ScrollView`'ı `.accessibilityHidden(true)` ile gizlenir, karartma katmanı `"Menüyü kapat"` düğmesi olarak sunulur, aksiyon düğmesi `"<Bölüm> ilerlemesini resetle"` etiketini taşır ve `.accessibilityAction(.escape)` ile iki parmak kaçış hareketiyle kapatma desteklenir.
  - `LevelPlayView` & `GamePhaseDotsView`: Üst ilerleme çubuğu birleştirilmiş `"Bölüm ilerlemesi"` + `"X / Y faz"` değeri sunar; `GamePhaseDotsView` birleştirilmiş `"Faz X/Y"` etiketi sunar; `AssistantButton`'da `"Kelime Asistanı"` + `.accessibilityHint("Cihaz içi kelime asistanını sağdan açar")`; VoiceOver etkinken (`accessibilityVoiceOverEnabled`) soru açılışı, şık seçimi, eşleştirme karosu, Farklıyı At kartı ve Kelime Asistanı çip seçimi otomatik seslendirmeleri ekran okuyucuyla çakışmamak için atlanır (`"Kelimeyi seslendir"` düğmesi manuel olarak kullanılabilir kalır).
  - `AssistantDrawerContainer`: Çekmece açıkken arkadaki oyun içeriği `.accessibilityHidden(true)` ile gizlenir, soldaki karartma katmanı `"Kelime Asistanını Kapat"` düğmesi olarak sunulur ve `.accessibilityAction(.escape)` ile iki parmak kaçış hareketiyle kapatma desteklenir.
  - `MistakeReviewBannerView`: Çoklu vuruş modunda `"Bu kelime için X / Y doğru"`.
  - `MatchBoardView`: Gizli ölçüm katmanı `.accessibilityHidden(true)` ve `.allowsHitTesting(false)` ile ekran okuyucudan gizlenir.
  - `AssistantMessageBubble`: Asistan metinleri `.textSelection(.enabled)` ile kopyalanabilir; önbellekten gelen balonlardaki `"Kayıtlı"` etiketi `"Önbellekten anında getirildi"` VoiceOver etiketiyle birleştirilir, `"Yeniden oluştur"` düğmesi `.accessibilityHint("Bu kelime için yapay zekadan yeni bir açıklama ister")` ipucu taşır ve alt eylem satırı Dynamic Type / dar genişlik için `ViewThatFits(in: .horizontal)` ile uyarlanır.

---

## 5. Sistem Mimarisi ve Teknik Tasarım

### 5.1 Proje Yapılandırması (`SynPop.xcodeproj/project.xcproj`)
- **Modern JSON Proje Formatı (`project.xcproj`):** Klasör senkronizasyonu (`"kind": "folder", "path": "SynPop"`) kullanır; `SynPop/` altına eklenen veya silinen kaynak ve varlık dosyaları otomatik olarak `SynPop` hedefine dahil olur. Kök dizindeki dokümantasyon dosyaları (`AGENTS.md`, `PRODUCT.md`) da Xcode Project Navigator içinde doğrudan görünecek şekilde `files` listesine hedef üyeliği (`target-membership`) olmadan referans olarak eklenmiştir (uygulama paketine `.app` içine kopyalanmazlar).
- **Kritik Derleme Ayarları:**
  - `IPHONEOS_DEPLOYMENT_TARGET`: `27.3` (hedef ve proje düzeyinde eşitlenmiş, Xcode 27.3 SDK'nın en yüksek uyarısız hedefi)
  - `SWIFT_VERSION`: `6` (tam Swift 6 dil modu ve derleme zamanı veri yarışı güvenliği)
  - `SWIFT_DEFAULT_ACTOR_ISOLATION`: `MainActor` (tüm tipler ve fonksiyonlar açıkça `nonisolated` işaretlenmedikçe `@MainActor` izolasyonundadır)
  - `SWIFT_APPROACHABLE_CONCURRENCY`: `YES`
  - `SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY`: `YES` (her dosya kullandığı modülü açıkça `import` etmelidir)
  - `SWIFT_COMPILATION_MODE[config=Release]`: `wholemodule`
  - `GENERATE_INFOPLIST_FILE`: `YES` (ayrı `Info.plist` dosyası yoktur; tüm anahtarlar `project.xcproj` içinde `INFOPLIST_KEY_*` olarak tanımlıdır)
  - `ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS`: `YES`
  - `STRING_CATALOG_GENERATE_SYMBOLS`: `YES`, `LOCALIZATION_PREFERS_STRING_CATALOGS`: `YES`
  - `ENABLE_USER_SCRIPT_SANDBOXING`: `YES`
  - Desteklenen yönelimler: iPhone (yalnızca `Portrait` — dikey kilitli), iPad (4 yönün tamamı).
- **Kullanılan Apple Çerçeveleri:** `SwiftUI`, `UIKit` *(yalnızca `UIGestureRecognizerRepresentable` kenar/çekmece kaydırma ile kart uzun basma köprüleri ve `UIImpactFeedbackGenerator` ön ısıtması)*, `Observation`, `Foundation`, `CoreGraphics`, `AVFoundation`, `os` *(`OSAllocatedUnfairLock`)*, `FoundationModels`, `Translation`.

### 5.2 Mimari Desen ve Bileşen Hiyerarşisi
Uygulama, **Observation (`@Observable`) tabanlı, tek yönlü callback akışlı MVVM** mimarisi izler. Global singleton veya `@EnvironmentObject` zinciri yerine açık bağımlılık enjeksiyonu (constructor injection) kullanılır.

```mermaid
flowchart TD
    App["SynPopApp (@main)"] --> Lib["WordLibrary (@Observable)"]
    App --> Prog["ProgressStore (@Observable)"]
    App --> AssistModel["WordAssistantModel (@Observable)"]
    App --> Speaker["WordSpeaker (@Observable)"]
    App --> CV["ContentView"]

    AssistModel --> AssistCache["AssistantAnswerCache (RAM + JSON)"]
    AssistModel --> AssistNorm["AssistantQueryNormalizer"]

    CV -.->|"açılış önyüklemesi"| Splash["SplashView"]
    CV --> Nav["NavigationStack&lt;ActiveLevelSession&gt;"]

    Nav --> Map["LevelMapView"]
    Map --> Card["LevelCardView → LevelCardContentView"]
    Card --> CardLongPress["CardLongPressGesture (UIGestureRecognizerRepresentable)"]
    Map -.->|"uzun basma menüsü"| ResetMenu["LevelResetMenuOverlay"]

    Nav --> Play["LevelPlayView (.id(session.id))"]
    Play --> Drawer["AssistantDrawerContainer"]
    Drawer --> EdgePan["TrailingDrawerPanGesture (UIGestureRecognizerRepresentable)"]
    Drawer -.->|"sağ çekmece"| AssistView["WordAssistantView"]
    Play --> Session["LevelSessionModel (@Observable)"]
    Session --> Planner["EtapPhasePlanner"]
    Play --> PhaseDots["GamePhaseDotsView"]
    Play --> Speaker
    Play --> Flashcard["FlashcardStageView → FlashcardDeckCardView (CardFlipFaceModifier)"]
    Play --> Basket["FlashcardSummaryView → FlashcardBasketGroupRow"]
    Play --> Match["MatchBoardView"]
    Match --> Engine["ScatteredPlacementEngine (nonisolated)"]
    Match --> Slot["MatchBoardTileSlot → MatchTileButton"]
    Play --> Quiz["QuizStageView → QuizOptionButton"]
    Play --> OddOneOut["OddOneOutStageView → OddOneOutCardButton"]
    Play --> ReviewBanner["MistakeReviewBannerView"]
    Play --> Victory["LevelVictoryView + PopBurstView"]

    AssistView --> AssistModel
    AssistView --> Grid["AssistantWordGridView (WordFlowLayout)"]
    AssistView --> Bubble["AssistantMessageBubble"]
    AssistView --> Composer["AssistantComposerBar"]
    AssistView -.->|"fallback"| Translation["Apple Translation (.translationPresentation)"]
```

### 5.3 Durum Sahipliği (State Ownership) Matrisi

| Durum Nesnesi | Tip | Sahip | Yaşam Süresi | Görev |
|---|---|---|---|---|
| `library` | `WordLibrary` (`@Observable`) | `SynPopApp` (`@State`, `deferLoad: true`) | Uygulama ömrü | Splash'te asenkron CSV yükleme, çakışma grafı, bölüm/checkpoint çözümleme |
| `progress` | `ProgressStore` (`@Observable`) | `SynPopApp` (`@State`, `deferLoad: true`) | Uygulama ömrü | Splash'te `UserDefaults` yükleme, günlük deste senkronizasyonu, kilit/yıldız/checkpoint yönetimi |
| `assistant` | `WordAssistantModel` (`@Observable`) | `SynPopApp` (`@State`) | Uygulama ömrü | Splash'te `AssistantAnswerCache` ön yüklemesi ve Apple Intelligence kontrolü, aktif sayfa/kelime bağlamına göre temizlenen sohbet geçmişi ve yerinde yenileme |
| `speaker` | `WordSpeaker` (`@Observable`) | `SynPopApp` (`@State`) | Uygulama ömrü | Splash'te sessiz ön ısıtma (`warmUp()`), paylaşımlı `AVSpeechSynthesizer` ve `AVAudioSession` yönetimi |
| `isLaunchReady`, `launchProgress`, `launchStatusText` | `Bool`, `Double`, `String` | `ContentView` (`@State`) | Açılış ömrü | Paralel uygulama önyüklemesi ve `SplashView` → `LevelMapView` geçişi |
| `navigationPath` | `[ActiveLevelSession]` | `ContentView` (`@State`) | Navigasyon | Aktif oyun oturumu yönlendirmesi |
| `appearanceRawValue` | `String` (`@AppStorage`) | `ContentView` | Kalıcı (`UserDefaults`) | Gündüz/Gece/Sistem tema seçimi (`SplashView` dahil) |
| `activeResetMenu`, `containerGlobalFrame` | `LevelResetMenuTarget?`, `CGRect` | `LevelMapView` (`@State`) | Harita ekranı ömrü | Kart odaklı saf SwiftUI sıfırlama menüsü hedefi ve ekran konumu |
| `session` | `LevelSessionModel` (`@Observable`) | `LevelPlayView` (`@State`) | Oturum ömrü (`.id(session.id)`) | Etap/faz durum makinesi, eşleştirme/sınav/tekrar state'i ve faz/soru geçiş zamanlayıcıları |
| `isAssistantOpen` / çekmece durumu | `Bool`, `CGFloat`, `AssistantContext?` | `LevelPlayView` & `AssistantDrawerContainer` (`@State`) | Oturum ömrü | Sağdan açılan asistan çekmecesi ilerleme oranı, kenar sürükleme ve kapanış temizliği |
| `placements`, `measuredSizes` | `[UUID: CGRect]`, `[UUID: CGSize]` | `MatchBoardView` (`@State`) | Eşleştirme aşaması ömrü (`.match` ↔ `.matchMistakeReview` boyunca yerinde korunur) | Toplu `PreferenceKey` karo ölçüm ve yerleşim önbelleği |

### 5.4 Oyun Oturumu Sonlu Durum Makinesi (`LevelSessionModel`)

```mermaid
stateDiagram-v2
    [*] --> Flashcard: Normal Bölüm prepareCurrentEtap() (tüm tekil terimler)
    [*] --> Match: Günlük Deste prepareCurrentEtap() → Alt Faz 1
    Flashcard --> Flashcard: Sağa (yalnızca bu kart geçilir) / Sola (grup listeye + kardeşler düşer) / Geri Al
    Flashcard --> FlashcardSummary: kart kuyruğu boşaldı (+ Özet Checkpoint)
    FlashcardSummary --> EtapComplete: 0 bilmediği grup (oyunlar atlanır)
    FlashcardSummary --> Quiz: 1-2 bilmediği grup (< 3 → Eşleştir atlanır, Tema ilerlet + Checkpoint)
    FlashcardSummary --> Match: 3+ bilmediği grup (Tema ilerlet + Çalışma Checkpoint)
    Match --> MatchMistakeReview: tahta bitti && matchMistakePairs != ∅ (180ms)
    Match --> Match: tahta bitti && hatasız && sonraki Eşleştir alt fazı var (180ms + Faz Checkpoint)
    Match --> Quiz: tüm Eşleştir alt fazları bitti (180ms + Oyun Checkpoint)
    MatchMistakeReview --> MatchMistakeReview: tahta bitti && matchMistakePairs != ∅ (180ms)
    MatchMistakeReview --> Match: temiz bitti && sonraki Eşleştir alt fazı var (180ms + Faz Checkpoint)
    MatchMistakeReview --> Quiz: temiz bitti && tüm Eşleştir alt fazları bitti (180ms + Oyun Checkpoint)
    Quiz --> QuizMistakeReview: sorular bitti && quizMistakePairs != ∅
    Quiz --> Quiz: hatasız && sonraki Sınav alt fazı var (+ Faz Checkpoint)
    Quiz --> OddOneOut: tüm Sınav alt fazları bitti (+ Oyun Checkpoint)
    QuizMistakeReview --> QuizMistakeReview: cleanHit < requiredCleanHits
    QuizMistakeReview --> Quiz: tüm öğeler isMastered && sonraki Sınav alt fazı var (+ Faz Checkpoint)
    QuizMistakeReview --> OddOneOut: tüm öğeler isMastered && tüm Sınav alt fazları bitti (+ Oyun Checkpoint)
    OddOneOut --> OddOneOutMistakeReview: sorular bitti && oddOneOutMistakePairs != ∅
    OddOneOut --> OddOneOut: hatasız && sonraki Farklıyı At alt fazı var (+ Faz Checkpoint)
    OddOneOut --> EtapComplete: tüm Farklıyı At alt fazları bitti
    OddOneOutMistakeReview --> OddOneOutMistakeReview: cleanHit < requiredCleanHits
    OddOneOutMistakeReview --> OddOneOut: tüm öğeler isMastered && sonraki Farklıyı At alt fazı var (+ Faz Checkpoint)
    OddOneOutMistakeReview --> EtapComplete: tüm öğeler isMastered && tüm Farklıyı At alt fazları bitti
    EtapComplete --> Flashcard: Normal Bölümde sonraki etap var (Tema ilerlet + Sessiz Etap Checkpoint)
    EtapComplete --> Match: Günlük Destede sonraki etap var (Tema ilerlet + Sessiz Etap Checkpoint)
    EtapComplete --> LevelComplete: son etap bitti (finishLevel + PopBurst)
    LevelComplete --> [*]
```

#### Sistemdeki Tüm Zamanlama ve Eşik Sabitleri
| Sabit / Gecikme | Değer | Konum | Amaç |
|---|---|---|---|
| `maxGroupsPerLevel` | `100` | `WordLibrary.swift` | Bölüm başına sabit maksimum kelime grubu (CSV sırasıyla) |
| `maxGroupsPerEtap` | `25` | `WordLibrary.swift` | Etap başına sabit maksimum kelime grubu (`25-25-25-25`) |
| `minimumMatchGroupCount` | `3` | `LevelSessionModel.swift` | Normal bölüm çalışma listesinde Eşleştirme fazını açmak için gereken minimum bilmediği grup sayısı (`1–2` grupta doğrudan `Seç → Farklıyı At` başlar) |
| Flashcard kaydırma / savurma eşiği ve çıkış süresi | `90 pt` / `180 pt` / `160 ms` (`110 ms` Reduce Motion) | `FlashcardStageView.swift` | Kartın `Biliyorum` / `Bilmiyorum` olarak onaylanma mesafesi ve uçuş animasyonu süresi |
| Flashcard otomatik seslendirme gecikmesi | `110 ms` (`60 ms` Reduce Motion) | `LevelPlayView.swift` | Yeni Flashcard ön yüzü açılır açılmaz hedef kelimeyi otomatik seslendirme gecikmesi |
| Flashcard ilerleme çubuğu ağırlığı | `%40` Flashcard + `%60` çalışma fazları | `LevelSessionModel.swift` | Normal bölümlerde her etabın eşit `1 / N` dilim içi pürüzsüz ilerleme paylaşımı |
| `maxPairsPerPhase` | `15` | `EtapPhasePlanner.swift` | Oyun içi alt faz başına ortalama maksimum eş anlam çifti/sorusu (`pairPhaseCount = max(maxGroupPairs, ceil(totalPairs / 15))`, `quizPhaseCount = max(maxGroupQuizQuestions, ceil(totalQuizQuestions / 15))`) |
| `targetVisiblePairs` | `7` | `LevelSessionModel.swift` | Eşleştirme tahtasındaki maksimum eşzamanlı çift (14 karo) |
| `quizReviewMasteryHits` | `1` | `LevelSessionModel.swift` | Sınav yanlış tekrarında ustalık için gereken temiz doğru sayısı |
| `oddOneOutReviewMasteryHits` | `1` | `LevelSessionModel.swift` | Farklıyı At yanlış tekrarında ustalık için gereken temiz doğru sayısı |
| Yanlış karo sıfırlama | `280 ms` | `LevelSessionModel.swift` | Kırmızı vurgu ve sarsılma sonrası `wrongTileIDs` temizliği |
| Eşleştirme faz geçişi | `180 ms` | `LevelSessionModel.swift` | Match / MatchReview tahtası boşaldığında yeni tur veya Quiz geçiş gecikmesi |
| Sınav geçişi (temiz / yanlışlı) | `ses bitimi + 55 ms` (taban `240 ms` / `300 ms`) | `LevelPlayView.swift` & `LevelSessionModel.swift` | Doğru şık seçildiğinde kelimenin telaffuzu bitene kadar bekleyip ardından sonraki soruya geçiş (VoiceOver'da taban süreyle geçer) |
| Sınav tekrar geçişi (temiz / yanlışlı) | `ses bitimi + 55 ms` (taban `200 ms` / `280 ms`) | `LevelPlayView.swift` & `LevelSessionModel.swift` | Sınav yanlış tekrarında doğru şık telaffuzu tamamlandıktan sonra sonraki soruya geçiş |
| Farklıyı At geçişi (temiz / yanlışlı) | `480 ms` / `560 ms` | `LevelSessionModel.swift` | Yabancı kelime elenip kalan eş anlamlı ikili yeşil parladıktan sonra sıradaki 3'lü soruya geçiş |
| Farklıyı At tekrar geçişi (temiz / yanlışlı) | `440 ms` / `540 ms` | `LevelSessionModel.swift` | Farklıyı At yanlış tekrarında çözüm görsel onayı sonrası sıradaki soruya geçiş |
| Otomatik soru seslendirme gecikmesi | `240 ms` (`150 ms` Reduce Motion) | `LevelPlayView.swift` | Çoktan seçmeli soru geçiş animasyonu tamamlandıktan (ve varsa son eşleştirme telaffuzu bittikten) hemen sonra otomatik telaffuzu başlatır |
| Ses kesme / kilitsiz etkileşim | `0 ms` (anında) | `LevelPlayView.swift` & `WordSpeaker.swift` | Eşleştirme karoları ve sınav şıkları konuşma sırasında kilitlenmez; yeni tıklama mevcut sesi anında kesip yeni kelimeyi çalar |
| Minimum açılış splash süresi | `550 ms` (`0 ms` Reduce Motion) | `ContentView.swift` | Önyükleme çok hızlı biterse splash ekranının ani parlamasını önleyen alt süre |
| Telaffuz hız çarpanı (`speechRateMultiplier`) | `0.9` | `WordSpeaker.swift` | `AVSpeechUtteranceDefaultSpeechRate * 0.9` İngilizce okuma hızı |
| Telaffuz ses seviyesi (`standard` / `mixed`) | `1.0` / `0.75` | `WordSpeaker.swift` | `.playback` + `.default` + `[.mixWithOthers]` ile arka plan müziğini kısmaz; `isOtherAudioPlaying` aktifken kelime sesini `0.75` ile dengeler |
| Telaffuz sessizlik kırpma eşiği / tampon / fade-out | `0.001` (`-60 dB`) / `5 ms` + `15 ms` / `8 ms` | `WordSpeaker.swift` | `AVSpeechSynthesizer.write` çıktısındaki `~220–500 ms` ölü sessizlik kuyruğunu yumuşak son ünsüzleri bozmadan kırpar |
| Telaffuz PCM LRU önbelleği / tahta ön sentezleme / `write` yedek eşiği | `64 klip` (`≤ 1M örnek ≈ 4 MB`) / en fazla `16 kelime` (`1.20 s`/kelime) / `0.75 s` sıcak, `1.15 s` soğuk (`+0.60 s` akış uzatması) | `WordSpeaker.swift` | Tahta açıldığında görünür kelimeleri önceden önbelleğe alıp ilk dokunuşta `0 ms` sentezleme gecikmesi sağlar; `.serious`/`.critical` termal durumda ön sentezleme atlanır, `write` gerçekten takılırsa doğrudan `speak(_:)` yedeğine düşer |
| Telaffuz koruma süreleri (kırpılmış / ilk başlatma / yedek `didStart` / ön ısıtma / HAL prime / `didFinish` yedek / genel) | `süre+latency+0.45 s` / `1.65 s` / `0.85 s` / `3.5 s` / `0.35 s` / `15 ms` / `2.2–4.8 s` | `WordSpeaker.swift` | Kırpılmış oynatmada tam süreye daraltılmış bitiş koruması; eksik `0`-frame kapanışında `didFinish` yedeği, paralel Splash HAL koruması ve doğrudan `speak(_:)` hattında `didStart`/`willSpeakRange` kurtarması |
| Ses oturumu & `AVAudioEngine` boşta kapatma süresi | `8.0 s` | `WordSpeaker.swift` | Aktif eşleştirme/sınav boyunca ses oturumu ile `AVAudioEngine`'i sıcak tutup boşta kalınca motoru durdurur ve `.notifyOthersOnDeactivation` çalıştırır |
| Yıldız açılış aralığı | `160 ms × 3` | `LevelVictoryView.swift` | Zafer ekranında 1→2→3 yıldız sıralı belirme |
| Kutlama / kısa patlama süresi | `1.15 s` / `0.58 s` | `PopBurstView.swift` | Canvas parçacık animasyonu süresi |
| AI stream UI güncelleme aralığı | `80 ms` | `WordAssistantModel.swift` | `ContinuousClock` tabanlı UI throttling |
| AI otomatik kaydırma aralığı | `180 ms` | `WordAssistantView.swift` | Streaming sırasında `scrollTo` throttling |
| AI oturum tur limiti | `4 tur` | `WordAssistantModel.swift` | KV-cache şişmesini önlemek için session yenileme sınırı |
| AI önbellek kapasitesi | `1.000 terim` (LRU, %10 tahliye) | `AssistantAnswerCache.swift` | Kalıcı `Application Support` JSON + RAM sözlük üst sınırı |
| AI önbellek disk yazım debounce | `350 ms` | `AssistantAnswerCache.swift` | Ardışık yazımları birleştiren atomik arka plan JSON yazımı (`releaseSession` sırasında `flush()`) |
| AI önbellek prompt sürümü | `v2` | `WordAssistantModel.swift` | `cachePromptVersion`; `@Generable` / sistem talimatı değişirse eski önbellek kayıtlarını güvenle geçersiz kılar |
| AI token limiti (Normal / Warm) | `120` / `90` | `WordAssistantModel.swift` | `temperature: 0.2`, `.serious` termal durumda kısılır |
| Sağ kenar çekmece aktivasyon bölgesi | `32 pt` | `AssistantDrawerContainer.swift` | Ekranın en sağ kenarından sola kaydırmayı başlatan dokunma bölgesi |
| Sağ çekmece genişliği ve yay süresi | `min(W × 0.88, 420 pt)` / `0.32 s (bounce: 0)` | `AssistantDrawerContainer.swift` | Taşmasız sağ kenara sabitlenen çekmece genişliği ve açılış/kapanış animasyonu |
| Çekmece sürükleme karar eşikleri | `380 pt/s` / `%30` açma / `%70` kapama | `AssistantDrawerContainer.swift` | Hızlı savurma veya mesafe eşiğine göre çekmeceyi açık/kapalı konumda kilitleme |
| Kart uzun basma süresi / hareket eşiği | `380 ms` / `10 pt` | `CardLongPressGesture.swift` | Kaydırma ve hızlı dokunmayla çakışmadan sıfırlama menüsünü tetikleme |
| Uzun basma sonrası dokunma bastırma penceresi | `120 ms` | `LevelCardView.swift` | Uzun basma bırakılırken yanlışlıkla bölüm açılmasını engelleme |
| Sıfırlama menüsü açılış / kapanış animasyonu | `0.26 s (bounce: 0.18)` / `0.15 s` | `LevelResetMenuOverlay.swift` | Yükselen kart (`1.04×`) ve `Resetle` menüsü geçiş süreleri (Reduce Motion'da `0.16 s` / `0.12 s` fade) |

### 5.5 Kalıcılık (Persistence) Şeması
İlerleme ve tema tercihleri `UserDefaults.standard` üzerinde (`ProgressStore(previewRecords:previewCheckpoints:)` önizleme başlatıcısı `persistsToUserDefaults = false` ile `UserDefaults`'a yazmaz), kalıcı Kelime Asistanı cevap önbelleği ise `Application Support` altında atomik JSON dosyası olarak (`AssistantAnswerCache(fileURL: nil)` önizleme/test başlatıcısı diske yazmaz) saklanır:

| Depo / Anahtar | Veri Tipi / Kodlama | İçerik |
|---|---|---|
| `UserDefaults`: `"SynPop.LevelProgress.v3"` | JSON (`[Int: LevelRecord]`) | `isCompleted: Bool`, `bestStars: Int (1...3)`, `bestAccuracy: Int (0...100)` (`0` anahtarı Günlük deste içindir, `1...N` normal bölümlerdir) |
| `UserDefaults`: `"SynPop.LevelCheckpoints.v1"` | JSON (`[Int: LevelCheckpoint]`) | `levelNumber` (`0` = Günlük, `1...N` = normal), `roundGroupIDs: [[String]]` (orijinal `allGroups` dilimleri), `completedEtapCount`, `highestReachedEtapIndex` (varsayılan `completedEtapCount`; geri sarınca daha önce ulaşılan etapların kilidini korur), `completedSteps`, `mistakes`, `maxStreak`, `streak`, `resumeStage: Stage` (`.flashcard`/`.flashcardSummary`/`.match`/`.quiz`/`.oddOneOut`, varsayılan `.match`), `resumeSubPhaseIndex: Int` (varsayılan `0`), `stageSubPhaseCount: Int` (varsayılan `1`), `savedStagePhases: [[SavedPair]]?`, `flashcardRemainingCards: [SavedFlashcard]?`, `flashcardInitialCardCount: Int?`, `flashcardUnknownGroupIDs: [String]?`, `activeEtapPracticeGroupIDs: [String]?`, `levelKnownGroupCount: Int`, `levelPracticedGroupCount: Int` *(özel `decodeIfPresent` ile eski v1 checkpoint kayıtları kayıpsız geri yüklenir)* |
| `UserDefaults`: `"SynPop.DailyDeckSignature.v1"` | Düz `String` | `daily_synonyms.csv` içindeki sıralı kanonik grup kimliklerinin imzası; dosya güncellendiğinde yalnızca Günlük (`0`) kaydını/checkpoint'ini sıfırlar |
| `UserDefaults`: `"SynPop.ActiveThemeIndex.v1"` | Düz `Int` (`0...9`) | Tüm uygulamaya yansıyan kalıcı aktif tema indeksi (`ProgressStore.activeThemeIndex`); her faz, oyun veya etap geçildiğinde değişir, açılışta Splash ekranının ilk karesi için senkron okunur |
| `UserDefaults`: `"SynPop.EtapThemeBag.v1"` | Plist `Dictionary` (`remaining: [Int]`, `last: Int`) | 10'luk `LevelTheme.etapPalette` içinden kalan tekrarsız rastgele tema indeksleri ve son çekilen indeks (döngü sınırı tekrarını önlemek için); `@ObservationIgnored` tutulur ve tema ilerlediğinde yazılır |
| `UserDefaults`: `"SynPop.AppAppearance"` | Düz `String` (`@AppStorage`) | `"system"` \| `"light"` \| `"dark"` |
| `Application Support/SynPop/assistant-answer-cache-v1.json` | Atomik JSON (`AssistantCachePayload`, ISO-8601 tarihler, `isExcludedFromBackup = true`) | `schemaVersion: Int (1)`, `entries: [String: CachedAssistantAnswer]` (`answer`, `languageCode`, `promptVersion`, `updatedAt`, `lastAccessedAt`); anahtar biçimi `"\(tr\|en)\|\(kanonikTerim)"`, en fazla `1.000` terim (LRU) |

### 5.6 Eşzamanlılık (Concurrency) ve Actor İzolasyonu
Proje düzeyinde `SWIFT_VERSION = 6` ve `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` aktiftir.
- **Açık `@MainActor` Denetleyiciler:** `WordLibrary`, `ProgressStore`, `LevelSessionModel`, `WordAssistantModel`, `AssistantAnswerCache`, `WordSpeaker`.
- **`nonisolated` Sınırlar:**
  - `ScatteredPlacementEngine` ve `ScatteredTileItem` — saf `CoreGraphics` / matematiksel yerleşim kodu, actor bağımsızdır.
  - `CachedAssistantAnswer`, `AssistantCachePayload` ve `AssistantAnswerCache` dosya I/O yardımcıları (`defaultFileURL()` üzerinde `URL.applicationSupportDirectory`, `readEntries(from:)`, `writePayload(_:to:)`) — `Task.detached` üzerinden ana iş parçacığı dışında lazy ön yükleme ve sıraya dizilmiş atomik JSON yazımı yapar.
  - `WordAssistantModel.readAvailabilitySnapshot(for:)` — `Task.detached(priority: .userInitiated)` içinden çağrılarak `SystemLanguageModel.availability` ve `supportsLocale` sorgularını ana iş parçacığı dışına taşır.
  - `SynonymTerm`, `SynonymGroup`, `FlashcardCard` (`Sendable`) ve `WordLibrary.loadBundleCSV(named:)` / `readBundleCSVContent(named:)` / `parseCSV(_:)` — Splash önyüklemesi sırasında `Task.detached(priority: .userInitiated)` üzerinden ana iş parçacığını bloklamadan CSV dosyalarını hem okur hem ayrıştırır.
  - `WordSpeaker.Engine` — `nonisolated` alt motor; İngilizce ses seçimi, paralel Splash TTS+HAL ön ısıtması (`audioFileSettings` örnekleme hızı + 32 örneklik sessiz `AVReadOnlyAudioPCMBuffer`), tahta kelimelerinin arka planda kesintiye uğratılabilir ön sentezlemesi (`prepareForPlayback`), `AVSpeechSynthesizer.write(_:toBufferCallback:)` sessizlik kırpma + `didFinish` yedek tamamlayıcı ve sınırlı `Sendable` `AVReadOnlyAudioPCMBuffer` LRU önbelleği (`64 klip / 1M örnek`), `AVAudioEngine` / `AVAudioPlayerNode` (iOS 27 `@Sendable` `.dataPlayedBack`) oynatımı, otomatik `AVSpeechSynthesizer.speak(_:)` yedeği, tembel `AVAudioEngineConfigurationChange` / `AVAudioSession` (`didBecomeInactiveNotification`, `mediaServicesWereResetNotification`) gözlemcileri ve oturum yönetimini özel `SynPop.WordSpeaker.Engine` seri arka plan kuyruğunda yürütür. `.dataPlayedBack` ve `AVSpeechSynthesizerDelegate` callback'leri `OSAllocatedUnfairLock` üzerinden token/`prepareGeneration` eşleştirip `Task { @MainActor [weak owner] in ... }` ile güvenli biçimde ana aktöre aktarır.

---

## 6. Kritik Algoritmalar ve Alt Sistemler

### 6.1 Çakışma Grafı ve Çeldirici Güvenliği (`WordLibrary` & `LevelSessionModel`)
- `WordLibrary.configure(with:)` her gruptaki tüm terimlerin `normalizedWord` (parantezli ipucu çıkarılmış temel kelime) değerleri arasında çift yönlü komşuluk kümesi kurar: `relatedWords: [String: Set<String>]`.
- **Örnekler:**
  - `employ (a method), use` ve `employ (staff), hire` grupları aynı `employ` kökünü paylaştığı için `relatedWords["employ"] = {"employ", "use", "hire"}` olur.
  - `eruption (volcano), violent discharge` ve `outbreak (conflict), eruption (of violence)` grupları aynı `eruption` kökünü paylaştığı için `relatedWords["eruption"] = {"eruption", "violent discharge", "outbreak"}` olur.
  - `withhold, hold back (details)` ve `restrain, hold back (someone)` grupları aynı `hold back` kökünü paylaştığı için `relatedWords["hold back"] = {"hold back", "withhold", "restrain"}` olur.
  - `outweigh, surpass (in importance)` ve `outperform, surpass (in results)` grupları aynı `surpass` kökünü paylaştığı için `relatedWords["surpass"] = {"surpass", "outweigh", "outperform"}` olur.
  - `moisture (wetness), dampness` ve `humidity, moisture (in air)` grupları aynı `moisture` kökünü paylaştığı için `relatedWords["moisture"] = {"moisture", "dampness", "humidity"}` olur.
  - `strain (pressure), tension` ve `strain (biology), variety (subtype)` grupları aynı `strain` kökünü paylaştığı için `relatedWords["strain"] = {"strain", "tension", "variety"}` olur.
  - `concur, agree (opinion)` ve `consent, agree (permission)` grupları aynı `agree` kökünü paylaştığı için `relatedWords["agree"] = {"agree", "concur", "consent"}` olur.
  - `put in (an object), insert` ve `put in (effort), devote` grupları aynı `put in` kökünü paylaştığı için `relatedWords["put in"] = {"put in", "insert", "devote"}` olur.
  - `spur (for action), catalyst` ve `stimulate (growth), boost, spur (progress)` grupları aynı `spur` kökünü paylaştığı için `relatedWords["spur"] = {"spur", "catalyst", "stimulate", "boost"}` olur.
  - `in the wake of, following (an event)` ve `subsequent, following (next in time)` grupları aynı `following` kökünü paylaştığı için `relatedWords["following"] = {"following", "in the wake of", "subsequent"}` olur.
  - `state (a fact), declare (clearly)` ve `proclaim, declare (publicly)` grupları aynı `declare` kökünü paylaştığı için `relatedWords["declare"] = {"declare", "state", "proclaim"}` olur.
  - `glimmer (light), gleam` ve `glimmer (of hope), faint sign` grupları aynı `glimmer` kökünü paylaştığı için `relatedWords["glimmer"] = {"glimmer", "gleam", "faint sign"}` olur.
  - `grave (problem), severe (critical), dire` ve `harsh, severe (tough)` grupları aynı `severe` kökünü paylaştığı için `relatedWords["severe"] = {"severe", "grave", "dire", "harsh"}` olur.
- **Grup-Ayrık Çoklu Faz ve Dalga Aralıklı Sınav Planlama (`EtapPhasePlanner`):**
  - `makeBalancedPairs(for:)`: Her gruptaki tüm $\binom{n}{2}$ ikili kombinasyonu dengeli turnuva yönelimiyle üretir (`(2 * distance < n) || (2 * distance == n && i < n / 2)`); böylece 3+ terimli her grupta her kelime eşit yakınlıkta hem soru (`firstTerm`) hem cevap (`secondTerm`) konumuna gelir.
  - **Simetrik Oyunlar (`buildPairPhaseBuckets` — `Eşleştir` & `Farklıyı At`):** `pairPhaseCount = max(maxGroupPairs, ceil(totalPairs / 15))` kova açılır. En çok çifte sahip gruplardan başlanarak her grubun tüm çiftleri `selectDistinctBuckets` ile **tamamen ayrı kovalara** (önce en az `groupsConflict`, sonra en küçük boyut) yerleştirilir. Böylece 2, 3, 4, 5, 6 veya 10+ terimli gruplarda dahi **hiçbir alt fazda aynı `SynonymGroup` iki kez bulunmaz** ve ortak köklü çok anlamlı gruplar ayrı alt fazlara dağıtılır.
  - **Çift Yönlü & 2 Dalgalı Sınav (`buildQuizPhaseBuckets` — `Seç`):** `quizPhaseCount = max(maxGroupQuizQuestions, ceil(totalQuizQuestions / 15))` sıralı kova açılır (`SynonymGroup.quizQuestionCount`: 2 terimli grup için `2`, 3+ terimli grup için $\binom{n}{2}$). Çoklu grupların tüm çiftleri ayrı kovalara yerleştirildikten sonra her 2 terimli grup için `A → B` ve `B → A` soruları `selectSpacedBucketPair` ile **en az `minGap = max(1, quizPhaseCount / 2)` faz aralıklı** iki ayrı kovaya atanır (`(conflicts, maxSize, sumSize, gapExcess)` önceliğiyle hem çakışma minimize edilir hem tüm kovalar `max - min ≤ 1` dengesinde tutulur). Kova sırası oynanış boyunca korunur (`0..<F`), yalnızca her kova içi karıştırılır; böylece ters yönler aralıklı dalgalarda gelir ve **hiçbir Quiz alt fazında aynı gruptan 2 soru oluşmaz**.
- **Eşleştirmede kullanım:** `groupsConflict(lhs, rhs)` iki grubun aynı kimliği taşıyıp taşımadığını veya herhangi iki teriminin `areRelated` olup olmadığını kontrol eder. `popNextConflictFreePair()` yeni çift eklerken yalnızca tahtadaki mevcut gruplarla çakışmayan adayları kabul eder ve kalan kuyrukta çakışma yoğunluğu yüksek olan çok anlamlı ailelere öncelik verir. Çakışmasız aday kalmadığında `return nil` ile bekler; tahtadaki aktif çift eşleştirilip temizlendiğinde bekleyen çift sıraya girer. Böylece ekranda aynı anda aynı kelimeden iki kopya veya aynı gruptan iki çift oluşması kesin olarak imkânsızdır.
- **Sınavda kullanım (`buildQuizPhases`, `orderQuizQuestions` & `makeQuizQuestion`):**
  1. `buildQuizPhases` tüm 2 terimli grupları çift yönlü (`A → B`, `B → A`, dalga aralıklı) ve 3+ terimli grupların tüm $\binom{n}{2}$ dengeli çiftlerini `EtapPhasePlanner.buildQuizPhaseBuckets` ile grup-ayrık alt fazlara ayırır; her alt faz içindeki sorular `orderQuizQuestions` ile son 2 soruluk pencere çakışmasız olacak şekilde sıralanır.
  2. Çeldirici üretiminde önce `levelTermPool`, yetmezse `globalTermPool` üzerinden rastgele sondaj yapılır (`min(pool.count * 2, 48)` deneme); hâlâ 4 şıka ulaşılmadıysa havuz karıştırılarak tam tarama yapılır.
  3. Her aday şık için 4 kural doğrulanır: farklı `groupID`, `seenWords` içinde olmamak, `!library.areRelated(prompt, candidate)` ve `!library.areRelated(answer, candidate)`.
- **Farklıyı At fazında kullanım (`buildOddOneOutPhases`, `orderOddOneOutQuestions` & `pickOddTerm`):**
  1. `buildOddOneOutPhases` yabancı aday bulunabilen grupların tüm $\binom{n}{2}$ çiftlerini `EtapPhasePlanner.buildPairPhaseBuckets` ile grup-ayrık alt fazlara ayırır; yabancı kelime seçiminde sırasıyla **tam 25 satırlık** `etapPool` → `levelTermPool` → `globalTermPool` taranır; her aday için farklı `groupID`, çiftteki iki terimle farklı kök, `!library.areRelated(first, candidate)`, `!library.areRelated(second, candidate)` ve `!library.groupsConflict(group, candidateGroup)` doğrulanır (çok anlamlı ailelerin farklı anlamları asla yabancı olarak karışmaz).
  2. Geçerli adaylar arasında tüm alt fazlar boyunca paylaşılan `intruderUsageCounts` ile en az kullanılmış kelimeler seçilerek etap içi kelimeler yabancı yuvasına dengeli dağıtılır; yanlış tekrarında (`oddOneOutLastIntruderByItemID`) aynı çift mümkünse taze bir yabancı kelimeyle gelir.
  3. `orderOddOneOutQuestions` her alt faz içinde son 2 soruluk çakışmasız pencereye ek olarak bir önceki sorunun yabancı kelimesini tekrar etmeyen ve yüksek çakışma yoğunluklu adaylara öncelik verir.

### 6.2 Dağınık Yerleştirme Motoru (`ScatteredPlacementEngine` & `MatchBoardView`)
Eşleştirme tahtası, karoların asla üst üste binmemesini ve her eşleşmede organik biçimde yeniden dağılmasını iki aşamalı bir boru hattıyla çözer:

1. **Aşama 1 — Toplu Hafif Gizli Ölçüm (`MatchBoardView` & `TileSizesPreferenceKey`):**
   - Görünmez bir `ZStack` (`opacity(0)`, `allowsHitTesting(false)`, `accessibilityHidden(true)`) yalnızca `TermLabelView` + `MatchTileButton` dolgu sabitlerini (`horizontal: 16`, `vertical: 10`, `bottomLip: 4`, `maxWidth: min(210, max(120, boardWidth * 0.52))`) render ederek `TileSizesPreferenceKey` üzerinden tüm karoların `ceil` yuvarlanmış `CGSize` boyutlarını **tek bir toplu `.onPreferenceChange` çağrısında** `measuredSizes` içine toplar (karo başına ayrı `@State` güncelleme fırtınasını önler).
   - Tüm aktif karolar ölçüldüğünde `recomputePlacementsIfReady()` tek seferde tetiklenir ve yeni eklenen karolar tek bir `withAnimation(.easeOut(duration: 0.18))` işlemiyle `.transition(.opacity)` kullanarak yerlerinde belirir. `MatchBoardView` `.match` ↔ `.matchMistakeReview` ve eşleştirme alt fazları boyunca yeniden oluşturulmadan yerinde kaldığı için `boardSize` yeniden sıfırlanmaz.
2. **Aşama 2 — Deterministik SplitMix64 + Merkeze Eğilimli Paketleme (`ScatteredPlacementEngine`):**
   - **PRNG:** 64-bit **SplitMix64** (`nextUnit`) ve **Box-Muller** normal dağılım üreticisi (`nextGaussian`), durum `MatchBoardView.@State private var rngState` içinde taşınır.
   - **Boşluk Kademesi:** `gap ∈ [9, 6, 4, 2]`, her boşluk değeri için en fazla 2 deneme.
   - **Yerleştirme Sırası:** Büyük ifadelerin sıkışmaması için `area + nextUnit() * 6500` skoruna göre büyükten küçüğe sıralanır (hem paketleme başarısı hem her turda rastgelelik sağlanır).
   - **3 Aşamalı Örnekleme (`sampleCenterBiasedRect`):**
     - Aşama 1: Gaussian (`σx = 0.76, σy = 0.44`, 68 deneme) — yatayda geniş, dikeyde merkeze yakın.
     - Aşama 2: Gaussian (`σx = 0.95, σy = 0.64`, 64 deneme).
     - Aşama 3: Uniform (`1.00, 1.00`, 56 deneme).
     - En fazla 8 çakışmayan aday toplandığında erken çıkılır.
   - **Aday Seçim Sezgileri (`pickRandomCandidate`):**
     - Eski konumdan kaçış: Mevcut bir karo için merkez uzaklığı `≥ min(W, H) * 0.16` olan adaylar tercih edilir.
     - Eş anlamlı ayrıştırma: Aynı `groupID`'li partner karo halihazırda yerleştirildiyse, kenar uzaklığı `edgeDistance ≥ 14pt` olan adaylar tercih edilerek çiftlerin birbirine yapışık gelmesi azaltılır.
   - **Yoğun Izgara Taraması (`denseScanValid`):** Stokastik örnekleme boş yer bulamazsa `9pt` adımlı jitter'lı ızgara taraması yapılır, merkeze uzaklığa göre sıralanır ve en yakın `min(14, count/3 + 1)` adaydan seçilir.
   - **Grup Yeniden Merkezleme (`recenterGroup`):** Tüm karoların sınırlayıcı kutusu hesaplanır; merkez ofsetinin `%72`'si + hafif rastgele sapma (`±min(20, W*0.05)`, `±min(26, H*0.05)`) uygulanır ve `edgeInset = 10pt` içinde kırpılır.
   - **Son Çare Paketleyici (`fallbackCenteredPack`):** Tüm kademeler başarısız olursa karolar karıştırılıp `5pt` aralıklı ortalanmış satırlara (`±3pt` dikey jitter ile) dizilir.

### 6.3 Cihaz İçi Yapay Zeka Motoru ve Kalıcı Önbellek (`WordAssistantModel`, `AssistantAnswerCache` & `AssistantQueryNormalizer`)
- **Model Yapılandırması ve Yapılandırılmış Çıktı (`@Generable`):** `SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)` — `contract (disease)`, `impotent`, `censure`, `demolish`, `exploit` gibi akademik kelimelerin yanlış pozitif güvenlik filtrelerine takılmasını en aza indirir. Kelime sorgularında (`matchedTerm != nil`) `streamResponse(to:generating:options:)` ile `TurkishTermExplanation` / `EnglishTermExplanation` akış halinde üretilir, alan başı önek/tekrar temizliği (`sanitizeField`) yapılıp sabit Markdown şablonuna dönüştürülür; `temperature = 0.2` ile uydurma kelime ve gereksiz uzatma en aza indirilir.
- **İki Katmanlı Kalıcı Önbellek ve Normalizasyon:**
  - `AssistantAnswerCache`: RAM sözlüğü + `Application Support/SynPop/assistant-answer-cache-v1.json` dosyası (`1.000` terim, gerçek LRU tahliyesi, `promptVersion` doğrulaması, `350 ms` debounce + sıraya dizilmiş atomik arka plan yazımı, `isExcludedFromBackup = true`). Okuma isabetlerinde diske yazılmaz; uygulama açılışında disk I/O yapılmaz, çekmece ilk açıldığında `prepareSession()` içinde `availability` kontrolüyle paralel olarak ön yüklenir (`preload()`).
  - `AssistantQueryNormalizer`: Serbest metin sorgularını önce ekrandaki `visibleTerms` ile (tam veya tekil bağlam eşleşmesi, kıvrık apostrof `’` → `'` normalizasyonu) eşleştirir; eşleşmezse `"<terim> ne demek?"`, `"what does ... mean?"` gibi kalıpları soyarak 1–4 kelimelik saf İngilizce kelime/ifadeleri kanonik `SynonymTerm`'e dönüştürür. Türkçe/İngilizce sohbet ve takip sorularını (`başka bir örnek ver`, `daha basit anlat`, `another example`) önbellek dışı bırakarak oturum içi sohbete yönlendirir.
  - **Önbellek Öncelikli Erişim & Takip Köprüsü:** Hem çip hem serbest metin aramalarında `availability.isReady` ve `.critical` termal kontrolünden önce önbelleğe bakılır (AI hazır değilse diğer dildeki kayıt da yedek olarak kontrol edilir). Önbellek isabeti eski `LanguageModelSession`'ı sıfırlayıp `CachedExchangeContext` kaydeder; hemen ardından gelen takip sorusu bu bağlamı spoylersiz biçimde yeni oturuma aktarır.
  - **Yerinde Yeniden Oluşturma (`regenerate(messageID:)`):** Mevcut balonu yerinde akış moduna alarak taze yanıt üretir ve yalnızca başarılı tamamlanmada disk önbelleğinin üzerine yazar; iptal (`stopGenerating`), hata veya `.critical` termal durumda önceki geçerli metin ve disk kaydı korunur.
- **Oturum & KV-Cache Stratejisi:**
  - Kelime araması (`matchedTerm != nil`) veya `sessionTurnCount >= 4` olduğunda mevcut `LanguageModelSession` sıfırlanır; eski kelimelerin bağlamı KV-cache'i şişirmezken son kelime için takip sorusu sorulabilir.
  - Sayfa veya ekrandaki kelimeler değiştiğinde (`AssistantContextKey` değişimi) ve haritaya dönüşte/yeni bölüm başlangıcında `syncContext(key:)` / `clearMessages(resettingContext:)` çağrılarak sohbetteki mesajlar ve aktif LLM oturumu temizlenir (`AssistantAnswerCache` korunur).
  - Çekmece kapanıp görünüm ağaçtan kaldırılınca (`onDisappear`) veya uygulama arka plana geçince (`scenePhase == .background`) `releaseSession()` ile oturum/görev bırakılır ve bekleyen önbellek yazımları `answerCache.flush()` ile diske aktarılır.
- **Hata Kurtarma Ağacı (`streamAnswer`):**
  1. `CancellationError`: Boş mesajı temizler, sessizce sonlandırır.
  2. `GeneratedContent.ParsingError` / `LanguageModelError.unsupportedGenerationGuide` / `.unsupportedCapability`: Yapılandırılmış çıktı (`@Generable`) sırasında oluşursa kalan deneme hakkıyla otomatik olarak düz metin akışına (`useStructuredOutput: false`) düşerek yeniden dener.
  3. `LanguageModelError.contextSizeExceeded`: Kalan deneme hakkı varsa oturumu sıfırlayıp tekrar dener; yoksa kullanıcıya sohbeti temizlemesini önerir.
  4. `LanguageModelError.unsupportedLanguageOrLocale`: Türkçe moddaysa ve deneme hakkı varsa `prefersTurkishInstructions = false`, `usesEnglishFallbackMode = true` yapıp İngilizce talimatlarla tekrar dener.
  5. `LanguageModelError.guardrailViolation` / `.refusal`: Deneme hakkı varsa tek seferlik nötr `LanguageModelSession` (`minimalTurkishInstructions` / `minimalEnglishInstructions`) ve sadeleştirilmiş prompt ile tekrar dener; yine reddedilirse çevrimdışı çeviri butonlu hata balonu gösterir.
  6. `.rateLimited`, `.timeout`, `LanguageModelSession.Error` (`.concurrentRequests`, `.transcriptMutationWhileResponding`), `SystemLanguageModel.Error.assetsUnavailable`: Uygun Türkçe hata mesajı ve gerektiğinde `refreshAvailabilityAsync()`.

---

## 7. Kod Tabanı Envanteri (Dosya Bazlı Referans)

Toplam **83 Swift dosyası**, **16.331 satır kod** (+ `synonyms.csv`, `daily_synonyms.csv` ve `Assets.xcassets`).

### 7.1 Giriş Noktası (1 dosya, 20 satır)
| Dosya | Satır | Sorumluluk |
|---|---|---|
| `SynPop/SynPopApp.swift` | 20 | `@main` uygulama girişi; `WordLibrary(deferLoad: true)`, `ProgressStore(deferLoad: true)`, `WordAssistantModel` ve paylaşımlı `WordSpeaker` kök `@State` örneklerini oluşturup `ContentView`'a enjekte eder. |

### 7.2 Modeller ve İş Mantığı — `SynPop/Models/` (42 dosya, 8.653 satır)
| Dosya | Satır | Tür / Rol | Kritik Semboller |
|---|---|---|---|
| `LevelSessionModel.swift` | 2.743 | `@Observable` oyun motoru | Normal bölümlerde her etap başı kelime bazlı Flashcard taraması (ekstra sıkı sağa kaydırma + sola kaydırmada anında listeye alma/kardeş eleme + `visibleFlashcards` 4 kartlı pencere + `FlashcardHistorySnapshot` Geri Al + `persistFlashcardProgressIfNeeded()` ertelenmiş yaşam döngüsü checkpoint'i + `FlashcardSummary` liste düzenleme + `0` grup atlama / `1–2` grup Eşleştir atlama / `3+` tam 3 oyun; Günlük destede doğrudan 3 oyun), 8 durumlu FSM (`Flashcard`, `FlashcardSummary`, `Match`, `Quiz`, `Farklıyı At` ve stage-local tekrarlar), sabit 25 satırlık `allGroups` + filtrelenmiş `groups`, `highestReachedEtapIndex` takibi (geri dönüşlerde daha önce ulaşılan etapları açık tutar), etap bitiminde kesinleşen `levelKnownGroupCount` / `levelPracticedGroupCount`, `EtapPhasePlanner` ile grup-ayrık alt faz üretimi, `orderFlashcardCards` çakışma aralıklı deste sıralama, etap içi tam 25'lik çeldirici havuzu koruması, normal/günlük uyarlı `progressFraction`, her özet/faz/oyun/etap geçişinde sessiz checkpoint (`onSaveCheckpoint` / `onClearCheckpoint`) ve `restoreActiveStage(from:)`, `onAdvanceTheme`, `sessionID`, `assistantContextKey`, doğruluk/yıldız/seri |
| `WordSpeaker.swift` | 2.127 | `@Observable` TTS yöneticisi | Ana iş parçacığını bloklamayan `nonisolated Engine` + `SynPop.WordSpeaker.Engine` seri kuyruğu + `OSAllocatedUnfairLock` token/`prepareGeneration` kilidi; paralel Splash TTS (`"hello"` @ `0.9×`) + 32 örneklik sessiz `AVReadOnlyAudioPCMBuffer` HAL ön ısıtması (`warmUp()`), `activeDirectSpeakToken` dahil tam `isAudioIdleOnQueue` korumalı tahta ön hazırlığı/ön sentezlemesi (`prepareForPlayback(preheating:)`), önbellek isabetinde arka plan ön sentezlemesini XPC `stopSpeaking` ile kesmeden `< 2 ms` oynatma ve eşleşen ön sentezlemeyi anında oynatmaya terfi ettirme (`promotedPreheatTarget`), `AVSpeechSynthesizer.write(_:toBufferCallback:)` (`usesApplicationAudioSession = true`, `didFinish` `15 ms` yedek tamamlayıcı) + `UnsafeBufferPointer` hızlı mono PCM kopyalama/kırpma (`-60 dB`, `NaN` temizliği, `5 ms`/`15 ms` + `3 ms` fade-in / `8 ms` fade-out) + `64 klip / 1M örnek` değiştirilemez `Sendable` `AVReadOnlyAudioPCMBuffer` LRU önbelleği + `AVAudioEngine`/`AVAudioPlayerNode` (iOS 27 `scheduleBuffer(_:atTime:options:completionCallbackType:completionHandler:)`, `.dataPlayedBack` sonrası temiz `playerNode.stop()`, `disconnectNodeOutput`/`connectNode`/`playAudio`) + anında ses kesme + doğrudan `speak(_:)` yedeğine düşmeden önce `AVAudioEngine` durdurma izolasyonu (`stopAudioEngineOnQueue()`) ve akış uzatmalı (`0.75/1.15 s + 0.60 s`) zamanlayıcı; arka plan müziğini kısmayan `.playback`/`.default`/`[.mixWithOthers]` oturumu ve `isOtherAudioPlaying` dinamik ses dengesi (`1.0` / `0.75`); `AVAudioEngineConfigurationChange` + `source == .system` filtreli `AVAudioSession.didBecomeInactiveNotification` / reset gözlemcileri, `8.0 s` boşta motor/oturum kapatma |
| `WordAssistantModel.swift` | 1.236 | `@Observable` AI denetleyicisi | `FoundationModels` `@Generable` / `@Guide` yapılandırılmış akış (`TurkishTermExplanation`, `EnglishTermExplanation`, `formatTurkishExplanation`, `sanitizeField`, `cachePromptVersion = 2`, `temperature = 0.2`, `120/90` token), düz metin yedeği, termal kontrol, 80ms throttle, KV-cache sıfırlama, `syncContext(key:)`, `clearActiveChatState()`, `presentCachedTermIfAvailable`, `presentCachedSendIfAvailable`, `regenerate(messageID:)`, önbellek takip köprüsü, hata kurtarma |
| `ProgressStore.swift` | 352 | `@Observable` kalıcılık deposu | Ertelenebilir asenkron `UserDefaults` I/O (`deferLoad`, `loadIfNeeded()`, `records`, `checkpoints`), kalıcı global aktif tema (`activeThemeIndex`, `activeTheme`, `advanceAppTheme()`) ve `@ObservationIgnored` tekrarsız 10'luk tema torbası (`refillEtapThemeBag`), günlük deste imza senkronizasyonu (`syncDailyDeck`), kilit kontrolü, en iyi skor güncelleme, bölüm sıfırlama (`resetLevel`) ve yalnızca aktif etabı sıfırlama (`resetCurrentEtap`) |
| `LevelCheckpoint.swift` | 346 | Faz/Flashcard bazlı kayıt modeli (`Codable`) | `Stage` (`.flashcard`/`.flashcardSummary`/`.match`/`.quiz`/`.oddOneOut`), `SavedPair`, `SavedFlashcard`, `roundGroupIDs`, `completedEtapCount`, `highestReachedEtapIndex`, `completedSteps`, `mistakes`, `maxStreak`, `streak`, `resumeStage`, `resumeSubPhaseIndex`, `stageSubPhaseCount`, `savedStagePhases`, `flashcardRemainingCards`, `flashcardInitialCardCount`, `flashcardUnknownGroupIDs`, `activeEtapPracticeGroupIDs`, `levelKnownGroupCount`, `levelPracticedGroupCount`, `canResetCurrentEtapOnly`, `resettingCurrentEtap()`, `startingAtEtap(index:for:existingCheckpoint:isLevelCompleted:)`, geriye dönük uyumlu `init(from:)`, `hasProgress`, `isAtEtapStart`, `resumeBadgeText`, `resumeAccessibilityText` |
| `WordLibrary.swift` | 273 | `@Observable` kelime deposu | Ertelenebilir asenkron çift CSV okuma ve `nonisolated` arka plan ayrıştırma (`deferLoad`, `loadBundleIfNeeded()`, `synonyms.csv` + `daily_synonyms.csv`), `relatedWords` grafı, `groupsConflict`, CSV sırasına göre sabit 100'lük bölüm ve 25'lik etap bölme (`partitionIntoEtaps`), tek/çok etaplı faz checkpoint doğrulaması (`resolveRounds`), günlük imza (`dailyDeckSignature`) |
| `AssistantQueryNormalizer.swift` | 254 | Sorgu normalizasyon motoru | `resolveLookupTerm(from:visibleTerms:)`, `cacheKey(for:languageCode:)`, ekrandaki bağlam eşleştirme, Türkçe/İngilizce soru kalıbı soyma, kıvrık apostrof normalizasyonu, takip sorusu ayrımı |
| `EtapPhasePlanner.swift` | 251 | Grup-ayrık çoklu alt faz planlayıcısı | `maxPairsPerPhase = 15`, `pairPhaseCount(for:)`, `quizPhaseCount(for:)`, dengeli turnuva yönelimli `makeBalancedPairs(for:)`, grup-ayrık `buildPairPhaseBuckets(from:conflictsWith:)` (Eşleştir & Farklıyı At), çift yönlü ve `minGap = max(1, count / 2)` dalga aralıklı `buildQuizPhaseBuckets(from:conflictsWith:)` (`selectSpacedBucketPair`, 2'li–10+'lı tüm gruplarda sıfır aynı-grup tekrarı) |
| `AssistantAnswerCache.swift` | 248 | `@MainActor` kalıcı önbellek | RAM + `URL.applicationSupportDirectory` atomik JSON (`1.000` terim LRU), `preload()`, `350ms` debounced sıraya dizilmiş arka plan yazımı, `flush()`, `promptVersion` doğrulaması, `isExcludedFromBackup` |
| `LevelTheme.swift` | 170 | Tema değer tipi | Derleme zamanı güvenli Asset Catalog sembolleriyle (`Color(.woodland...)`, `Color(.etap...)`, `Color(.themeBase...)`) 6 `Woodland*` bölüm teması + `LevelTheme.daily` + 10 global/etap teması (`etapPalette`: `WoodlandPine`–`EtapWalnut`), `Color.mix` tabanlı yüzey/arka plan/kenarlık/ipucu yardımcıları (`backgroundTop`, `backgroundBottom`, `surface`, `surfaceElevated`, `surfaceMuted`, `border`, `hintAccent`), `forLevel(_:)`, `forEtap(_:)` |
| `LevelEtap.swift` | 54 | Etap değer tipi | `number`, orijinal `allGroups`, aktif çalışma `groups`, `matchPhases`, `matchPhaseCount`, `quizQuestionCount`, `quizPhaseCount`, `oddOneOutQuestionCount`, `oddOneOutPhaseCount`, `totalPhaseCount`, `matchPairCount`, `baseStepCount` |
| `AssistantAvailability.swift` | 51 | AI durum enum'u | `.ready`, `.deviceNotEligible`, `.appleIntelligenceNotEnabled`, `.modelNotReady` + Türkçe metin/ikon |
| `AssistantMessage.swift` | 41 | Mesaj modeli (`Sendable`) | `role`, `text`, `isStreaming`, `isError`, `fallbackQuery`, `isCached`, `isEnglishFallback`, `lookupRawTerm`, `cacheKey`, `timestamp` |
| `SynonymTerm.swift` | 40 | `nonisolated` terim değer tipi (`Codable`, `Sendable`) | Parantezli `(hint)` ayrıştırması, `normalizedWord`, `normalizedFull` |
| `EtapPhase.swift` | 37 | Faz enum'u | `.flashcard`, `.flashcardSummary`, `.match`, `.matchMistakeReview`, `.quiz`, `.quizMistakeReview`, `.oddOneOut`, `.oddOneOutMistakeReview`, `.mode`, `.isFlashcardStage`, `.isMatchStage`, `.isOddOneOutStage` |
| `ForestColor.swift` | 34 | Renk token sabiti | Derleme zamanı güvenli 25 generated Asset Catalog `Color(.forest...)` statik referansı (`oddAccent` & `oddAccentSecondary` dahil) |
| `GameMode.swift` | 34 | Mod rozet enum'u | `.flashcard` ("Kartlar"), `.basket` ("Özet"), `.match` ("Eşleştir"), `.quiz` ("Seç"), `.oddOneOut` ("Farklıyı At"), `.review` ("Tekrar") |
| `SynonymGroup.swift` | 26 | `nonisolated` eş anlamlı grubu (`Sendable`) | `terms`, deterministik kanonik `id`, `pairCombinationCount`, `quizQuestionCount` (2 terim → `2`, 3+ terim → `pairCombinationCount`) |
| `OddOneOutQuestion.swift` | 25 | Farklıyı At soru modeli | `groupID`, `synonymFirst`, `synonymSecond`, `oddTerm`, karıştırılmış 3 `cards` |
| `MatchPair.swift` | 24 | Çift modeli | Benzersiz `id: UUID`, kanonik `pairKey`, `group`, `first: MatchTile`, `second: MatchTile` |
| `AssistantContext.swift` | 21 | Asistan bağlamı | `theme`, `levelTitle?`, `visibleTerms`, `contextKey?` |
| `FlashcardCard.swift` | 21 | `nonisolated` Flashcard modeli (`Sendable`) | Benzersiz `id: UUID`, `group: SynonymGroup`, `frontTerm: SynonymTerm`, `backSynonyms: [SynonymTerm]` |
| `GameLevel.swift` | 19 | Bölüm değer tipi | `dailyNumber = 0`, `isDaily`, `number`, `groups`, `theme`, `title` ("Günlük" / "Bölüm N") |
| `MatchTileTapOutcome.swift` | 18 | Eşleştirme dokunma sonucu | `.ignored`, `.selected`, `.deselected`, `.matched`, `.mismatched`, `spokenTerm` |
| `QuizQuestion.swift` | 17 | Soru modeli | `groupID`, `prompt`, `correctAnswer`, `options` |
| `MistakeReviewItem.swift` | 16 | Tekrar takip modeli | Çift bazlı `id`, `group`, `firstTerm`, `secondTerm`, `preferredInitialPromptID`, `requiredCleanHits`, `cleanHits`, `lastPromptID`, `isMastered` |
| `AppAppearance.swift` | 15 | Tema modu enum'u | `.system`, `.light`, `.dark` → `ColorScheme?` |
| `MatchTile.swift` | 15 | Karo modeli | Benzersiz `id: UUID`, `groupID`, `term`, `partnerTerm?` |
| `ActiveLevelSession.swift` | 13 | Navigasyon hedefi | Benzersiz `id: UUID`, `level`, `checkpoint?` |
| `LevelResetMenuTarget.swift` | 44 | Uzun basma menüsü hedef modeli | Uzun basılan kartın `level`, durum metrikleri, `cardFrame` konumu ve `totalEtapCount` / `highestUnlockedEtapIndex` / `activeEtapIndex` / `showsEtapPicker` / `canResetCurrentEtapOnly` hesaplamaları |
| `AssistantContextKey.swift` | 11 | Asistan bağlam anahtarı | `sessionID`, `etapIndex`, `phase`, `gameSubPhaseIndex`, `isLevelComplete`, `stageID`, `visibleTileIDs` |
| `CachedAssistantAnswer.swift` | 9 | `nonisolated` önbellek kaydı (`Codable`, `Sendable`) | `answer`, `languageCode`, `promptVersion`, `updatedAt`, `lastAccessedAt` |
| `AssistantCachePayload.swift` | 8 | `nonisolated` disk zarfı (`Codable`, `Sendable`) | `currentSchemaVersion = 1`, `schemaVersion`, `entries` |
| `OddOneOutCardState.swift` | 8 | Kart görsel durum enum'u | `.idle`, `.wrong`, `.eliminatedOdd`, `.revealedSynonym` |
| `EtapPairEntry.swift` | 7 | Alt faz çift girdisi | `group`, `firstTerm`, `secondTerm` |
| `LevelRecord.swift` | 7 | Bölüm rekoru (`Codable`) | `isCompleted`, `bestStars`, `bestAccuracy` |
| `OddOneOutSelectionOutcome.swift` | 7 | Farklıyı At dokunma sonucu | `.ignored`, `.wrong(SynonymTerm)`, `.correct(SynonymTerm)` |
| `QuizSelectionOutcome.swift` | 7 | Sınav şık seçim sonucu | `.ignored`, `.wrong(SynonymTerm)`, `.correct(SynonymTerm, minimumDelayMilliseconds: Int)` |
| `AssistantRole.swift` | 6 | Mesaj rolü (`Sendable`) | `.user`, `.assistant` |
| `FlashcardHistorySnapshot.swift` | 6 | Flashcard Geri Al anlık görüntüsü | `remainingCards: [FlashcardCard]`, `unknownGroupIDs: [String]` |
| `FlashcardSwipeDirection.swift` | 6 | Flashcard kaydırma yönü (`Sendable`) | `.known` ("Biliyorum"), `.unknown` ("Bilmiyorum") |
| `MatchStageData.swift` | 6 | Tahta veri sarmalayıcısı | Benzersiz `id: UUID`, `pairs: [MatchPair]` |

### 7.3 Ekranlar — `SynPop/Views/` (25 dosya, 6.360 satır)
| Dosya | Satır | Sorumluluk |
|---|---|---|
| `LevelPlayView.swift` | 1.007 | Ana oyun ekranı: `AssistantDrawerContainer` sarmalayıcısı (`isEdgeOpenEnabled: session.currentPhase != .flashcard` ve `onSpeakTerm: speakAssistantTerm` dahil), normal/günlük uyarlı ilerleme çubuğu ve kalıcı global tema (`progress.activeTheme`), HUD (`Etap M/N` temalı hapı + `GamePhaseDotsView` + aktif tema gradyanlı `Kartlar` / `Özet` / `Eşleştir` / `Seç` / `Farklıyı At` ve uyarı renkli `Tekrar` rozeti), `ZStack` oyun sahnesi kapsayıcısı (`FlashcardStageView`, `FlashcardSummaryView`, `MatchBoardView`, `QuizStageView`, `OddOneOutStageView`, `LevelVictoryView`), `onClearCheckpoint` ve kapanış/arka-plan/`onDisappear` anında ertelenmiş `persistFlashcardProgressIfNeeded()` kaydı, `SpeechTaskOwner` korumalı Flashcard ilk kart ve soru otomatik telaffuzu (`scheduleAutoSpeak(for: FlashcardCard)` + `isFlashcardSpeaking`), Flashcard/Özet spoylersiz asistan bağlamı ve 3 kartlı `audioPreheatWords` ön hazırlığı, doğru şıkta `speakAndWait` ile bekleyen `quizAdvanceTask`, `PopBurstView`, paylaşımlı `WordSpeaker` entegrasyonu ve tamamlama kaydı |
| `LevelResetMenuOverlay.swift` | 426 | Blur'süz saf SwiftUI kart yönetim menüsü: aktif temalı kart ve menü yüzeyi, karartma katmanı, yerinde `1.04×` yükselen `LevelCardContentView` önizlemesi, çok etaplı ilerlemiş/tamamlanmış bölümlerde `ETAP SEÇ` hap ızgarası (açık/aktif/kilitli etaplar), aktif etap ortasında Türkçe ek uyumlu `Etap X’i/’yi/’ü Sıfırla` aksiyonu ve `Bölümü Resetle` / `Günlüğü Resetle` / `Resetle`, Reduce Motion ve VoiceOver `.escape` desteği |
| `FlashcardStageView.swift` | 392 | 120Hz kimlik-kararlı fiziksel Flashcard deste ekranı: ekran ortasında büyük dikey dikdörtgen (`maxWidth: 356, minHeight: 330, idealHeight: 456, maxHeight: 468`) `ForEach(visibleCards)` 4 katmanlı basamaklı kart destesi (sıfır yeniden kurulumlu `Transaction(disablesAnimations: true)` geçiş, sürüklemede pürüzsüz öne adım, tek üst kart gölgesi), kartın hemen `14pt` üstünde belirgin kalan kart kapsülü (`17pt heavy`), `DragGesture` + uçuş çıkış animasyonu ve kart destesinin hemen altında manyetik büyüyen `✕ N` / `↩` / `✓ N` kompakt kontrol çubuğu, dokunsal geri bildirim (`.sensoryFeedback`), Reduce Motion ve VoiceOver rotor aksiyonları |
| `LevelMapView.swift` | 370 | Ana harita ekranı: kalıcı global tema (`progress.activeTheme`), marka başlığı, tema geçişi, normal havuz yıldız/bölüm/kelime sayaçları, 1. sırada Günlük kartı + ardından normal bölümler (`LazyVGrid`), global çerçeve bazlı `LevelResetMenuOverlay` orkestrasyonu (etap seçerek doğrudan açma, aktif etabı sıfırlama ve tam bölüm sıfırlama) |
| `FlashcardDeckCardView.swift` | 369 | 3D çevrilebilir minimal Flashcard bileşeni: `isTopCard` optimizasyonuyla arka yüz (`> 3` eş anlamlıda `ScrollView`), üst parlama ve gölgeyi yalnızca aktif kartta oluşturma; `CardFlipFaceModifier` ile 90° tam geçişli ön/arka yüz (Reduce Motion'da fade), etiket/açıklama gürültüsüz ön yüzde büyük uyarlanabilir tipografi (`44/38/32pt black rounded`) + bağlam ipucu + animasyonlu hoparlör düğmesi, arka yüzde silik referans kelime + dokunulunca seslendirilen eş anlamlı satırları, sürükleme yönüne göre dairesel `✓`/`✕` köşe simgeleri ve Light/Dark önizlemeleri |
| `OddOneOutCardButton.swift` | 352 | 3'lü Farklıyı At 3D dokunsal kelime kartı: aktif tema (`theme`) yüzey/dudak/kenarlık/rozet/ipucu ve elenen kart vurgusu, `.idle` / `.wrong` / `.eliminatedOdd` / `.revealedSynonym` durumları, renk+metin+ikon rozetleri, `ShakeModifier`, `reduceMotion` ve Türkçe VoiceOver desteği (titreşimsiz) |
| `WordAssistantView.swift` | 322 | Asistan çekmece içeriği: aktif tema arka planı/yüzeyleri, başlık, uyarı bandı, kelime çipleri (`selectTerm` içinde `onSpeakTerm` telaffuz tetiklemesi + önbellek öncelikli çip/metin yönlendirmesi), `LazyVStack` sohbet, yerinde yenileme köprüsü, throttled auto-scroll, composer, `dismissKeyboardTrigger` ve `onClose` köprüsü, `.translationPresentation`, `scenePhase` kaynak salımı |
| `AssistantDrawerContainer.swift` | 310 | Sağdan açılan asistan çekmecesi kapsayıcısı: aktif tema çekmece arka planı/kenarlığı, `isEdgeOpenEnabled` kontrollü sağ kenar ipucu hapı ve kenar sürükleme izni, karartmalı arka plan düğmesi, `0.32s` taşmasız yay animasyonu, `TrailingDrawerPanGesture` 1:1 interaktif açma/kapama, `onSpeakTerm` telaffuz köprüsü, nesil korumalı kapanış temizliği (`onDidClose`), klavye izolasyonu ve Reduce Motion / VoiceOver erişilebilirliği |
| `MatchBoardView.swift` | 292 | Dağınık eşleştirme arenası: `.match` ↔ `.matchMistakeReview` ve alt fazlar boyunca yerinde korunan `boardSize` ve yumuşak başlık/arena/tema renk geçişi, `TileSizesPreferenceKey` ile tüm karoları tek toplu güncellemede ölçen hafif gizli ölçüm katmanı (`ceil` yuvarlama + `> 0.5pt` histerezis), `ScatteredPlacementEngine` entegrasyonu, yeni karolar için tek işlemde `.transition(.opacity)` fade-in, kilitsiz anında tıklanabilir karo yerleşimi, `boardSize` histerezisi (`> 4pt`), `pruneStaleMeasurements()` |
| `ContentView.swift` | 281 | Kök navigasyon, görünüm modu (`@AppStorage`), Swift 6 uyumlu paralel açılış önyüklemesi (`runAppBootstrap()` + `CardLongPressGesture.warmUpHaptics()`, `"Hazırlanıyor..."` → `"Neredeyse hazır..."` → `"Hazır!"`), aktif temalı `SplashView` → `LevelMapView` geçişi, `scenePhase != .active` arka plan ses durdurma koruması, haritaya dönüşte sohbet temizliği, günlük deste imza senkronizasyonu, paylaşımlı `WordAssistantModel` & `WordSpeaker` enjeksiyonu, sabit bölüm/checkpoint ve belirli etaptan doğrudan başlatma (`openLevelAtEtap`) orkestrasyonu |
| `LevelCardView.swift` | 254 | Harita kartı etkileşim kapsayıcısı: aktif tema (`appTheme`) aktarımlı `LevelCardContentView` + kilitli sarsılma, `CardLongPressGesture` (`380ms`) uzun basma köprüsü, `120ms` dokunma bastırma koruması, faz bazlı checkpoint VoiceOver etiketi (`resumeAccessibilityText`) ve `Resetle` rotor aksiyonu |
| `AssistantMessageBubble.swift` | 242 | Kullanıcı/asistan sohbet balonu: aktif temalı balon/düğme yüzeyleri, `@State` önbellekli inline Markdown (`AttributedString`), `"Düşünüyor..."` durumu, `"Kayıtlı"` göstergesi, `"Yeniden oluştur"` ve çevrimdışı çeviri butonları (`ViewThatFits`) |
| `FlashcardSummaryView.swift` | 225 | Sade etap özeti ekranı: `matchedGeometryEffect` kayan `Çalışılacak` / `Bildiğim` sekme çubuğu, sıfır `ForEach` diff / sıfır `ScrollView` yükseklik sıçraması için `ZStack` içinde paralel tutulan iki ayrı `ScrollView`, `LazyVStack(spacing: 10)` içinde her kelime grubu için ayrı `FlashcardBasketGroupRow` kartları, `0` çalışılacak kelime kutlama durumu ve `ArcadeButtonStyle` ana aksiyon düğmesi (`Çalışmaya Başla (N)`) |
| `LevelVictoryView.swift` | 214 | Bölüm ve Günlük tamamlama kartı: aktif temalı kart/buton yüzeyleri, 3 aşamalı yıldız animasyonu, kilit açma veya günlük tamamlama bildirimi, normal bölümlerde Flashcard `knownGroupCount` / `practicedGroupCount` özet hapı, 3 istatistik hapı, sonraki/tekrar/harita aksiyonları |
| `LevelCardContentView.swift` | 184 | Paylaşımlı harita kartı görsel gövdesi (Günlük + Normal): aktif global temaya (`appTheme`) uyumlu yüzey/kenarlık/vurgu, 4 görsel durum, faz/flashcard/özet devam rozeti (`checkpoint.resumeBadgeText`), eşit yükseklikli `"Günlük"` / numara gösterimi, yükseltilmiş menü önizleme gölgesi (`isElevatedPreview`) |
| `OddOneOutStageView.swift` | 177 | Farklıyı At 3'lü hızlı tekrar görünümü: aktif tema (`theme`) yüzeyli yönerge + ilerleme sayacı kartı ve 3 `OddOneOutCardButton` yığını (çözüm anında `.allowsHitTesting(resolvedOddID == nil)`) |
| `MatchTileButton.swift` | 175 | 3D dokunsal kelime karosu: aktif temaya uyumlu yüzey, 3D dudak, kenarlık, bağlam ipucu, üst parlama, normal/seçili/yanlış durumları, `ShakeModifier` |
| `QuizStageView.swift` | 174 | Çoktan seçmeli soru kartı: aktif tema yüzeyi/kenarlığı/ipucu + faz içi `M/N` soru sayacı kapsülü + seslendirme butonu + A–D `QuizOptionButton` listesi (yalnızca doğru şık sonrası geçişte `.allowsHitTesting(selectedCorrectID == nil)`) |
| `QuizOptionButton.swift` | 127 | A–D şık butonu: aktif tema yüzeyi/kenarlığı/harf rozeti/ipucu, doğru/yanlış renk ve ikonlar, `ShakeModifier`, pasiflik kilidi |
| `SplashView.swift` | 125 | Aktif temalı açılış ekranı: `SynPopBackground`, nefes alan amblem (`reduceMotion` uyumlu), temalı önyükleme ilerleme çubuğu ve genel durum metni, Light/Dark ve VoiceOver destekli |
| `FlashcardBasketGroupRow.swift` | 108 | Bireysel gölgesiz Çalışılacak/Bildiğim grup kartı (`cornerRadius: 18`): `WordFlowLayout` içinde yumuşak çerçevesiz kapsüllerde dokunulunca seslendirilen terimler ve sakin `xmark` / `plus` dairesel geçiş düğmesi |
| `MistakeReviewBannerView.swift` | 72 | Yanlış tekrarı üst şeridi: kalan kelime sayacı veya `requiredCleanHits > 1` için nokta ilerleme göstergesi |
| `AssistantComposerBar.swift` | 64 | Alt metin giriş alanı (aktif tema yüzeyi/kenarlığı) + gönder / durdur yuvarlak aksiyon düğmesi |
| `AssistantWordGridView.swift` | 62 | `WordFlowLayout` içinde ekrandaki görünür kelimelerin aktif temalı tek dokunuşluk kapsül çipleri |
| `MatchBoardTileSlot.swift` | 36 | Karo konumlama yuvası: deterministik UUID dinlenme açısı (`±2.4°`), glide pozisyon animasyonu, `zIndex` önceliği (fade-in tek toplu `.transition(.opacity)` ile `MatchBoardView`'dan yönetilir) |

### 7.4 Özel Yerleşim Motorları — `SynPop/Views/Layout/` (3 dosya, 452 satır)
| Dosya | Satır | Sorumluluk |
|---|---|---|
| `ScatteredPlacementEngine.swift` | 374 | `nonisolated` dağınık karo yerleştirme motoru (SplitMix64, Box-Muller, 3 kademeli Gaussian/Uniform, 9pt yoğun tarama, yeniden merkezleme, satır fallback) |
| `WordFlowLayout.swift` | 70 | SwiftUI `Layout` protokolü ile satır sarımlı kapsül çip yerleşimi (`horizontalSpacing: 8`, `verticalSpacing: 8`) |
| `ScatteredTileItem.swift` | 8 | `nonisolated` giriş struct'ı (`id`, `groupID`, `size`) |

### 7.5 Ortak UI Bileşenleri — `SynPop/Views/Components/` (12 dosya, 846 satır)
| Dosya | Satır | Sorumluluk |
|---|---|---|
| `TrailingDrawerPanGesture.swift` | 164 | `UIGestureRecognizerRepresentable` (`UIPanGestureRecognizer` + `UIGestureRecognizerDelegate`): kapalıyken yalnızca `isEdgeOpenEnabled` aktifse sağ `32pt` kenardan sola kaydırmayı yakalar (dokunmaları engellemez), açıkken dikey `ScrollView` kaydırmasını ve `UITextField` düzenlemesini koruyarak sağa kaydırmayla çekmeceyi kapatır |
| `GamePhaseDotsView.swift` | 142 | Aktif temaya uyumlu ölçeklenebilir çoklu alt faz göstergesi: `2...6` fazda dairesel noktalar (`● ○ ○`, 6 fazda `4pt` sıkı aralık), `> 6` fazda (`maxVisibleDotCount = 6`, ör. 5/6/10 terimli gruplarda) taşmayı önleyen kompakt aktif nokta + monospaced `X/Y` sayacı (`● 2/10`); aktif tema kapsül yüzeyi içinde aktif gösterge, tamamlanan halkalar ve kapsül çerçevesi tamamen `theme.primary` rengini alır, yanlış tekrarında aktif gösterge ve kapsül çerçevesi kehribara (`ForestColor.warning`) döner; Light/Dark, `reduceMotion` ve Türkçe VoiceOver (`"Faz X/Y"`) destekli |
| `CardLongPressGesture.swift` | 127 | `UIGestureRecognizerRepresentable` (`UILongPressGestureRecognizer` + `UIGestureRecognizerDelegate`): yalnızca kilidi açık kartlarda `380ms` / `10pt` uzun basmayı algılar, `UIScrollView` kaydırma ve normal dokunmayla çakışmaz, global kart çerçevesini yalnızca basma anında hesaplar ve dokunma/açılışta haptik motorunu ısıtır (`warmUpHaptics()`) |
| `PopBurstView.swift` | 105 | `TimelineView` + `Canvas` genişleyen halka ve 26 (kutlama) / 14 (kısa) parçacık patlaması; `reduceMotion` ve `.critical` termal korumalı |
| `SynPopBackground.swift` | 69 | Aktif temaya uyarlı (`theme.backgroundTop` → `theme.backgroundBottom`) gündüz/gece gradyanı + 3 blur'süz temalı `RadialGradient` atmosferik orb, `reduceMotion` uyumlu geçiş (`0.55s` / `0.18s`) |
| `TermLabelView.swift` | 64 | Kelime + opsiyonel bağlam ipucu (`compact: true` sade alt satır, `compact: false` kapsül rozet) |
| `VictoryStatPill.swift` | 39 | Zafer ekranı istatistik kutusu (`DOĞRULUK`, `MAX SERİ`, `HATA`, aktif temalı yüzey/kenarlık) |
| `ArcadeButtonStyle.swift` | 36 | Tema gradyanlı, basılınca `0.98×` küçülen ve gölgesi sıkılaşan birincil aksiyon buton stili |
| `AssistantButton.swift` | 35 | Oyun içi `sparkles` asistan çekmecesini sağdan açan aktif temalı dairesel buton |
| `CardFlipFaceModifier.swift` | 27 | `Animatable` 3D Y-ekseni kart çevirme değiştiricisi (`90°` eşiğinde tam ön/arka görünürlük ve tıklama değişimi, aynasız arka yüz) |
| `ShakeModifier.swift` | 25 | `keyframeAnimator` tabanlı yatay sarsılma `ViewModifier`ı (`reduceMotion` uyumlu) |
| `ResetMenuRowButtonStyle.swift` | 13 | Kart sıfırlama menüsündeki `Resetle` satırı için `ForestColor.errorSurface` basılma vurgusu sağlayan `ButtonStyle` |

---

## 8. Performans, Bellek, Termal ve Ölçeklenme Analizi

### 8.1 Halihazırda Uygulanan Optimizasyonlar

#### Render, GPU ve Animasyon Verimliliği
1. **Blur'süz Atmosferik Arka Plan (`SynPopBackground`):** Pahalı gerçek zamanlı `.blur()` veya `Material` geçişleri yerine 3 adet yumuşak `RadialGradient` çemberi kullanılır ve `.clipped()` ile ekran dışı çizim (*overdraw*) engellenir.
2. **Sıfır Boşta Kare Maliyeti (`PopBurstView` & `ShakeModifier`):** `PopBurstView`, `TimelineView(.animation)` görünümünü yalnızca `burstStart != nil` iken oluşturur ve `duration + 0.05s` sonunda `.task(id:)` ile tamamen ağaçtan kaldırır. `ShakeModifier` yalnızca `trigger` arttığında çalışan yerel `.keyframeAnimator` kullanır.
3. **Toplu Hafif Gizli Ölçüm Katmanı (`MatchBoardView` & `TileSizesPreferenceKey`):** Karoları ölçmek için tüm `MatchTileButton` (gölge, 3 `RoundedRectangle`, gradyan, `ShakeModifier`) kopyalanmaz; yalnızca `TermLabelView` + padding `TileSizesPreferenceKey` üzerinden `ceil` yuvarlama ve `> 0.5pt` histerezis ile **tek bir toplu `.onPreferenceChange` çağrısında** toplanır (14 ayrı karo başına `@State` güncelleme ve `.onAppear { withAnimation }` fırtınası yerine tek yerleşim ve tek `.transition(.opacity)` fade-in işlemi çalışır).
4. **Boyut Değişimi Histerezisi ve Yerinde Korunan `MatchBoardView` (`MatchBoardView` & `LevelPlayView`):** `boardSize` yalnızca en az `> 4pt` değiştiğinde güncellenir; `LevelPlayView` içindeki oyun sahneleri HUD'dan ayrı bir **`ZStack`** kapsayıcısında tutulur ve `MatchBoardView` üzerinde `.id(board.id)` kullanılmadan `stageTransitionKey` ile yönetilir. Böylece `.match` → `.matchMistakeReview` (veya Eşleştir Faz 1 → Faz 2) geçişinde `MatchBoardView` yıkılıp yeniden oluşturulmaz, `boardSize` sıfırlanmaz, iki tam ekran `MatchBoardView` üst üste grup-opaklık (*allowsGroupOpacity*) ara belleğine alınmaz ve yalnızca başlık/arena rengi ile yeni karolar akıcı biçimde güncellenir.
5. **Harita Dönüşünde Sıfır Yeniden Bölme Maliyeti (`WordLibrary` & `ContentView`):** Bölümler (100'lük) ve etaplar (25'lik) CSV sırasına göre sabit tutulduğundan haritaya dönüşte veya sıfırlamada tüm kelime havuzu yeniden karıştırılıp yeniden dilimlenmez; `NavigationStack` pop animasyonunda ek CPU/UI güncelleme yükü oluşmaz, rastgeleleştirme yalnızca etaba girilirken o etabın 25 kelimesi üzerinde yapılır.
6. **Tembel Listeler:** `LevelMapView` içinde `LazyVGrid`, `WordAssistantView` içinde `LazyVStack` kullanılır.
7. **Düşük GPU Maliyetli Sağ Çekmece (`AssistantDrawerContainer`):** Çekmece gölgesi yalnızca düz arka plan `Rectangle` katmanına uygulanır (sohbet `ScrollView` içeriği için ekran dışı alfa maskeleme yapılmaz); kapalıyken `WordAssistantView` ağaçtan tamamen kaldırılır (`activeContext = nil`), ve alttaki oyun alanı `.ignoresSafeArea(.keyboard)` ile izole edilerek klavye açılışında `MatchBoardView` yerleşim motorunun yeniden tetiklenmesi önlenir.
8. **Soğuk Başlatmasız Kart Sıfırlama Menüsü (`LevelResetMenuOverlay` & `CardLongPressGesture`):** Harita kartlarında ilk uzun basmada donmaya yol açan sistem `.contextMenu` (`UIContextMenuInteraction` / Liquid Glass / arka plan blur shader derlemesi ve `UICollectionView` menü önizleme hattı) kaldırılıp yerine blur'süz, düz karartmalı, doğrudan kartın konumuna kenetlenen saf SwiftUI `LevelResetMenuOverlay` getirilir. `CardLongPressGesture` kart koordinatını kaydırma sırasında değil yalnızca uzun basma anında `.global - .local` farkıyla hesaplar; Taptic Engine bağlantısı ise açılışta (`CardLongPressGesture.warmUpHaptics()`) ve dokunma anında (`.prepare()`) önceden ısıtılarak ilk uzun basma dahil sıfır gecikme sağlanır.
9. **Takılmasız Çoktan Seçmeli Soru Geçişi (`LevelPlayView` & `WordSpeaker`):**
   - `QuizStageView` (`.id(question.id)`) doğrudan `VStack` yerine bir **`ZStack`** içine alınarak çıkan ve giren soru kartlarının aynı dikey yuvada üst üste binmesi sağlanır (geçiş sırasında `VStack` yüksekliğinin ikiye katlanıp `Spacer`/metin yerleşimini sıkıştırması engellenir).
   - Soru değişimi `.animation(..., value: question.id)` değiştiricisi tüm ekranı saran dış HUD `VStack`'inden kaldırılıp yalnızca sınav kapsayıcısına daraltılır (`accessibilityReduceMotion` açıksa yatay kayma yerine `0.14s` opaklık geçişi kullanılır).
   - Soru değişiminde gereksiz state yazımları (boş durumda `WordAssistantModel.clearActiveChatState()`) engellenir ve konuşma sırasında UI kilidi uygulanmadığı için kilit kaynaklı ek `body` değerlendirmesi oluşmaz.
   - Doğru şık seçildiğinde `speakAndWait` ile kelimenin telaffuzu tamamlanana kadar beklenip (+ `55ms` nefes payı) ardından soru değiştirildiği ve otomatik soru seslendirmesi `240ms` (Reduce Motion'da `150ms`) olarak hizalandığı için, ne doğru şıkkın okunuşu yarıda kesilir ne de `220ms` kayma animasyonu ortasında `isPromptSpeaking`/`.symbolEffect` tetiklenir.
   - `WordSpeaker` tüm `AVAudioSession` ve `AVSpeechSynthesizer` çağrılarını `SynPop.WordSpeaker.Engine` seri arka plan kuyruğunda asenkron yürütür (`MainActor` üzerinde `.sync` bloklaması sıfırdır).

10. **120Hz Takılmasız Flashcard Deste Akışı (`FlashcardStageView`, `FlashcardDeckCardView` & `LevelSessionModel`):**
    - Kart kaydırma sırasında her hamlede senkron `JSONEncoder` / `UserDefaults` yazımı ve arka plandaki `LevelMapView` geçersizleştirmesi yapılmaz; Flashcard ilerlemesi yalnızca deste bittiğinde, kapatıldığında, arka plana alındığında veya ekran kalktığında (`persistFlashcardProgressIfNeeded`) diske kaydedilir.
    - Aktif 4 kart tek bir kimlik-kararlı `ForEach(visibleCards, id: \.element.id)` yığınında tutulur; üst kart çıktığında `depth 1 → 0` olan kart yıkılıp yeniden oluşturulmadan aynı `View` örneğiyle ve `Transaction(disablesAnimations: true)` ile sıfır sıçramayla öne geçer.
    - Gölge (`.shadow`), üst parlama ve arka yüz (`backFace`) yalnızca en üstteki aktif kart (`isTopCard`) için oluşturulur; arkadaki 3 katmanlı deste sıfır gölge ve sıfır `ViewThatFits` çift ölçüm maliyetiyle çizilir.
    - Özet ekranında (`FlashcardSummaryView`) `Çalışılacak` ve `Bildiğim` listeleri tek `ZStack` içinde iki ayrı `ScrollView` olarak hazır tutulur ve `toggleBasketMembership` her dokunuşta diske yazmaz; sekme geçişleri yalnızca GPU opaklık geçişi (`0.16s`) ve `matchedGeometryEffect` kayan sekme hapıyla sıfır `ForEach` diff ve sıfır `ScrollView` sıçramasıyla tamamlanır.

#### Cihaz İçi Yapay Zeka, Termal ve Bellek Yönetimi
11. **Termal Durum Adaptasyonu (`ProcessInfo.ThermalState`):**
    - `WordAssistantModel`: `.critical` sıcaklıkta yapay zeka çıkarımı tamamen duraklatılır ve kullanıcı çevrimdışı `Translation` aracına yönlendirilir. `.serious` sıcaklıkta `maximumResponseTokens` `120 → 90`'a düşürülür ve otomatik yeniden deneme hakkı `1 → 0`'a çekilir.
    - `PopBurstView`: `.critical` sıcaklıkta Canvas parçacık animasyonu atlanır.
12. **80ms Akış (Stream) Throttling (`WordAssistantModel`):** LLM token akışı her token'da değil, `ContinuousClock` ile en fazla 80ms aralıklarla (~12.5 Hz) SwiftUI state'ine yansıtılır; son parça akış bitiminde garanti altına alınır.
13. **180ms Otomatik Kaydırma Throttling (`WordAssistantView`):** Streaming sırasında `proxy.scrollTo` en fazla ~5.5 Hz frekansta çalışır.
14. **Önbellekli Markdown Ayrıştırma (`AssistantMessageBubble`):** `AttributedString(markdown:)` her `body` değerlendirmesinde değil, yalnızca `init` ve `.onChange(of: message.text)` anında çalışır.
15. **KV-Cache, Kalıcı Önbellek ve Bellek Hijyeni (`WordAssistantModel` & `AssistantAnswerCache`):**
    - Her kelime aramasında ve en fazla 4 turda bir `LanguageModelSession` sıfırlanır; bağlam penceresi büyümez ve TTFT (ilk token gecikmesi) düşük kalır.
    - Sayfa veya ekrandaki görünür kelimeler değiştiğinde (`AssistantContextKey`) ve haritaya dönüşte/bölüm geçişlerinde `syncContext(key:)` / `clearMessages(resettingContext:)` ile sohbet mesajları ve aktif oturum temizlenerek bellek birikimi önlenir.
    - Çekmece kapatıldığında (`onDisappear`) ve uygulama arka plana alındığında (`scenePhase == .background`) `releaseSession()` çağrılarak model oturumu belleği serbest bırakılır ve bekleyen önbellek yazımları `answerCache.flush()` ile diske aktarılır.
    - `prepareSession()` içindeki `answerCache.preload()` ve `refreshAvailabilityAsync()`, uygulama açılışındaki `SplashView` önyüklemesi sırasında `Task.detached(priority: .userInitiated)` üzerinde paralel olarak çalıştırılır; böylece Kelime Asistanı ilk açıldığında disk okuması veya model durum kontrolü bekletmez.
    - `AssistantAnswerCache` (en fazla `1.000` giriş, gerçek LRU tahliyesi, okuma isabetlerinde sıfır disk yazımı, `350 ms` debounce + sıraya dizilmiş atomik JSON yazımı) tekrar sorulan kelimeleri **O(1)** sürede sıfır Neural Engine maliyetiyle yanıtlar.

#### Veri Yapısı ve Sistem Kaynak Optimizasyonları
16. **`@ObservationIgnored` Tembel Havuzlar (`LevelSessionModel`):** `levelTermPool` ve `globalTermPool` lazy oluşturulur ve `@ObservationIgnored` işaretlenerek SwiftUI gözlem izleme maliyetinden muaf tutulur.
17. **Ölçüm Temizliği (`MatchBoardView.pruneStaleMeasurements`):** Eşleşip tahtadan çıkan karoların UUID'leri `measuredSizes` ve `placements` sözlüklerinden silinir; uzun etaplarda sözlük büyümesi sıfırlanır.
18. **Paralel Açılış Önyüklemesi, Çakışmasız Tahta Ön Sentezleme ve Ana İş Parçacığı Dışı Kırpılmış-PCM Ses/Haptik Motoru (`SplashView`, `WordSpeaker`, `LevelPlayView` & `CardLongPressGesture`):** CSV dosyaları (`WordLibrary`), `UserDefaults` ilerlemesi (`ProgressStore`), AI sözlük önbelleği + erişilebilirlik (`WordAssistantModel`), haptik bağlantısı (`CardLongPressGesture.warmUpHaptics()`) ve `.playback`/`.default`/`[.mixWithOthers]` oturumunda `AVSpeechSynthesizer.write` (`"hello"` @ `0.9×`) ile 32 örneklik sessiz `AVAudioEngine`/CoreAudio HAL ön ısıtmasını **paralel** yürüten `WordSpeaker.warmUp()` uygulama açılışında tek seferde çalıştırılır. `warmUp()` sonunda `AVAudioEngine` durdurulur ancak `.mixWithOthers` ses oturumu hemen kapatılmak yerine `8.0 s` boşta penceresiyle sıcak tutulur (arka plana geçişte `ContentView` anında kapatır); böylece `LevelMapView`'dan bölüme girerken HAL uykusu ve `.AVAudioEngineConfigurationChange` engellenir. `LevelPlayView` açıldığında `prepareForPlayback(preheating:)` (VoiceOver kapalı ve termal durum normalken) `isAudioIdleOnQueue` (`activeWriteToken == 0 && activePlaybackToken == 0 && activeDirectSpeakToken == 0 && warmUpToken == 0 && promotedPreheatTarget == nil && !directSynthesizer.isSpeaking`) doğrulamasıyla aktif konuşma veya doğrudan yedek konuşma yoksa `AVAudioEngine`'i canlı tutup ekrandaki görünür kelimeleri (`≤ 16`) RAM LRU önbelleğine (`≤ 64 klip / 4 MB`) arka planda önceden sentezler ve ilk dokunuşta `< 10 ms` yanıt verir; aktif bir kelime okunurken (ör. `Eşleştir → Yanlış Tekrarı` `180 ms` geçişinde) `AVAudioSession`/`AVAudioEngine`'e dokunmadan yalnızca yeni ön sentezleme kuyruğunu günceller. Önbellek isabetli bir dokunuşta devam eden arka plan ön sentezlemesi (`bufferSynthesizer.write`) senkron XPC `stopSpeaking` ile kesilip sentezleyici yok edilmez; dokunulan kelime tam o anda ön sentezleniyorsa `promotedPreheatTarget` ile sıfır tekrar sentezle doğrudan oynatmaya terfi ettirilir. Yalnızca farklı önbelleksiz bir kelime veya zaman aşımı nedeniyle iptal edilen `write()` işlemlerinde `bufferSynthesizer` temizce sıfırlanır; oynatma (veya sessiz HAL ön tamponu) tamamlandığında `playerNode.stop()` ile düğüm boşta bırakılmaz ve PCM kopyalama/kırpma (`UnsafeBufferPointer` ile hızlı kopyalama, `NaN`/kırpma temizliği, `3 ms` fade-in / `8 ms` fade-out) Debug derlemelerinde dahi düşük CPU maliyetiyle tamamlanır. `WordSpeaker.init()` kendi başına ses donanımı ayırmaz (önizleme ve test dostudur) ve tüm iç defterdarlık alanları `@ObservationIgnored` işaretlidir; arka plan müziği/YouTube sesi hiç kısılmaz (`isOtherAudioPlaying` aktifken `playerNode.volume` ve yedek `utterance.volume` `0.75` olarak dengelenir). Önbellek ıskasında `AVAudioSession`/`AVAudioEngine` (`disconnectNodeOutput` + `connectNode` ile) sentezlemeyle örtüştürülür, eksik `0`-frame kapanışlarında `didFinish + 15 ms` yedek tamamlayıcı devralır ve akış uzatmalı (`0.75/1.15 s + 0.60 s`) zamanlayıcı yalnızca gerçekten takılan seslerde önce `AVAudioEngine`'i tamamen durdurup (`stopAudioEngineOnQueue()`) ardından `speak(_:)` yedeğine düşer. `AVAudioEngineConfigurationChange` ve `source == .system` filtreli `AVAudioSession.didBecomeInactiveNotification` / reset gözlemcileri donanım değişimlerini güvenle yönetir; `8.0 s` boşta kalma sonunda (veya `stop()` anında hemen) ön sentezleme ile `AVAudioEngine` durdurulur ve `AVAudioSession` `.notifyOthersOnDeactivation` ile pasif edilir.

### 8.2 Algoritmik Karmaşıklık Tablosu

| İşlem | Zaman Karmaşıklığı | Bellek Karmaşıklığı | Mevcut Pratik Maliyet (310 grup / 14 karo) |
|---|---|---|---|
| CSV yükleme + `relatedWords` (`WordLibrary.configure`) | `O(G · T²)` | `O(G · T²)` | `< 1 ms` (`G=310`, günlük `63`, `T≈2.05`) |
| `groupsConflict` | `O(T₁ · T₂)` | `O(1)` | Sabit (~4 hash lookup) |
| Flashcard deste üretimi & sıralaması (`orderFlashcardCards`) | `O(E² · T²)` | `O(E)` | `E ≤ 55` tekil terim → `< 0.5 ms` |
| `EtapPhasePlanner` (`buildPairPhaseBuckets` / `buildQuizPhaseBuckets`) | `O(G_e · (F · G_e + F²))` | `O(P)` | `G_e ≤ 25`, `F ≤ 6` (10'lu grupta `F = 45`), `P ≤ 55` → `< 0.2 ms` |
| `popNextConflictFreePair` | `O(R² · T² + R · A · T²)` | `O(R + A)` | Alt faz başına `R ≤ 15`, `A ≤ 7` → mikrosaniye düzeyi |
| Quiz çeldirici üretimi (`makeQuizQuestion`) | Beklenen `O(1)` (≤48 sonda), en kötü `O(N)` | `O(1)` (en kötü `O(N)`) | `< 0.1 ms` |
| Farklıyı At üretimi & sıralaması (`buildOddOneOutPhases` + `orderOddOneOutQuestions`) | `O(P · E + F · Q² · T²)` | `O(P + E)` | Alt faz başına `Q ≤ 15`, `E ≤ 55` → `< 0.2 ms` |
| `ScatteredPlacementEngine.placeFresh` (normal durum) | `O(K · S · K) = O(K² · S)` | `O(K)` | `K ≤ 14`, `S ≤ 188` → `~0.2–1.0 ms` |
| `ScatteredPlacementEngine.denseScanValid` (sıkışık fallback) | `O((W/9) · (H/9) · K + M log M)` | `O((W/9) · (H/9))` | `~2.200` ızgara noktası → `~3–12 ms` (cihaza bağlı) |
| AI önbellekli terim sorgusu (`AssistantAnswerCache`) | `O(1)` (LRU amortize `O(1)`) | `O(1000)` sabit üst sınır (~250 KB) | RAM isabeti `< 0.1 ms`, ilk soğuk yükleme `< 1 ms` |
| `ProgressStore` kaydetme | `O(L)` JSON encode | `O(L)` | `L` bölüm sayısı → birkaç KB |

*(G: toplam grup sayısı, G_e: etap grubu ≤ 25, T: gruptaki terim sayısı, F: oyun içi alt faz sayısı, P: etabın toplam çift/soru sayısı, R: aktif alt fazda kalan eşleştirme çifti, A: aktif çift ≤ 7, Q: alt faz Farklıyı At sorusu, E: etap terim havuzu, K: aktif karo ≤ 14, S: stokastik deneme sayısı, M: geçerli ızgara adayı, L: kayıtlı bölüm sayısı.)*

### 8.3 Ölçeklenme Darboğazları ve Performans İzleme Noktaları
1. **`ScatteredPlacementEngine` Ana İş Parçacığı Çalışması:** `MatchBoardView.recomputePlacementsIfReady()` yerleşim motorunu doğrudan `@MainActor` üzerinde senkron çağırır. Normal şartlarda `< 1 ms` sürse de, çok dar alanlarda (ör. küçük ekran, büyük Dynamic Type veya iPad bölünmüş ekran / yatay mod) 4 boşluk × 2 deneme boyunca `denseScanValid`'e düşülürse 120Hz ProMotion (`8.3 ms`) kare bütçesi aşılabilir. `ScatteredPlacementEngine` halihazırda `nonisolated` olduğu için gerekirse kolayca arka plan görevine taşınabilir.
2. **Çok Büyük Veri Setlerinde İndeksleme (`WordLibrary.loadBundleIfNeeded`):** CSV dosyalarının hem diskten okunması hem `parseCSV` ile ayrıştırılması `SplashView` sırasında `nonisolated` olarak arka iş parçacığında çalışır; yalnızca `configure` (çakışma grafı ve bölüm indeksleme) `@MainActor` üzerinde çalışır ve 310 grupta `< 1 ms` sürer (veri seti 5.000+ satıra çıkarsa indeksleme de arka plana taşınabilir).
3. **14 Eşzamanlı Dinamik Karo Gölgesi (`MatchTileButton`):** Aktif 14 karonun her biri kendi `.shadow()` ve `strokeBorder` katmanlarıyla eşzamanlı `.position` + `.rotationEffect` animasyonuna girer. Profiling sırasında GPU kompozisyon maliyeti yükselirse gölge yarıçapı veya rasterizasyon optimize edilebilir.
4. **`WordFlowLayout` Çift Ölçüm:** `sizeThatFits` ve `placeSubviews` içinde `subview.sizeThatFits(.unspecified)` her geçişte tekrarlanır (`cache: inout ()` kullanılmaz). 5–14 çipte önemsizdir; çip sayısı onlarcaya çıkarsa `Layout.Cache` eklenmelidir.
5. **`UserDefaults` Tam Sözlük Yazımı:** Her etap checkpoint'inde tüm `checkpoints` sözlüğü yeniden JSON'a kodlanıp `UserDefaults`'a yazılır; çok sayıda bölümde (yüzlerce) dosya/SQLite depolamaya geçiş düşünülebilir.

---

## 9. Teknik Borç, Bilinen Sınırlar ve Gelişim Alanları

Aktif kod tabanında **açık teknik borç bulunmamaktadır** (kullanılmayan eski alanlar ve renk tokenları temizlenmiştir). Aşağıdaki maddeler teknik borç değil, **bilinçli kapsam kararları** ve **doğrulanmış tasarım özellikleridir**:

1. **Bilinçli Kapsam Dışı Kararlar:**
   - **Test Hedefi:** Projede `XCTest` / `Swift Testing` test hedefi bulunmaması bilinçli bir tercihtir; test yazılmayacaktır.
   - **Yerelleştirme (Localization):** Arayüz yalnızca Türkçe metinlerle (İngilizce hedef kelimelerle) çalışacak şekilde sabit tasarlanmıştır; çok dilli `Localizable.xcstrings` yerelleştirmesi yapılmayacaktır.
   - **iPad Tasarımı:** Uygulama iPhone dikey (`Portrait`) odaklıdır; iPad özel yerleşimi ve çoklu görev/yatay düzen optimizasyonu şu an kapsam dışıdır.
2. **Doğrulanmış Tasarım Özelliği — 1-Hop Çakışma Grafı ve Alt Faz İzolasyonu (`WordLibrary` & `EtapPhasePlanner`):**
   - `WordLibrary.relatedWords` 1-hop komşuluk kurar (`employ` → `{employ, use, hire}`). Aynı kök üzerinden dolaylı ilişkilenen `use` ve `hire` doğrudan birbirine bağlı değildir (`relatedWords["use"]` içinde `hire` yoktur); yalnızca `employ` üzerinden çakışırlar ve mevcut veri seti için bu davranış doğrudur (`use` ve `hire` eş anlamlı değildir).
   - Ayrıca `EtapPhasePlanner.buildPairPhaseBuckets` / `buildQuizPhaseBuckets` (`conflictsWith: library.groupsConflict`) ve `LevelSessionModel.popNextConflictFreePair` sayesinde ortak köklü çok anlamlı gruplar farklı alt fazlara dağıtılır ve aynı tahtada yan yana çakışmazlar.
