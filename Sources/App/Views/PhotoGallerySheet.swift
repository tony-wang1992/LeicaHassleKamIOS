import SwiftUI
import Photos
import UIKit

/// Gallery sheet opened from the bottom-left photo storage icon.
struct PhotoGallerySheet: View {
    enum GalleryTab: String, CaseIterable, Identifiable {
        case systemAlbum = "systemAlbum"
        case inApp = "inApp"

        var id: String { rawValue }
    }

    @ObservedObject var engine: CameraEngine
    @ObservedObject var systemLibrary: SystemPhotoLibraryManager

    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @State private var activeTab: GalleryTab
    @State private var isEditing: Bool = false
    @State private var selectedSystemIDs: Set<String> = []
    @State private var selectedInAppIDs: Set<UUID> = []
    @State private var selectedSystemItem: SystemPhotoItem? = nil
    @State private var selectedInAppRecord: StoredPhotoRecord? = nil
    @State private var showInAppBatchDeleteConfirm: Bool = false

    private let leicaRed = Color(red: 0.886, green: 0.024, blue: 0.075)
    private let hassleOrange = Color(red: 1.0, green: 0.416, blue: 0.0)
    private let gold = Color(red: 0.96, green: 0.81, blue: 0.55)

    private var accent: Color {
        engine.brandSystem == .leica ? leicaRed : hassleOrange
    }

    private var gridColumns: [GridItem] {
        let count = verticalSizeClass == .compact ? 5 : 3
        return Array(repeating: GridItem(.flexible(), spacing: 3), count: count)
    }

    init(engine: CameraEngine, systemLibrary: SystemPhotoLibraryManager) {
        self.engine = engine
        self.systemLibrary = systemLibrary
        let initial: GalleryTab = engine.photoStorageLocation == .systemAlbum ? .systemAlbum : .inApp
        self._activeTab = State(initialValue: initial)
    }

    private var showTabSwitcher: Bool {
        engine.photoStorageLocation == .systemAlbum && !engine.inAppPhotos.isEmpty
    }

    private var currentHasItems: Bool {
        activeTab == .systemAlbum ? !systemLibrary.items.isEmpty : !engine.inAppPhotos.isEmpty
    }

    private var selectedCount: Int {
        activeTab == .systemAlbum ? selectedSystemIDs.count : selectedInAppIDs.count
    }

    private var allSelected: Bool {
        if activeTab == .systemAlbum {
            return !systemLibrary.items.isEmpty && selectedSystemIDs.count == systemLibrary.items.count
        }
        return !engine.inAppPhotos.isEmpty && selectedInAppIDs.count == engine.inAppPhotos.count
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if showTabSwitcher {
                    Picker("图库来源", selection: $activeTab) {
                        Text("本机相册").tag(GalleryTab.systemAlbum)
                        Text("App 内 (\(engine.inAppPhotos.count))").tag(GalleryTab.inApp)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }

                Group {
                    switch activeTab {
                    case .systemAlbum: systemAlbumContent
                    case .inApp: inAppAlbumContent
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if isEditing && currentHasItems {
                    editBottomBar
                }
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle(activeTab == .systemAlbum ? "本机相册" : "App 内相册")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }.foregroundColor(accent)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if currentHasItems {
                        Button(isEditing ? "取消" : "编辑") {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                isEditing.toggle()
                                if !isEditing {
                                    selectedSystemIDs.removeAll()
                                    selectedInAppIDs.removeAll()
                                }
                            }
                        }
                        .foregroundColor(isEditing ? .white : accent)
                    }
                }
            }
            .onAppear {
                if activeTab == .systemAlbum { systemLibrary.requestAccessAndLoad() }
            }
            .onChange(of: activeTab) { newTab in
                isEditing = false
                selectedSystemIDs.removeAll()
                selectedInAppIDs.removeAll()
                if newTab == .systemAlbum { systemLibrary.requestAccessAndLoad() }
            }
            .sheet(item: $selectedSystemItem) { item in
                SystemPhotoDetailSheet(
                    item: item,
                    systemLibrary: systemLibrary,
                    accent: accent,
                    onDeleted: {
                        engine.refreshLatestThumbnailForCurrentStorage()
                        engine.showBanner("已从本机相册删除")
                    }
                )
            }
            .sheet(item: $selectedInAppRecord) { record in
                if let fullImage = AppPhotoStore.shared.loadFullImage(for: record) {
                    let baseImage = AppPhotoStore.shared.loadBaseImage(for: record) ?? fullImage
                    let videoURL = AppPhotoStore.shared.videoURL(for: record)
                    PhotoPreviewSheet(
                        engine: engine,
                        initialImage: fullImage,
                        baseImage: baseImage,
                        videoURL: videoURL,
                        meta: record.meta,
                        record: record,
                        onDelete: { engine.deleteInAppPhotos(ids: [record.id]) },
                        onExportToSystemAlbum: { engine.exportInAppPhotoToSystemAlbum(record) }
                    )
                }
            }
            .confirmationDialog(
                "确定删除所选的 \(selectedInAppIDs.count) 张 App 内照片？",
                isPresented: $showInAppBatchDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("删除 \(selectedInAppIDs.count) 张照片", role: .destructive) {
                    engine.deleteInAppPhotos(ids: selectedInAppIDs)
                    selectedInAppIDs.removeAll()
                    isEditing = false
                }
                Button("取消", role: .cancel) {}
            }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var systemAlbumContent: some View {
        switch systemLibrary.authorizationStatus {
        case .denied, .restricted:
            VStack(spacing: 14) {
                Image(systemName: "photo.on.rectangle.angled").font(.system(size: 40)).foregroundColor(accent)
                Text("需要相册读写权限").font(.headline).foregroundColor(.white)
                Button("前往系统设置") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(accent, in: Capsule())
            }
        case .notDetermined:
            ProgressView().tint(accent)
        default:
            if systemLibrary.items.isEmpty {
                emptyStateView(icon: "photo.stack", title: "本机相册暂无照片", subtitle: "拍摄的照片会保存到这里，并支持浏览与删除。")
            } else {
                ScrollView {
                    LazyVGrid(columns: gridColumns, spacing: 3) {
                        ForEach(systemLibrary.items) { item in
                            let selected = selectedSystemIDs.contains(item.id)
                            SystemPhotoGridCell(asset: item.asset, systemLibrary: systemLibrary, isEditing: isEditing, isSelected: selected, accent: accent)
                                .onTapGesture {
                                    if isEditing {
                                        if selected { selectedSystemIDs.remove(item.id) }
                                        else { selectedSystemIDs.insert(item.id) }
                                    } else {
                                        selectedSystemItem = item
                                    }
                                }
                        }
                    }
                    .padding(3)
                }
            }
        }
    }

