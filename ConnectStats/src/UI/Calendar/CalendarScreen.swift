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
import RZUtils

/// What the calendar screen asks its host to do.
struct CalendarActions {
    var openActivity: (String) -> Void = { _ in }
    /// Garmin's health data of a date
    var openDay: (String) -> Void = { _ in }
    /// The activity list on the week or month of a stats card.
    var filterList: (CalendarStatsRow.Kind, Date) -> Void = { _, _ in }
}

/// The modern calendar (`designs/ui-modernization.md` §4.7, §5.4): month view on top, the
/// selected day's activities or stats below.
struct CalendarScreen: View {
    @Bindable var store: CalendarStore
    let actions: CalendarActions

    var body: some View {
        List {
            MonthCalendarView(calendar: store.calendar,
                              selectedDay: store.selectedDay,
                              visibleMonth: store.visibleMonth,
                              markers: store.markers,
                              markersGeneration: store.markersGeneration,
                              onSelect: { store.select(day: $0) },
                              onMonthChange: { store.showMonth(containing: $0) })
                // Wider than a phone (iPad), UICalendarView shows the
                // neighbouring months beside this one: keep it phone width, centred.
                .frame(maxWidth: Self.maxMonthWidth)
                .frame(maxWidth: .infinity)
                .listRowInsets(EdgeInsets(top: 0, leading: Theme.Spacing.s, bottom: 0, trailing: Theme.Spacing.s))
                .listRowBackground(Theme.Color.card)
                .listRowSeparator(.hidden)

            controls
                .listRowInsets(rowInsets)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

            switch store.segment {
            case .activities: activities
            case .stats: stats
            }
        }
        .accessibilityIdentifier("calendarScreen")
        .listStyle(.plain)
        .readableMargins()
        .scrollContentBackground(.hidden)
        .background(Theme.Color.background)
    }

    /// Widest month view: a large phone. Wider (500 tried), it already shows the edges of the
    /// next and previous months.
    static let maxMonthWidth: CGFloat = 420

    private var rowInsets: EdgeInsets {
        EdgeInsets(top: Theme.Spacing.s, leading: Theme.Spacing.l, bottom: Theme.Spacing.s, trailing: Theme.Spacing.l)
    }

    private var controls: some View {
        HStack(spacing: Theme.Spacing.m) {
            Picker(L10n.string("ui.calendar.show"), selection: $store.segment) {
                Text(L10n.string("ui.calendar.segment.activities")).tag(CalendarStore.Segment.activities)
                Text(L10n.string("ui.calendar.segment.stats")).tag(CalendarStore.Segment.stats)
            }
            .pickerStyle(.segmented)
            Menu {
                Picker(L10n.string("ui.stats.type"), selection: Binding(get: { store.typeKey },
                                                                        set: { store.selectType($0) })) {
                    ForEach(store.typeChoices) { choice in
                        Text(choice.name).tag(choice.key)
                    }
                }
            } label: {
                Label(store.typeChoices.first { $0.key == store.typeKey }?.name ?? store.typeKey,
                      systemImage: "line.3.horizontal.decrease.circle")
                    .font(Theme.Font.chip)
                    .lineLimit(1)
            }
            .tint(Theme.Color.accentInk)
            .fixedSize()
        }
    }

    // MARK: - Activities

    @ViewBuilder private var activities: some View {
        if let night = store.night {
            Button { actions.openDay(night.date) } label: { NightRowView(row: night.row) }
                .buttonStyle(.plain)
                .listRowInsets(rowInsets)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
        if store.dayRows.isEmpty {
            Text(L10n.string("ui.calendar.day.empty"))
                .font(Theme.Font.summaryEmpty)
                .foregroundStyle(Theme.Color.textSecondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, Theme.Spacing.l)
                .listRowInsets(rowInsets)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        } else {
            ForEach(store.dayRows) { row in
                Button { actions.openActivity(row.id) } label: {
                    ActivityCardView(row: row, isCompare: row.id == store.compareId)
                }
                .buttonStyle(.plain)
                .listRowInsets(rowInsets)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .swipeActions(edge: .leading) {
                    if !row.isDay {
                        let isCompare = row.id == store.compareId
                        Button {
                            store.toggleCompare(row.id)
                        } label: {
                            Label(L10n.string(isCompare ? "ui.list.compare.clear" : "ui.list.compare"),
                                  systemImage: "arrow.left.arrow.right")
                        }
                        .tint(.blue)
                    }
                }
                .swipeActions(edge: .trailing) {
                    if !row.isDay {
                        Button {
                            store.toggleIgnore(row.id)
                        } label: {
                            Label(L10n.string(row.isSkipped ? "ui.list.use" : "ui.list.ignore"),
                                  systemImage: row.isSkipped ? "eye" : "eye.slash")
                        }
                        .tint(.gray)
                    }
                }
            }
        }
    }

    // MARK: - Stats

    private var stats: some View {
        ForEach(store.stats) { row in
            CalendarStatsCard(row: row,
                              onCycleComparison: { store.cycleComparison() },
                              onShowActivities: row.kind == .day ? nil : {
                                  actions.filterList(row.kind, store.selectedDay)
                              })
                .listRowInsets(rowInsets)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
    }
}

/// One period: title and count, the values, and a comparison a tap cycles through.
private struct CalendarStatsCard: View {
    let row: CalendarStatsRow
    let onCycleComparison: () -> Void
    let onShowActivities: (() -> Void)?

    var body: some View {
        DetailCard {
            HStack(alignment: .firstTextBaseline) {
                Text(row.title)
                    .font(Theme.Font.cardTitle)
                    .foregroundStyle(Theme.Color.textPrimary)
                Spacer()
                Text(row.countText)
                    .font(Theme.Font.secondary)
                    .foregroundStyle(Theme.Color.textSecondary)
            }
            if !row.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), alignment: .topLeading)],
                          alignment: .leading, spacing: Theme.Spacing.s) {
                    ForEach(row.values) { value in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(value.caption)
                                .font(Theme.Font.metricCaption)
                                .textCase(.uppercase)
                                .foregroundStyle(Theme.Color.textSecondary)
                            Text(value.value)
                                .font(Theme.Font.metricValue)
                                .foregroundStyle(Theme.Color.textPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                            if let comparison = value.comparison {
                                Button(action: onCycleComparison) {
                                    Text(comparison)
                                        .font(Theme.Font.secondary)
                                        .foregroundStyle(value.comparisonIsBetter == true
                                                         ? Theme.Color.accentInk : Theme.Color.textSecondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityHint(L10n.string("ui.calendar.comparison.hint"))
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                if let onShowActivities {
                    Button(action: onShowActivities) {
                        Label(L10n.string("ui.stats.calendar.activities"), systemImage: "list.bullet")
                            .font(Theme.Font.chip)
                    }
                    .buttonStyle(.borderless)
                    .tint(Theme.Color.accentInk)
                }
            }
        }
    }
}
