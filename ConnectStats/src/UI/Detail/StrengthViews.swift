//  MIT License
//
//  Created on 24/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import SwiftUI

/// The exercises of a strength activity, in place of the laps such files don't have: a summary
/// per exercise, its sets when tapped, and each set opens the set screen.
struct ExercisesCard: View {
    let strength: StrengthModel
    let sportColor: Color
    let onOpenSet: (Int) -> Void

    @State private var inOrder = false
    @State private var expanded: Set<Int> = []

    var body: some View {
        DetailCard {
            HStack {
                CardTitle(text: L10n.string("ui.strength.exercises"), symbol: "dumbbell")
                Spacer()
                Text(strength.title)
                    .font(Theme.Font.secondary)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .accessibilityIdentifier("strengthTotals")
            }
            if !strength.timeline.isEmpty {
                StrengthTimeline(segments: strength.timeline, color: sportColor)
            }
            Picker(L10n.string("ui.strength.order"), selection: $inOrder) {
                Text(L10n.string("ui.strength.order.exercise")).tag(false)
                Text(L10n.string("ui.strength.order.time")).tag(true)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("strengthOrder")
            if inOrder {
                ForEach(strength.sets) { set in
                    setButton(set, title: set.exercise)
                    if set.id != strength.sets.last?.id { divider }
                }
            } else {
                ForEach(strength.groups) { group in
                    groupButton(group)
                    if expanded.contains(group.id) {
                        ForEach(group.rows) { set in
                            setButton(set, title: set.title)
                                .padding(.leading, Theme.Spacing.l)
                        }
                    }
                    if group.id != strength.groups.last?.id { divider }
                }
            }
        }
    }

    private var divider: some View {
        Rectangle().fill(Theme.Color.cardBorder).frame(height: 1)
    }

    private func groupButton(_ group: StrengthModel.Group) -> some View {
        let isOpen = expanded.contains(group.id)
        return Button {
            withAnimation(.snappy) {
                if isOpen { expanded.remove(group.id) } else { expanded.insert(group.id) }
            }
        } label: {
            HStack(spacing: Theme.Spacing.s) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(group.title)
                        .font(Theme.Font.cardTitle)
                        .foregroundStyle(group.isSkipped ? Theme.Color.textSecondary : Theme.Color.textPrimary)
                    HStack(alignment: .firstTextBaseline) {
                        Text(group.summary)
                            .foregroundStyle(group.isSkipped ? Theme.Color.textSecondary : Theme.Color.textPrimary)
                        Spacer(minLength: 4)
                        if let heartRate = group.heartRate {
                            HeartRateText(text: heartRate)
                        }
                    }
                    .font(Theme.Font.secondary)
                }
                Image(systemName: "chevron.down")
                    .font(Theme.Font.secondary)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("exerciseRow-\(group.id)")
    }

    private func setButton(_ set: StrengthModel.SetRow, title: String) -> some View {
        Button { onOpenSet(set.id) } label: {
            StrengthSetRow(set: set, title: title)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("setRow-\(set.id)")
    }
}

struct StrengthSetRow: View {
    let set: StrengthModel.SetRow
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .foregroundStyle(Theme.Color.textSecondary)
                Spacer(minLength: 4)
                Text([set.effort, set.weight].compactMap { $0 }.joined(separator: " × "))
                    .foregroundStyle(set.isSkipped ? Theme.Color.textSecondary : Theme.Color.textPrimary)
            }
            HStack(spacing: Theme.Spacing.m) {
                if let duration = set.duration {
                    Text(duration)
                }
                if let average = set.averageHeartRate, let highest = set.maxHeartRate {
                    HeartRateText(text: "\(average) / \(highest)")
                }
                Spacer(minLength: 4)
                if let rest = set.rest {
                    Text(String(format: L10n.string("ui.strength.rest.n"), rest))
                }
            }
            .foregroundStyle(Theme.Color.textSecondary)
        }
        .font(Theme.Font.secondary)
        .padding(.vertical, Theme.Spacing.xs)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct HeartRateText: View {
    let text: String

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "heart.fill")
                .imageScale(.small)
            Text(text)
        }
        .foregroundStyle(Theme.Color.textSecondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(format: L10n.string("ui.strength.hr.n"), text))
    }
}

/// Work, rest and skipped sets along the session.
private struct StrengthTimeline: View {
    let segments: [StrengthModel.Segment]
    let color: Color

    var body: some View {
        Canvas { context, size in
            for segment in segments {
                // CGFloat throughout: Xcode 26 finds the operators ambiguous when Double is mixed in
                let height: CGFloat = segment.kind == .work ? size.height : size.height / 3
                let x: CGFloat = CGFloat(segment.start) * size.width
                let y: CGFloat = (size.height - height) / 2
                // At least a point wide, so that a skipped set still shows
                let width: CGFloat = max(1, CGFloat(segment.length) * size.width - 1)
                let rect = CGRect(x: x, y: y, width: width, height: height)
                let fill: Color
                switch segment.kind {
                case .work: fill = color
                case .rest: fill = Theme.Color.cardBorder
                case .skipped: fill = Theme.Color.textSecondary
                }
                context.fill(Path(roundedRect: rect, cornerRadius: min(2, rect.width / 2)), with: .color(fill))
            }
        }
        .frame(height: 16)
        // The rows below say the same in text
        .accessibilityHidden(true)
    }
}

/// Under the chart of the set screen.
struct StrengthSetValues: View {
    let set: StrengthSetDetailModel

    var body: some View {
        DetailCard {
            CardTitle(text: L10n.string("ui.strength.values"), symbol: "dumbbell")
            rows(set.values)
        }
        .accessibilityIdentifier("setValues")
        DetailCard {
            CardTitle(text: L10n.string("ui.strength.raw"), symbol: "doc.text.magnifyingglass")
            rows(set.recorded)
        }
        .accessibilityIdentifier("setRecorded")
    }

    private func rows(_ rows: [ActivityDetailModel.MetricRow]) -> some View {
        ForEach(rows) { row in
            HStack(alignment: .firstTextBaseline) {
                Text(row.label)
                    .foregroundStyle(Theme.Color.textSecondary)
                Spacer()
                Text(row.value.text)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .multilineTextAlignment(.trailing)
            }
            .font(Theme.Font.secondary)
            .accessibilityElement(children: .combine)
        }
    }
}
