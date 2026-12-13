import Foundation

// MARK: - Caltrans CWWP2 chain control (cc) shapes

struct CCFile: Decodable { let data: [CCEntry] }
struct CCEntry: Decodable { let cc: CCRecord }

struct CCRecord: Decodable {
    struct Location: Decodable {
        let district: FlexString?
        let locationName: FlexString?
        let nearbyPlace: FlexString?
        let longitude: FlexString?
        let latitude: FlexString?
        let direction: FlexString?
        let county: FlexString?
        let route: FlexString?
    }
    struct StatusData: Decodable {
        struct Stamp: Decodable {
            let statusDate: FlexString?
            let statusTime: FlexString?
        }
        let statusTimestamp: Stamp?
        let status: FlexString?
        let statusDescription: FlexString?
    }
    let index: FlexString?
    let location: Location?
    let inService: FlexString?
    let statusData: StatusData?
}

// MARK: - Caltrans CWWP2 lane closure system (lcs) shapes

struct LCSFile: Decodable { let data: [LCSEntry] }
struct LCSEntry: Decodable { let lcs: LCSRecord }

struct LCSRecord: Decodable {
    struct Location: Decodable {
        struct Begin: Decodable {
            let beginLocationName: FlexString?
            let beginNearbyPlace: FlexString?
            let beginLatitude: FlexString?
            let beginLongitude: FlexString?
            let beginCounty: FlexString?
            let beginRoute: FlexString?
        }
        struct End: Decodable {
            let endLocationName: FlexString?
            let endNearbyPlace: FlexString?
        }
        let travelFlowDirection: FlexString?
        let begin: Begin?
        let end: End?
    }
    struct Closure: Decodable {
        struct Stamp: Decodable {
            let closureStartEpoch: FlexString?
            let closureEndEpoch: FlexString?
            let isClosureEndIndefinite: FlexString?
        }
        struct Code1097: Decodable { let isCode1097: FlexString? }
        struct Code1098: Decodable { let isCode1098: FlexString? }
        struct Code1022: Decodable { let isCode1022: FlexString? }
        let closureID: FlexString?
        let closureTimestamp: Stamp?
        let facility: FlexString?
        let typeOfClosure: FlexString?
        let typeOfWork: FlexString?
        let lanesClosed: FlexString?
        let totalExistingLanes: FlexString?
        let code1098: Code1098?
        let code1022: Code1022?
    }
    let index: FlexString?
    let location: Location?
    let closure: Closure?
}

// MARK: - Nevada 511 shape

struct NVRoadCondition: Decodable {
    let id: Int?
    let locationDescription: String?
    let overallStatus: String?
    let secondaryConditions: [String]?
    let areaName: String?
    let roadwayName: String?
    let lastUpdated: Int?

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case locationDescription = "LocationDescription"
        case overallStatus = "Overall Status"
        case secondaryConditions = "Secondary Conditions"
        case areaName = "AreaName"
        case roadwayName = "RoadwayName"
        case lastUpdated = "LastUpdated"
    }
}

// MARK: - Service

enum RoadService {
    static let ccD3 = URL(string: "https://cwwp2.dot.ca.gov/data/d3/cc/ccStatusD03.json")!
    static let ccD9 = URL(string: "https://cwwp2.dot.ca.gov/data/d9/cc/ccStatusD09.json")!
    static let lcsD3 = URL(string: "https://cwwp2.dot.ca.gov/data/d3/lcs/lcsStatusD03.json")!
    static let lcsD9 = URL(string: "https://cwwp2.dot.ca.gov/data/d9/lcs/lcsStatusD09.json")!

    static func fetch(window: DateInterval, includeDonner: Bool, ndotKey: String) async -> RoadSnapshot {
        async let cc3 = capture { try await loadChain(ccD3, includeDonner: includeDonner) }
        async let cc9 = capture { try await loadChain(ccD9, includeDonner: includeDonner) }
        async let lc3 = capture { try await loadClosures(lcsD3, window: window, includeDonner: includeDonner) }
        async let lc9 = capture { try await loadClosures(lcsD9, window: window, includeDonner: includeDonner) }
        async let nv = capture { try await loadNevada(key: ndotKey, includeDonner: includeDonner) }
        async let r50 = capture { try await loadReport(route: "50", includeDonner: includeDonner) }
        async let r395 = capture { try await loadReport(route: "395", includeDonner: includeDonner) }
        async let r80 = capture { try await loadReport(route: "80", includeDonner: includeDonner) }
        async let r190 = capture { try await loadReport(route: "190", includeDonner: includeDonner) }

        let resCC3 = await cc3
        let resCC9 = await cc9
        let resLC3 = await lc3
        let resLC9 = await lc9
        let resNV = await nv
        let resR50 = await r50
        let resR395 = await r395
        let resR80 = await r80
        let resR190 = await r190

        var errors: [String: String] = [:]
        func value<T>(_ r: Result<T, Error>, _ label: String) -> T? {
            switch r {
            case .success(let v): return v
            case .failure(let e):
                errors[label] = e.localizedDescription
                return nil
            }
        }

        var snap = RoadSnapshot()
        snap.ndotConfigured = !ndotKey.isEmpty
        snap.chain += value(resCC3, "Caltrans D3 chain control") ?? []
        snap.chain += value(resCC9, "Caltrans D9 chain control") ?? []
        snap.closures += value(resLC3, "Caltrans D3 closures") ?? []
        snap.closures += value(resLC9, "Caltrans D9 closures") ?? []
        if snap.ndotConfigured {
            snap.nv += value(resNV, "Nevada 511") ?? []
        }
        snap.report += value(resR50, "Caltrans road report US-50") ?? []
        snap.report += value(resR395, "Caltrans road report US-395") ?? []
        snap.report += value(resR80, "Caltrans road report I-80") ?? []
        snap.report += value(resR190, "Caltrans road report CA-190") ?? []
        snap.errors = errors
        snap.fetchedAt = Date()
        return snap
    }

