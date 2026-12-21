import WidgetKit
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Timeline Provider

struct CameraWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    let thumbnail: UIImage?
}

struct CameraWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> CameraWidgetEntry {
        CameraWidgetEntry(date: Date(), snapshot: .placeholder, thumbnail: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (CameraWidgetEntry) -> Void) {
        completion(CameraWidgetEntry(
            date: Date(),
            snapshot: SharedStore.shared.loadSnapshot(),
            thumbnail: SharedStore.shared.loadLastCaptureImage()
        ))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CameraWidgetEntry>) -> Void) {
        let entry = CameraWidgetEntry(
            date: Date(),
            snapshot: SharedStore.shared.loadSnapshot(),
            thumbnail: SharedStore.shared.loadLastCaptureImage()
        )
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date().addingTimeInterval(1800)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

private extension View {
    @ViewBuilder
    func camWidgetBackground(_ color: Color) -> some View {
        if #available(iOS 17.0, *) {
            self.containerBackground(color, for: .widget)
        } else {
            self.background(color)
        }
    }
}

private let leicaRed = Color(red: 0.886, green: 0.024, blue: 0.075)
private let hassleOrange = Color(red: 1.0, green: 0.416, blue: 0.0)
private let gold = Color(red: 0.96, green: 0.81, blue: 0.55)
private var scheme: String { AppEdition.current.urlScheme }
private var brandAccentColor: Color { AppEdition.current == .leicaOnly ? leicaRed : hassleOrange }

// MARK: - 1 & 2. Gallery Strip Widget (Dark & Light)

struct CameraStripView: View {
    let entry: CameraWidgetEntry
    let isDark: Bool

    private var bgColor: Color { isDark ? Color(red: 0.055, green: 0.055, blue: 0.06) : Color(red: 0.965, green: 0.955, blue: 0.935) }
    private var primary: Color { isDark ? .white : Color(red: 0.10, green: 0.10, blue: 0.11) }
    private var secondary: Color { isDark ? Color.white.opacity(0.58) : Color.black.opacity(0.48) }
    private var holeColor: Color { isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.10) }

    var body: some View {
        Link(destination: URL(string: "\(scheme)://launch?brand=leica&mode=leicaPhoto")!) {
            VStack(spacing: 6) {
                sprocketRow
                ZStack {
                    if let uiImage = entry.thumbnail {
                        Image(uiImage: uiImage).resizable().scaledToFill()
                    } else {
                        LinearGradient(
                            colors: isDark
                                ? [Color(red: 0.12, green: 0.08, blue: 0.08), Color(red: 0.05, green: 0.05, blue: 0.06)]
                                : [Color(red: 0.89, green: 0.87, blue: 0.84), Color(red: 0.94, green: 0.93, blue: 0.91)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        HStack(spacing: 8) {
                            Circle().fill(leicaRed).frame(width: 24, height: 24)
                                .overlay(Text("L").font(.caption2.bold()).foregroundColor(.white))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(AppEdition.current == .leicaOnly ? "LEICA KAM" : "HASSLE × LEICA")
                                    .font(.caption.weight(.bold)).foregroundColor(primary)
                                Text("轻点打开取景器 · 记录第一帧")
                                    .font(.system(size: 10)).foregroundColor(secondary)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(brandAccentColor.opacity(0.28), lineWidth: 0.7))

                HStack(spacing: 6) {
                    Text(entry.snapshot.lastAspectLabel)
                        .font(.system(size: 9, weight: .bold).monospacedDigit())
                        .foregroundColor(leicaRed)
                    Text(entry.snapshot.lastExifLine)
                        .font(.system(size: 8.5).monospacedDigit())
                        .foregroundColor(primary.opacity(0.85))
                        .lineLimit(1)
                    Spacer()
                    Text(entry.snapshot.presetTitle)
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundColor(secondary)
                        .lineLimit(1)
                }
                sprocketRow
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .camWidgetBackground(bgColor)
        }
    }

    private var sprocketRow: some View {
        HStack(spacing: 0) {
            ForEach(0..<12, id: \.self) { idx in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(holeColor)
                    .frame(width: 11, height: 5.5)
                if idx < 11 { Spacer(minLength: 2) }
            }
        }
    }
}

struct CameraStripDarkWidget: Widget {
    let kind = "CameraStripDarkWidget"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CameraWidgetProvider()) { entry in
            CameraStripView(entry: entry, isDark: true)
        }
        .configurationDisplayName(AppEdition.current == .leicaOnly ? "徕卡胶片条 · 深色" : "双镜胶片条 · 深色")
        .description("展示最近一张成片与 EXIF 参数（深色）。")
        .supportedFamilies([.systemMedium])
    }
}

struct CameraStripLightWidget: Widget {
    let kind = "CameraStripLightWidget"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CameraWidgetProvider()) { entry in
            CameraStripView(entry: entry, isDark: false)
        }
        .configurationDisplayName(AppEdition.current == .leicaOnly ? "徕卡胶片条 · 浅色" : "双镜胶片条 · 浅色")
        .description("展示最近一张成片与 EXIF 参数（浅色）。")
        .supportedFamilies([.systemMedium])
    }
}

