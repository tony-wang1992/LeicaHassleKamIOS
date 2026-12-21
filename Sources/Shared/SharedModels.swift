import Foundation
import CoreGraphics

// MARK: - Edition & Brand System

enum AppEdition: String, Codable {
    case fusion = "fusion"
    case leicaOnly = "leicaOnly"

    static var current: AppEdition {
        #if EDITION_LEICA_ONLY
        return .leicaOnly
        #else
        return .fusion
        #endif
    }

    var appDisplayName: String {
        switch self {
        case .fusion: return "Hassle×Leica"
        case .leicaOnly: return "Leica Kam"
        }
    }

    var urlScheme: String {
        switch self {
        case .fusion: return "hassleleica"
        case .leicaOnly: return "leicakam"
        }
    }

    var appGroupID: String {
        switch self {
        case .fusion: return "group.com.tony.hassleleica.shared"
        case .leicaOnly: return "group.com.tony.leicakam.shared"
        }
    }

    var storageFolderName: String {
        switch self {
        case .fusion: return "HassleLeicaPhotos"
        case .leicaOnly: return "LeicaKamPhotos"
        }
    }

    var supportsHasselblad: Bool {
        self == .fusion
    }

    var defaultBrandSystem: CameraBrandSystem {
        .leica
    }

    var versionTag: String { "1.1.0" }
}

enum CameraBrandSystem: String, CaseIterable, Identifiable, Codable {
    case leica = "LEICA"
    case hasselblad = "HASSELBLAD"

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .leica: return "LEICA"
        case .hasselblad: return "HASSEL"
        }
    }

    var displayName: String {
        switch self {
        case .leica: return "徕卡系统"
        case .hasselblad: return "哈苏系统"
        }
    }

    static var availableCases: [CameraBrandSystem] {
        AppEdition.current.supportsHasselblad ? [.leica, .hasselblad] : [.leica]
    }
}

// MARK: - Camera Body & Aspect Ratios

enum CameraBodyMode: String, CaseIterable, Identifiable, Codable {
    case leicaMain = "LEICA 4:3"
    case leicaRearCard = "背屏 16:10"
    case xpan = "XPAN"
    case x2d = "X2D II"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .leicaMain: return "Leica Optics"
        case .leicaRearCard: return "ESP Rear"
        case .xpan: return "65:24"
        case .x2d: return "4:3 / 16:9"
        }
    }

    var shortLabel: String {
        switch self {
        case .leicaMain: return "LEICA"
        case .leicaRearCard: return "背屏"
        case .xpan: return "XPAN 65:24"
        case .x2d: return "X2D II"
        }
    }

    var isLeica: Bool {
        self == .leicaMain || self == .leicaRearCard
    }

    static func available(for brand: CameraBrandSystem) -> [CameraBodyMode] {
        switch brand {
        case .leica: return [.leicaMain, .leicaRearCard]
        case .hasselblad: return AppEdition.current.supportsHasselblad ? [.xpan, .x2d] : [.leicaMain, .leicaRearCard]
        }
    }
}

enum ShootingOrientationMode: String, CaseIterable, Identifiable, Codable {
    case auto = "auto"
    case landscape = "landscape"
    case portrait = "portrait"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "自动旋转（跟随横竖屏）"
        case .landscape: return "强制横屏拍摄"
        case .portrait: return "锁定竖屏拍摄"
        }
    }

    var shortLabel: String {
        switch self {
        case .auto: return "自动"
        case .landscape: return "横屏"
        case .portrait: return "竖屏"
        }
    }
}

enum LeicaAspectRatio: String, CaseIterable, Identifiable, Codable {
    case ratio4x3 = "4:3"
    case ratio3x2 = "3:2"
    case ratio16x9 = "16:9"
    case ratio1x1 = "1:1"
    case ratioFull = "全屏"

    var id: String { rawValue }

    var displayTitle: String {
        switch self {
        case .ratio4x3: return "4:3"
        case .ratio3x2: return "3:2 徕卡经典"
        case .ratio16x9: return "16:9"
        case .ratio1x1: return "1:1"
        case .ratioFull: return "全屏"
        }
    }

    /// Orientation-aware display/output ratio (width / height).
    func outputAspectRatio(isLandscape: Bool) -> CGFloat {
        switch self {
        case .ratio4x3: return isLandscape ? (4.0 / 3.0) : (3.0 / 4.0)
        case .ratio3x2: return isLandscape ? (3.0 / 2.0) : (2.0 / 3.0)
        case .ratio16x9: return isLandscape ? (16.0 / 9.0) : (9.0 / 16.0)
        case .ratio1x1: return 1.0
        case .ratioFull: return isLandscape ? (19.5 / 9.0) : (9.0 / 19.5)
        }
    }

