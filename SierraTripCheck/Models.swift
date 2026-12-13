import Foundation

// MARK: - Route

struct RoutePoint: Identifiable, Hashable {
    let id: String
    let name: String
    let leg: String
    let elevation: String
    let note: String
    let latitude: Double
    let longitude: Double
}

enum RouteCatalog {
    static let core: [RoutePoint] = [
        RoutePoint(id: "plv", name: "Placerville (foothills)", leg: "US-50", elevation: "1,900 ft",
                   note: "Rain, fog and flooding; snow is rare", latitude: 38.7296, longitude: -120.7985),
        RoutePoint(id: "echo", name: "Echo Summit", leg: "US-50", elevation: "7,382 ft",
                   note: "Chain controls and avalanche holds", latitude: 38.8140, longitude: -120.0310),
        RoutePoint(id: "slt", name: "South Lake Tahoe / Meyers", leg: "US-50", elevation: "6,300 ft",
                   note: "Lake effect snow, slick town roads", latitude: 38.8546, longitude: -120.0040),
        RoutePoint(id: "spo", name: "Spooner Summit", leg: "US-50 (NV)", elevation: "7,146 ft",
                   note: "Last pass before Carson Valley", latitude: 39.1000, longitude: -119.9030),
        RoutePoint(id: "min", name: "Carson Valley (Minden)", leg: "US-395", elevation: "4,700 ft",
                   note: "Start of 395 south; wind and ice", latitude: 38.9540, longitude: -119.7650),
        RoutePoint(id: "wal", name: "Walker / Walker Canyon", leg: "US-395", elevation: "5,400 ft",
                   note: "Narrow canyon: ice and rockfall", latitude: 38.5260, longitude: -119.4540),
        RoutePoint(id: "bri", name: "Bridgeport", leg: "US-395", elevation: "6,470 ft",
                   note: "Wind-prone, slow to plow after storms", latitude: 38.2577, longitude: -119.2291)
    ]

    static let donner = RoutePoint(id: "don", name: "Donner Summit (I-80)", leg: "I-80", elevation: "7,239 ft",
                                   note: "Only on the I-80 to Reno alternative", latitude: 39.3170, longitude: -120.3280)

    /// South of Bridgeport to Death Valley. Ordered north to south; `returnSplitID` is where the
    /// *return* trip's two days divide (everything from that point south is the short "day 1" home,
    /// i.e. Death Valley to Lone Pine; everything before it joins `core` as the long "day 2" home).
    static let southbound: [RoutePoint] = [
        RoutePoint(id: "conway", name: "Conway Summit", leg: "US-395", elevation: "8,143 ft",
                   note: "Steepest climb south of Bridgeport; first to ice and close", latitude: 38.0870, longitude: -119.1711),
        RoutePoint(id: "leev", name: "Lee Vining / Mono Basin", leg: "US-395", elevation: "6,780 ft",
                   note: "Open high desert; wind and black ice off the lake", latitude: 37.9586, longitude: -119.1220),
        RoutePoint(id: "sherwin", name: "Mammoth / Sherwin Grade", leg: "US-395", elevation: "7,000 ft",
                   note: "Heaviest snow totals on this leg; chain control common", latitude: 37.5960, longitude: -118.8720),
        RoutePoint(id: "bishop", name: "Bishop", leg: "US-395", elevation: "4,150 ft",
                   note: "Usually clear; last fuel and supplies before Death Valley", latitude: 37.3639, longitude: -118.3953),
        RoutePoint(id: "lonepine", name: "Lone Pine", leg: "US-395", elevation: "3,727 ft",
                   note: "Turnoff for CA-190 east to Death Valley", latitude: 36.6058, longitude: -118.0623),
        RoutePoint(id: "panamint", name: "Towne Pass / Death Valley approach", leg: "CA-190", elevation: "4,956 ft",
                   note: "Can ice overnight; flash-flood washouts possible after rain, even with no snow", latitude: 36.3850, longitude: -117.1800)
    ]

    static let returnSplitID = "lonepine"

    static let highPoints: Set<String> = ["echo", "spo", "don", "bri", "slt", "wal", "conway", "sherwin", "panamint"]
}

// MARK: - Weather

struct WeatherMetrics {
    var covered: Bool
    var snowWindowIn: Double?
    var snowPriorIn: Double
    var iceWindowIn: Double
    var gustMaxMph: Double?
    var tempMinF: Double?
}

struct AlertInfo: Identifiable, Hashable {
    let id: String
    let event: String
    let headline: String?
    let onset: Date?
    let ends: Date?
}

struct ForecastPeriod: Identifiable, Hashable {
    let id: String
    let name: String
    let summary: String
    let temperature: Int
    let wind: String
}

struct PointScore {
    var value: Double?
    var why: [String]
}

