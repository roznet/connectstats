//  MIT License
//
//  Created on 26/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import SwiftUI

/// Which muscles the sets targeted: a body shaded by sets or by time, and the numbers behind it. A tap
/// on a muscle outlines it and opens its row.
struct MuscleCard<Footer: View>: View {
    let model: MuscleModel
    let color: Color
    /// Under the notes.
    @ViewBuilder let footer: Footer

    @State private var metric = MuscleModel.Metric.sets
    @State private var selected: Muscle?
    @State private var showAll = false

    /// Rows shown before "Show all". Computed: a generic type can't have a stored static.
    private var firstRows: Int { 6 }

    private var rows: [MuscleModel.Row] { model.rows[metric] ?? [] }
    private var visibleRows: [MuscleModel.Row] {
        // A tapped muscle further down has to show
        let further = rows.dropFirst(firstRows).contains { $0.muscle == selected }
        return showAll || further ? rows : Array(rows.prefix(firstRows))
    }

    var body: some View {
        DetailCard {
            CardTitle(text: L10n.string("ui.muscles.title"), symbol: "figure.arms.open")
            if !rows.isEmpty {
                if model.metrics.count > 1 {
                    Picker(L10n.string("ui.muscles.metric"), selection: $metric) {
                        ForEach(model.metrics, id: \.self) { metric in
                            Text(L10n.string(metric == .sets ? "ui.muscles.metric.sets" : "ui.muscles.metric.time")).tag(metric)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("muscleMetric")
                }
                drawing
                legend
                list
            }
            ForEach([model.notTargeted].compactMap { $0 } + model.notes, id: \.self) { note in
                Text(note)
                    .font(Theme.Font.secondary)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            footer
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("muscleCard")
    }

    // MARK: Drawing

    private var drawing: some View {
        let steps = Dictionary(uniqueKeysWithValues: rows.map { ($0.muscle, $0.step) })
        return HStack(alignment: .top, spacing: Theme.Spacing.m) {
            figure(.front, caption: "ui.muscles.front", steps: steps)
            figure(.back, caption: "ui.muscles.back", steps: steps)
        }
        .frame(maxWidth: .infinity)
        // One element: the rows below say the same, muscle by muscle
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(format: L10n.string("ui.muscles.drawing"), rows.prefix(3).map(\.title).joined(separator: ", ")))
        .accessibilityIdentifier("muscleDrawing")
    }

    private func figure(_ figure: BodyFigure, caption: String, steps: [Muscle: Int]) -> some View {
        VStack(spacing: Theme.Spacing.xs) {
            BodyFigureView(figure: figure, steps: steps, selected: selected, color: color) { select($0) }
            Text(L10n.string(caption))
                .font(Theme.Font.metricCaption)
                .foregroundStyle(Theme.Color.textSecondary)
        }
    }

    private func select(_ muscle: Muscle?) {
        withAnimation(.snappy) { selected = muscle == selected ? nil : muscle }
    }

    private var legend: some View {
        HStack(spacing: Theme.Spacing.s) {
            swatch(Theme.Color.bodyNeutral)
            Text(L10n.string("ui.muscles.legend.none"))
            Spacer(minLength: Theme.Spacing.s)
            Text(L10n.string("ui.muscles.legend.less"))
            HStack(spacing: Theme.Spacing.xs) {
                ForEach(Theme.Opacity.muscleSteps, id: \.self) { swatch(color.opacity($0)) }
            }
            Text(L10n.string("ui.muscles.legend.more"))
        }
        .font(Theme.Font.metricCaption)
        .foregroundStyle(Theme.Color.textSecondary)
        .accessibilityHidden(true)
    }

    private func swatch(_ color: Color) -> some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous).fill(color).frame(width: 14, height: 14)
    }

    // MARK: List

    @ViewBuilder private var list: some View {
        Text(L10n.string("ui.muscles.columns"))
            .font(Theme.Font.metricCaption)
            .foregroundStyle(Theme.Color.textSecondary)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityHidden(true)
        ForEach(visibleRows) { row in
            Button { select(row.muscle) } label: { rowLabel(row) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("muscleRow-\(row.muscle.rawValue)")
            if selected == row.muscle {
                ForEach(row.exercises) { exercise in
                    exerciseRow(exercise)
                }
            }
        }
        if rows.count > firstRows {
            Button {
                withAnimation(.snappy) {
                    // Closing also lets go of a muscle that would keep the list open
                    if visibleRows.count == rows.count, let muscle = selected,
                       !rows.prefix(firstRows).contains(where: { $0.muscle == muscle }) {
                        selected = nil
                        showAll = false
                    } else {
                        showAll.toggle()
                    }
                }
            } label: {
                Text(visibleRows.count == rows.count ? L10n.string("ui.muscles.show.less")
                                                     : String(format: L10n.string("ui.muscles.show.all"), rows.count))
                    .font(Theme.Font.cardTitle)
                    .foregroundStyle(Theme.Color.accentInk)
                    .frame(maxWidth: .infinity, minHeight: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("muscleShowAll")
        }
        if let selected, !rows.contains(where: { $0.muscle == selected }) {
            Text(String(format: L10n.string("ui.muscles.selected.none"), L10n.string("ui.muscle.\(selected.rawValue)")))
                .font(Theme.Font.cardTitle)
                .foregroundStyle(Theme.Color.textPrimary)
                .accessibilityIdentifier("muscleSelectedNone")
        }
    }

    private func rowLabel(_ row: MuscleModel.Row) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(row.title)
                    .font(Theme.Font.cardTitle)
                Spacer(minLength: 4)
                Text(row.value)
                    .font(Theme.Font.secondary)
                Image(systemName: "chevron.down")
                    .font(Theme.Font.secondary)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .rotationEffect(.degrees(selected == row.muscle ? 180 : 0))
            }
            .foregroundStyle(Theme.Color.textPrimary)
            GeometryReader { geometry in
                HStack(spacing: 1) {
                    if row.mainFraction > 0 {
                        Rectangle().fill(color)
                            .frame(width: geometry.size.width * CGFloat(row.mainFraction))
                    }
                    Rectangle().fill(color.opacity(Theme.Opacity.muscleSteps[1]))
                        .frame(width: max(0, geometry.size.width * CGFloat(row.helpingFraction) - 1))
                }
                .clipShape(Capsule())
            }
            .frame(height: 6)
        }
        .padding(.vertical, Theme.Spacing.xs)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.title)
        .accessibilityValue(row.accessibilityValue)
        .accessibilityAddTraits(.isButton)
    }