    /// Portrait display/output ratio (width / height).
    var outputAspectRatio: CGFloat {
        outputAspectRatio(isLandscape: false)
    }
}

enum X2DAspectRatio: String, CaseIterable, Identifiable, Codable {
    case ratio4x3 = "4:3"
    case ratio16x9 = "16:9"

    var id: String { rawValue }

    func aspectRatio(isLandscape: Bool) -> CGFloat {
        switch self {
        case .ratio4x3: return isLandscape ? (4.0 / 3.0) : (3.0 / 4.0)
        case .ratio16x9: return 16.0 / 9.0
        }
    }

    var displayAspectRatio: CGFloat {
        aspectRatio(isLandscape: false)
    }

    var outputAspectRatio: CGFloat {
        displayAspectRatio
    }
}

enum X2DBodyTheme: String, CaseIterable, Identifiable, Codable {
    case mossGreen = "苔绿机身"
    case obsidian = "曜石黑"

    var id: String { rawValue }
}

// MARK: - Leica Core Options

enum LeicaResolutionMode: String, CaseIterable, Identifiable, Codable {
    case mp12_5 = "12.5M"
    case mp50 = "50M"

    var id: String { rawValue }

    func next() -> LeicaResolutionMode {
        self == .mp12_5 ? .mp50 : .mp12_5
    }
}

enum LeicaColorLook: String, CaseIterable, Identifiable, Codable {
    case authentic = "authentic"
    case vibrant = "vibrant"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .authentic: return "徕卡经典"
        case .vibrant: return "徕卡生动"
        }
    }

    var shortLabel: String {
        switch self {
        case .authentic: return "经典"
        case .vibrant: return "生动"
        }
    }

    var linkedPreset: FilmPreset {
        self == .authentic ? .leicaAuthentic : .leicaVibrant
    }

    func toggled() -> LeicaColorLook {
        self == .authentic ? .vibrant : .authentic
    }
}

enum LeicaShutterSoundStyle: String, CaseIterable, Identifiable, Codable {
    case rangefinderM = "rangefinderM"
    case classicSL = "classicSL"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rangefinderM: return "M 旁轴轻音"
        case .classicSL: return "SL 机械快门"
        }
    }
}

enum LeicaPortraitLens: String, CaseIterable, Identifiable, Codable {
    case none = "none"
    case mm35BW = "mm35BW"
    case mm50Swirl = "mm50Swirl"
    case mm75Portrait = "mm75Portrait"
    case mm90Soft = "mm90Soft"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "默认"
        case .mm35BW: return "35mm 人文黑白"
        case .mm50Swirl: return "50mm 旋焦"
        case .mm75Portrait: return "75mm 肖像"
        case .mm90Soft: return "90mm 柔焦"
        }
    }

    var shortTitle: String {
        switch self {
        case .none: return "默认"
        case .mm35BW: return "35黑白"
        case .mm50Swirl: return "50旋焦"
        case .mm75Portrait: return "75肖像"
        case .mm90Soft: return "90柔焦"
        }
    }

    var recommendedFStop: Double {
        switch self {
        case .none: return 2.8
        case .mm35BW: return 2.0
        case .mm50Swirl: return 1.4
        case .mm75Portrait: return 1.8
        case .mm90Soft: return 2.0
        }
    }
}

enum LeicaStickerTemplate: String, CaseIterable, Identifiable, Codable {
    case leicaStrip = "leicaStrip"
    case leitzEditorial = "leitzEditorial"
    case duoPolaroid = "duoPolaroid"
    case redDotJournal = "redDotJournal"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .leicaStrip: return "徕卡胶片条"
        case .leitzEditorial: return "Leitz 画报"
        case .duoPolaroid: return "双格拍立得"
        case .redDotJournal: return "红标手账"
        }
    }
}

