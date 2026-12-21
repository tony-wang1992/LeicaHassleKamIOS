import Foundation
import Photos
import PhotosUI
import UIKit
import Combine

/// Wrapper for a `PHAsset` so it can be used cleanly in SwiftUI grids and sheets.
struct SystemPhotoItem: Identifiable, Hashable {
    let id: String
    let asset: PHAsset

    init(asset: PHAsset) {
        self.id = asset.localIdentifier
        self.asset = asset
    }

    static func == (lhs: SystemPhotoItem, rhs: SystemPhotoItem) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

/// Manages read/write browsing and deletion of system Photos library assets.
/// Never requests authorization automatically when the app is in `.inApp` storage mode.
final class SystemPhotoLibraryManager: NSObject, ObservableObject, PHPhotoLibraryChangeObserver {
    @Published var authorizationStatus: PHAuthorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @Published var items: [SystemPhotoItem] = []
    @Published var isLoading: Bool = false

    private let imageManager = PHCachingImageManager()
    private let fetchQueue = DispatchQueue(label: "com.hasslekam.systemPhotoLibrary.fetch", qos: .userInitiated)
    private var isRegisteredObserver: Bool = false

    deinit {
        if isRegisteredObserver {
            PHPhotoLibrary.shared().unregisterChangeObserver(self)
        }
    }

    private var isAuthorizedOrLimited: Bool {
        authorizationStatus == .authorized || authorizationStatus == .limited
    }

    private func registerObserverIfNeeded() {
        guard !isRegisteredObserver else { return }
        PHPhotoLibrary.shared().register(self)
        isRegisteredObserver = true
    }

    /// Checks current read/write status without triggering any permission prompt.
    func checkStatusAndLoadIfAuthorized() {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        DispatchQueue.main.async {
            self.authorizationStatus = status
        }
        guard status == .authorized || status == .limited else {
            return
        }
        registerObserverIfNeeded()
        reloadAssets()
    }

    /// Requests read/write authorization when the user opens the system album gallery.
    func requestAccessAndLoad() {
        let current = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if current == .authorized || current == .limited {
            DispatchQueue.main.async {
                self.authorizationStatus = current
            }
            registerObserverIfNeeded()
            reloadAssets()
            return
        }
        if current == .denied || current == .restricted {
            DispatchQueue.main.async {
                self.authorizationStatus = current
            }
            return
        }

        PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] status in
            DispatchQueue.main.async {
                guard let self else { return }
                self.authorizationStatus = status
                if status == .authorized || status == .limited {
                    self.registerObserverIfNeeded()
                    self.reloadAssets()
                }
            }
        }
    }

    func reloadAssets() {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else {
            DispatchQueue.main.async {
                self.authorizationStatus = status
                self.items = []
                self.isLoading = false
            }
            return
        }

        DispatchQueue.main.async {
            self.authorizationStatus = status
            self.isLoading = true
        }

        fetchQueue.async { [weak self] in
            let options = PHFetchOptions()
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            options.fetchLimit = 300
            let result = PHAsset.fetchAssets(with: .image, options: options)
            var fetched: [SystemPhotoItem] = []
            fetched.reserveCapacity(result.count)
            result.enumerateObjects { asset, _, _ in
                fetched.append(SystemPhotoItem(asset: asset))
            }
            DispatchQueue.main.async {
                self?.items = fetched
                self?.isLoading = false
            }
        }
    }

    /// Fetches the newest system album thumbnail ONLY if read/write permission is already granted.
    func fetchLatestThumbnail(
        targetSize: CGSize = CGSize(width: 160, height: 160),
        completion: @escaping (UIImage?) -> Void
    ) {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else {
            return
        }

        fetchQueue.async { [weak self] in
            guard let self else { return }
            let options = PHFetchOptions()
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            options.fetchLimit = 1
            let result = PHAsset.fetchAssets(with: .image, options: options)
            guard let asset = result.firstObject else {
                DispatchQueue.main.async { completion(nil) }
                return
            }

            let reqOptions = PHImageRequestOptions()
            reqOptions.deliveryMode = .highQualityFormat
            reqOptions.resizeMode = .fast
            reqOptions.isNetworkAccessAllowed = true
            self.imageManager.requestImage(
                for: asset,
                targetSize: targetSize,
                contentMode: .aspectFill,
                options: reqOptions
            ) { image, _ in
                DispatchQueue.main.async {
                    completion(image)
                }
            }
        }
    }

    @discardableResult
    func requestThumbnail(
        for asset: PHAsset,
        targetSize: CGSize,
        completion: @escaping (UIImage?) -> Void
    ) -> PHImageRequestID {
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        return imageManager.requestImage(
            for: asset,
            targetSize: targetSize,
            contentMode: .aspectFill,
            options: options
        ) { image, _ in
            DispatchQueue.main.async {
                completion(image)
            }
        }
    }

    @discardableResult
    func requestFullImage(
        for asset: PHAsset,
        completion: @escaping (UIImage?) -> Void
    ) -> PHImageRequestID {
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .exact
        options.isNetworkAccessAllowed = true
        return imageManager.requestImage(
            for: asset,
            targetSize: CGSize(width: 2048, height: 2048),
            contentMode: .aspectFit,
            options: options
        ) { image, _ in
            DispatchQueue.main.async {
                completion(image)
            }
        }
    }

    func cancelImageRequest(_ id: PHImageRequestID) {
        imageManager.cancelImageRequest(id)
    }

    func deleteAssets(_ assets: [PHAsset], completion: @escaping (Bool, Error?) -> Void) {
        guard !assets.isEmpty else {
            DispatchQueue.main.async { completion(false, nil) }
            return
        }
        PHPhotoLibrary.shared().performChanges({
            PHAssetChangeRequest.deleteAssets(assets as NSArray)
        }) { [weak self] success, error in
            DispatchQueue.main.async {
                if success {
                    self?.reloadAssets()
                }
                completion(success, error)
            }
        }
    }

    func presentLimitedLibraryPicker() {
        DispatchQueue.main.async {
            guard let topVC = Self.topViewController() else { return }
            PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: topVC)
        }
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
        let root = scenes.first?.windows.first(where: { $0.isKeyWindow })?.rootViewController
            ?? scenes.first?.windows.first?.rootViewController
        var current = root
        while let presented = current?.presentedViewController {
            current = presented
        }
        return current
    }

    // MARK: - PHPhotoLibraryChangeObserver

    func photoLibraryDidChange(_ changeInstance: PHChange) {
        DispatchQueue.main.async { [weak self] in
            self?.reloadAssets()
        }
    }
}
