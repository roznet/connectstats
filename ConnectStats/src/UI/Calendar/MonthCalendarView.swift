//  MIT License
//
//  Created on 04/12/2026 for ConnectStats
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

/// The native month view (`UICalendarView`, `designs/ui-modernization.md` §4.7) with one
/// dot per activity in its sport colour, hosted for SwiftUI. All the logic is in
/// `DayMarkersBuilder` and `CalendarStore`; this only draws and reports taps and paging.
struct MonthCalendarView: UIViewRepresentable {
    let calendar: Calendar
    let selectedDay: Date
    let visibleMonth: Date
    let markers: [DateComponents: DayMarkers]
    let markersGeneration: Int
    let onSelect: (Date) -> Void
    let onMonthChange: (Date) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> UICalendarView {
        let view = UICalendarView()
        view.calendar = calendar
        view.locale = .autoupdatingCurrent
        view.tintColor = Theme.uiColor(.accentInk)
        view.wantsDateDecorations = true
        view.delegate = context.coordinator
        let selection = UICalendarSelectionSingleDate(delegate: context.coordinator)
        selection.selectedDate = dayComponents(selectedDay)
        view.selectionBehavior = selection
        view.visibleDateComponents = monthComponents(visibleMonth)
        context.coordinator.shownMarkers = markers
        context.coordinator.shownGeneration = markersGeneration
        return view
    }

    func updateUIView(_ view: UICalendarView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        if view.calendar.firstWeekday != calendar.firstWeekday || view.calendar.timeZone != calendar.timeZone {
            view.calendar = calendar
        }
        if let selection = view.selectionBehavior as? UICalendarSelectionSingleDate {
            let wanted = dayComponents(selectedDay)
            if selection.selectedDate.map(Coordinator.key) != Coordinator.key(wanted) {
                selection.setSelected(wanted, animated: false)
            }
        }
        let wantedMonth = monthComponents(visibleMonth)
        if view.visibleDateComponents.year != wantedMonth.year || view.visibleDateComponents.month != wantedMonth.month {
            view.setVisibleDateComponents(wantedMonth, animated: true)
        }
        if coordinator.shownGeneration != markersGeneration {
            // Only the days whose dots changed, old and new.
            let changed = Set(coordinator.shownMarkers.keys).union(markers.keys).filter {
                coordinator.shownMarkers[$0] != markers[$0]
            }
            coordinator.shownMarkers = markers
            coordinator.shownGeneration = markersGeneration
            if !changed.isEmpty {
                view.reloadDecorations(forDateComponents: changed.map { components($0) }, animated: false)
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UICalendarView, context: Context) -> CGSize? {
        let width = proposal.width ?? uiView.bounds.width
        guard width > 0, width.isFinite else { return nil }
        let size = uiView.systemLayoutSizeFitting(CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
                                                  withHorizontalFittingPriority: .required,
                                                  verticalFittingPriority: .fittingSizeLevel)
        return CGSize(width: width, height: size.height)
    }

    private func dayComponents(_ date: Date) -> DateComponents {
        components(calendar.dateComponents([.year, .month, .day], from: date))
    }

    private func monthComponents(_ date: Date) -> DateComponents {
        var rv = calendar.dateComponents([.year, .month], from: date)
        rv.calendar = calendar
        return rv
    }

    /// Our keys carry no calendar; the view wants one to resolve them.
    private func components(_ key: DateComponents) -> DateComponents {
        var rv = key
        rv.calendar = calendar
        return rv
    }

    @MainActor
    final class Coordinator: NSObject, UICalendarViewDelegate, UICalendarSelectionSingleDateDelegate {
        var parent: MonthCalendarView
        var shownMarkers: [DateComponents: DayMarkers] = [:]
        var shownGeneration = -1

        init(parent: MonthCalendarView) {
            self.parent = parent
        }

        /// Year, month and day only: the view's components also carry calendar and era.
        static func key(_ components: DateComponents) -> DateComponents {
            DateComponents(year: components.year, month: components.month, day: components.day)
        }

        func calendarView(_ calendarView: UICalendarView, decorationFor dateComponents: DateComponents) -> UICalendarView.Decoration? {
            guard let day = shownMarkers[Coordinator.key(dateComponents)], let first = day.dots.first else {
                return nil
            }
            if day.dots.count == 1 && !day.hasOverflow {
                return .default(color: Theme.uiColor(first.colorToken), size: .medium)
            }
            let dots = day.dots
            let overflow = day.hasOverflow
            return .customView {
                DayDotsView.make(dots: dots, overflow: overflow)
            }
        }

        func calendarView(_ calendarView: UICalendarView, didChangeVisibleDateComponentsFrom previousDateComponents: DateComponents) {
            var month = calendarView.visibleDateComponents
            month.day = 15
            if let date = parent.calendar.date(from: Coordinator.key(month)) {
                parent.onMonthChange(date)
            }
        }

        func dateSelection(_ selection: UICalendarSelectionSingleDate, didSelectDate dateComponents: DateComponents?) {
            guard let dateComponents, let date = parent.calendar.date(from: Coordinator.key(dateComponents)) else {
                return
            }
            parent.onSelect(date)
        }
    }
}

/// Up to `DayMarkersBuilder.maxDots` dots in a row, then a "+".
///
/// `UICalendarView` lays a custom decoration out from its frame and intrinsic size, not
/// from Auto Layout: a constraint-sized `UIStackView` came out zero-sized, so days with
/// more than one activity showed nothing. This view sizes itself and draws its dots.
final class DayDotsView: UIView {
    static let dotSize: CGFloat = 6
    static let spacing: CGFloat = 2
    static let plusFont = UIFont.systemFont(ofSize: 9, weight: .bold)

    private let dots: [Theme.Sport]
    private let overflow: Bool

    @MainActor
    static func make(dots: [Theme.Sport], overflow: Bool) -> UIView {
        DayDotsView(dots: dots, overflow: overflow)
    }

    init(dots: [Theme.Sport], overflow: Bool) {
        self.dots = dots
        self.overflow = overflow
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        isAccessibilityElement = false
        frame = CGRect(origin: .zero, size: intrinsicContentSize)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    private static var plusSize: CGSize {
        ("+" as NSString).size(withAttributes: [.font: plusFont])
    }

    override var intrinsicContentSize: CGSize {
        let n = CGFloat(dots.count)
        var width = n * Self.dotSize + max(n - 1, 0) * Self.spacing
        var height = Self.dotSize
        if overflow {
            let plus = Self.plusSize
            width += Self.spacing + ceil(plus.width)
            height = max(height, ceil(plus.height))
        }
        return CGSize(width: width, height: height)
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        intrinsicContentSize
    }

    override func draw(_ rect: CGRect) {
        let size = intrinsicContentSize
        var x = (bounds.width - size.width) / 2
        let y = (bounds.height - Self.dotSize) / 2
        for sport in dots {
            Theme.uiColor(sport.colorToken).setFill()
            UIBezierPath(ovalIn: CGRect(x: x, y: y, width: Self.dotSize, height: Self.dotSize)).fill()
            x += Self.dotSize + Self.spacing
        }
        if overflow {
            let plus = Self.plusSize
            ("+" as NSString).draw(at: CGPoint(x: x, y: (bounds.height - plus.height) / 2),
                                   withAttributes: [.font: Self.plusFont, .foregroundColor: Theme.uiColor(.textSecondary)])
        }
    }
}