    private func exerciseRow(_ exercise: MuscleModel.ExerciseRow) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(exercise.title)
                .foregroundStyle(Theme.Color.textPrimary)
            Spacer(minLength: 4)
            Text(exercise.isMain ? exercise.value : String(format: L10n.string("ui.muscles.helping.n"), exercise.value))
                .foregroundStyle(Theme.Color.textSecondary)
        }
        .font(Theme.Font.secondary)
        .padding(.leading, Theme.Spacing.l)
        .accessibilityElement(children: .combine)
    }
}

extension MuscleCard where Footer == EmptyView {
    init(model: MuscleModel, color: Color) {
        self.init(model: model, color: color) { EmptyView() }
    }
}

/// The card for the strength sessions of a period, with what isn't in it.
struct MuscleStatsCard: View {
    let store: MuscleStatsStore

    var body: some View {
        if let model = store.model {
            MuscleCard(model: model, color: Theme.Color.sport(.fitness)) { status }
        } else {
            // No session read yet, or none with a set
            DetailCard {
                CardTitle(text: L10n.string("ui.muscles.title"), symbol: "figure.arms.open")
                status
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("muscleCard")
        }
    }

    @ViewBuilder private var status: some View {
        let reading = store.reading
        if reading.unread > 0 {
            HStack(spacing: Theme.Spacing.s) {
                if reading.isWorking { ProgressView() }
                Text(reading.total == 1 ? L10n.string("ui.muscles.unread.one")
                     : String(format: L10n.string("ui.muscles.unread.other"), reading.unread, reading.total))
                    .foregroundStyle(Theme.Color.textPrimary)
                    .accessibilityIdentifier("muscleUnread")
                Spacer(minLength: 4)
                if reading.canDownload {
                    Button(L10n.string("ui.muscles.download")) { store.downloadUnread() }
                        .foregroundStyle(Theme.Color.accentInk)
                        .accessibilityIdentifier("muscleDownload")
                }
            }
            .font(Theme.Font.cardTitle)
        }
        if reading.unavailable > 0 {
            note(reading.total == 1 ? L10n.string("ui.muscles.unavailable.one")
                 : String(format: L10n.string("ui.muscles.unavailable.other"), reading.unavailable, reading.total))
        } else if store.model == nil, reading.unread == 0 {
            note(L10n.string("ui.muscles.empty"))
        }
        note(L10n.string("ui.muscles.scope"))
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(Theme.Font.secondary)
            .foregroundStyle(Theme.Color.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("muscleNote")
    }
}

/// One side of the body. `onTap` gets `nil` for a tap beside every muscle.
struct BodyFigureView: View {
    let figure: BodyFigure
    /// Shade of the targeted muscles, 1...`MuscleModel.steps`.
    let steps: [Muscle: Int]
    let selected: Muscle?
    let color: Color
    let onTap: (Muscle?) -> Void

    private static let maxHeight: CGFloat = 300
    /// Points, how far from a muscle a tap still counts.
    private static let tolerance: CGFloat = 9

    var body: some View {
        GeometryReader { geometry in
            let scale: CGFloat = geometry.size.width / BodyFigure.size.width
            Canvas { context, _ in
                context.scaleBy(x: scale, y: scale)
                for shape in figure.shapes {
                    // Opaque first: a shade must not mix with a shape under it
                    context.fill(shape.path, with: .color(Theme.Color.card))
                    context.fill(shape.path, with: .color(fill(shape.muscle)))
                    if shape.muscle != nil {
                        context.stroke(shape.path, with: .color(Theme.Color.card), lineWidth: 1 / scale)
                    }
                }
                // On top of the neighbours
                for shape in figure.shapes where shape.muscle != nil && shape.muscle == selected {
                    context.stroke(shape.path, with: .color(Theme.Color.textPrimary), lineWidth: 2 / scale)
                }
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { tap in
                onTap(figure.muscle(at: CGPoint(x: tap.location.x / scale, y: tap.location.y / scale),
                                    tolerance: BodyFigureView.tolerance / scale))
            })
        }
        .aspectRatio(BodyFigure.size.width / BodyFigure.size.height, contentMode: .fit)
        .frame(maxHeight: BodyFigureView.maxHeight)
    }

    private func fill(_ muscle: Muscle?) -> Color {
        guard let muscle else { return Theme.Color.bodyNeutral.opacity(0.5) }
        guard let step = steps[muscle] else { return Theme.Color.bodyNeutral }
        return color.opacity(Theme.Opacity.muscleSteps[step - 1])
    }
}