    private static func capture<T>(_ work: () async throws -> T) async -> Result<T, Error> {
        do { return .success(try await work()) } catch { return .failure(error) }
    }

    // MARK: Chain control

    private static func loadChain(_ url: URL, includeDonner: Bool) async throws -> [ChainSign] {
        let f: CCFile = try await HTTP.json(url)
        return parseChain(f, includeDonner: includeDonner)
    }

    static func digits(_ s: String?) -> String { (s ?? "").filter(\.isNumber) }

    static func parseChain(_ f: CCFile, includeDonner: Bool) -> [ChainSign] {
        var out: [ChainSign] = []
        for entry in f.data {
            let r = entry.cc
            let route = digits(r.location?.route?.value)
            guard route == "50" || route == "395" || route == "190" || (includeDonner && route == "80") else { continue }
            if route == "395" {
                // The stretch from the Nevada line south through Bridgeport to Lone Pine (covers both
                // the overnight-in-Bridgeport leg and the next day's drive toward Death Valley).
                guard let lat = Double(r.location?.latitude?.value ?? ""), lat >= 36.2 else { continue }
            }
            if route == "190" {
                // CA-190 is non-contiguous; only keep the Death Valley / Panamint segment, not the
                // separate stretch far to the west near Porterville.
                guard let lon = Double(r.location?.longitude?.value ?? ""), lon >= -117.6 else { continue }
            }
            if (r.inService?.value.lowercased() ?? "true") == "false" { continue }
            let raw = r.statusData?.status?.value ?? "Not Reported"
            let stamp = r.statusData?.statusTimestamp
            let updated = [stamp?.statusDate?.value, stamp?.statusTime?.value].compactMap { $0 }.joined(separator: " ")
            let name = r.location?.locationName?.value ?? r.location?.nearbyPlace?.value ?? "Chain control point"
            out.append(ChainSign(id: r.index?.value ?? UUID().uuidString,
                                 route: route,
                                 location: name,
                                 county: r.location?.county?.value ?? "",
                                 direction: r.location?.direction?.value ?? "",
                                 statusRaw: raw,
                                 level: ChainLevel.parse(caltransStatus: raw),
                                 detail: r.statusData?.statusDescription?.value ?? "",
                                 updated: updated))
        }
        return out
    }

    // MARK: Lane / full closures (planned and active)

    private static func loadClosures(_ url: URL, window: DateInterval, includeDonner: Bool) async throws -> [ClosureItem] {
        let f: LCSFile = try await HTTP.json(url)
        return parseClosures(f, window: window, includeDonner: includeDonner)
    }

    static func parseClosures(_ f: LCSFile, window: DateInterval, includeDonner: Bool) -> [ClosureItem] {
        var out: [ClosureItem] = []
        for entry in f.data {
            let r = entry.lcs
            guard let c = r.closure, let b = r.location?.begin else { continue }
            let route = digits(b.beginRoute?.value)
            guard route == "50" || route == "395" || route == "190" || (includeDonner && route == "80") else { continue }
            if route == "395" {
                guard let lat = Double(b.beginLatitude?.value ?? ""), lat >= 36.2 else { continue }
            }
            if route == "190" {
                guard let lon = Double(b.beginLongitude?.value ?? ""), lon >= -117.6 else { continue }
            }
            if c.code1022?.isCode1022?.value.lowercased() == "true" { continue }   // cancelled
            if c.code1098?.isCode1098?.value.lowercased() == "true" { continue }   // ended
            guard let startEpoch = Double(c.closureTimestamp?.closureStartEpoch?.value ?? "") else { continue }
            let start = Date(timeIntervalSince1970: startEpoch)
            let indefinite = c.closureTimestamp?.isClosureEndIndefinite?.value.lowercased() == "true"
            let endEpoch = Double(c.closureTimestamp?.closureEndEpoch?.value ?? "")
            let end: Date? = (indefinite || endEpoch == nil) ? nil : Date(timeIntervalSince1970: endEpoch!)
            guard start <= window.end, (end ?? .distantFuture) >= window.start else { continue }
            let type = c.typeOfClosure?.value ?? ""
            out.append(ClosureItem(id: c.closureID?.value ?? r.index?.value ?? UUID().uuidString,
                                   route: route,
                                   county: b.beginCounty?.value ?? "",
                                   from: b.beginLocationName?.value ?? b.beginNearbyPlace?.value ?? "",
                                   to: r.location?.end?.endLocationName?.value ?? r.location?.end?.endNearbyPlace?.value ?? "",
                                   direction: r.location?.travelFlowDirection?.value ?? "",
                                   type: type,
                                   work: c.typeOfWork?.value ?? "",
                                   lanes: c.lanesClosed?.value ?? "",
                                   facility: c.facility?.value ?? "",
                                   start: start,
                                   end: end,
                                   isFull: type.lowercased().contains("full")))
        }
        return out.sorted { $0.blocksTravel && !$1.blocksTravel }
    }