// MARK: - 3 & 4. Quick Bar Widget (Dark & Light)

struct CameraQuickBarView: View {
    let entry: CameraWidgetEntry
    let isDark: Bool

    private var bgColor: Color { isDark ? Color(red: 0.06, green: 0.06, blue: 0.065) : Color(red: 0.96, green: 0.955, blue: 0.94) }
    private var tileBg: Color { isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.055) }
    private var primary: Color { isDark ? .white : Color(red: 0.11, green: 0.11, blue: 0.12) }
    private var secondary: Color { isDark ? Color.white.opacity(0.55) : Color.black.opacity(0.45) }

    private var items: [(title: String, sub: String, icon: String, url: String, tint: Color)] {
        if AppEdition.current == .leicaOnly {
            return [
                ("拍照", "徕卡", "camera.fill", "\(scheme)://launch?brand=leica&mode=leicaPhoto", leicaRed),
                ("人像", "大师", "person.crop.circle", "\(scheme)://launch?brand=leica&mode=leicaPortrait", primary),
                ("M9", "一瞬", "sparkles", "\(scheme)://launch?brand=leica&mode=leicaInstantM9", gold),
                ("大头贴", "背屏", "rectangle.inset.filled", "\(scheme)://launch?brand=leica&mode=leicaSticker", primary),
            ]
        } else {
            return [
                ("XPAN", "65:24", "rectangle.split.1x2.fill", "\(scheme)://launch?brand=hasselblad&body=xpan&mode=normal", hassleOrange),
                ("X2D II", "4:3", "camera.fill", "\(scheme)://launch?brand=hasselblad&body=x2d&mode=normal", primary),
                ("徕卡", "经典", "circle.inset.filled", "\(scheme)://launch?brand=leica&mode=leicaPhoto", leicaRed),
                ("M9", "一瞬", "sparkles", "\(scheme)://launch?brand=leica&mode=leicaInstantM9", gold),
            ]
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 5) {
                    Circle().fill(leicaRed).frame(width: 9, height: 9)
                    Text(AppEdition.current == .leicaOnly ? "LEICA KAM · 快捷栏" : "HASSLE × LEICA · 快捷栏")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.8)
                        .foregroundColor(primary)
                }
                Spacer()
                Text(entry.snapshot.presetShortCode)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(isDark ? gold : leicaRed)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(tileBg, in: Capsule())
            }
            HStack(spacing: 8) {
                ForEach(items, id: \.title) { item in
                    Link(destination: URL(string: item.url)!) {
                        VStack(spacing: 6) {
                            Image(systemName: item.icon)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(item.tint)
                            VStack(spacing: 1) {
                                Text(item.title).font(.system(size: 10, weight: .bold)).foregroundColor(primary)
                                Text(item.sub).font(.system(size: 8.5)).foregroundColor(secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(tileBg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
        }
        .padding(12)
        .camWidgetBackground(bgColor)
    }
}

struct CameraQuickBarDarkWidget: Widget {
    let kind = "CameraQuickBarDarkWidget"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CameraWidgetProvider()) { entry in
            CameraQuickBarView(entry: entry, isDark: true)
        }
        .configurationDisplayName("拍摄快捷栏 · 深色")
        .description("一键直达常用拍摄模式（深色）。")
        .supportedFamilies([.systemMedium])
    }
}

struct CameraQuickBarLightWidget: Widget {
    let kind = "CameraQuickBarLightWidget"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CameraWidgetProvider()) { entry in
            CameraQuickBarView(entry: entry, isDark: false)
        }
        .configurationDisplayName("拍摄快捷栏 · 浅色")
        .description("一键直达常用拍摄模式（浅色）。")
        .supportedFamilies([.systemMedium])
    }
}

