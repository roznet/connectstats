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
import UIKit

/// The photos to page through, and the one to open at.
struct PhotoPages: Identifiable {
    let photos: [ActivityPhotosModel.Photo]
    let selection: String
    var id: String { selection }
}

/// Full screen, one photo per page: zoom, where it was taken, share.
struct PhotoViewer: View {
    /// As they were when it opened: a photo deleted since says that it is gone.
    let photos: [ActivityPhotosModel.Photo]
    /// The activity's map, drawn without a track when it has none.
    let map: ActivityMapModel
    let source: ActivityPhotoSource

    @State private var selection: String
    @State private var isZoomed = false
    @State private var share = PhotoShare()
    @Environment(\.dismiss) private var dismiss

    init(pages: PhotoPages, map: ActivityMapModel, source: ActivityPhotoSource) {
        photos = pages.photos
        self.map = map
        self.source = source
        _selection = State(initialValue: pages.selection)
    }

    private var photo: ActivityPhotosModel.Photo? {
        photos.first { $0.id == selection }
    }

    /// Decided for all the pages, so that the photo doesn't jump between two of them.
    private var hasPlaces: Bool {
        photos.contains { $0.position != nil }
    }

    var body: some View {
        GeometryReader { geometry in
            let isWide = geometry.size.width > geometry.size.height
            let layout = isWide ? AnyLayout(HStackLayout(spacing: Theme.Spacing.s)) : AnyLayout(VStackLayout(spacing: Theme.Spacing.s))
            layout {
                pages(screen: geometry.size)
                    .overlay(alignment: .topTrailing) { buttons }
                    .overlay(alignment: .bottom) { caption }
                if hasPlaces && !isZoomed {
                    PhotoPlace(position: photo?.position, map: map)
                        .frame(width: isWide ? geometry.size.width * 0.4 : nil,
                               height: isWide ? nil : geometry.size.height * 0.33)
                }
            }
        }
        .background(Color.black.ignoresSafeArea())
        .overlay { fetching }
        .onChange(of: selection) { isZoomed = false }
        .sheet(item: $share.file) { file in
            ShareSheet(url: file.url) { share.file = nil }
                .ignoresSafeArea()
                .presentationDetents([.medium, .large])
        }
        .alert(L10n.string("ui.photos.share.failed.title"), isPresented: $share.failed) {
            Button(L10n.string("OK"), role: .cancel) {}
        } message: {
            Text(L10n.string("ui.photos.share.failed.message"))
        }
        .onDisappear { share.cancel() }
    }

    private func pages(screen: CGSize) -> some View {
        TabView(selection: $selection) {
            ForEach(photos) { photo in
                ZoomablePhoto(photo: photo, source: source, screen: screen,
                              isCurrent: photo.id == selection, isZoomed: $isZoomed)
                    .tag(photo.id)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
    }

    private var buttons: some View {
        HStack(spacing: Theme.Spacing.s) {
            Button {
                share.start(id: selection, source: source)
            } label: {
                symbol("square.and.arrow.up.circle.fill")
            }
            .accessibilityLabel(L10n.string("ui.photos.share"))
            .accessibilityIdentifier("photoShare")
            Button {
                dismiss()
            } label: {
                symbol("xmark.circle.fill")
            }
            .accessibilityLabel(L10n.string("ui.photos.close"))
            .accessibilityIdentifier("photoClose")
        }
        .padding(Theme.Spacing.m)
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.title)
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, .black.opacity(0.6))
            .frame(width: 44, height: 44)
    }

    private var caption: some View {
        Text(photo?.caption ?? "")
            .font(Theme.Font.secondary)
            .foregroundStyle(.white)
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, Theme.Spacing.s)
            .background(Capsule().fill(.black.opacity(0.6)))
            .padding(Theme.Spacing.l)
            .allowsHitTesting(false)
    }

    @ViewBuilder
    private var fetching: some View {
        if let progress = share.progress {
            ZStack {
                // Nothing behind it can be tapped meanwhile
                Color.black.opacity(0.4).ignoresSafeArea()
                VStack(spacing: Theme.Spacing.m) {
                    ProgressView(value: min(1, max(0, progress))) {
                        Text(L10n.string("ui.photos.share.fetching"))
                            .font(Theme.Font.secondary)
                    }
                    Button(L10n.string("Cancel")) { share.cancel() }
                        .font(Theme.Font.chip)
                        .foregroundStyle(Theme.Color.accentInk)
                        .frame(minHeight: 44)
                }
                .foregroundStyle(Theme.Color.textPrimary)
                .padding(Theme.Spacing.l)
                .frame(maxWidth: 280)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.card).fill(Theme.Color.card))
            }
        }
    }
}

