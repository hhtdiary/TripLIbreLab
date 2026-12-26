import LabCore
import Photos
import UIKit

/// Finds and shows photos that stay in the photo library. Lab keeps only their identifiers, and only for hidden ones.
@MainActor
final class PhotoLibrary {
    enum Access { case notAsked, denied, limited, full }

    private let manager = PHImageManager.default()

    var access: Access {
        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .authorized: .full
        case .limited: .limited
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    func ask() async { _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite) }

    /// Photos taken in a time span, without screenshots.
    func photos(in span: DateInterval) -> [PhotoRef] {
        guard access == .full || access == .limited else { return [] }
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate < %@", span.start as NSDate, span.end as NSDate)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        options.includeAssetSourceTypes = [.typeUserLibrary]
        var found: [PhotoRef] = []
        PHAsset.fetchAssets(with: .image, options: options).enumerateObjects { asset, _, _ in
            guard !asset.mediaSubtypes.contains(.photoScreenshot), let taken = asset.creationDate else { return }
            let place = asset.location.map { Coordinate($0.coordinate.latitude, $0.coordinate.longitude) }
            found.append(PhotoRef(id: asset.localIdentifier, taken: taken, coordinate: place))
        }
        return found
    }

    /// Loads a picture. `large` may fetch the original from the person's own iCloud Photos; thumbnails never do.
    func image(_ id: String, side: CGFloat, large: Bool = false) async -> UIImage? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
        if let image = await request(asset, side: side, large: large, mode: .highQualityFormat) { return image }
        // The original may be only in iCloud. The small copy the device keeps is better than an empty frame.
        return await request(asset, side: side, large: false, mode: .fastFormat)
    }

    private func request(_ asset: PHAsset, side: CGFloat, large: Bool, mode: PHImageRequestOptionsDeliveryMode) async -> UIImage? {
        let options = PHImageRequestOptions()
        options.deliveryMode = mode
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = large
        let size = CGSize(width: side, height: side)
        // Both delivery modes used here call back exactly once.
        return await withCheckedContinuation { done in
            manager.requestImage(for: asset, targetSize: size, contentMode: large ? .aspectFit : .aspectFill, options: options) { image, _ in
                done.resume(returning: image)
            }
        }
    }
}
