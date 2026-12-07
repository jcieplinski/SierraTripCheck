import Foundation

/// Synthetic scenarios so the verdict logic can be exercised before NWS covers the travel date.
enum DemoData {
    static func result(for p: RoutePoint, mode: DataMode) -> PointResult {
        let high = RouteCatalog.highPoints.contains(p.id)
        let m: WeatherMetrics
        var alerts: [AlertInfo] = []

        switch mode {
        case .live, .quiet:
            m = WeatherMetrics(covered: true, snowWindowIn: 0, snowPriorIn: 0, iceWindowIn: 0,
                               gustMaxMph: high ? 18 : 10, tempMinF: high ? 30 : 45)
        case .moderate:
            m = WeatherMetrics(covered: true, snowWindowIn: high ? 0.5 : 0, snowPriorIn: high ? 10 : 1, iceWindowIn: 0,
                               gustMaxMph: high ? 38 : 15, tempMinF: high ? 22 : 36)
            if p.id == "echo" || p.id == "bri" { alerts = [alert("Wind Advisory", p.id)] }
        case .big:
            let snow: Double = p.id == "plv" ? 0 : p.id == "min" ? 4 : p.id == "wal" ? 9 : high ? 16 : 3
            m = WeatherMetrics(covered: true, snowWindowIn: snow, snowPriorIn: high ? 14 : 2, iceWindowIn: 0,
                               gustMaxMph: (p.id == "bri" || p.id == "min") ? 52 : high ? 40 : 20, tempMinF: high ? 24 : 38)
            if ["echo", "slt", "spo", "bri", "wal", "don"].contains(p.id) { alerts = [alert("Winter Storm Warning", p.id)] }
            if p.id == "min" { alerts = [alert("Winter Weather Advisory", p.id)] }
        }
        return PointResult(point: p, metrics: m, alerts: alerts, activeNow: alerts, periods: [], error: nil,
                           score: Scoring.score(m, alerts: alerts))
    }

    static func roads(mode: DataMode) -> RoadSnapshot {
        func sign(_ id: String, _ route: String, _ name: String, _ status: String) -> ChainSign {
            ChainSign(id: id, route: route, location: name, county: "", direction: "",
                      statusRaw: status, level: ChainLevel.parse(caltransStatus: status),
                      detail: "Demo data", updated: "")
        }
        var s = RoadSnapshot()
        s.isDemo = true
        switch mode {
        case .live, .quiet:
            s.chain = [sign("d1", "50", "Echo Summit (demo)", "R-0"), sign("d2", "395", "Bridgeport (demo)", "R-0")]
        case .moderate:
            s.chain = [sign("d1", "50", "Echo Summit (demo)", "R-2"), sign("d2", "395", "Bridgeport (demo)", "R-0")]
        case .big:
            s.chain = [sign("d1", "50", "Echo Summit (demo)", "R-3"), sign("d2", "395", "Bridgeport (demo)", "RC")]
        }
        return s
    }

    private static func alert(_ event: String, _ id: String) -> AlertInfo {
        AlertInfo(id: "demo-\(event)-\(id)", event: event, headline: "Demo alert", onset: nil, ends: nil)
    }
}
