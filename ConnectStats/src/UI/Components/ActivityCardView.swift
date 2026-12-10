//  MIT License
//
//  Created on 30/11/2026 for ConnectStats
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

/// The activity card from PR 116 (icon badge, title, date, type pill, three primary
/// metrics, secondary strip), drawn from an `ActivityRowModel` and theme tokens only.
///
/// `isCompare` is list state (the organizer's compare activity), not row data, so marking
/// another activity only reconfigures two cells.
struct ActivityCardView: View {
    let row: ActivityRowModel
    var isCompare: Bool = false

    private var sportColor: SwiftUI.Color { Theme.Color.sport(row.sport) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            Rectangle()
                .fill(Theme.Color.cardBorder)
                .frame(height: 1)
            HStack(alignment: .top, spacing: 8) {
                ForEach(Array(row.primary.enumerated()), id: \.offset) { index, metric in
                    MetricColumn(metric: metric,
                                 valueColor: index == 2 ? sportColor : Theme.Color.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if !row.secondary.isEmpty || isCompare || row.isSkipped {
                HStack(spacing: Theme.Spacing.m) {
                    secondaryStrip
                    Spacer(minLength: 0)
                    tags
                }
            }
        }
        .padding(Theme.Spacing.m)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(Theme.Color.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.Color.cardBorder, lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.accessibilityLabel)
        .accessibilityValue(statusText)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("activityCard-\(row.id)")
    }

    private var statusText: String {
        var status: [String] = []
        if isCompare { status.append(L10n.string("ui.list.tag.compare")) }
        if row.isSkipped { status.append(L10n.string("ui.list.tag.ignored")) }
        return status.joined(separator: ", ")
    }

    @ViewBuilder
    private var tags: some View {
        HStack(spacing: Theme.Spacing.s) {
            if isCompare {
                StatusTag(symbolName: "arrow.left.arrow.right", text: L10n.string("ui.list.tag.compare"),
                          color: Theme.Color.accentInk)
            }
            if row.isSkipped {
                StatusTag(symbolName: "eye.slash", text: L10n.string("ui.list.tag.ignored"),
                          color: Theme.Color.textSecondary)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: row.symbolName)
                .font(.body.weight(.semibold))
                .foregroundStyle(sportColor)
                .frame(width: 36, height: 36)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.badge, style: .continuous)
                        .fill(sportColor.opacity(Theme.Opacity.pillTint))
                )
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(row.title)
                    .font(Theme.Font.cardTitle)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
                Text(row.subtitle)
                    .font(Theme.Font.cardSubtitle)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(row.typeName)
                .font(Theme.Font.pill)
                .foregroundStyle(sportColor)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(sportColor.opacity(Theme.Opacity.pillTint)))
        }
    }

    private var secondaryStrip: some View {
        HStack(spacing: Theme.Spacing.m) {
            ForEach(Array(row.secondary.enumerated()), id: \.offset) { _, metric in
                HStack(spacing: 4) {
                    Text(metric.caption)
                        .foregroundStyle(Theme.Color.textSecondary)
                    Text(metric.value?.text ?? "—")
                        .foregroundStyle(Theme.Color.textPrimary)
                }
                .font(Theme.Font.secondary)
                .lineLimit(1)
            }
        }
    }
}

/// A small icon + label marker in the card's bottom row (compare, ignored).
private struct StatusTag: View {
    let symbolName: String
    let text: String
    let color: SwiftUI.Color

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: symbolName)
            Text(text)
        }
        .font(Theme.Font.pill)
        .foregroundStyle(color)
        .lineLimit(1)
    }
}

private struct MetricColumn: View {
    let metric: ActivityRowModel.Metric
    let valueColor: SwiftUI.Color

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(metric.caption)
                .font(Theme.Font.metricCaption)
                .textCase(.uppercase)
                .foregroundStyle(Theme.Color.textSecondary)
                .lineLimit(1)
            if let value = metric.value {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(value.value)
                        .font(Theme.Font.metricValue)
                        .foregroundStyle(valueColor)
                    if !value.unit.isEmpty {
                        Text(value.unit)
                            .font(Theme.Font.metricUnit)
                            .foregroundStyle(Theme.Color.textSecondary)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            } else {
                Text("—")
                    .font(Theme.Font.metricValue)
                    .foregroundStyle(Theme.Color.textSecondary)
            }
        }
    }
}