enum LeicaDeviceIdentity: String, CaseIterable, Identifiable, Codable {
    case xiaomi17UltraLeica = "xiaomi17UltraLeica"
    case leitzphoneXiaomi = "leitzphoneXiaomi"
    case xiaomi17ProMax = "xiaomi17ProMax"
    case xiaomi17Pro = "xiaomi17Pro"
    case leicaM11P = "leicaM11P"
    case leicaM9 = "leicaM9"
    case nativeIPhone = "nativeIPhone"
    case custom = "custom"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .xiaomi17UltraLeica: return "Xiaomi 17 Ultra by Leica"
        case .leitzphoneXiaomi: return "LEITZPHONE powered by Xiaomi"
        case .xiaomi17ProMax: return "Xiaomi 17 Pro Max"
        case .xiaomi17Pro: return "Xiaomi 17 Pro"
        case .leicaM11P: return "LEICA M11-P"
        case .leicaM9: return "LEICA M9"
        case .nativeIPhone: return "iPhone"
        case .custom: return "自定义机型"
        }
    }

    var make: String {
        switch self {
        case .xiaomi17UltraLeica, .xiaomi17ProMax, .xiaomi17Pro:
            return "Xiaomi"
        case .leitzphoneXiaomi:
            return "Leica"
        case .leicaM11P, .leicaM9:
            return "Leica Camera AG"
        case .nativeIPhone:
            return "Apple"
        case .custom:
            return "Leica"
        }
    }

    func resolvedModelName(customText: String) -> String {
        if self == .custom {
            let trimmed = customText.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "LEICA Q3" : trimmed
        }
        return displayName
    }

    func resolvedMake(customText: String) -> String {
        if self == .custom {
            let model = resolvedModelName(customText: customText)
            if model.lowercased().contains("xiaomi") { return "Xiaomi" }
            if model.lowercased().contains("iphone") { return "Apple" }
            if model.lowercased().contains("hassel") { return "Hasselblad" }
            return "Leica"
        }
        return make
    }
}

struct BeautySettings: Codable, Equatable {
    var smooth: Double = 0.0
    var brighten: Double = 0.0
    var warmth: Double = 0.0

    var isActive: Bool {
        smooth > 0.01 || brighten > 0.01 || warmth > 0.01
    }

    static let off = BeautySettings(smooth: 0, brighten: 0, warmth: 0)
}

enum LeicaEffectTab: String, CaseIterable, Identifiable {
    case filters = "滤镜"
    case beauty = "美颜"

    var id: String { rawValue }
}

// MARK: - Shooting Modes (Leica + Hasselblad)

enum ShootingMode: String, CaseIterable, Identifiable, Codable {
    // Leica modes
    case leicaPhoto = "leicaPhoto"
    case leicaPortrait = "leicaPortrait"
    case leicaInstantM9 = "leicaInstantM9"
    case leicaSticker = "leicaSticker"
    case leicaPro = "leicaPro"

    // Shared modes
    case nightArt = "nightArt"
    case liveArt = "liveArt"

    // Hasselblad modes
    case normal = "normal"
    case hq = "hq"
    case hqRaw = "hqRaw"
    case up = "up"
    case fast = "fast"
    case doubleExposure = "doubleExposure"
    case xpanPano = "xpanPano"

    var id: String { rawValue }

    var shortBadge: String {
        switch self {
        case .leicaPhoto: return "拍照"
        case .leicaPortrait: return "人像"
        case .leicaInstantM9: return "一瞬M9"
        case .leicaSticker: return "大头贴"
        case .leicaPro: return "专业"
        case .nightArt: return "夜景"
        case .liveArt: return "实况"
        case .normal: return "普通"
        case .hq: return "HQ"
        case .hqRaw: return "RAW"
        case .up: return "UP"
        case .fast: return "快速"
        case .doubleExposure: return "双曝"
        case .xpanPano: return "全景"
        }
    }

    var displayTitle: String {
        switch self {
        case .leicaPhoto: return "徕卡拍照"
        case .leicaPortrait: return "徕卡人像 · 大师镜头"
        case .leicaInstantM9: return "徕卡一瞬 · M9 CCD"
        case .leicaSticker: return "背屏大头贴"
        case .leicaPro: return "徕卡专业手动"
        case .nightArt: return "夜景 ART"
        case .liveArt: return "Live Art 动态"
        case .normal: return "普通 · LUNA.4I"
        case .hq: return "LUNA 高质量 HQ"
        case .hqRaw: return "LUNA HQ RAW"
        case .up: return "LUNA UP 超高像素"
        case .fast: return "快速拍摄 ISP"
        case .doubleExposure: return "双重曝光"
        case .xpanPano: return "XPAN 全景"
        }
    }

    var isLeicaMode: Bool {
        switch self {
        case .leicaPhoto, .leicaPortrait, .leicaInstantM9, .leicaSticker, .leicaPro:
            return true
        default:
            return false
        }
    }

    static func modes(for brand: CameraBrandSystem) -> [ShootingMode] {
        switch brand {
        case .leica:
            return [.leicaPhoto, .leicaPortrait, .leicaInstantM9, .leicaSticker, .leicaPro, .nightArt, .liveArt]
        case .hasselblad:
            return [.normal, .hq, .hqRaw, .up, .fast, .nightArt, .liveArt, .doubleExposure, .xpanPano]
        }
    }
}

