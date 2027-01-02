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

/// What the card asks its host to do.
struct NumberCardActions {
    var openWay: (NumberWay, NumberRef) -> Void = { _, _ in }
    var openActivity: (String) -> Void = { _ in }
    /// A period, and the field it was reached from.
    var openPeriod: (StatsPeriod, String?) -> Void = { _, _ in }
}

// MARK: - Where the card is

/// The card beside the screen in a wide window, as a sheet in a narrow one and on iPhone. Decided
/// by the width of the screen with the numbers, not by the device.
enum NumberCardLayout {
    static let cardWidth: CGFloat = 300
    /// What is left for the screen is at least a phone's width.
    static let minimumWidthBeside: CGFloat = cardWidth + 375

    static func isBeside(width: CGFloat) -> Bool { width >= minimumWidthBeside }
}

extension View {
    /// Shows the card of `store` when a number is open.
    func numberCard(_ store: NumberCardStore?, actions: NumberCardActions) -> some View {
        modifier(NumberCardHost(store: store, actions: actions))
    }
}

private struct NumberCardHost: ViewModifier {
    let store: NumberCardStore?
    let actions: NumberCardActions
    @State private var width: CGFloat = 0

    private var isBeside: Bool { NumberCardLayout.isBeside(width: width) }

    func body(content: Content) -> some View {
        HStack(spacing: 0) {
            content.frame(maxWidth: .infinity)
            if isBeside, let store, let model = store.model {
                Rectangle().fill(Theme.Color.cardBorder).frame(width: 1).ignoresSafeArea()
                card(model, store: store)
                    .frame(width: NumberCardLayout.cardWidth)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .sheet(isPresented: Binding(
            get: { width > 0 && !isBeside && store?.model != nil },
            // Not when the window got wide: the card is then beside the screen
            set: { if !$0, !isBeside { store?.close() } })) {
                if let store, let model = store.model {
                    card(model, store: store)
                        // Tall enough to show the ways without scrolling
                        .presentationDetents([.fraction(0.72), .large])
                        .presentationDragIndicator(.visible)
                }
            }
        .onDisappear {
            // A sheet must not outlive its screen. Beside, the card waits for the way back.
            if !isBeside { store?.close() }
        }
    }

    private func card(_ model: NumberCardModel, store: NumberCardStore) -> some View {
        NumberCardView(model: model, onRelated: { store.open($0) }, onClose: { store.close() },
                       onWay: { way in leave(store) { actions.openWay(way, model.ref) } },
                       onActivity: { id in leave(store) { actions.openActivity(id) } },
                       onPeriod: { period in leave(store) { actions.openPeriod(period, model.ref.fieldKey) } })
    }

    /// The sheet goes before the next screen comes; the card beside the screen stays.
    private func leave(_ store: NumberCardStore, _ open: () -> Void) {
        if !isBeside { store.close() }
        open()
    }
}

// MARK: - The card

struct NumberCardView: View {
    let model: NumberCardModel
    var onRelated: (NumberRef) -> Void = { _ in }
    var onClose: () -> Void = {}
    var onWay: (NumberWay) -> Void = { _ in }
    var onActivity: (String) -> Void = { _ in }
    var onPeriod: (StatsPeriod) -> Void = { _ in }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                header
                if !model.related.isEmpty {
                    related
                }
                if let history = model.history {
                    NumberHistoryView(history: history, onActivity: onActivity, onPeriod: onPeriod)
                } else if model.isLoadingHistory {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                } else if let note = model.note {
                    Text(note)
                        .font(Theme.Font.secondary)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .accessibilityIdentifier("numberNote")
                }
                if !model.ways.isEmpty {
                    ways
                }
            }
            .padding(Theme.Spacing.l)
        }
        .background(Theme.Color.background.ignoresSafeArea())
        .accessibilityIdentifier("numberCard")
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text([model.title, model.place].compactMap { $0 }.joined(separator: " · "))
                    .font(Theme.Font.cardTitle)
                    .foregroundStyle(Theme.Color.textSecondary)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(model.value.value)
                        .font(.largeTitle.weight(.bold).monospacedDigit())
                        .foregroundStyle(Theme.Color.textPrimary)
                    if !model.value.unit.isEmpty {
                        Text(model.value.unit)
                            .font(Theme.Font.cardTitle)
                            .foregroundStyle(Theme.Color.textSecondary)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("numberValue")
            Spacer(minLength: Theme.Spacing.s)
            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.string("ui.number.close"))
            .accessibilityIdentifier("numberClose")
        }
    }

    private var related: some View {
        DetailCard {
            ForEach(model.related) { item in
                if let ref = item.ref {
                    Button { onRelated(ref) } label: { relatedRow(item) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("numberRelated-\(ref.fieldKey)")
                } else {
                    relatedRow(item)
                        .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func relatedRow(_ item: NumberCardModel.Related) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(item.label)
                .foregroundStyle(Theme.Color.textSecondary)
            Spacer(minLength: 4)
            Text(item.value.text)
                .foregroundStyle(Theme.Color.textPrimary)
            if item.ref != nil {
                NumberTapMark()
            }
        }
        .font(.subheadline.monospacedDigit())
        .frame(minHeight: 32)
        .contentShape(Rectangle())
    }

    private var ways: some View {
        DetailCard {
            ForEach(model.ways, id: \.self) { way in
                Button { onWay(way) } label: {
                    HStack {
                        Label(L10n.string("ui.number.way.\(way.id)"), systemImage: symbol(way))
                            .foregroundStyle(Theme.Color.accentInk)
                        Spacer(minLength: 4)
                        NumberTapMark()
                    }
                    .font(Theme.Font.cardTitle)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("numberWay-\(way.id)")
            }
        }
    }

    private func symbol(_ way: NumberWay) -> String {
        switch way {
        case .graph: return "chart.xyaxis.line"
        case .laps: return "flag.checkered"
        case .activities: return "list.bullet"
        case .overTime: return "calendar"
        }
    }
}

/// Says that a number can be tapped. Only on those that open a card.
struct NumberTapMark: View {
    var body: some View {
        Image(systemName: "chevron.forward")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(Theme.Color.textSecondary)
            .accessibilityHidden(true)
    }
}

/// The last activities side by side, each a button as tall as the drawing.
private struct NumberHistoryView: View {
    let history: NumberCardModel.History
    let onActivity: (String) -> Void
    let onPeriod: (StatsPeriod) -> Void

    private static let height: CGFloat = 96
    private static let dot: CGFloat = 9

    var body: some View {
        DetailCard {
            CardTitle(text: history.title)
            Text(history.top)
                .font(Theme.Font.secondary)
                .foregroundStyle(Theme.Color.textSecondary)
            HStack(spacing: 2) {
                ForEach(history.points) { point in
                    if let open = action(point) {
                        Button(action: open) { column(point) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(point.accessibilityLabel)
                            .accessibilityIdentifier("numberHistory-\(point.id)")
                    } else {
                        column(point)
                            .accessibilityElement()
                            .accessibilityLabel(point.accessibilityLabel)
                            .accessibilityIdentifier("numberHistory-\(point.id)")
                    }
                }
            }
            .frame(height: Self.height)
            if let bottom = history.bottom {
                Text(bottom)
                    .font(Theme.Font.secondary)
                    .foregroundStyle(Theme.Color.textSecondary)
            }
            HStack {
                Text(history.firstDate)
                Spacer(minLength: 4)
                Text(history.lastDate)
            }
            .font(Theme.Font.cardSubtitle)
            .foregroundStyle(Theme.Color.textSecondary)
            .accessibilityHidden(true)
        }
    }

    private func action(_ point: NumberCardModel.Point) -> (() -> Void)? {
        guard !point.isCurrent else { return nil }
        if let id = point.activityId { return { onActivity(id) } }
        return point.period.map { period in { onPeriod(period) } }
    }

    private func column(_ point: NumberCardModel.Point) -> some View {
        let color = point.isCurrent ? Theme.Color.accentInk : Theme.Color.textSecondary
        return GeometryReader { geo in
            if let position = point.position {
                if history.isTotal {
                    // A real 0 keeps a line, a missing value has nothing
                    let height = max(2, geo.size.height * position)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(color)
                        .frame(height: height)
                        .padding(.horizontal, 2)
                        .offset(y: geo.size.height - height)
                } else {
                    let size = point.isCurrent ? Self.dot + 4 : Self.dot
                    Circle()
                        .fill(color)
                        .frame(width: size, height: size)
                        .position(x: geo.size.width / 2,
                                  y: size / 2 + (geo.size.height - size) * (1 - position))
                }
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }
}

// MARK: - Lap by lap

/// One field for every lap. A row opens the lap.
struct NumberLapsScreen: View {
    let load: () -> NumberLapsModel?
    let sport: Theme.Sport
    let openLap: (Int) -> Void
    @State private var model: NumberLapsModel?

    var body: some View {
        ScrollView {
            DetailCard {
                ForEach(model?.rows ?? []) { row in
                    Button { openLap(row.id) } label: {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(row.title)
                                    .font(Theme.Font.cardTitle)
                                Spacer(minLength: 4)
                                Text(row.value?.text ?? "—")
                                    .font(Theme.Font.metricValue)
                            }
                            .foregroundStyle(Theme.Color.textPrimary)
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Theme.Color.cardBorder)
                                    if let relative = row.relative {
                                        Capsule().fill(Theme.Color.sport(sport))
                                            .frame(width: max(4, geo.size.width * relative))
                                    }
                                }
                            }
                            .frame(height: 6)
                            .accessibilityHidden(true)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                        .accessibilityElement(children: .combine)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("numberLap-\(row.id)")
                }
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.vertical, Theme.Spacing.m)
            .readableColumn()
        }
        .accessibilityIdentifier("numberLaps")
        .background(Theme.Color.background.ignoresSafeArea())
        .navigationTitle(model?.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        // Also on the way back from a lap, in case the units or the laps changed
        .onAppear { model = load() ?? model }
    }
}
