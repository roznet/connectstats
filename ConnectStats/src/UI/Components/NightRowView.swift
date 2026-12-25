//  MIT License
//
//  Created on 25/12/2026 for ConnectStats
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

/// A night between two activities: slim, with no card around it, so that the activities stay
/// what the list is about.
///
/// No good or bad colour on any value: HRV and resting HR mean nothing without the user's own
/// habits, and the score is Garmin's.
struct NightRowView: View {
    let row: NightRowModel

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.m) {
            Image(systemName: row.isPending ? "moon.zzz" : "moon")
                .font(.body.weight(.semibold))
                .foregroundStyle(row.isPending ? Theme.Color.textSecondary : Theme.Color.sleepLight)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                    Text(row.title)
                        .font(row.isPending ? Theme.Font.cardSubtitle : Theme.Font.nightTitle)
                        .foregroundStyle(row.isPending ? Theme.Color.textSecondary : Theme.Color.textPrimary)
                        .layoutPriority(1)
                    if let score = row.score {
                        Text(score)
                            .font(Theme.Font.nightScore)
                            .foregroundStyle(Theme.Color.textSecondary)
                    }
                    Spacer(minLength: Theme.Spacing.s)
                    metric("ui.night.hrv", row.hrv)
                    metric("ui.night.restinghr", row.restingHR)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                if !row.stages.isEmpty {
                    SleepStageBar(stages: row.stages)
                }
                Text(row.subtitle)
                    .font(Theme.Font.cardSubtitle)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, Theme.Spacing.m)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.accessibilityLabel)
        .accessibilityHint(L10n.string("ui.night.hint"))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("nightRow-\(row.id)")
    }

    @ViewBuilder
    private func metric(_ caption: String, _ value: String?) -> some View {
        if let value {
            HStack(spacing: 4) {
                Text(L10n.string(caption)).foregroundStyle(Theme.Color.textSecondary)
                Text(value).foregroundStyle(Theme.Color.textPrimary)
            }
            .font(Theme.Font.secondary)
        }
    }
}

/// The share of each sleep stage, as one thin bar.
struct SleepStageBar: View {
    let stages: [(stage: NightRowModel.Stage, share: Double)]
    private let gap: CGFloat = 2

    var body: some View {
        GeometryReader { geometry in
            let width = max(0, geometry.size.width - gap * CGFloat(stages.count - 1))
            HStack(spacing: gap) {
                ForEach(stages, id: \.stage) { entry in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Theme.Color.sleep(entry.stage))
                        .frame(width: width * entry.share)
                }
            }
        }
        .frame(height: 5)
    }
}
