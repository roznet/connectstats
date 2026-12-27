//  MIT License
//
//  Created on 27/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to deal
//  in the Software without restriction, including without limitation the rights
//  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//  copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in all
//  copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
//  SOFTWARE.
//

import Foundation
import Photos
import UIKit

/// What the user lets the app see of the photo library.
enum ActivityPhotoAccess {
    case notAsked, denied, limited, full

    var canRead: Bool { self == .limited || self == .full }
}

/// Where the detail store gets the photos of a period from. A protocol for the tests.
protocol ActivityPhotoSource {
    /// `nil` when the user hasn't turned photos on, or iOS doesn't allow them.
    var readableAccess: ActivityPhotoAccess? { get }
    /// Called off the main thread.
    func photos(in period: ClosedRange<Date>) -> [PhotoCandidate]
}

/// The user's photo library. Opt-in: nothing is read before the user turns on "Add photos to
/// activities" (`isEnabled`), and iOS asks for access only then. Photos are looked up each
/// time an activity opens: nothing is copied, stored or sent.
final class ActivityPhotoLibrary: ActivityPhotoSource {

    static let shared = ActivityPhotoLibrary()

    /// Not the legacy `CONFIG_SHOW_PHOTOS`: a value left there by an old version is no opt-in.
    static let configKey = "config_activity_photos"

    var access: ActivityPhotoAccess {
        ActivityPhotoLibrary.access(PHPhotoLibrary.authorizationStatus(for: .readWrite))
    }

    /// The user's choice alone, whatever iOS allows.
    var isEnabled: Bool {
        GCAppGlobal.configGetInt(ActivityPhotoLibrary.configKey, defaultValue: 0) == 1
    }

    var readableAccess: ActivityPhotoAccess? {
        guard isEnabled else { return nil }
        let access = access
        return access.canRead ? access : nil
    }

    func setEnabled(_ enabled: Bool) {
        GCAppGlobal.configSet(ActivityPhotoLibrary.configKey, intVal: enabled ? 1 : 0)
        GCAppGlobal.saveSettings()
    }

    /// Asks iOS when it hasn't been asked yet, else returns what the user chose.
    func requestAccess() async -> ActivityPhotoAccess {
        ActivityPhotoLibrary.access(await PHPhotoLibrary.requestAuthorization(for: .readWrite))
    }

    static func access(_ status: PHAuthorizationStatus) -> ActivityPhotoAccess {
        switch status {
        case .authorized: return .full
        case .limited: return .limited
        case .notDetermined: return .notAsked
        case .denied, .restricted: return .denied
        @unknown default: return .denied
        }
    }

    /// PhotoKit filters on the date but not on the location: the matcher does that.
    func photos(in period: ClosedRange<Date>) -> [PhotoCandidate] {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate <= %@",
                                        period.lowerBound as NSDate, period.upperBound as NSDate)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        var found: [PhotoCandidate] = []
        PHAsset.fetchAssets(with: .image, options: options).enumerateObjects { asset, _, _ in
            guard !asset.mediaSubtypes.contains(.photoScreenshot), let date = asset.creationDate else { return }
            found.append(PhotoCandidate(id: asset.localIdentifier, date: date, coordinate: asset.location?.coordinate))
        }
        return found
    }

    /// The image of a photo, a rough one first when that is quicker. Fetched from iCloud when
    /// the original isn't on the phone. Ends without an image when the photo is gone.
    static func images(id: String, pixelSize: CGSize, contentMode: PHImageContentMode) -> AsyncStream<UIImage> {
        AsyncStream { continuation in
            guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else {
                continuation.finish()
                return
            }
            let options = PHImageRequestOptions()
            options.deliveryMode = .opportunistic
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = true
            let request = PHImageManager.default().requestImage(for: asset, targetSize: pixelSize,
                                                                contentMode: contentMode, options: options) { image, info in
                if let image {
                    continuation.yield(image)
                }
                let isRough = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if !isRough {
                    continuation.finish()
                }
            }
            continuation.onTermination = { reason in
                if case .cancelled = reason {
                    PHImageManager.default().cancelImageRequest(request)
                }
            }
        }
    }
}
