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
import Photos

/// The photos taken during the activity, under the map. Not shown when there is none.
struct PhotosCard: View {
    let model: ActivityPhotosModel
    /// The user shares only selected photos: let them select more.
    let onSelectMore: () -> Void
    let onOpenSystemSettings: () -> Void

    /// Grows with the text size.
    @ScaledMetric(relativeTo: .caption2) private var captionHeight: CGFloat = 22
    @State private var showsUnplaced = false
    @State private var opened: ActivityPhotosModel.Photo?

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
        .fullScreenCover(item: $opened) { photo in
            PhotoViewer(photos: visible, selection: photo.id)
        }
    }

    private func strip(_ photos: [ActivityPhotosModel.Photo]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: Theme.Spacing.s) {
                ForEach(photos) { photo in
                    Button {
                        opened = photo
                    } label: {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            LibraryPhoto(id: photo.id, size: CGSize(width: 104, height: 104), fills: true)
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
                }
            }
        }
        .frame(height: 104 + captionHeight)
    }
}

/// A photo of the library, drawn once PhotoKit has it.
private struct LibraryPhoto: View {
    let id: String
    /// In points.
    let size: CGSize
    let fills: Bool

    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: fills ? .fill : .fit)
            } else {
                if fills {
                    Theme.Color.cardBorder
                }
                if failed {
                    Image(systemName: "photo")
                        .foregroundStyle(Theme.Color.textSecondary)
                } else {
                    ProgressView()
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .task(id: id) {
            let pixels = CGSize(width: size.width * displayScale, height: size.height * displayScale)
            for await next in ActivityPhotoLibrary.images(id: id, pixelSize: pixels,
                                                          contentMode: fills ? .aspectFill : .aspectFit) {
                image = next
            }
            failed = image == nil && !Task.isCancelled
        }
    }
}

/// Full screen, one photo per page.
private struct PhotoViewer: View {
    let photos: [ActivityPhotosModel.Photo]
    @State var selection: String

    @Environment(\.dismiss) private var dismiss

    private var caption: String {
        photos.first { $0.id == selection }?.caption ?? ""
    }

    var body: some View {
        GeometryReader { geometry in
            TabView(selection: $selection) {
                ForEach(photos) { photo in
                    LibraryPhoto(id: photo.id, size: geometry.size, fills: false)
                        .accessibilityLabel(String(format: L10n.string("ui.photos.photo"), photo.caption))
                        .tag(photo.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .overlay(alignment: .topTrailing) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .black.opacity(0.6))
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(L10n.string("ui.photos.close"))
            .padding(Theme.Spacing.m)
        }
        .overlay(alignment: .bottom) {
            Text(caption)
                .font(Theme.Font.secondary)
                .foregroundStyle(.white)
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.vertical, Theme.Spacing.s)
                .background(Capsule().fill(.black.opacity(0.6)))
                .padding(Theme.Spacing.l)
        }
        .background(Color.black.ignoresSafeArea())
    }
}