// MARK: - 5 & 6. Shutter Dial Widget (Dark & Light)

struct CameraDialView: View {
    let entry: CameraWidgetEntry
    let isDark: Bool
    @Environment(\.widgetFamily) private var family

    private var bgColor: Color { isDark ? Color(red: 0.055, green: 0.058, blue: 0.06) : Color(red: 0.96, green: 0.955, blue: 0.935) }
    private var primary: Color { isDark ? .white : Color(red: 0.11, green: 0.11, blue: 0.12) }
    private var secondary: Color { isDark ? Color.white.opacity(0.58) : Color.black.opacity(0.48) }
    private var dialRing: Color { isDark ? Color.white.opacity(0.18) : Color.black.opacity(0.14) }
    private var pillBg: Color { isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.06) }

    private var quickPresets: [(label: String, key: String)] {
        if AppEdition.current == .leicaOnly {
            return [
                ("徕卡经典", "leica_authentic"),
                ("徕卡生动", "leica_vibrant"),
                ("徕卡 M9", "leica_m9"),
                ("黑白高对比", "leica_bw_hc"),
            ]
        }
        return [
            ("徕卡经典", "leica_authentic"),
            ("哈苏电影", "hassle_cinema"),
            ("徕卡 M9", "leica_m9"),
            ("Portra 400", "portra_400"),
        ]
    }

    var body: some View {
        HStack(spacing: 14) {
            Link(destination: URL(string: "\(scheme)://launch?preset=\(entry.snapshot.presetKey)")!) {
                ZStack {
                    Circle()
                        .fill(isDark ? Color(red: 0.11, green: 0.115, blue: 0.12) : Color.white)
                        .shadow(color: .black.opacity(isDark ? 0.4 : 0.12), radius: 4, y: 2)
                    Circle()
                        .strokeBorder(dialRing, style: StrokeStyle(lineWidth: 2, dash: [2, 3.5]))
                        .padding(5)
                    Capsule()
                        .fill(leicaRed)
                        .frame(width: 3.5, height: 10)
                        .offset(y: -36)
                    VStack(spacing: 2) {
                        Text(entry.snapshot.presetShortCode)
                            .font(.system(size: 16, weight: .bold).monospacedDigit())
                            .foregroundColor(leicaRed)
                        Text(entry.snapshot.presetTitle)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundColor(primary)
                            .lineLimit(1)
                        Text(entry.snapshot.brandSystem.rawValue)
                            .font(.system(size: 7.5, weight: .semibold))
                            .foregroundColor(secondary)
                    }
                    .padding(.horizontal, 6)
                }
                .frame(width: family == .systemSmall ? 116 : 104, height: family == .systemSmall ? 116 : 104)
            }

            if family != .systemSmall {
                VStack(alignment: .leading, spacing: 6) {
                    Text("快门拨盘 · 色彩直达")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(primary)
                    Text("轻点以指定影像色彩启动相机")
                        .font(.system(size: 8.5))
                        .foregroundColor(secondary)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                        ForEach(quickPresets, id: \.key) { preset in
                            let active = entry.snapshot.presetKey == preset.key
                            Link(destination: URL(string: "\(scheme)://launch?preset=\(preset.key)")!) {
                                Text(preset.label)
                                    .font(.system(size: 9.5, weight: active ? .bold : .medium))
                                    .foregroundColor(active ? .white : primary)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .background(active ? leicaRed : pillBg, in: RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .camWidgetBackground(bgColor)
    }
}

struct CameraDialDarkWidget: Widget {
    let kind = "CameraDialDarkWidget"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CameraWidgetProvider()) { entry in
            CameraDialView(entry: entry, isDark: true)
        }
        .configurationDisplayName("快门拨盘 · 深色")
        .description("机械快门拨盘样式，快速切换色彩风格（深色）。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct CameraDialLightWidget: Widget {
    let kind = "CameraDialLightWidget"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CameraWidgetProvider()) { entry in
            CameraDialView(entry: entry, isDark: false)
        }
        .configurationDisplayName("快门拨盘 · 浅色")
        .description("机械快门拨盘样式，快速切换色彩风格（浅色）。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Widget Bundle (6 Total)

@main
struct CameraWidgetBundle: WidgetBundle {
    var body: some Widget {
        CameraStripDarkWidget()
        CameraStripLightWidget()
        CameraQuickBarDarkWidget()
        CameraQuickBarLightWidget()
        CameraDialDarkWidget()
        CameraDialLightWidget()
    }
}