// MARK: - AI Color (Hassleblad) & Aperture Starburst

enum AIColorStyle: String, CaseIterable, Identifiable, Codable {
    case hassleCinema = "hassleCinema"
    case vibrant = "vibrant"
    case realColor = "realColor"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hassleCinema: return "哈苏电影"
        case .vibrant: return "鲜艳"
        case .realColor: return "真实色彩"
        }
    }

    var subtitle: String {
        switch self {
        case .hassleCinema: return "Hassle Cinema"
        case .vibrant: return "Vibrant"
        case .realColor: return "Real Color"
        }
    }

    var linkedPreset: FilmPreset {
        switch self {
        case .hassleCinema: return .hassleCinema
        case .vibrant: return .vibrant
        case .realColor: return .realColor
        }
    }
}

enum ApertureStop: String, CaseIterable, Identifiable, Codable {
    case off = "off"
    case f148 = "f148"
    case f20 = "f20"
    case f28 = "f28"
    case f40 = "f40"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: return "光圈关"
        case .f148: return "f/1.48"
        case .f20: return "f/2.0"
        case .f28: return "f/2.8"
        case .f40: return "f/4.0"
        }
    }

    var shortLabel: String {
        switch self {
        case .off: return "f/AUTO"
        case .f148: return "f/1.48"
        case .f20: return "f/2.0"
        case .f28: return "f/2.8"
        case .f40: return "f/4.0"
        }
    }

    var rays: Int {
        switch self {
        case .off: return 0
        case .f148: return 6
        case .f20: return 6
        case .f28: return 8
        case .f40: return 12
        }
    }

    var starburstIntensity: Double {
        switch self {
        case .off: return 0.0
        case .f148: return 0.55
        case .f20: return 0.72
        case .f28: return 0.88
        case .f40: return 1.0
        }
    }

    func next() -> ApertureStop {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .off }
        return all[(idx + 1) % all.count]
    }
}

// MARK: - Film Presets (11 Leica/Rear Native + 18 HassleKam + Custom 3D LUT)

enum FilmPreset: Identifiable, Equatable, Hashable, Codable {
    // Leica & Native Rear presets
    case leicaAuthentic
    case leicaVibrant
    case leicaM9
    case leicaBWNat
    case leicaBWHC
    case leicaBleach
    case leicaBlue
    case leicaSepia
    case rearCream
    case rearFresh
    case original

    // Hasselblad / Classic Film presets
    case hassleCinema
    case vibrant
    case realColor
    case natural
    case portrait
    case landscape
    case xpanChrome
    case goldenHour
    case mono
    case fujiFilm
    case vivoZeiss
    case vivoFilm
    case portra400
    case ektar100
    case velvia50
    case triX400
    case cinestill800T

    case customLUT(name: String, filename: String)

    var id: String {
        switch self {
        case .leicaAuthentic: return "leica_authentic"
        case .leicaVibrant: return "leica_vibrant"
        case .leicaM9: return "leica_m9"
        case .leicaBWNat: return "leica_bw_nat"
        case .leicaBWHC: return "leica_bw_hc"
        case .leicaBleach: return "leica_bleach"
        case .leicaBlue: return "leica_blue"
        case .leicaSepia: return "leica_sepia"
        case .rearCream: return "rear_cream"
        case .rearFresh: return "rear_fresh"
        case .original: return "original"
        case .hassleCinema: return "hassle_cinema"
        case .vibrant: return "vibrant"
        case .realColor: return "real_color"
        case .natural: return "natural"
        case .portrait: return "portrait"
        case .landscape: return "landscape"
        case .xpanChrome: return "xpan_chrome"
        case .goldenHour: return "golden_hour"
        case .mono: return "mono"
        case .fujiFilm: return "fuji_film"
        case .vivoZeiss: return "vivo_zeiss"
        case .vivoFilm: return "vivo_film"
        case .portra400: return "portra_400"
        case .ektar100: return "ektar_100"
        case .velvia50: return "velvia_50"
        case .triX400: return "trix_400"
        case .cinestill800T: return "cinestill_800t"
        case .customLUT(_, let filename): return "lut_\(filename)"
        }
    }

