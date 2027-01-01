//  MIT License
//
//  Created on 01/01/2027 for ConnectStats
//
//  Copyright (c) 2027 Brice Rosenzweig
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

/// Keeps phone-width screens readable in a wide window (iPad), without a check on the device.
enum ReadableWidth {
    static let maximum: CGFloat = 800

    /// The margin each side that leaves `maximum`. nil (the system's own) when there is no extra room.
    static func margin(for width: CGFloat) -> CGFloat? {
        width > maximum ? (width - maximum) / 2 : nil
    }
}

extension View {
    /// The content of a `ScrollView`: centred, no wider than `ReadableWidth.maximum`. Inside the
    /// scroll view, so the sides still scroll.
    func readableColumn() -> some View {
        frame(maxWidth: ReadableWidth.maximum)
            .frame(maxWidth: .infinity)
    }

    /// The same for a `Form` or a `List`, which lay out their own content. Not for a screen with a
    /// horizontal scroll view inside: it could take the margins too.
    func readableMargins() -> some View {
        modifier(ReadableMargins())
    }
}

private struct ReadableMargins: ViewModifier {
    @State private var margin: CGFloat?

    func body(content: Content) -> some View {
        content
            .contentMargins(.horizontal, margin, for: .scrollContent)
            .onGeometryChange(for: CGFloat?.self) { ReadableWidth.margin(for: $0.size.width) } action: { margin = $0 }
    }
}
