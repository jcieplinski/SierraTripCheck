import Foundation
import Observation

@MainActor
@Observable
final class TripViewModel {
    var departure: Date = TripViewModel.defaultDeparture()
    var durationHours = 9
    var includeDonner = false
    var mode: DataMode = .live

    var results: [PointResult] = []
    var roads: RoadSnapshot?
    var isLoading = false
    var lastRefresh: Date?

    var window: DateInterval {
        DateInterval(start: departure, duration: Double(durationHours) * 3600)
    }

    /// Chain control and Nevada conditions describe *now*, so they only count when you leave within ~36 hours.
    var roadStatusIsScored: Bool {
        mode.isDemo || (departure.timeIntervalSinceNow < 36 * 3600 && window.end > Date())
    }

    var points: [RoutePoint] {
        var p = RouteCatalog.core
        if includeDonner { p.insert(RouteCatalog.donner, at: 1) }
        return p
    }

    func verdict(manualClosure: Bool) -> Verdict {
        Scoring.verdict(points: results, roads: roads, live: roadStatusIsScored, manualClosure: manualClosure)
    }

    static func defaultDeparture() -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = Fmt.pacific
        var comps = DateComponents(year: 2026, month: 12, day: 27, hour: 7, minute: 0)
        comps.timeZone = Fmt.pacific
        if let d = cal.date(from: comps), d > Date() { return d }
        let tomorrow = cal.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        return cal.date(bySettingHour: 7, minute: 0, second: 0, of: tomorrow) ?? tomorrow
    }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        let w = window
        let pts = points
        let m = mode
        let donner = includeDonner

        if m.isDemo {
            results = pts.map { DemoData.result(for: $0, mode: m) }
            roads = DemoData.roads(mode: m)
            lastRefresh = Date()
            return
        }

        let key = Keychain.get("ndotKey") ?? ""
        async let roadTask = RoadService.fetch(window: w, includeDonner: donner, ndotKey: key)

        let collected: [(Int, PointResult)] = await withTaskGroup(of: (Int, PointResult).self) { group in
            for (i, p) in pts.enumerated() {
                group.addTask { (i, await WeatherService.result(for: p, window: w)) }
            }
            var acc: [(Int, PointResult)] = []
            for await item in group { acc.append(item) }
            return acc
        }
        results = collected.sorted { $0.0 < $1.0 }.map { $0.1 }
        roads = await roadTask
        lastRefresh = Date()
    }
}
