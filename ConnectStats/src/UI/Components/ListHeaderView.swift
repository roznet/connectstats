//  MIT License
//
//  Created on 01/12/2026 for ConnectStats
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

/// What the list header shows. Built by `ActivityListStore`, fixed in snapshot tests.
struct ListHeaderModel: Hashable {
    var chips: [SportChip]
    /// Type key of the selected chip, derived from the search. `nil` = "All".
    var selectedChip: String?
    var summary: PeriodSummary?

    /// Chips only help with at least two sports ("All" + 2).
    var showsChips: Bool { chips.count > 2 }
}

/// Header of the modern list (`designs/ui-modernization.md` §5.1): sport chips that
/// compose with the search, and the "this week" card. Values only, no model access.
struct ListHeaderView: View {
    let model: ListHeaderModel
    var onSelectChip: (SportChip) -> Void = { _ in }
    var onOpenSummary: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.showsChips {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(model.chips) { chip in
                            SportChipView(chip: chip, isSelected: chip.typeKey == model.selectedChip) {
                                onSelectChip(chip)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                }
            }
            if let summary = model.summary {
                WeekSummaryCard(summary: summary, onOpen: onOpenSummary)
                    .padding(.horizontal, 14)
            }
        }
        .padding(.top, 4)
        .padding(.bottom, 6)
    }
}

private struct SportChipView: View {
    let chip: SportChip
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: chip.symbolName)
                    .foregroundStyle(isSelected ? Theme.Color.onAccent : Theme.Color.sport(chip.sport))
                Text(chip.title)
                    .foregroundStyle(isSelected ? Theme.Color.onAccent : Theme.Color.textPrimary)
                    .lineLimit(1)
            }
            .font(Theme.Font.chip)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                Capsule().fill(isSelected ? Theme.Color.accent : Theme.Color.card)
            )
            .overlay(
                Capsule().strokeBorder(isSelected ? SwiftUI.Color.clear : Theme.Color.cardBorder, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(chip.title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("sportChip-\(chip.typeKey ?? "all")")
    }
}

private struct WeekSummaryCard: View {
    let summary: PeriodSummary
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(summary.kicker)
                        .font(Theme.Font.summaryKicker)
                        .textCase(.uppercase)
                        .lineLimit(2)
                    Text(summary.headline)
                        .font(summary.isEmpty ? Theme.Font.summaryEmpty : Theme.Font.summaryHeadline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .foregroundStyle(Theme.Color.onAccent)
                Spacer(minLength: 8)
                Image(systemName: "arrow.right")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.Color.onAccent)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Theme.Color.onAccent.opacity(0.11)))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .fill(Theme.Color.accent)
            )
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary.accessibilityLabel)
        .accessibilityHint(L10n.string("ui.summary.open.hint"))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("weekSummaryCard")
    }
}
