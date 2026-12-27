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
import ImageIO
import Observation
import UniformTypeIdentifiers

enum PhotoShareError: Error {
    /// Gone from the library, or not fetched from iCloud.
    case unavailable
    case unreadable
}

/// The file a photo is shared as: without the location it was taken at, as a photo of the start
/// is often taken at home. Removing it doesn't touch the picture when the format allows it.
enum PhotoShareFile {
    static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SharedPhotos", isDirectory: true)

    /// Writes the photo to a temporary file, in place of any earlier one. Call it off main.
    static func write(_ original: PhotoOriginal) throws -> URL {
        let photo = try withoutLocation(original.data)
        removeAll()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Edited in Photos, a HEIC can come as a JPEG: the extension is the one of the bytes
        let name = ((original.name as NSString).lastPathComponent as NSString).deletingPathExtension
        let url = folder.appendingPathComponent(name.isEmpty ? "Photo" : name)
            .appendingPathExtension(photo.type.preferredFilenameExtension ?? "jpg")
        try photo.data.write(to: url, options: .atomic)
        return url
    }

    /// At launch and before the next photo, not when the share sheet closes: the app that got the
    /// file may still be reading it.
    static func removeAll() {
        try? FileManager.default.removeItem(at: folder)
    }

    /// The photo without its location. Never returns one that still has it.
    static func withoutLocation(_ data: Data) throws -> (data: Data, type: UTType) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
              let identifier = CGImageSourceGetType(source), let type = UTType(identifier as String) else {
            throw PhotoShareError.unreadable
        }
        guard hasLocation(source) else { return (data, type) }
        // Copies the encoded picture as it is, only the metadata changes
        let copy = NSMutableData()
        // Given back its own metadata: excluding the GPS alone loses the orientation of a JPEG, and
        // leaves the GPS in a HEIC
        var options: [CFString: Any] = [kCGImageMetadataShouldExcludeGPS: true]
        options[kCGImageDestinationMetadata] = CGImageSourceCopyMetadataAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), nil)
        if let destination = CGImageDestinationCreateWithData(copy as CFMutableData, identifier, CGImageSourceGetCount(source), nil),
           CGImageDestinationCopyImageSource(destination, source, options as CFDictionary, nil),
           let check = CGImageSourceCreateWithData(copy as CFData, nil), CGImageSourceGetCount(check) > 0, !hasLocation(check) {
            return (copy as Data, type)
        }
        return (try jpeg(source), .jpeg)
    }

    /// For the formats whose metadata can't be rewritten (raw): a new JPEG that has none.
    private static func jpeg(_ source: CGImageSource) throws -> Data {
        let index = CGImageSourceGetPrimaryImageIndex(source)
        let data = NSMutableData()
        guard let image = CGImageSourceCreateImageAtIndex(source, index, nil),
              let destination = CGImageDestinationCreateWithData(data as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw PhotoShareError.unreadable
        }
        var options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.95]
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        options[kCGImagePropertyOrientation] = properties?[kCGImagePropertyOrientation]
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw PhotoShareError.unreadable }
        return data as Data
    }

    /// In the EXIF or in the XMP of any image of the file.
    static func hasLocation(_ source: CGImageSource) -> Bool {
        (0..<CGImageSourceGetCount(source)).contains { index in
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gps = properties?[kCGImagePropertyGPSDictionary] as? [CFString: Any] ?? [:]
            if gps.keys.contains(where: { $0 != kCGImagePropertyGPSVersion }) {
                return true
            }
            guard let metadata = CGImageSourceCopyMetadataAtIndex(source, index, nil) else { return false }
            return [kCGImagePropertyGPSLatitude, kCGImagePropertyGPSLongitude].contains { key in
                CGImageMetadataCopyTagMatchingImageProperty(metadata, kCGImagePropertyGPSDictionary, key) != nil
            }
        }
    }
}

/// Sharing one photo from the photo page: fetch, write the file, show the sheet.
@MainActor
@Observable
final class PhotoShare {
    struct File: Identifiable {
        let url: URL
        var id: URL { url }
    }

    /// 0 to 1 while the photo is being fetched, else `nil`.
    private(set) var progress: Double?
    /// Ready to be shared: shows the sheet.
    var file: File?
    var failed = false
    @ObservationIgnored private var task: Task<Void, Never>?

    func start(id: String, source: ActivityPhotoSource) {
        guard task == nil else { return }
        progress = 0
        task = Task {
            do {
                let url = try await prepare(id: id, source: source)
                if Task.isCancelled {
                    PhotoShareFile.removeAll()
                } else {
                    file = File(url: url)
                }
            } catch {
                failed = !Task.isCancelled
            }
            progress = nil
            task = nil
        }
    }

    func cancel() {
        task?.cancel()
    }

    private func prepare(id: String, source: ActivityPhotoSource) async throws -> URL {
        var original: PhotoOriginal?
        for try await step in source.original(id: id) {
            switch step {
            case .progress(let value): progress = value
            case .done(let photo): original = photo
            }
        }
        try Task.checkCancellation()
        guard let original else { throw PhotoShareError.unavailable }
        return try await Task.detached(priority: .userInitiated) { try PhotoShareFile.write(original) }.value
    }
}
