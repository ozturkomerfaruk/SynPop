import Foundation

enum AssistantAvailability: Equatable, Sendable {
    case ready
    case deviceNotEligible
    case appleIntelligenceNotEnabled
    case modelNotReady

    var isReady: Bool {
        self == .ready
    }

    var title: String {
        switch self {
        case .ready:
            "Cihaz İçi AI Hazır"
        case .deviceNotEligible:
            "Bu Cihaz Desteklenmiyor"
        case .appleIntelligenceNotEnabled:
            "Apple Intelligence Kapalı"
        case .modelNotReady:
            "Yerel Model Hazırlanıyor"
        }
    }

    var detail: String {
        switch self {
        case .ready:
            "Apple Intelligence modeli cihazında internetsiz olarak çalışıyor."
        case .deviceNotEligible:
            "Yerel sohbet asistanı Apple Intelligence destekleyen cihazlarda çalışır. Aşağıdan çevrimdışı hızlı çeviriyi kullanabilirsin."
        case .appleIntelligenceNotEnabled:
            "Yerel asistanı kullanmak için iPhone Ayarlar > Apple Intelligence ve Siri bölümünden Apple Intelligence'ı açabilirsin."
        case .modelNotReady:
            "Cihaz içi yapay zeka modeli indiriliyor veya hazırlanıyor. Kısa süre sonra tekrar kontrol edebilirsin."
        }
    }

    var systemImage: String {
        switch self {
        case .ready:
            "sparkles"
        case .deviceNotEligible:
            "iphone.slash"
        case .appleIntelligenceNotEnabled:
            "apple.intelligence"
        case .modelNotReady:
            "arrow.down.circle"
        }
    }
}