    var title: String {
        switch self {
        case .leicaAuthentic: return "徕卡经典"
        case .leicaVibrant: return "徕卡生动"
        case .leicaM9: return "徕卡 M9"
        case .leicaBWNat: return "徕卡自然黑白"
        case .leicaBWHC: return "黑白高对比"
        case .leicaBleach: return "徕卡漂白"
        case .leicaBlue: return "徕卡蓝调"
        case .leicaSepia: return "徕卡褐调"
        case .rearCream: return "奶油"
        case .rearFresh: return "清新"
        case .original: return "原图"
        case .hassleCinema: return "哈苏电影"
        case .vibrant: return "鲜艳"
        case .realColor: return "真实色彩"
        case .natural: return "自然"
        case .portrait: return "人像"
        case .landscape: return "风光"
        case .xpanChrome: return "XPAN 正片"
        case .goldenHour: return "黄金时刻"
        case .mono: return "黑白"
        case .fujiFilm: return "富士胶片"
        case .vivoZeiss: return "vivo 蔡司"
        case .vivoFilm: return "vivo 胶片"
        case .portra400: return "Portra 400"
        case .ektar100: return "Ektar 100"
        case .velvia50: return "Velvia 50"
        case .triX400: return "Tri-X 400"
        case .cinestill800T: return "CineStill 800T"
        case .customLUT(let name, _): return name
        }
    }

    var shortCode: String {
        switch self {
        case .leicaAuthentic: return "AUTH"
        case .leicaVibrant: return "VIB+"
        case .leicaM9: return "M9"
        case .leicaBWNat: return "BW-N"
        case .leicaBWHC: return "BWHC"
        case .leicaBleach: return "BLCH"
        case .leicaBlue: return "BLUE"
        case .leicaSepia: return "SEPA"
        case .rearCream: return "CRM"
        case .rearFresh: return "FRSH"
        case .original: return "ORIG"
        case .hassleCinema: return "CINE"
        case .vibrant: return "VIB"
        case .realColor: return "REAL"
        case .natural: return "HNCS"
        case .portrait: return "PORT"
        case .landscape: return "LAND"
        case .xpanChrome: return "XPAN"
        case .goldenHour: return "GOLD"
        case .mono: return "MONO"
        case .fujiFilm: return "FUJI"
        case .vivoZeiss: return "ZEISS"
        case .vivoFilm: return "VFILM"
        case .portra400: return "P400"
        case .ektar100: return "E100"
        case .velvia50: return "V50"
        case .triX400: return "TX4"
        case .cinestill800T: return "800T"
        case .customLUT: return "LUT"
        }
    }

    var internalKey: String { id }

    static var leicaPresets: [FilmPreset] {
        [
            .leicaAuthentic,
            .leicaVibrant,
            .leicaM9,
            .leicaBWNat,
            .leicaBWHC,
            .leicaBleach,
            .leicaBlue,
            .leicaSepia,
            .rearCream,
            .rearFresh,
            .original
        ]
    }

    static var hasslePresets: [FilmPreset] {
        [
            .hassleCinema,
            .vibrant,
            .realColor,
            .original,
            .natural,
            .portrait,
            .landscape,
            .xpanChrome,
            .goldenHour,
            .mono,
            .fujiFilm,
            .leicaM9,
            .vivoZeiss,
            .vivoFilm,
            .portra400,
            .ektar100,
            .velvia50,
            .triX400,
            .cinestill800T
        ]
    }

    static var builtInPresets: [FilmPreset] {
        if AppEdition.current == .leicaOnly {
            return leicaPresets
        }
        return leicaPresets + hasslePresets.filter { $0 != .original && $0 != .leicaM9 }
    }

    static func presets(for brand: CameraBrandSystem) -> [FilmPreset] {
        switch brand {
        case .leica: return leicaPresets
        case .hasselblad: return AppEdition.current.supportsHasselblad ? hasslePresets : leicaPresets
        }
    }

    static func fromKey(_ key: String) -> FilmPreset? {
        builtInPresets.first { $0.id == key }
    }
}

// MARK: - Watermark & Frame Styles (6 Leica + 9 Hassle/Noel + None)

enum WatermarkStyle: String, CaseIterable, Identifiable, Codable {
    case none = "none"

    // 6 Leica styles
    case leicaClassicWhite = "leicaClassicWhite"
    case leicaClassicBlack = "leicaClassicBlack"
    case leicaFilmFrame = "leicaFilmFrame"
    case leicaInstantM9 = "leicaInstantM9"
    case leicaLeitzBadge = "leicaLeitzBadge"
    case leicaStickerFrame = "leicaStickerFrame"

