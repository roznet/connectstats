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

/// Health and zones (legacy `GCHealthViewController`): preferred source, refresh, and the
/// zones of each source, with a tick on those in use. A tap opens the zone editor on a
/// manual copy, of the field's manual zones if there are some.
struct HealthZonesScreen: View {

    struct Row: Identifiable {
        let id: String
        let title: String
        let summary: String
        let inUse: Bool
        let calculator: GCHealthZoneCalculator
    }

    struct Source: Identifiable {
        var id: String { key }
        let key: String
        let name: String
        let rows: [Row]
    }

    var editZones: (GCHealthZoneCalculator) -> Void

    @State private var sources: [Source] = []
    @State private var preferred = ""

    init(editZones: @escaping (GCHealthZoneCalculator) -> Void = { _ in }) {
        self.editZones = editZones
    }

    var body: some View {
        Form {
            Section {
                if !sources.isEmpty {
                    Picker(L10n.string("ui.settings.health.preferred"),
                           selection: Binding(get: { preferred },
                                              set: { GCModernSettingsBridge.setPreferredZoneSourceKey($0); reload() })) {
                        ForEach(sources) { source in
                            Text(source.name).tag(source.key)
                        }
                    }
                    .pickerStyle(.menu)
                }
                Button(L10n.string("ui.settings.health.refresh")) {
                    GCModernSettingsBridge.refreshZones()
                }
            }
            ForEach(sources) { source in
                Section(source.name) {
                    ForEach(source.rows) { row in
                        Button { editZones(row.calculator) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(row.title)
                                        .foregroundStyle(Theme.Color.textPrimary)
                                    Text(row.summary)
                                        .font(.footnote.monospacedDigit())
                                        .foregroundStyle(Theme.Color.textSecondary)
                                        .lineLimit(2)
                                }
                                Spacer()
                                if row.inUse {
                                    Image(systemName: "checkmark")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(Theme.Color.accentInk)
                                        .accessibilityLabel(L10n.string("ui.settings.zones.inUse"))
                                }
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Theme.Color.textSecondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("zoneRow-\(source.key)-\(row.calculator.field.activityType ?? "")-\(row.calculator.field.key ?? "")")
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.Color.background)
        .tint(Theme.Color.accentInk)
        .onAppear(perform: reload)
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name(kNotifySettingsChange))) { _ in reload() }
    }

    private func reload() {
        sources = GCModernSettingsBridge.zoneSourceKeys().map { key in
            let rows = GCModernSettingsBridge.zoneCalculators(forSourceKey: key).enumerated().map { index, calc in
                Row(id: "\(key)-\(index)", title: GCModernSettingsBridge.zoneCalculatorTitle(calc),
                    summary: GCModernSettingsBridge.zoneCalculatorSummary(calc),
                    inUse: GCModernSettingsBridge.isZoneCalculatorInUse(calc), calculator: calc)
            }
            return Source(key: key, name: GCModernSettingsBridge.zoneSourceDescription(key), rows: rows)
        }
        preferred = GCModernSettingsBridge.preferredZoneSourceKey()
    }
}

/// Edits the boundaries between zones of a manual copy (legacy `GCHealthZonesViewController`,
/// a multi-slider). Boundaries must increase; the last zone keeps its ceiling.
struct ZoneEditorScreen: View {
    let calculator: GCHealthZoneCalculator
    var onSaved: () -> Void

    @State private var floors: [Double]
    @State private var showInvalid = false
    @State private var showReset = false
    /// Title of the reset button, nil without a saved edit to remove.
    private let resetTitle: String?
    private let ceiling: Double
    private let unitName: String

    init(calculator: GCHealthZoneCalculator, onSaved: @escaping () -> Void = {}) {
        self.calculator = calculator
        self.onSaved = onSaved
        let zones: [GCHealthZone] = calculator.zones ?? []
        _floors = State(initialValue: zones.map(\.floor))
        ceiling = zones.map(\.ceiling).max() ?? 0
        unitName = calculator.unit()?.abbr ?? ""
        if GCModernSettingsBridge.hasManualZones(calculator) {
            resetTitle = GCModernSettingsBridge.sourceWithoutManualZones(calculator)
                .map { String(format: L10n.string("ui.settings.zones.reset"), $0) }
                ?? L10n.string("ui.settings.zones.remove")
        } else {
            resetTitle = nil
        }
    }

    var body: some View {
        Form {
            Section {
                ForEach(Array(floors.indices), id: \.self) { index in
                    HStack {
                        Text(zoneName(index))
                        Spacer()
                        TextField("", value: $floors[index], format: .number.precision(.fractionLength(0...1)))
                            .keyboardType(.decimalPad)
                            .accessibilityIdentifier("zoneFloor-\(index)")
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 100)
                        Text(unitName)
                            .foregroundStyle(Theme.Color.textSecondary)
                    }
                }
            } header: {
                Text(GCModernSettingsBridge.zoneCalculatorTitle(calculator))
            } footer: {
                Text(L10n.string("ui.settings.zones.footer"))
            }
            if let resetTitle {
                Section {
                    Button(resetTitle, role: .destructive) { showReset = true }
                        .accessibilityIdentifier("zoneReset")
                        .confirmationDialog(L10n.string("ui.settings.zones.reset.message"), isPresented: $showReset,
                                            titleVisibility: .visible) {
                            Button(resetTitle, role: .destructive) {
                                GCModernSettingsBridge.removeManualZones(calculator)
                                onSaved()
                            }
                            .accessibilityIdentifier("zoneResetConfirm")
                            Button(L10n.string("ui.stats.cancel"), role: .cancel) {}
                        }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.Color.background)
        .tint(Theme.Color.accentInk)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.string("ui.settings.zones.save"), action: save)
                    .accessibilityIdentifier("zoneSave")
            }
        }
        .alert(L10n.string("ui.settings.zones.invalid"), isPresented: $showInvalid) {
            Button(L10n.string("ui.stats.done"), role: .cancel) {}
        }
    }

    private func zoneName(_ index: Int) -> String {
        let zones: [GCHealthZone] = calculator.zones ?? []
        if index < zones.count, let name = zones[index].zoneName, !name.isEmpty {
            return name
        }
        return String(format: L10n.string("ui.settings.zones.zone"), index + 1)
    }

    /// Floors strictly increasing and under the last ceiling, then each zone's ceiling is
    /// the next floor, as the legacy slider did.
    static func isValid(_ floors: [Double], ceiling: Double) -> Bool {
        guard let last = floors.last, last < ceiling else { return false }
        return zip(floors, floors.dropFirst()).allSatisfy { $0 < $1 }
    }

    private func save() {
        guard Self.isValid(floors, ceiling: ceiling) else {
            showInvalid = true
            return
        }
        let zones: [GCHealthZone] = calculator.zones ?? []
        for (index, zone) in zones.enumerated() where index < floors.count {
            zone.floor = floors[index]
            zone.ceiling = index + 1 < floors.count ? floors[index + 1] : ceiling
        }
        GCModernSettingsBridge.saveManualZoneCalculator(calculator)
        onSaved()
    }
}
