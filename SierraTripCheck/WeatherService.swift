import Foundation

// MARK: - NWS response shapes (only what we use)

struct NWSPointsResponse: Decodable {
    struct Props: Decodable {
        let forecastGridData: String
        let forecast: String?
    }
    let properties: Props
}

struct NWSLayerValue: Decodable {
    let validTime: String
    let value: Double?
}

struct NWSLayer: Decodable {
    let values: [NWSLayerValue]
}

struct NWSGridResponse: Decodable {
    struct Props: Decodable {
        let snowfallAmount: NWSLayer?
        let windGust: NWSLayer?
        let temperature: NWSLayer?
        let iceAccumulation: NWSLayer?
    }
    let properties: Props
}

struct NWSAlertsResponse: Decodable {
    struct Feature: Decodable {
        struct Props: Decodable {
            let event: String?
            let headline: String?
            let onset: String?
            let effective: String?
            let ends: String?
            let expires: String?
        }
        let id: String?
        let properties: Props
    }
    let features: [Feature]
}

struct NWSForecastResponse: Decodable {
    struct Period: Decodable {
        let name: String
        let startTime: String
        let endTime: String
        let temperature: Int
        let windSpeed: String
        let shortForecast: String
    }
    struct Props: Decodable { let periods: [Period] }
    let properties: Props
}

// MARK: - Service

enum WeatherService {
    enum Agg { case sum, maximum, minimum }

    static func result(for point: RoutePoint, window: DateInterval) async -> PointResult {
        do {
            let pointsURL = URL(string: "https://api.weather.gov/points/\(point.latitude),\(point.longitude)")!
            let meta: NWSPointsResponse = try await HTTP.json(pointsURL, accept: "application/geo+json")
            guard let gridURL = URL(string: meta.properties.forecastGridData) else {
                throw HTTPError.status(0, "api.weather.gov (bad grid URL)")
            }
            let alertsURL = URL(string: "https://api.weather.gov/alerts/active?point=\(point.latitude),\(point.longitude)")!
            let forecastURL = meta.properties.forecast.flatMap { URL(string: $0) }

            async let gridTask: NWSGridResponse = HTTP.json(gridURL, accept: "application/geo+json")
            async let alertsTask: NWSAlertsResponse? = try? HTTP.json(alertsURL, accept: "application/geo+json")
            async let forecastTask: NWSForecastResponse? = optionalForecast(forecastURL)

            let grid = try await gridTask
            let alertsResp = await alertsTask
            let forecastResp = await forecastTask

            let m = metrics(from: grid, window: window)
            let active: [AlertInfo] = (alertsResp?.features ?? []).compactMap { f in
                guard let ev = f.properties.event else { return nil }
                return AlertInfo(id: f.id ?? UUID().uuidString,
                                 event: ev,
                                 headline: f.properties.headline,
                                 onset: DateParsing.iso(f.properties.onset ?? f.properties.effective),
                                 ends: DateParsing.iso(f.properties.ends ?? f.properties.expires))
            }
            let overlapping = active.filter {
                ($0.onset ?? .distantPast) < window.end && ($0.ends ?? .distantFuture) > window.start
            }
            let periods: [ForecastPeriod] = (forecastResp?.properties.periods ?? []).compactMap { p in
                guard let s = DateParsing.iso(p.startTime), let e = DateParsing.iso(p.endTime),
                      e > window.start, s < window.end else { return nil }
                return ForecastPeriod(id: p.startTime, name: p.name, summary: p.shortForecast,
                                      temperature: p.temperature, wind: p.windSpeed)
            }
            let scoreAlerts = m.covered ? overlapping : []
            return PointResult(point: point, metrics: m, alerts: scoreAlerts, activeNow: active,
                               periods: Array(periods.prefix(3)), error: nil,
                               score: Scoring.score(m, alerts: scoreAlerts))
        } catch {
            return PointResult(point: point, metrics: nil, error: error.localizedDescription,
                               score: PointScore(value: nil, why: ["Could not load"]))
        }
    }

    private static func optionalForecast(_ url: URL?) async -> NWSForecastResponse? {
        guard let url else { return nil }
        return try? await HTTP.json(url, accept: "application/geo+json")
    }

    static func metrics(from grid: NWSGridResponse, window: DateInterval) -> WeatherMetrics {
        let p = grid.properties
        let a = window.start, b = window.end
        let prior = a.addingTimeInterval(-48 * 3600)
        let dataEnd = [p.snowfallAmount, p.windGust, p.temperature].compactMap { layerEnd($0) }.max() ?? .distantPast

        let snow = aggregate(p.snowfallAmount, from: a, to: b, .sum).map { $0 / 25.4 }
        let snowPrior = (aggregate(p.snowfallAmount, from: prior, to: a, .sum) ?? 0) / 25.4
        let ice = (aggregate(p.iceAccumulation, from: a, to: b, .sum) ?? 0) / 25.4
        let gust = aggregate(p.windGust, from: a, to: b, .maximum).map { $0 * 0.621371 }
        let temp = aggregate(p.temperature, from: a, to: b, .minimum).map { $0 * 9 / 5 + 32 }
        let covered = dataEnd >= a && (snow != nil || gust != nil || temp != nil)
        return WeatherMetrics(covered: covered, snowWindowIn: snow, snowPriorIn: snowPrior,
                              iceWindowIn: ice, gustMaxMph: gust, tempMinF: temp)
    }

    static func layerEnd(_ layer: NWSLayer?) -> Date? {
        layer?.values.compactMap { DateParsing.interval($0.validTime)?.end }.max()
    }

    /// Aggregates a gridpoint layer over [a, b]. Sums are pro-rated by overlap.
    static func aggregate(_ layer: NWSLayer?, from a: Date, to b: Date, _ mode: Agg) -> Double? {
        guard let layer else { return nil }
        var sum = 0.0
        var hi: Double?
        var lo: Double?
        var covered = 0.0
        for v in layer.values {
            guard let val = v.value, let t = DateParsing.interval(v.validTime) else { continue }
            let s = max(a, t.start), e = min(b, t.end)
            guard e > s else { continue }
            let overlap = e.timeIntervalSince(s)
            covered += overlap
            sum += val * overlap / t.duration
            hi = hi.map { Swift.max($0, val) } ?? val
            lo = lo.map { Swift.min($0, val) } ?? val
        }
        guard covered > 0 else { return nil }
        switch mode {
        case .sum: return sum
        case .maximum: return hi
        case .minimum: return lo
        }
    }
}
