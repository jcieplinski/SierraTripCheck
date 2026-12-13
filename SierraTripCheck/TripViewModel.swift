import Foundation
import Observation

@MainActor
@Observable
final class TripViewModel {
    var departure: Date = TripViewModel.defaultDeparture()
    var durationHours = 6
    var day2DurationHours = 6
    var includeDonner = false
    var mode: DataMode = .live

    /// false = San Francisco -> Bridgeport -> Death Valley (outbound). true = Death Valley -> Lone Pine
    /// -> San Francisco, the drive home the way you came.
    var reversed = false {
        didSet {
            guard reversed != oldValue else { return }
            // The home leg splits unevenly: a short hop out of Death Valley, then one long day
            // back over the Sierra, so the sensible default hours-on-the-road flip too.
            if reversed {
                durationHours = 3
                day2DurationHours = 8
            } else {
                durationHours = 6
                day2DurationHours = 6
            }
        }
    }

    var results: [PointResult] = []
    var roads: RoadSnapshot?
    var isLoading = false
    var lastRefresh: Date?

    var window: DateInterval {
        DateInterval(start: departure, duration: Double(durationHours) * 3600)
    }

    /// The second day always starts the next morning, after the overnight stay wherever day 1 ends.
    var day2Window: DateInterval {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = Fmt.pacific
        let start = cal.date(byAdding: .day, value: 1, to: departure) ?? departure.addingTimeInterval(24 * 3600)
        return DateInterval(start: start, duration: Double(day2DurationHours) * 3600)
    }

    /// Chain control and Nevada conditions describe *now*, so they only count when you leave within ~36 hours.
    var roadStatusIsScored: Bool {
        mode.isDemo || (departure.timeIntervalSinceNow < 36 * 3600 && window.end > Date())
    }

    /// San Francisco-side points: Placerville through Bridgeport (plus Donner if toggled on).
    var points: [RoutePoint] {
        var p = RouteCatalog.core
        if includeDonner { p.insert(RouteCatalog.donner, at: 1) }
        return p
    }

    /// Bridgeport-side points: Conway Summit through the Death Valley approach.
    var southPoints: [RoutePoint] { RouteCatalog.southbound }

    private var returnSplitIndex: Int? {
        RouteCatalog.southbound.firstIndex { $0.id == RouteCatalog.returnSplitID }
    }

    /// Return trip, day 1: the short hop from Death Valley up to Lone Pine.
    private var returnDay1: [RoutePoint] {
        guard let idx = returnSplitIndex else { return RouteCatalog.southbound }
        return Array(RouteCatalog.southbound[idx...])
    }

    /// Return trip, day 2: Lone Pine all the way back through Bridgeport to San Francisco.
    private var returnDay2: [RoutePoint] {
        guard let idx = returnSplitIndex else { return points }
        return Array(RouteCatalog.southbound[..<idx]) + points
    }

    var day1Points: [RoutePoint] { reversed ? returnDay1 : points }
    var day2Points: [RoutePoint] { reversed ? returnDay2 : southPoints }

    var day1Label: String { reversed ? "Death Valley to Lone Pine" : "to Bridgeport" }
    var day2Label: String { reversed ? "Lone Pine to home via Bridgeport" : "Bridgeport to Death Valley" }
    var departureLabel: String { reversed ? "Depart" : "Depart" }

    func verdict(manualClosure: Bool) -> Verdict {
        Scoring.verdict(points: results, roads: roads, live: roadStatusIsScored, manualClosure: manualClosure,
                        day1Label: day1Label, day2Label: day2Label)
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
        let w2 = day2Window
        let day1Pts = day1Points
        let day2Pts = day2Points
        let m = mode
        let donner = includeDonner

        if m.isDemo {
            results = day1Pts.map { pt -> PointResult in
                var r = DemoData.result(for: pt, mode: m)
                r.day = 1
                return r
            } + day2Pts.map { pt -> PointResult in
                var r = DemoData.result(for: pt, mode: m)
                r.day = 2
                return r
            }
            roads = DemoData.roads(mode: m)
            lastRefresh = Date()
            return
        }

        let key = Keychain.get("ndotKey") ?? ""
        let roadWindow = DateInterval(start: w.start, end: w2.end)
        async let roadTask = RoadService.fetch(window: roadWindow, includeDonner: donner, ndotKey: key)

        let legs: [(RoutePoint, DateInterval, Int)] = day1Pts.map { ($0, w, 1) } + day2Pts.map { ($0, w2, 2) }
        let collected: [(Int, PointResult)] = await withTaskGroup(of: (Int, PointResult).self) { group in
            for (i, leg) in legs.enumerated() {
                group.addTask {
                    var r = await WeatherService.result(for: leg.0, window: leg.1)
                    r.day = leg.2
                    return (i, r)
                }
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
