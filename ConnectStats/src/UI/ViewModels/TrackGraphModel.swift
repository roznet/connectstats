//  MIT License
//
//  Created on 03/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import Foundation
import RZUtils
import RZChartSpec

/// What the track graph screen shows (`designs/ui-modernization.md` §5.2, decided
/// 2026-12-03): one chart, a main field and an optional second field as colour, second
/// axis or scatter x, a View menu, time or distance, smoothing, lap bands. The lap and swim
/// lap screens are the same screen with `lapIndex` set.
struct TrackGraphConfig: Hashable {

    enum View: String, CaseIterable, Hashable {
        case line, rollingBest, histogram, zones, compare
    }

    enum SecondRole: String, CaseIterable, Hashable {
        case color, axis, scatter
    }

    enum Smoothing: Hashable {
        /// The legacy automatic window for noisy fields (`estimateMovingAverageFor:`).
        case auto
        case off
        case samples(Int)
    }

    /// `nil` = the default field (speed, else heart rate, else the first one).
    var fieldKey: String?
    var secondKey: String?
    var secondRole: SecondRole = .color
    var view: View = .line
    var distanceAxis = false
    var smoothing: Smoothing = .auto
    /// Every other lap shaded. Off by default (owner, 2026-12-03).
    var showLaps = false
    /// The lap of a lap screen: highlighted, and the summary below is this lap's.
    var lapIndex: Int?
    /// The set of a set screen (`StrengthSet.id`), as `lapIndex` for a lap.
    var setIndex: Int?

    static let smoothingChoices: [Smoothing] = [.auto, .off, .samples(10), .samples(30), .samples(60),
                                                .samples(120), .samples(300), .samples(600)]
}

struct TrackGraphModel {

    struct Field: Hashable, Identifiable {
        var id: String { key }
        let key: String
        let name: String
    }

    /// Colour scale of the second field, or the swim strokes.
    enum Legend: Equatable {
        /// The ends of the colour scale, low colour first ("slow", "fast" for a speed or pace).
        case scale(name: String, low: String, high: String)
        case strokes([(name: String, colorIndex: Int)])

        static func == (a: Legend, b: Legend) -> Bool {
            switch (a, b) {
            case let (.scale(n1, l1, h1), .scale(n2, l2, h2)): return n1 == n2 && l1 == l2 && h1 == h2
            case let (.strokes(s1), .strokes(s2)): return s1.map(\.name) == s2.map(\.name) && s1.map(\.colorIndex) == s2.map(\.colorIndex)
            default: return false
            }
        }
    }

    let activityId: String
    /// With the field resolved.
    let config: TrackGraphConfig
    let title: String
    /// `nil` when the activity has nothing to draw for this configuration.
    let spec: ChartSpec?
    let fields: [Field]
    /// The views this activity and field have (rolling best needs the field to have one,
    /// zones a zone calculator, compare a compare activity).
    let views: [TrackGraphConfig.View]
    /// The window `.auto` stands for, in samples (0 = none).
    let autoWindow: Int
    let legend: Legend?
}

// MARK: - Input

/// What the builder needs, read once from the activity by `TrackGraphSource`.
struct TrackGraphData {

    struct Field {
        let key: String
        let name: String
        let isNoisy: Bool
        /// On the configuration's x axis, in the display unit.
        let rows: TrackGraphSeries
    }

    let activityId: String
    let fields: [TrackGraphModel.Field]
    let main: Field
    let second: Field?
    /// The compare activity's main field, same axis and unit.
    let compare: TrackGraphSeries?
    /// x of every trackpoint, for the breaks at stops.
    let trackX: [Double]
    /// x where each lap starts, in lap order, and the end of the track.
    let lapStarts: [Double]
    let end: Double
    /// Swim lengths with their stroke, swim activities only.
    let lengths: [TrackChartSpecBuilder.Length]
    /// Samples per 10 s, the `.auto` window, when the main field is noisy.
    let autoWindow: Int
    let views: [TrackGraphConfig.View]
    /// Where the set of a set screen is on the x axis.
    var focus: ClosedRange<Double>?
    /// The legacy analyses of the other views, already computed.
    var scatter: (xy: GCStatsDataSerieWithUnit, regression: TrackGraphSeries?)?
    var rollingBest: (curve: TrackGraphSeries, standardized: TrackGraphSeries?)?
    var histogram: TrackGraphSeries?
    var zones: (total: TrackGraphSeries, lap: TrackGraphSeries?)?
    var cumulativeDifference: TrackGraphSeries?
}

// MARK: - Builder

/// Pure: `(data, configuration, locale) -> TrackGraphModel`. Every chart goes through
/// `TrackChartSpecBuilder`.
struct TrackGraphBuilder {
    let locale: Locale

    /// The legacy window for a noisy second field (`GCTrackStats.l_movingAverage`).
    static let secondWindow = 10

    /// The window used for a field: `.auto` is the legacy automatic one, noisy fields only.
    static func window(_ smoothing: TrackGraphConfig.Smoothing, noisy: Bool, auto: Int) -> Int {
        switch smoothing {
        case .auto: return noisy ? auto : 0
        case .off: return 0
        case .samples(let n): return n
        }
    }

    /// The rows drawn for a field: speed and pace break at the stops the standard filter
    /// dropped, then smoothing (in m/s for a pace).
    static func prepared(_ rows: TrackGraphSeries, trackX: [Double], window: Int) -> TrackGraphSeries {
        let broken = rows.isSpeed ? rows.breaking(at: trackX) : rows
        return broken.smoothed(window: window)
    }

