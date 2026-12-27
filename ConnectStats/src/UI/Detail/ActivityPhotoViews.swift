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

import SwiftUI

/// The photos taken during the activity, under the map. Not shown when there is none.
struct PhotosCard: View {
    let model: ActivityPhotosModel
    let source: ActivityPhotoSource
    /// `nil` when the activity has no track.
    let map: ActivityMapModel?
    /// The user shares only selected photos: let them select more.
    let onSelectMore: () -> Void
    let onOpenSystemSettings: () -> Void

    /// Grows with the text size.
    @ScaledMetric(relativeTo: .caption2) private var captionHeight: CGFloat = 22
    @State private var showsUnplaced = false
    @State private var opened: PhotoPages?

    private var visible: [ActivityPhotosModel.Photo] {
        showsUnplaced ? model.photos + model.unplaced : model.photos
    }

    var body: some View {
        DetailCard {
            HStack {
                CardTitle(text: L10n.string("ui.photos.title"), symbol: "photo.on.rectangle")
                Spacer()
                if !model.photos.isEmpty {
                    Text(model.photos.count, format: .number)
                        .font(Theme.Font.secondary)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .accessibilityHidden(true)
                }
            }
            if !model.photos.isEmpty {
                strip(model.photos)
            }
            if !model.unplaced.isEmpty {
                Button {
                    showsUnplaced.toggle()
                } label: {
                    HStack {
                        Text(String(format: L10n.string("ui.photos.unplaced"), model.unplaced.count))
                            .foregroundStyle(Theme.Color.textSecondary)
                        Spacer(minLength: Theme.Spacing.s)
                        Text(L10n.string(showsUnplaced ? "ui.photos.hide" : "ui.photos.show"))
                            .foregroundStyle(Theme.Color.accentInk)
                    }
                    .font(Theme.Font.secondary)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("photosUnplaced")
                if showsUnplaced {
                    strip(model.unplaced)
                }
            }
            if model.isLimited {
                Text(L10n.string("ui.photos.limited"))
                    .font(Theme.Font.secondary)
                    .foregroundStyle(Theme.Color.textSecondary)
                HStack(spacing: Theme.Spacing.l) {
                    Button(L10n.string("ui.photos.limited.select"), action: onSelectMore)
                    Button(L10n.string("ui.photos.settings"), action: onOpenSystemSettings)
                }
                .font(Theme.Font.chip)
                .foregroundStyle(Theme.Color.accentInk)
                .buttonStyle(.plain)
                .frame(minHeight: 44)
            }
        }
        .accessibilityIdentifier("detailPhotos")
        .fullScreenCover(item: $opened) { pages in
            PhotoViewer(pages: pages, map: map ?? .empty(activityId: model.activityId), source: source)
        }
    }

    private func strip(_ photos: [ActivityPhotosModel.Photo]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: Theme.Spacing.s) {
                ForEach(photos) { photo in
                    Button {
                        opened = PhotoPages(photos: visible, selection: photo.id)
                    } label: {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            LibraryPhoto(id: photo.id, source: source, size: CGSize(width: 104, height: 104))
                                .frame(width: 104, height: 104)
                                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.pill, style: .continuous))
                            Text(photo.caption)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(Theme.Color.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .frame(width: 104, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(String(format: L10n.string("ui.photos.photo"), photo.caption))
                    .accessibilityIdentifier("photo-\(photo.id)")
                }
            }
        }
        .frame(height: 104 + captionHeight)
    }
}

/// The thumbnail of a photo, drawn once its source has it.
struct LibraryPhoto: View {
    let id: String
    let source: ActivityPhotoSource
    /// In points.
    let size: CGSize
    /// `false` puts off reading the image.
    var isNeeded = true

    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Theme.Color.cardBorder
                if failed {
                    Image(systemName: "photo")
                        .foregroundStyle(Theme.Color.textSecondary)
                } else {
                    ProgressView()
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .task(id: isNeeded ? id : nil) {
            guard isNeeded else { return }
            let pixels = CGSize(width: size.width * displayScale, height: size.height * displayScale)
            for await next in source.images(id: id, pixelSize: pixels, contentMode: .aspectFill) {
                image = next
            }
            failed = image == nil && !Task.isCancelled
        }
    }
}

/// A photo, or a group of them, on the full map.
struct PhotoMarker: View {
    /// In points: two markers are never drawn closer than that.
    static let size: CGFloat = 40

    let group: PhotoMapGroup
    let source: ActivityPhotoSource
    /// `false` while it is far from what the map shows.
    let isNeeded: Bool

    var body: some View {
        LibraryPhoto(id: group.id, source: source, size: CGSize(width: Self.size, height: Self.size), isNeeded: isNeeded)
            .clipShape(Circle())
            .overlay(Circle().stroke(Theme.Color.card, lineWidth: 3))
            .shadow(radius: 2)
            .overlay(alignment: .topTrailing) {
                if group.photos.count > 1 {
                    Text(group.photos.count, format: .number)
                        .font(Theme.Font.pill)
                        .foregroundStyle(Theme.Color.onAccent)
                        .padding(5)
                        .background(Circle().fill(Theme.Color.accent))
                        .offset(x: 6, y: -6)
                }
            }
            .contentShape(Circle())
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(label)
            .accessibilityIdentifier("mapPhoto-\(group.id)")
    }

    private var label: String {
        group.photos.count > 1
            ? String(format: L10n.string("ui.photos.group"), group.photos.count)
            : String(format: L10n.string("ui.photos.photo"), group.photos[0].caption)
    }
}

/// Where the photo of the photo page was taken. Hollow and dashed when it is only an estimate.
struct PhotoPlaceMarker: View {
    let isEstimated: Bool

    var body: some View {
        Image(systemName: "camera.fill")
            .font(Theme.Font.pill)
            .foregroundStyle(isEstimated ? Theme.Color.textPrimary : Theme.Color.onAccent)
            .frame(width: 28, height: 28)
            .background(Circle().fill(isEstimated ? Theme.Color.card : Theme.Color.accent))
            .overlay(Circle().strokeBorder(Theme.Color.textPrimary,
                                           style: StrokeStyle(lineWidth: isEstimated ? 2 : 0, dash: [4, 3])))
            .shadow(radius: 2)
            .accessibilityHidden(true)
    }
}