    @ViewBuilder
    private var inAppAlbumContent: some View {
        if engine.inAppPhotos.isEmpty {
            emptyStateView(icon: "folder.fill", title: "App 内相册暂无照片", subtitle: "当前为默认「App 内存储」模式，拍摄的照片不会主动写入系统相册。")
        } else {
            ScrollView {
                LazyVGrid(columns: gridColumns, spacing: 3) {
                    ForEach(engine.inAppPhotos) { record in
                        let selected = selectedInAppIDs.contains(record.id)
                        InAppPhotoGridCell(record: record, isEditing: isEditing, isSelected: selected, accent: accent)
                            .onTapGesture {
                                if isEditing {
                                    if selected { selectedInAppIDs.remove(record.id) }
                                    else { selectedInAppIDs.insert(record.id) }
                                } else {
                                    selectedInAppRecord = record
                                }
                            }
                    }
                }
                .padding(3)
            }
        }
    }

    private func emptyStateView(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 38)).foregroundColor(.white.opacity(0.35))
            Text(title).font(.headline).foregroundColor(.white.opacity(0.88))
            Text(subtitle).font(.caption).foregroundColor(.secondary).multilineTextAlignment(.center).padding(.horizontal, 36)
        }
    }

    private var editBottomBar: some View {
        HStack {
            Button(allSelected ? "取消全选" : "全选") {
                if activeTab == .systemAlbum {
                    selectedSystemIDs = allSelected ? [] : Set(systemLibrary.items.map { $0.id })
                } else {
                    selectedInAppIDs = allSelected ? [] : Set(engine.inAppPhotos.map { $0.id })
                }
            }
            .font(.subheadline)
            .foregroundColor(gold)
            Spacer()
            Text("已选 \(selectedCount) 张").font(.subheadline.monospacedDigit()).foregroundColor(.white.opacity(0.85))
            Spacer()
            Button(role: .destructive) {
                if activeTab == .systemAlbum { deleteSelectedSystemAssets() }
                else { showInAppBatchDeleteConfirm = true }
            } label: {
                Label("删除", systemImage: "trash").font(.subheadline.weight(.semibold))
                    .foregroundColor(selectedCount == 0 ? .gray : .red)
            }
            .disabled(selectedCount == 0)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Color(white: 0.1).ignoresSafeArea(edges: .bottom))
    }

    private func deleteSelectedSystemAssets() {
        let targets = systemLibrary.items.filter { selectedSystemIDs.contains($0.id) }.map { $0.asset }
        guard !targets.isEmpty else { return }
        systemLibrary.deleteAssets(targets) { success, _ in
            if success {
                selectedSystemIDs.removeAll()
                isEditing = false
                engine.refreshLatestThumbnailForCurrentStorage()
                engine.showBanner("已从本机相册删除 \(targets.count) 张照片")
            }
        }
    }
}