    // 9 Hassle / Noel styles
    case hasslebladClassic = "hasselbladClassic"
    case xpanCinema = "xpanCinema"
    case exifBar = "exifBar"
    case lunaBadge = "lunaBadge"
    case noelBokeh = "noelBokeh"
    case noelSnow = "noelSnow"
    case noelPine = "noelPine"
    case noelNordicRed = "noelNordicRed"
    case noelStarlight = "noelStarlight"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "无相框"
        case .leicaClassicWhite: return "徕卡经典白框"
        case .leicaClassicBlack: return "徕卡经典黑框"
        case .leicaFilmFrame: return "徕卡四边画框"
        case .leicaInstantM9: return "徕卡一瞬 M9"
        case .leicaLeitzBadge: return "LEITZ 暗金框"
        case .leicaStickerFrame: return "大头贴模板框"
        case .hasslebladClassic: return "哈苏经典白框"
        case .xpanCinema: return "XPAN 电影黑框"
        case .exifBar: return "专业参数条"
        case .lunaBadge: return "LUNA.4I 标志"
        case .noelBokeh: return "圣诞彩晕"
        case .noelSnow: return "冬日落雪"
        case .noelPine: return "松枝红果"
        case .noelNordicRed: return "北欧红韵"
        case .noelStarlight: return "星芒金夜"
        }
    }

    var isLeica: Bool {
        switch self {
        case .leicaClassicWhite, .leicaClassicBlack, .leicaFilmFrame, .leicaInstantM9, .leicaLeitzBadge, .leicaStickerFrame:
            return true
        default:
            return false
        }
    }

    var isNoel: Bool {
        switch self {
        case .noelBokeh, .noelSnow, .noelPine, .noelNordicRed, .noelStarlight:
            return true
        default:
            return false
        }
    }

    static var availableCases: [WatermarkStyle] {
        if AppEdition.current == .leicaOnly {
            return [.none, .leicaClassicWhite, .leicaClassicBlack, .leicaFilmFrame, .leicaInstantM9, .leicaLeitzBadge, .leicaStickerFrame]
        }
        return allCases
    }
}

// MARK: - Edition-Specific App Icons (Exact 1:1 with xcassets & project.yml)

#if EDITION_LEICA_ONLY
enum AppIconOption: String, CaseIterable, Identifiable, Codable {
    case defaultIcon = "AppIcon"
    case leicaRed = "LeicaRed"
    case leicaSilver = "LeicaSilver"
    case leicaSafari = "LeicaSafari"
    case leicaM9 = "LeicaM9"
    case leicaNoctilux = "LeicaNoctilux"

    var id: String { rawValue }

    var alternateIconName: String? {
        self == .defaultIcon ? nil : rawValue
    }

    var previewAssetName: String {
        "IconPreview_\(rawValue)"
    }

    var title: String {
        switch self {
        case .defaultIcon: return "经典黑"
        case .leicaRed: return "徕卡红"
        case .leicaSilver: return "M11 银铬"
        case .leicaSafari: return "军绿限量"
        case .leicaM9: return "M9 钛灰"
        case .leicaNoctilux: return "夜神光圈"
        }
    }
}
#else
enum AppIconOption: String, CaseIterable, Identifiable, Codable {
    case defaultIcon = "AppIcon"
    case leicaClassic = "LeicaClassic"
    case leicaRed = "LeicaRed"
    case leicaSilver = "LeicaSilver"
    case leicaSafari = "LeicaSafari"
    case leicaM9 = "LeicaM9"
    case leicaNoctilux = "LeicaNoctilux"
    case hassleDefault = "HassleDefault"
    case noelHat = "NoelHat"
    case noelSnow = "NoelSnow"
    case noelPine = "NoelPine"
    case noelNordicRed = "NoelNordicRed"
    case noelLaurel = "NoelLaurel"

    var id: String { rawValue }

    var alternateIconName: String? {
        self == .defaultIcon ? nil : rawValue
    }

    var previewAssetName: String {
        "IconPreview_\(rawValue)"
    }

    var title: String {
        switch self {
        case .defaultIcon: return "双镜融合"
        case .leicaClassic: return "徕卡黑"
        case .leicaRed: return "徕卡红"
        case .leicaSilver: return "M11 银铬"
        case .leicaSafari: return "军绿限量"
        case .leicaM9: return "M9 钛灰"
        case .leicaNoctilux: return "夜神光圈"
        case .hassleDefault: return "哈苏默认"
        case .noelHat: return "圣诞帽"
        case .noelSnow: return "落雪"
        case .noelPine: return "松枝"
        case .noelNordicRed: return "北欧红"
        case .noelLaurel: return "月桂"
        }
    }
}
#endif

// MARK: - Grid, Timer, Blend, Manual Controls

