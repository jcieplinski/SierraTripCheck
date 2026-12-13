import SwiftUI

extension Level {
    var color: Color {
        switch self {
        case .go: return .green
        case .caution: return .orange
        case .noGo: return .red
        case .unknown: return .gray
        }
    }
}

extension ChainLevel {
    var color: Color {
        switch self {
        case .none: return .green
        case .r1, .r2: return .orange
        case .r3, .held, .closed: return .red
        case .unknown: return .gray
        }
    }
}

struct ContentView: View {
    @State private var vm = TripViewModel()
    @AppStorage("manualClosure") private var manualClosure = false
    @State private var showSettings = false

    var body: some View {
        TabView {
            HomeTab(vm: vm, manualClosure: $manualClosure, showSettings: $showSettings)
                .tabItem { Label("Home", systemImage: "house.fill") }

            RoadTab(vm: vm)
                .tabItem { Label("Road", systemImage: "road.lanes") }

            PointsTab(vm: vm)
                .tabItem { Label("Points", systemImage: "mappin.and.ellipse") }

            MapTab(vm: vm)
                .tabItem { Label("Map", systemImage: "map.fill") }

            ScheduleTab()
                .tabItem { Label("Schedule", systemImage: "calendar") }
        }
        .task { await vm.refresh() }
        .sheet(isPresented: $showSettings) { SettingsView(vm: vm) }
    }
}

// MARK: - Tabs

struct HomeTab: View {
    let vm: TripViewModel
    @Binding var manualClosure: Bool
    @Binding var showSettings: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ControlsCard(vm: vm)
                    VerdictCard(vm: vm, verdict: vm.verdict(manualClosure: manualClosure))
                    ManualCard(vm: vm, manualClosure: $manualClosure)
                    Text("Decision aid only. Forecasts are uncertain and roads can close within hours. Always confirm with Caltrans QuickMap and Nevada 511 before you leave.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal)
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Sierra Trip Check")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
            }
            .refreshable { await vm.refresh() }
        }
    }
}

struct RoadTab: View {
    let vm: TripViewModel

    var body: some View {
        NavigationStack {
            ScrollView {
                RoadsSection(vm: vm)
                    .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Road Status")
            .refreshable { await vm.refresh() }
        }
    }
}

struct PointsTab: View {
    let vm: TripViewModel

    var body: some View {
        NavigationStack {
            ScrollView {
                PointsSection(vm: vm)
                    .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Points")
            .refreshable { await vm.refresh() }
        }
    }
}

struct ScheduleTab: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                ScheduleCard()
                    .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Schedule")
        }
    }
}

// MARK: - Controls