    func model(_ data: TrackGraphData, config requested: TrackGraphConfig) -> TrackGraphModel {
        let bundle = L10n.bundle(for: locale)
        func s(_ key: String) -> String { L10n.string(key, bundle: bundle) }

        var config = requested
        config.fieldKey = data.main.key
        if !data.views.contains(config.view) {
            config.view = .line
        }
        let xLabel = s(config.distanceAxis ? "ui.graph.x.distance" : "ui.graph.x.time")
        let mainWindow = TrackGraphBuilder.window(config.smoothing, noisy: data.main.isNoisy, auto: data.autoWindow)

        var spec: ChartSpec?
        var legend: TrackGraphModel.Legend?
        var title = data.main.name

        switch config.view {
        case .line:
            let main = TrackGraphBuilder.prepared(data.main.rows, trackX: data.trackX, window: mainWindow)
            let mainInput = TrackChartSpecBuilder.Input(key: data.main.key, name: data.main.name, rows: main)
            var second: TrackChartSpecBuilder.Input?
            if let other = data.second {
                let window = config.smoothing == .off || !other.isNoisy ? 0 : TrackGraphBuilder.secondWindow
                let rows = TrackGraphBuilder.prepared(other.rows, trackX: data.trackX, window: window)
                second = TrackChartSpecBuilder.Input(key: other.key, name: other.name, rows: rows)
            }
            if config.secondRole == .scatter, let second, let scatter = data.scatter {
                spec = TrackChartSpecBuilder.scatter(mainInput, over: second, xySerie: scatter.xy, regression: scatter.regression)
                title = String(format: s("ui.graph.title.scatter"), data.main.name, second.name)
                break
            }
            let compare = data.compare.map {
                TrackChartSpecBuilder.Input(key: data.main.key, name: s("ui.graph.compare"),
                                            rows: TrackGraphBuilder.prepared($0, trackX: [], window: mainWindow))
            }
            var bands: [BandSpec] = []
            let isSwim = !data.lengths.isEmpty
            if isSwim {
                bands = TrackChartSpecBuilder.strokeBands(data.lengths) { GCFields.swimStrokeName(gcSwimStrokeType(rawValue: UInt($0)) ?? .other) }
                let used = Set(data.lengths.compactMap(\.stroke)).sorted()
                legend = .strokes(used.map { (GCFields.swimStrokeName(gcSwimStrokeType(rawValue: UInt($0)) ?? .other),
                                              TrackChartSpecBuilder.Palette.stroke($0)) })
            }
            if config.showLaps || config.lapIndex != nil {
                let lapFormat = s("ui.detail.lap.lap")
                bands += TrackChartSpecBuilder.lapBands(starts: data.lapStarts, end: data.end,
                                                        highlight: config.lapIndex, all: config.showLaps && !isSwim) {
                    String(format: lapFormat, $0)
                }
            }
            if let focus = data.focus, let index = config.setIndex, focus.upperBound > focus.lowerBound {
                bands.append(BandSpec(id: "set\(index)", name: String(format: s("ui.strength.set"), index + 1),
                                      start: focus.lowerBound, end: focus.upperBound,
                                      colorIndex: TrackChartSpecBuilder.Palette.highlight))
            }
            let role: TrackChartSpecBuilder.Second = config.secondRole == .axis ? .axis : .color
            spec = TrackChartSpecBuilder.line(mainInput, second: second, as: role,
                                              compare: second == nil ? compare : nil,
                                              mark: isSwim ? .step : .line, xLabel: xLabel, bands: bands)
            if role == .color, let second {
                // The colour scale is fitted to what is visible (ChartView), so the legend
                // names the ends rather than values; the ruler shows the values.
                let speed = second.rows.isSpeed
                legend = .scale(name: second.name, low: s(speed ? "ui.graph.legend.slow" : "ui.graph.legend.low"),
                                high: s(speed ? "ui.graph.legend.fast" : "ui.graph.legend.high"))
            }
        case .rollingBest:
            if let best = data.rollingBest {
                title = String(format: s("ui.graph.title.best"), data.main.name)
                spec = TrackChartSpecBuilder.curve(
                    .init(key: data.main.key, name: title, rows: best.curve),
                    standardized: best.standardized.map { .init(key: data.main.key, name: s("ui.graph.standardized"), rows: $0) })
            }
        case .histogram:
            if let histogram = data.histogram {
                title = String(format: s("ui.graph.title.histogram"), data.main.name)
                spec = TrackChartSpecBuilder.steps(.init(key: "count", name: title, rows: histogram), xLabel: data.main.name)
            }
        case .zones:
            if let zones = data.zones {
                title = String(format: s("ui.graph.title.zones"), data.main.name)
                spec = TrackChartSpecBuilder.steps(
                    .init(key: "zones", name: title, rows: zones.total),
                    part: zones.lap.map { .init(key: "zones", name: s("ui.graph.lap"), rows: $0) },
                    xLabel: s("ui.graph.x.zone"))
            }
        case .compare:
            if let difference = data.cumulativeDifference {
                title = s(config.distanceAxis ? "ui.graph.title.timeahead" : "ui.graph.title.distanceahead")
                spec = TrackChartSpecBuilder.curve(.init(key: "ahead", name: title, rows: difference), xLabel: xLabel)
            }
        }
        if let built = spec, built.series.allSatisfy({ $0.y.storage.allSatisfy(\.isNaN) }) {
            spec = nil
        }
        return TrackGraphModel(activityId: data.activityId, config: config, title: title, spec: spec,
                               fields: data.fields, views: data.views, autoWindow: data.main.isNoisy ? data.autoWindow : 0,
                               legend: legend)
    }
}