enum GridStyle: String, CaseIterable, Identifiable, Codable {
    case none = "关闭"
    case ruleOfThirds = "三分线"
    case goldenRatio = "黄金比例"
    case crosshair = "十字准星"

    var id: String { rawValue }
}

enum SelfTimerOption: Int, CaseIterable, Identifiable, Codable {
    case off = 0
    case sec3 = 3
    case sec5 = 5
    case sec10 = 10

    var id: Int { rawValue }

    var label: String {
        rawValue == 0 ? "关" : "\(rawValue)s"
    }

    func next() -> SelfTimerOption {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .off }
        return all[(idx + 1) % all.count]
    }
}

enum DoubleExposureBlend: String, CaseIterable, Identifiable, Codable {
    case screen = "滤色"
    case softLight = "柔光"
    case multiply = "正片叠底"

    var id: String { rawValue }
}

enum ManualControlType: String, CaseIterable, Identifiable {
    case ev = "EV"
    case iso = "ISO"
    case shutter = "S"
    case whiteBalance = "WB"
    case focus = "MF"

    var id: String { rawValue }
}

// MARK: - Photo Storage Location

enum PhotoStorageLocation: String, CaseIterable, Identifiable, Codable {
    case inApp = "inApp"
    case systemAlbum = "systemAlbum"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .inApp: return "App 内存储"
        case .systemAlbum: return "本机相册"
        }
    }

    var descriptionText: String {
        switch self {
        case .inApp: return "拍摄的照片默认仅保存在 App 内，不主动写入系统相册"
        case .systemAlbum: return "拍摄的照片将直接保存到本机相册，并可在左下角图库中浏览与删除"
        }
    }
}

// MARK: - Photo Metadata & Widget Snapshot

struct CapturedPhotoMeta: Codable, Equatable {
    let brandSystem: CameraBrandSystem
    let bodyMode: CameraBodyMode
    let x2dAspect: X2DAspectRatio
    let leicaAspect: LeicaAspectRatio
    let shootingMode: ShootingMode
    let focalLengthMM: Int
    let aperture: Double
    let simulatedApertureLabel: String
    let shutterSeconds: Double
    let iso: Int
    let presetName: String
    let presetKey: String
    let isAIHDR: Bool
    let deviceIdentityName: String
    let deviceMake: String
    let resolutionModeLabel: String
    let leicaColorLookLabel: String
    let portraitLensLabel: String
    let isPortraitBokehEligible: Bool
    let isM9Enhanced: Bool
    let stickerTemplate: LeicaStickerTemplate
    let timestamp: Date
    let width: Int
    let height: Int