struct ControlsCard: View {
    @Bindable var vm: TripViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            DatePicker(vm.departureLabel, selection: $vm.departure, displayedComponents: [.date, .hourAndMinute])
                .environment(\.timeZone, Fmt.pacific)
            VStack(alignment: .leading, spacing: 0) {
                Stepper("Day 1 hours on the road: \(vm.durationHours)", value: $vm.durationHours, in: 4...16)
                Text("(\(vm.day1Label))")
                    .font(.caption)
            }
            VStack(alignment: .leading, spacing: 0) {
                Stepper("Day 2 hours on the road: \(vm.day2DurationHours)", value: $vm.day2DurationHours, in: 4...10)
                Text("(\(vm.day2Label))")
                    .font(.caption)
            }
            HStack {
                Button {
                    Task { await vm.refresh() }
                } label: {
                    Label("Check", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.borderedProminent)
                .disabled(vm.isLoading)
                ProgressView().padding(.leading, 6)
                    .opacity(vm.isLoading ? 1.0 : 0.0)
                Spacer()
                if let t = vm.lastRefresh {
                    Text("Updated \(t.formatted(date: .omitted, time: .shortened))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: - Verdict

struct VerdictCard: View {
    let vm: TripViewModel
    let verdict: Verdict

    private var caption: String {
        var s = "Day 1: \(Fmt.when(vm.window.start)) to \(Fmt.when(vm.window.end)) | Day 2: \(Fmt.when(vm.day2Window.start)) to \(Fmt.when(vm.day2Window.end))"
        if let score = verdict.score { s += String(format: " | risk score %.1f", score) }
        if vm.mode.isDemo { s += " | DEMO" }
        return s
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if vm.results.isEmpty {
                HStack { ProgressView(); Text("Checking conditions...") }
            } else {
                Text(verdict.title)
                    .font(.system(size: 32, weight: .heavy))
                    .foregroundStyle(verdict.level.color)
                Text(caption)
                    .font(.caption).foregroundStyle(.secondary)
                if !vm.roadStatusIsScored && !vm.mode.isDemo {
                    Label("Live chain control and Nevada status are shown below but not scored: your trip is more than 36 hours away.",
                          systemImage: "clock")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(Array(verdict.reasons.enumerated()), id: \.offset) { _, r in
                    Label(r, systemImage: "circle.fill")
                        .labelStyle(BulletLabelStyle())
                        .font(.subheadline)
                }
                Text(verdict.advice).font(.footnote).foregroundStyle(.secondary).padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(verdict.level.color.opacity(vm.results.isEmpty ? 0.0 : 0.12), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(verdict.level.color.opacity(vm.results.isEmpty ? 0 : 0.6), lineWidth: 2))
    }
}

struct BulletLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\u{2022}")
            configuration.title
        }
    }
}

struct ManualCard: View {
    @Bindable var vm: TripViewModel
    @Binding var manualClosure: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Also check Donner Summit (I-80 to Reno route)", isOn: $vm.includeDonner)
            Text("Storm closures and CHP holds can appear on QuickMap before they reach the data feeds.")
                .font(.caption).foregroundStyle(.secondary)
            VStack(spacing: 6) {
                HStack {
                    Link("QuickMap", destination: URL(string: "https://quickmap.dot.ca.gov/")!)
                    Spacer()
                    Link("NVRoads", destination: URL(string: "https://www.nvroads.com/")!)
                }
                HStack {
                    Link("NWS Reno", destination: URL(string: "https://www.weather.gov/rev/")!)
                    Spacer()
                    Link("NWS Sacramento", destination: URL(string: "https://www.weather.gov/sto/")!)
                }
            }
            .font(.footnote)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: - Roads

struct RoadsSection: View {
    let vm: TripViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let r = vm.roads {
                if r.isDemo { Text("Demo data").font(.caption).foregroundStyle(.orange) }
                chainBlock(r)
                closuresBlock(r)
                nevadaBlock(r)
                reportBlock(r)
                if !r.errors.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(r.errors.sorted(by: { $0.key < $1.key }), id: \.key) { k, v in
                            Label("\(k): \(v)", systemImage: "exclamationmark.triangle")
                                .font(.caption).foregroundStyle(.orange)
                        }
                    }
                }
                Text("Caltrans feeds refresh every 1 to 5 minutes. Fetched \(r.fetchedAt.formatted(date: .omitted, time: .shortened)).")
                    .font(.caption2).foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder
    private func chainBlock(_ r: RoadSnapshot) -> some View {
        Text("Chain control (Caltrans)").font(.subheadline.bold())
        if r.chain.isEmpty {
            Text("No chain-control points reported for US-50 or US-395 on this route.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        let deduped = dedupedChain(r.chain)
        LazyVStack(alignment: .leading, spacing: 10) {
            ForEach(Array(deduped.enumerated()), id: \.offset) { _, s in
                VStack(alignment: .leading, spacing: 4) {
                    Text(s.level.label)
                        .font(.caption.bold())
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(s.level.color.opacity(0.18), in: Capsule())
                        .foregroundStyle(s.level.color)
                    Text("\(Fmt.route(s.route)) \(s.location)")
                        .font(.footnote)
                        .lineLimit(2)
                        .truncationMode(.tail)
                    if !s.detail.isEmpty {
                        Text(s.detail)
                            .font(.caption2).foregroundStyle(.secondary)
                            .lineLimit(2)
                            .truncationMode(.tail)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func dedupedChain(_ chain: [ChainSign]) -> [ChainSign] {
        var seen = Set<String>()
        var out: [ChainSign] = []
        for s in chain.sorted(by: { $0.level > $1.level }) {
            let key = "\(s.route)|\(s.location)|\(s.level.rawValue)|\(s.detail)"
            if seen.insert(key).inserted { out.append(s) }
        }
        return out
    }

    @ViewBuilder
    private func closuresBlock(_ r: RoadSnapshot) -> some View {
        Text("Closures during your window (Caltrans)").font(.subheadline.bold())
        if r.closures.isEmpty {
            Text("No planned lane or full closures found on US-50 or US-395 for your window.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        let shown = Array(r.closures.prefix(12))
        ForEach(Array(shown.enumerated()), id: \.offset) { _, c in
            VStack(alignment: .leading, spacing: 1) {
                Text("\(c.blocksTravel ? "FULL CLOSURE" : c.isAncillaryFacility ? "\(c.facility) closed (road stays open)" : "Lane closure") | \(Fmt.route(c.route)) \(c.direction)")
                    .font(.footnote.bold())
                    .foregroundStyle(c.blocksTravel ? Color.red : Color.primary)
                    .lineLimit(2)
                    .truncationMode(.tail)
                Text("\(c.from)\(c.to.isEmpty ? "" : " to \(c.to)") | \(c.work)")
                    .font(.caption)
                    .lineLimit(2)
                    .truncationMode(.tail)
                Text("\(Fmt.when(c.start)) to \(c.end.map { Fmt.when($0) } ?? "indefinite")")
                    .font(.caption2).foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        if r.closures.count > 12 {
            Text("+ \(r.closures.count - 12) more").font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func nevadaBlock(_ r: RoadSnapshot) -> some View {
        Text("Nevada 511 (US-50, US-395)").font(.subheadline.bold())
        if !r.ndotConfigured {
            Text("Add your free Nevada 511 developer key in Settings to include Spooner Summit and Carson Valley road status.")
                .font(.footnote).foregroundStyle(.secondary)
        } else if r.nv.isEmpty && r.errors["Nevada 511"] == nil {
            Text("No matching Nevada road-condition records.").font(.footnote).foregroundStyle(.secondary)
        }
        ForEach(Array(r.nv.enumerated()), id: \.offset) { _, c in
            VStack(alignment: .leading, spacing: 1) {
                Text("\(c.roadway) | \(c.status)")
                    .font(.footnote.bold()).foregroundStyle(c.level == .none ? Color.primary : c.level.color)
                    .lineLimit(2)
                    .truncationMode(.tail)
                if !c.location.isEmpty {
                    Text(c.location).font(.caption)
                        .lineLimit(2)
                        .truncationMode(.tail)
                }
                if !c.secondary.isEmpty {
                    Text(c.secondary.joined(separator: "; ")).font(.caption2).foregroundStyle(.secondary)
                        .lineLimit(2)
                        .truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func reportBlock(_ r: RoadSnapshot) -> some View {
        if !r.report.isEmpty {
            Text("Caltrans text road report (best-effort scrape)").font(.subheadline.bold())
            ForEach(r.report) { l in
                Label("\(l.route): \(l.text)", systemImage: l.isClosure ? "exclamationmark.triangle.fill" : "info.circle")
                    .font(.caption)
                    .foregroundStyle(l.isClosure ? Color.orange : Color.primary)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: - Weather points

struct PointsSection: View {
    let vm: TripViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            let day1 = vm.results.filter { $0.day == 1 }
            let day2 = vm.results.filter { $0.day == 2 }
            if !day1.isEmpty {
                Text("Day 1 — \(vm.day1Label)").font(.headline)
                ForEach(day1) { PointCard(result: $0) }
            }
            if !day2.isEmpty {
                Text("Day 2 — \(vm.day2Label)").font(.headline).padding(.top, day1.isEmpty ? 0 : 8)
                ForEach(day2) { PointCard(result: $0) }
            }
        }
    }
}

struct PointCard: View {
    let result: PointResult

    private var badge: (String, Color) {
        guard let s = result.score.value else { return ("?", .gray) }
        return s >= 6 ? ("HIGH", .red) : s >= 3 ? ("ELEVATED", .orange) : ("LOW", .green)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(result.point.name).font(.subheadline.bold())
                Spacer()
                Text(badge.0).font(.caption.bold())
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(badge.1.opacity(0.18), in: Capsule())
                    .foregroundStyle(badge.1)
            }
            Text("\(result.point.leg) | \(result.point.elevation) | \(result.point.note)")
                .font(.caption).foregroundStyle(.secondary)

            if let e = result.error {
                Label(e, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.red)
            } else if let m = result.metrics {
                metric("Snow in window", m.snowWindowIn.map { String(format: "%.1f\"", $0) })
                metric("Snow prior 48h", String(format: "%.1f\"", m.snowPriorIn))
                metric("Max gust", m.gustMaxMph.map { String(format: "%.0f mph", $0) })
                metric("Low temp", m.tempMinF.map { String(format: "%.0f\u{00B0}F", $0) })
                metric("Ice", String(format: "%.2f\"", m.iceWindowIn))
                if !m.covered {
                    Text("Your date is beyond the current NWS forecast range.")
                        .font(.caption).foregroundStyle(.secondary)
                    if !result.activeNow.isEmpty {
                        Text("Active now: " + result.activeNow.map(\.event).joined(separator: ", "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                ForEach(result.alerts) { a in
                    Text(a.event)
                        .font(.caption.bold())
                        .padding(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background((Scoring.alertPoints(a.event) >= 4 ? Color.red : Color.orange).opacity(0.15),
                                    in: RoundedRectangle(cornerRadius: 6))
                }
                ForEach(result.periods) { p in
                    Text("\(p.name): \(p.summary), \(p.temperature)\u{00B0}, wind \(p.wind)")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
    }

    private func metric(_ label: String, _ value: String?) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value ?? "n/a")
        }
        .font(.footnote)
    }
}

// MARK: - Static guidance

struct ScheduleCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("When to check").font(.headline)
            row("7 days out", "NWS forecasts begin to cover your date. Note storm track and timing. Book refundable lodging.")
            row("72 to 24 hours", "A Winter Storm Watch may appear. Read the NWS Reno and Sacramento forecast discussions. Decide whether to shift the day.")
            row("Under 24 hours", "Warnings and advisories appear. Check 395 wind forecasts. Open this app: road status starts counting inside 36 hours.")
            row("Morning of", "Re-check QuickMap and NVRoads, and look at cameras. Leave early because refreeze is worst at dawn.")
            Divider()
            Text("Plowing: US-50 and I-80 are priority routes and usually bare within a day. US-395 near Bridgeport has far fewer plows: a normal storm clears in about a day, a big wind-driven storm can close it for days. Plowed does not mean dry: shaded canyons, bridges and early mornings keep black ice.")
                .font(.footnote).foregroundStyle(.secondary)
            Text("Chain control: R-1 chains on drive axle (4WD exempt). R-2 chains on all vehicles except 4WD with snow tires on all wheels. R-3 chains on all vehicles, no exceptions.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
    }

    private func row(_ when: String, _ what: String) -> some View {
        HStack(alignment: .top) {
            Text(when).font(.footnote.bold()).frame(width: 110, alignment: .leading)
            Text(what).font(.footnote)
        }
    }
}

struct CheckRow: View {
    let text: String
    @AppStorage private var done: Bool

    init(_ text: String, key: String) {
        self.text = text
        _done = AppStorage(wrappedValue: false, key)
    }

    var body: some View {
        Button { done.toggle() } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(done ? Color.green : Color.secondary)
                Text(text).font(.footnote).foregroundStyle(.primary).multilineTextAlignment(.leading)
            }
        }
        .buttonStyle(.plain)
    }
}

struct PrepCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Pack and plan").font(.headline)
            CheckRow("Chains that fit my tires (check the owner's manual), and I have practiced fitting them", key: "prep0")
            CheckRow("Full tank or full charge, charging stops planned if electric (cold cuts range)", key: "prep1")
            CheckRow("Blanket, warm layers, water, snacks, charger, flashlight, small shovel", key: "prep2")
            CheckRow("Refundable lodging at South Lake Tahoe or Carson Valley as a fallback", key: "prep3")
            CheckRow("Told someone my route and expected arrival (cell coverage is patchy on 395)", key: "prep4")
            CheckRow("Leave early and plan to be off 395 before dark", key: "prep5")
            CheckRow("Fuel up in Bishop or Lone Pine: services are sparse to and from Death Valley", key: "prep6")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: - Settings

struct SettingsView: View {
    @Bindable var vm: TripViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var key = Keychain.get("ndotKey") ?? ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Return trip (Death Valley back to San Francisco)", isOn: $vm.reversed)
                } header: {
                    Text("Trip Direction")
                } footer: {
                    Text("On: Day 1 is the short Death Valley to Lone Pine hop, and Day 2 is the long drive back through Bridgeport to San Francisco.")
                }
                Section {
                    Picker("Data", selection: $vm.mode) {
                        ForEach(DataMode.allCases) { Text($0.label).tag($0) }
                    }
                } header: {
                    Text("Data Source")
                }
                Section {
                    SecureField("Developer key", text: $key)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Link("Get a free key (nvroads.com/developers)", destination: URL(string: "https://www.nvroads.com/developers/doc")!)
                } header: {
                    Text("Nevada 511")
                } footer: {
                    Text("Adds Nevada road status for US-50 over Spooner Summit and US-395 through Carson Valley. The key is stored in the iOS Keychain. Nevada limits calls to 10 per minute.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) {
                        Keychain.set(key.trimmingCharacters(in: .whitespacesAndNewlines), for: "ndotKey")
                        dismiss()
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() }
                }
            }
        }
    }
}
