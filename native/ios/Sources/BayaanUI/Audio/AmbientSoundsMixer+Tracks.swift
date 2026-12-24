import BayaanCoreModels
import Foundation

// MARK: - 7 Ambient Tracks & Presets

/// All 7 canonical ambient soundscapes matching `audio_contract_reference.json` (`types/ambient.ts`)
/// and bundled `bayaan_data/audio/ambient/*.mp3` assets.
public enum AmbientSoundTrack: String, CaseIterable, Codable, Sendable, Identifiable {
    case rain
    case forest
    case ocean
    case stream
    case thunder
    case fireplace
    case wind

    public var id: String { rawValue }

    public var i18nKey: String {
        "sheets:ambient.sounds.\(rawValue)"
    }

    public var displayName: String {
        switch self {
        case .rain: return "Rain"
        case .forest: return "Forest"
        case .ocean: return "Ocean"
        case .stream: return "Stream"
        case .thunder: return "Thunder"
        case .fireplace: return "Fireplace"
        case .wind: return "Wind"
        }
    }

    public func localizedDisplayName(
        language: LanguageCode,
        engine: (any BayaanEngineProtocol)? = nil
    ) -> String {
        let arFallback: String = switch self {
        case .rain: "مطر"
        case .forest: "غابة"
        case .ocean: "محيط"
        case .stream: "جدول ماء"
        case .thunder: "رعد"
        case .fireplace: "موقد"
        case .wind: "رياح"
        }
        return BayaanPlayerStudyL10n.t(
            i18nKey,
            engine: engine,
            language: language,
            en: displayName,
            ar: arFallback
        )
    }

    public var bundledFilename: String { rawValue }

    public var soundKind: AmbientSoundKind {
        switch self {
        case .rain: return .rain
        case .forest: return .forest
        case .ocean: return .ocean
        case .stream: return .stream
        case .thunder: return .thunder
        case .fireplace: return .fireplace
        case .wind: return .wind
        }
    }

    public init(soundKind: AmbientSoundKind) {
        switch soundKind {
        case .rain: self = .rain
        case .forest: self = .forest
        case .ocean: self = .ocean
        case .stream: self = .stream
        case .thunder: self = .thunder
        case .fireplace: self = .fireplace
        case .wind: self = .wind
        }
    }

    public var defaultMixVolume: Float {
        switch self {
        case .rain: return 0.55
        case .forest: return 0.45
        case .ocean: return 0.50
        case .stream: return 0.45
        case .thunder: return 0.35
        case .fireplace: return 0.50
        case .wind: return 0.40
        }
    }
}

public struct AmbientTrackChannel: Hashable, Codable, Sendable, Identifiable {
    public var id: AmbientSoundTrack { track }
    public let track: AmbientSoundTrack
    public var isEnabled: Bool
    public var volume: Float

    public init(track: AmbientSoundTrack, isEnabled: Bool = false, volume: Float = 0.5) {
        self.track = track
        self.isEnabled = isEnabled
        self.volume = min(1.0, max(0.0, volume))
    }
}

public struct AmbientPreset: Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let subtitle: String
    public let weights: [AmbientSoundTrack: Float]

    public init(id: String, name: String, subtitle: String, weights: [AmbientSoundTrack: Float]) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.weights = weights
    }

    public func localizedName(language: LanguageCode) -> String {
        guard language == .ar else { return name }
        switch id {
        case "night-rain": return "مطر ليلي"
        case "forest-stream": return "جدول الغابة"
        case "ocean-calm": return "هدوء المحيط"
        case "warm-hearth": return "موقد دافئ"
        default: return name
        }
    }

    public func localizedSubtitle(language: LanguageCode) -> String {
        guard language == .ar else { return subtitle }
        switch id {
        case "night-rain": return "مطر هادئ ورعد بعيد"
        case "forest-stream": return "نسيم الغابة وخرير الماء"
        case "ocean-calm": return "أمواج هادئة ورياح ساحلية"
        case "warm-hearth": return "دفء الموقد ومطر خفيف"
        default: return subtitle
        }
    }

    public static let allPresets: [AmbientPreset] = [
        AmbientPreset(
            id: "night-rain",
            name: "Night Rain",
            subtitle: "Gentle rain & distant thunder",
            weights: [.rain: 0.65, .thunder: 0.25]
        ),
        AmbientPreset(
            id: "forest-stream",
            name: "Forest Stream",
            subtitle: "Woodland breeze & flowing water",
            weights: [.forest: 0.55, .stream: 0.50, .wind: 0.20]
        ),
        AmbientPreset(
            id: "ocean-calm",
            name: "Ocean Calm",
            subtitle: "Rolling waves & coastal wind",
            weights: [.ocean: 0.70, .wind: 0.30]
        ),
        AmbientPreset(
            id: "warm-hearth",
            name: "Warm Hearth",
            subtitle: "Crackling fireplace & soft rain",
            weights: [.fireplace: 0.65, .rain: 0.35]
        ),
    ]
}