struct PointResult: Identifiable {
    var id: String { point.id }
    let point: RoutePoint
    var metrics: WeatherMetrics?
    var alerts: [AlertInfo] = []
    var activeNow: [AlertInfo] = []
    var periods: [ForecastPeriod] = []
    var error: String?
    var score: PointScore
    /// Which leg of the trip this point was scored for. Assigned by TripViewModel, since the same
    /// point can fall on either day depending on trip direction (outbound vs. the drive home).
    var day: Int = 1
}

// MARK: - Roads

enum ChainLevel: Int, Comparable {
    case none = 0, r1, r2, r3, held, closed, unknown

    static func < (a: ChainLevel, b: ChainLevel) -> Bool { a.rawValue < b.rawValue }

    var label: String {
        switch self {
        case .none: return "No restrictions"
        case .r1: return "R-1"
        case .r2: return "R-2"
        case .r3: return "R-3"
        case .held: return "Traffic held / escorted"
        case .closed: return "CLOSED"
        case .unknown: return "Not reported"
        }
    }

    /// Extra risk points. R-1/R-2 only raise the verdict to caution (see Scoring) so the same storm isn't double-counted.
    var bonus: Double { self == .r3 ? 3 : 0 }

    var isHard: Bool { self == .held || self == .closed }

    /// Decodes the Caltrans chain-control status codes (R-0..R-3, RC, ESC, HT, etc.).
    static func parse(caltransStatus raw: String) -> ChainLevel {
        let s = raw.uppercased().replacingOccurrences(of: " ", with: "")
        switch s {
        case "", "R-0", "R0", "W", "NOTREPORTED":
            return s == "NOTREPORTED" ? .unknown : .none
        case "R-1", "R1", "R-1MODIFIED", "R1MODIFIED": return .r1
        case "R-2", "R2": return .r2
        case "R-3", "R3": return .r3
        case "RC", "ROADCLOSED": return .closed
        case "ESC", "HT", "VM": return .held
        // Truck-only controls (Donner): not restrictions for cars.
        case "TH", "TS", "TTA", "TTS", "TTSD", "MIN", "MAX": return .none
        default: return .unknown
        }
    }

    /// Best-effort reading of Nevada 511 free-text road status.
    static func parse(nevadaStatus raw: String) -> ChainLevel {
        let t = raw.lowercased()
        if t.contains("closed") || t.contains("holding traffic") { return .closed }
        if t.contains("chain") || t.contains("traction") {
            if t.contains("truck") && !t.contains("all vehicles") { return .none }
            if t.contains("except") || t.contains("snow tire") { return .r2 }
            return .r3
        }
        return .none
    }
}

struct ChainSign: Identifiable {
    let id: String
    let route: String
    let location: String
    let county: String
    let direction: String
    let statusRaw: String
    let level: ChainLevel
    let detail: String
    let updated: String
}

struct ClosureItem: Identifiable {
    let id: String
    let route: String
    let county: String
    let from: String
    let to: String
    let direction: String
    let type: String
    let work: String
    let lanes: String
    let facility: String
    let start: Date
    let end: Date?
    /// Caltrans marks this "Full" per its own type code, which may just mean an ancillary facility (see below).
    let isFull: Bool

    /// Rest areas, vista points, weigh stations and chain-up areas can show as "Full" closures
    /// while the through lanes stay open; only count a closure as blocking if it isn't one of those.
    private static let ancillaryFacilities = ["rest area", "vista point", "weigh station", "chain install area", "chain up area"]
    var isAncillaryFacility: Bool { Self.ancillaryFacilities.contains { facility.lowercased().contains($0) } }
    var blocksTravel: Bool { isFull && !isAncillaryFacility }
}

struct NVCondition: Identifiable {
    let id: String
    let roadway: String
    let area: String
    let location: String
    let status: String
    let secondary: [String]
    let level: ChainLevel
    let updated: Date?
}

struct ReportLine: Identifiable {
    let id = UUID()
    let route: String
    let text: String
    let isClosure: Bool
}

struct RoadSnapshot {
    var chain: [ChainSign] = []
    var closures: [ClosureItem] = []
    var nv: [NVCondition] = []
    var report: [ReportLine] = []
    var errors: [String: String] = [:]
    var ndotConfigured = false
    var fetchedAt = Date()
    var isDemo = false
}

// MARK: - Verdict

enum Level: String {
    case go, caution, noGo, unknown
}

struct Verdict {
    let level: Level
    let title: String
    let score: Double?
    let reasons: [String]
    let advice: String
}

enum DataMode: String, CaseIterable, Identifiable {
    case live, quiet, moderate, big
    var id: String { rawValue }
    var label: String {
        switch self {
        case .live: return "Live data"
        case .quiet: return "Demo: quiet day"
        case .moderate: return "Demo: storm the day before"
        case .big: return "Demo: big storm on travel day"
        }
    }
    var isDemo: Bool { self != .live }
}