    // MARK: Nevada 511 (optional, needs a free developer key)

    private static func loadNevada(key: String, includeDonner: Bool) async throws -> [NVCondition] {
        guard !key.isEmpty else { return [] }
        var lastError: Error = HTTPError.status(0, "nvroads.com")
        for version in ["v3", "v2"] {
            var comps = URLComponents(string: "https://www.nvroads.com/api/\(version)/get/roadconditions")!
            comps.queryItems = [URLQueryItem(name: "key", value: key), URLQueryItem(name: "format", value: "json")]
            do {
                let rows: [NVRoadCondition] = try await HTTP.json(comps.url!)
                return parseNevada(rows, includeDonner: includeDonner)
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    static func parseNevada(_ rows: [NVRoadCondition], includeDonner: Bool) -> [NVCondition] {
        let pattern = includeDonner ? #"(^|[^0-9])(395|50|80)([^0-9]|$)"# : #"(^|[^0-9])(395|50)([^0-9]|$)"#
        return rows.compactMap { r in
            guard let name = r.roadwayName, name.range(of: pattern, options: .regularExpression) != nil else { return nil }
            let status = r.overallStatus ?? "Not reported"
            return NVCondition(id: String(r.id ?? Int.random(in: 0..<Int.max)),
                               roadway: name,
                               area: r.areaName ?? "",
                               location: r.locationDescription ?? "",
                               status: status,
                               secondary: r.secondaryConditions ?? [],
                               level: ChainLevel.parse(nevadaStatus: status),
                               updated: r.lastUpdated.map { Date(timeIntervalSince1970: TimeInterval($0)) })
        }
    }

    // MARK: Caltrans text road report (best effort; the page is HTML, not an API)

    private static func loadReport(route: String, includeDonner: Bool) async throws -> [ReportLine] {
        let url = URL(string: "https://roads.dot.ca.gov/?roadnumber=\(route)")!
        let data = try await HTTP.data(url, accept: "text/html")
        let html = String(decoding: data, as: UTF8.self)
        return parseReport(html: html, route: route, includeDonner: includeDonner)
    }

    static func parseReport(html: String, route: String, includeDonner: Bool) -> [ReportLine] {
        var keywords: [String]
        switch route {
        case "50": keywords = ["El Dorado", "Echo", "Meyers", "Tahoe", "Placerville", "Pollock", "Sacramento Co", "Nevada State"]
        case "395": keywords = ["Bridgeport", "Nevada State", "Walker", "Topaz", "Sonora Junction", "Coleville", "Antelope", "Devil", "Alpine Co",
                                 "Mono Co", "Conway", "Lee Vining", "June Lake", "Mammoth", "Inyo Co", "Bishop", "Big Pine", "Independence", "Lone Pine", "Olancha"]
        case "190": keywords = ["Death Valley", "Panamint", "Towne Pass", "Stovepipe", "Inyo Co"]
        default:
            keywords = ["San Francisco Co", "Alameda Co", "Contra Costa Co", "Solano Co", "Yolo Co", "Sacramento Co"]
            if includeDonner { keywords += ["Placer Co", "Donner", "Nevada Co"] }
        }
        var seen = Set<String>()
        var out: [ReportLine] = []
        for line in plainLines(fromHTML: html) {
            guard keywords.contains(where: { line.localizedCaseInsensitiveContains($0) }) else { continue }
            guard seen.insert(line).inserted else { continue }
            let lower = line.lowercased()
            let isClosure = lower.contains("closed") || lower.contains("closure")
            out.append(ReportLine(route: Fmt.route(route), text: line, isClosure: isClosure))
        }
        return Array(out.prefix(12))
    }

    static func plainLines(fromHTML html: String) -> [String] {
        var s = html
        s = s.replacingOccurrences(of: "(?is)<(script|style)[^>]*>.*?</\\1>", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)<br\\s*/?>|</p>|</div>|</li>|</tr>|</h[1-6]>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (k, v) in ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'"] {
            s = s.replacingOccurrences(of: k, with: v)
        }
        return s.components(separatedBy: .newlines)
            .map { $0.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces) }
            .filter { $0.count > 15 }
    }
}
