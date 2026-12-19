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
| `SynPop/synonyms.csv` ekleme/düzenleme veya `WordLibrary` / `SynonymTerm` ayrıştırma değişikliği | Bölüm 3 (Veri Seti İstatistikleri, Bölüm/Etap/Adım Hesapları), Bölüm 6.1 (Çakışma Grafı) |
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
  - `ProgressStore` (`"SynPop.LevelProgress.v3"`, `"SynPop.LevelCheckpoints.v1"`) ve `@AppStorage("SynPop.AppAppearance")` anahtarlarında geriye dönük uyumluluğu bozma.
  - `Codable` modellerde (`LevelRecord`, `LevelCheckpoint`, `SynonymTerm`) kırıcı şema değişikliği gerekiyorsa depolama anahtarı sürümünü artır veya güvenli varsayılan/migrasyon ekle.

---

## 4. Performans ve Termal Güvenlik Kuralları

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

## 5. Değişiklik Sonrası Kontrol Listesi

Her kod değişikliğinden sonra aşağıdakileri doğrula:

1. Kodun Xcode / Swift derleyicisiyle hatasız derlendiğini kontrol et (mümkünse simülatör hedefiyle `xcodebuild`).
2. Değiştirilen görünümlerde Light/Dark `#Preview` ve `accessibilityReduceMotion` davranışlarını gözden geçir.
3. **`PRODUCT.md` dosyasını yapılan tüm kod, mimari, veri seti, dosya envanteri ve performans değişiklikleriyle eşzamanlı olarak güncelle.**
4. Yanıtında hem kod değişikliklerini hem de `PRODUCT.md` üzerinde yapılan güncellemeleri özetle.