/// Where the photo was taken. One map for all the pages: only its marker changes.
private struct PhotoPlace: View {
    let position: PhotoPosition?
    let map: ActivityMapModel

    var body: some View {
        VStack(spacing: Theme.Spacing.xs) {
            if let position {
                ActivityMaps.provider.view(for: map,
                                           options: ActivityMapOptions(interactive: true, showCompare: false),
                                           overlay: ActivityMapOverlay(place: position), onTap: nil)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                    .accessibilityIdentifier("photoMap")
            } else {
                Color.clear
            }
            Text(note)
                .font(Theme.Font.secondary)
                .foregroundStyle(.white.opacity(0.8))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("photoPlaceNote")
        }
        .padding(.horizontal, Theme.Spacing.m)
    }

    private var note: String {
        switch position?.source {
        case .recorded: return L10n.string("ui.photos.place.recorded")
        case .estimated: return L10n.string("ui.photos.place.estimated")
        case nil: return L10n.string("ui.photos.place.none")
        }
    }
}

/// One page.
private struct ZoomablePhoto: View {
    let photo: ActivityPhotosModel.Photo
    let source: ActivityPhotoSource
    /// In points.
    let screen: CGSize
    let isCurrent: Bool
    @Binding var isZoomed: Bool

    /// Longest side asked for when zoomed in, in pixels: 50 MB once decoded.
    private static let largePixels: CGFloat = 4_096

    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?
    /// Only while zoomed in: too big to keep one per page.
    @State private var large: UIImage?
    @State private var isGone = false