private struct SystemPhotoGridCell: View {
    let asset: PHAsset
    let systemLibrary: SystemPhotoLibraryManager
    let isEditing: Bool
    let isSelected: Bool
    let accent: Color

    @State private var thumbnail: UIImage? = nil
    @State private var requestID: PHImageRequestID = PHInvalidImageRequestID

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottomTrailing) {
                Color.white.opacity(0.08)
                if let image = thumbnail {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.width).clipped()
                }
                if isEditing {
                    selectionOverlay(isSelected: isSelected, accent: accent)
                }
            }
            .frame(width: geo.size.width, height: geo.size.width).clipped()
            .onAppear {
                let scale = UIScreen.main.scale
                requestID = systemLibrary.requestThumbnail(for: asset, targetSize: CGSize(width: geo.size.width * scale, height: geo.size.width * scale)) { self.thumbnail = $0 }
            }
            .onDisappear {
                if requestID != PHInvalidImageRequestID { systemLibrary.cancelImageRequest(requestID); requestID = PHInvalidImageRequestID }
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

private struct InAppPhotoGridCell: View {
    let record: StoredPhotoRecord
    let isEditing: Bool
    let isSelected: Bool
    let accent: Color

    @State private var thumbnail: UIImage? = nil

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottomTrailing) {
                Color.white.opacity(0.08)
                if let image = thumbnail {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.width).clipped()
                }
                if !isEditing {
                    HStack(spacing: 3) {
                        if record.meta.isM9Enhanced {
                            Text("M9").font(.system(size: 8, weight: .bold)).foregroundColor(.white)
                                .padding(.horizontal, 4).padding(.vertical, 2)
                                .background(Color(red: 0.886, green: 0.024, blue: 0.075), in: Capsule())
                        }
                        if record.videoFilename != nil {
                            Text("LIVE").font(.system(size: 8, weight: .bold)).foregroundColor(.white)
                                .padding(.horizontal, 4).padding(.vertical, 2)
                                .background(Color.black.opacity(0.65), in: Capsule())
                        }
                        if record.rawFilename != nil {
                            Text("RAW").font(.system(size: 8, weight: .bold)).foregroundColor(.black)
                                .padding(.horizontal, 4).padding(.vertical, 2)
                                .background(Color(red: 0.96, green: 0.81, blue: 0.55), in: Capsule())
                        }
                    }
                    .padding(4)
                }
                if isEditing { selectionOverlay(isSelected: isSelected, accent: accent) }
            }
            .frame(width: geo.size.width, height: geo.size.width).clipped()
            .onAppear {
                if thumbnail == nil {
                    DispatchQueue.global(qos: .userInitiated).async {
                        let loaded = AppPhotoStore.shared.loadThumbnail(for: record)
                        DispatchQueue.main.async { self.thumbnail = loaded }
                    }
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

private func selectionOverlay(isSelected: Bool, accent: Color) -> some View {
    ZStack(alignment: .topTrailing) {
        Color.black.opacity(isSelected ? 0.35 : 0.08)
        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 20))
            .foregroundColor(isSelected ? accent : .white)
            .background(Circle().fill(isSelected ? Color.black : Color.black.opacity(0.35)))
            .padding(6)
    }
}

struct SystemPhotoDetailSheet: View {
    let item: SystemPhotoItem
    let systemLibrary: SystemPhotoLibraryManager
    let accent: Color
    let onDeleted: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var fullImage: UIImage? = nil
    @State private var requestID: PHImageRequestID = PHInvalidImageRequestID
    @State private var isDeleting: Bool = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                ZStack {
                    Color.black
                    if let image = fullImage { Image(uiImage: image).resizable().scaledToFit().padding(8) }
                    else { ProgressView().tint(accent) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let image = fullImage {
                    ShareLink(item: Image(uiImage: image), preview: SharePreview(AppEdition.current.appDisplayName, image: Image(uiImage: image))) {
                        Label("分享照片", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(accent, in: Capsule())
                    }
                }
            }
            .padding()
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("相册照片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(role: .destructive) {
                        guard !isDeleting else { return }
                        isDeleting = true
                        systemLibrary.deleteAssets([item.asset]) { ok, _ in
                            isDeleting = false
                            if ok { onDeleted(); dismiss() }
                        }
                    } label: { Image(systemName: "trash").foregroundColor(.red) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }.foregroundColor(accent)
                }
            }
            .onAppear { requestID = systemLibrary.requestFullImage(for: item.asset) { self.fullImage = $0 } }
            .onDisappear { if requestID != PHInvalidImageRequestID { systemLibrary.cancelImageRequest(requestID) } }
        }
        .preferredColorScheme(.dark)
    }
}