    init(
        brandSystem: CameraBrandSystem = .leica,
        bodyMode: CameraBodyMode,
        x2dAspect: X2DAspectRatio = .ratio4x3,
        leicaAspect: LeicaAspectRatio = .ratio4x3,
        shootingMode: ShootingMode,
        focalLengthMM: Int,
        aperture: Double,
        simulatedApertureLabel: String,
        shutterSeconds: Double,
        iso: Int,
        presetName: String,
        presetKey: String,
        isAIHDR: Bool,
        deviceIdentityName: String = "Xiaomi 17 Ultra by Leica",
        deviceMake: String = "Xiaomi",
        resolutionModeLabel: String = "12.5M",
        leicaColorLookLabel: String = "徕卡经典",
        portraitLensLabel: String = "默认",
        isPortraitBokehEligible: Bool = false,
        isM9Enhanced: Bool = false,
        stickerTemplate: LeicaStickerTemplate = .leicaStrip,
        timestamp: Date,
        width: Int,
        height: Int
    ) {
        self.brandSystem = brandSystem
        self.bodyMode = bodyMode
        self.x2dAspect = x2dAspect
        self.leicaAspect = leicaAspect
        self.shootingMode = shootingMode
        self.focalLengthMM = focalLengthMM
        self.aperture = aperture
        self.simulatedApertureLabel = simulatedApertureLabel
        self.shutterSeconds = shutterSeconds
        self.iso = iso
        self.presetName = presetName
        self.presetKey = presetKey
        self.isAIHDR = isAIHDR
        self.deviceIdentityName = deviceIdentityName
        self.deviceMake = deviceMake
        self.resolutionModeLabel = resolutionModeLabel
        self.leicaColorLookLabel = leicaColorLookLabel
        self.portraitLensLabel = portraitLensLabel
        self.isPortraitBokehEligible = isPortraitBokehEligible
        self.isM9Enhanced = isM9Enhanced
        self.stickerTemplate = stickerTemplate
        self.timestamp = timestamp
        self.width = width
        self.height = height
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        brandSystem = try c.decodeIfPresent(CameraBrandSystem.self, forKey: .brandSystem) ?? .leica
        bodyMode = try c.decode(CameraBodyMode.self, forKey: .bodyMode)
        x2dAspect = try c.decodeIfPresent(X2DAspectRatio.self, forKey: .x2dAspect) ?? .ratio4x3
        leicaAspect = try c.decodeIfPresent(LeicaAspectRatio.self, forKey: .leicaAspect) ?? .ratio4x3
        shootingMode = try c.decode(ShootingMode.self, forKey: .shootingMode)
        focalLengthMM = try c.decode(Int.self, forKey: .focalLengthMM)
        aperture = try c.decode(Double.self, forKey: .aperture)
        simulatedApertureLabel = try c.decodeIfPresent(String.self, forKey: .simulatedApertureLabel) ?? "f/AUTO"
        shutterSeconds = try c.decode(Double.self, forKey: .shutterSeconds)
        iso = try c.decode(Int.self, forKey: .iso)
        presetName = try c.decode(String.self, forKey: .presetName)
        presetKey = try c.decode(String.self, forKey: .presetKey)
        isAIHDR = try c.decodeIfPresent(Bool.self, forKey: .isAIHDR) ?? false
        deviceIdentityName = try c.decodeIfPresent(String.self, forKey: .deviceIdentityName) ?? "Xiaomi 17 Ultra by Leica"
        deviceMake = try c.decodeIfPresent(String.self, forKey: .deviceMake) ?? "Xiaomi"
        resolutionModeLabel = try c.decodeIfPresent(String.self, forKey: .resolutionModeLabel) ?? "12.5M"
        leicaColorLookLabel = try c.decodeIfPresent(String.self, forKey: .leicaColorLookLabel) ?? "徕卡经典"
        portraitLensLabel = try c.decodeIfPresent(String.self, forKey: .portraitLensLabel) ?? "默认"
        isPortraitBokehEligible = try c.decodeIfPresent(Bool.self, forKey: .isPortraitBokehEligible) ?? false
        isM9Enhanced = try c.decodeIfPresent(Bool.self, forKey: .isM9Enhanced) ?? false
        stickerTemplate = try c.decodeIfPresent(LeicaStickerTemplate.self, forKey: .stickerTemplate) ?? .leicaStrip
        timestamp = try c.decode(Date.self, forKey: .timestamp)
        width = try c.decode(Int.self, forKey: .width)
        height = try c.decode(Int.self, forKey: .height)
    }

    var formattedShutter: String {
        if shutterSeconds >= 1.0 {
            return String(format: "%.1fs", shutterSeconds)
        } else if shutterSeconds > 0 {
            let denom = max(1, Int(round(1.0 / shutterSeconds)))
            return "1/\(denom)s"
        } else {
            return "AUTO"
        }
    }

    var exifLine: String {
        String(
            format: "%dmm  f/%.1f  %@  ISO %d",
            focalLengthMM,
            aperture,
            formattedShutter,
            iso
        )
    }

    var resolutionLabel: String {
        let mp = Double(width * height) / 1_000_000.0
        if mp >= 1.0 {
            return String(format: "%.1f MP", mp)
        }
        return "\(width)×\(height)"
    }

    var aspectBadge: String {
        switch bodyMode {
        case .xpan: return "65:24"
        case .x2d: return x2dAspect.rawValue
        case .leicaRearCard: return "16:10"
        case .leicaMain: return leicaAspect.rawValue
        }
    }
}

struct WidgetSnapshot: Codable {
    var brandSystem: CameraBrandSystem
    var bodyMode: CameraBodyMode
    var presetKey: String
    var presetTitle: String
    var presetShortCode: String
    var lastExifLine: String
    var lastAspectLabel: String
    var lastDateString: String
    var deviceIdentity: String
    var hasPhoto: Bool
    var updatedAt: Date

    static let placeholder = WidgetSnapshot(
        brandSystem: .leica,
        bodyMode: AppEdition.current == .leicaOnly ? .leicaMain : .xpan,
        presetKey: FilmPreset.leicaAuthentic.id,
        presetTitle: FilmPreset.leicaAuthentic.title,
        presetShortCode: FilmPreset.leicaAuthentic.shortCode,
        lastExifLine: "23mm  f/1.8  1/125s  ISO 100",
        lastAspectLabel: AppEdition.current == .leicaOnly ? "4:3" : "65:24",
        lastDateString: "v1.1.0",
        deviceIdentity: "Xiaomi 17 Ultra by Leica",
        hasPhoto: false,
        updatedAt: Date()
    )
}