    var body: some View {
        ZStack {
            if let shown = large ?? image {
                ZoomingImage(image: shown, label: String(format: L10n.string("ui.photos.photo"), photo.caption),
                             isCurrent: isCurrent) { isZoomed = $0 }
            } else if isGone {
                VStack(spacing: Theme.Spacing.s) {
                    Image(systemName: "photo")
                        .font(.title)
                    Text(L10n.string("ui.photos.gone"))
                        .font(Theme.Font.secondary)
                }
                .foregroundStyle(.white.opacity(0.8))
            } else {
                ProgressView()
                    .tint(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Again when the phone turns: a photo can be bigger the other way
        .task(id: screen) {
            let pixels = CGSize(width: screen.width * displayScale, height: screen.height * displayScale)
            for await next in source.images(id: photo.id, pixelSize: pixels, contentMode: .aspectFit)
            // Never a rougher one than the one on screen
            where next.size.width * next.scale >= (image.map { $0.size.width * $0.scale } ?? 0) {
                image = next
            }
            isGone = image == nil && !Task.isCancelled
        }
        .task(id: isCurrent && isZoomed) {
            guard isCurrent && isZoomed else {
                large = nil
                return
            }
            let pixels = CGSize(width: Self.largePixels, height: Self.largePixels)
            for await next in source.images(id: photo.id, pixelSize: pixels, contentMode: .aspectFit)
            // The rough one that comes first can be worse than the one on screen
            where next.size.width * next.scale > (image.map { $0.size.width * $0.scale } ?? 0) {
                large = next
            }
        }
    }
}

/// Pinch, double tap and pan. A scroll view rather than SwiftUI gestures: at its smallest it has
/// nothing to scroll, so a swipe goes to the pages around it.
private struct ZoomingImage: UIViewRepresentable {
    let image: UIImage
    let label: String
    let isCurrent: Bool
    let onZoom: (Bool) -> Void

    func makeUIView(context: Context) -> ZoomingImageView {
        ZoomingImageView()
    }

    func updateUIView(_ view: ZoomingImageView, context: Context) {
        view.onZoom = onZoom
        view.show(image, label: label)
        if !isCurrent {
            view.reset()
        }
    }
}

final class ZoomingImageView: UIScrollView, UIScrollViewDelegate {
    private static let doubleTapZoom: CGFloat = 2.5

    /// Told at the end of a pinch or double tap.
    var onZoom: ((Bool) -> Void)?
    private let imageView = UIImageView()
    /// The bounds the image was last fitted in.
    private var fittedIn: CGSize = .zero
    /// What `onZoom` was last told.
    private var isZoomed = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        maximumZoomScale = 6
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        decelerationRate = .fast
        imageView.isAccessibilityElement = true
        imageView.accessibilityTraits = .image
        imageView.accessibilityIdentifier = "photoImage"
        addSubview(imageView)
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(doubleTapped(_:)))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// A sharper image of the same photo keeps the zoom.
    func show(_ image: UIImage, label: String) {
        imageView.accessibilityLabel = label
        guard image !== imageView.image else { return }
        let old = imageView.image?.size
        imageView.image = image
        if let old, old.height > 0, image.size.height > 0,
           abs(old.width / old.height - image.size.width / image.size.height) < 0.02 {
            return
        }
        fittedIn = .zero
        setNeedsLayout()
    }

    func reset() {
        isZoomed = false
        if zoomScale != 1 {
            zoomScale = 1
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != fittedIn {
            fit()
        }
        center()
    }

    /// Fits the image in the bounds. When these change while zoomed (the map goes away, the phone
    /// turns), the image keeps its size on screen and what is in the middle stays there.
    private func fit() {
        guard let size = imageView.image?.size, size.width > 0, size.height > 0, bounds.width > 0, bounds.height > 0 else { return }
        let shown = imageView.frame
        let keepsZoom = fittedIn != .zero && zoomScale > 1 && shown.width > 0 && shown.height > 0
        let middle = keepsZoom ? CGPoint(x: (contentOffset.x + fittedIn.width / 2 - shown.minX) / shown.width,
                                         y: (contentOffset.y + fittedIn.height / 2 - shown.minY) / shown.height) : .zero
        fittedIn = bounds.size
        let scale = min(bounds.width / size.width, bounds.height / size.height)
        let fitted = CGSize(width: size.width * scale, height: size.height * scale)
        zoomScale = 1
        imageView.frame = CGRect(origin: .zero, size: fitted)
        contentSize = fitted
        guard keepsZoom else { return }
        zoomScale = min(maximumZoomScale, max(1, shown.width / fitted.width))
        contentOffset = CGPoint(x: min(max(0, middle.x * contentSize.width - bounds.width / 2), max(0, contentSize.width - bounds.width)),
                                y: min(max(0, middle.y * contentSize.height - bounds.height / 2), max(0, contentSize.height - bounds.height)))
    }

    /// In the middle while it is smaller than the screen.
    private func center() {
        imageView.center = CGPoint(x: max(contentSize.width, bounds.width) / 2, y: max(contentSize.height, bounds.height) / 2)
    }

    @objc private func doubleTapped(_ recognizer: UITapGestureRecognizer) {
        let zoomsIn = !isZoomed
        let point = recognizer.location(in: imageView)
        UIView.animate(withDuration: 0.3) {
            if zoomsIn {
                let size = CGSize(width: self.bounds.width / Self.doubleTapZoom, height: self.bounds.height / Self.doubleTapZoom)
                self.zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2,
                                     width: size.width, height: size.height), animated: false)
            } else {
                self.zoomScale = 1
            }
            self.center()
        } completion: { _ in
            self.tell(zoomsIn)
        }
    }

    private func tell(_ zoomed: Bool) {
        isZoomed = zoomed
        onZoom?(zoomed)
    }

    // MARK: - UIScrollViewDelegate

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

    func scrollViewDidZoom(_ scrollView: UIScrollView) { center() }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        tell(scale > 1.01)
    }
}

/// The iOS share sheet. Not `ShareLink`: "Save Image" has to be left out, as the photo is already
/// in the library and saving needs a permission the app doesn't ask for.
private struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    let onDone: () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        sheet.excludedActivityTypes = [.saveToCameraRoll]
        sheet.completionWithItemsHandler = { activity, completed, _, _ in
            // Backing out of one app leaves the sheet up, to pick another
            if completed || activity == nil {
                onDone()
            }
        }
        return sheet
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
