import XCTest
@testable import SierraTripCheck

final class SierraTripCheckTests: XCTestCase {

    private func window() -> DateInterval {
        DateInterval(start: Date(timeIntervalSince1970: 1_798_000_000), duration: 9 * 3600)
    }

    func testChainParsingFiltersRouteAndDecodesStatus() throws {
        let json = """
        {"data":[
         {"cc":{"index":"a","location":{"route":"395","latitude":"38.30","locationName":"3 mi north of Bridgeport","county":"MNO"},"inService":"true","statusData":{"status":"R-2","statusDescription":"Chains required"}}},
         {"cc":{"index":"b","location":{"route":"395","latitude":"37.60","locationName":"Mammoth"},"inService":"true","statusData":{"status":"R-3"}}},
         {"cc":{"index":"c","location":{"route":"50","latitude":"38.81","locationName":"Echo Summit"},"inService":"true","statusData":{"status":"RC"}}}
        ]}
        """
        let f = try JSONDecoder().decode(CCFile.self, from: Data(json.utf8))
        let signs = RoadService.parseChain(f, includeDonner: false)
        XCTAssertEqual(signs.count, 2)
        XCTAssertEqual(signs.first { $0.id == "a" }?.level, ChainLevel.r2)
        XCTAssertEqual(signs.first { $0.id == "c" }?.level, ChainLevel.closed)
    }

    func testFullClosureInWindowForcesNoGo() throws {
        let w = window()
        let s = Int(w.start.addingTimeInterval(-3600).timeIntervalSince1970)
        let e = Int(w.end.addingTimeInterval(3600).timeIntervalSince1970)
        let json = """
        {"data":[{"lcs":{"index":"x","location":{"travelFlowDirection":"East",
          "begin":{"beginLocationName":"Echo Summit","beginLatitude":"38.81","beginCounty":"ED","beginRoute":"50"},
          "end":{"endLocationName":"Meyers"}},
          "closure":{"closureID":"C1","closureTimestamp":{"closureStartEpoch":"\(s)","closureEndEpoch":"\(e)","isClosureEndIndefinite":"false"},
          "typeOfClosure":"Full","typeOfWork":"Avalanche control","code1098":{"isCode1098":"false"},"code1022":{"isCode1022":"false"}}}}]}
        """
        let f = try JSONDecoder().decode(LCSFile.self, from: Data(json.utf8))
        let items = RoadService.parseClosures(f, window: w, includeDonner: false)
        XCTAssertEqual(items.count, 1)
        XCTAssertTrue(items[0].isFull)
        var snap = RoadSnapshot()
        snap.closures = items
        let v = Scoring.verdict(points: [], roads: snap, live: false, manualClosure: false)
        XCTAssertEqual(v.level, Level.noGo)
    }

    func testDemoScenarios() {
        func verdict(_ mode: DataMode) -> Level {
            let pts = RouteCatalog.core.map { DemoData.result(for: $0, mode: mode) }
            return Scoring.verdict(points: pts, roads: DemoData.roads(mode: mode), live: true, manualClosure: false).level
        }
        XCTAssertEqual(verdict(.quiet), Level.go)
        XCTAssertEqual(verdict(.moderate), Level.caution)
        XCTAssertEqual(verdict(.big), Level.noGo)
    }

    func testUncoveredForecastIsUnknown() {
        let m = WeatherMetrics(covered: false, snowWindowIn: nil, snowPriorIn: 0, iceWindowIn: 0, gustMaxMph: nil, tempMinF: nil)
        let r = PointResult(point: RouteCatalog.core[0], metrics: m, score: Scoring.score(m, alerts: []))
        let v = Scoring.verdict(points: [r], roads: nil, live: false, manualClosure: false)
        XCTAssertEqual(v.level, Level.unknown)
    }

    func testNWSIntervalParsing() {
        let t = DateParsing.interval("2026-12-27T06:00:00+00:00/PT6H")
        XCTAssertNotNil(t)
        XCTAssertEqual(t?.duration, 6 * 3600)
        XCTAssertEqual(DateParsing.interval("2026-12-27T06:00:00+00:00/P1DT6H")?.duration, 30 * 3600)
    }

    func testSnowAggregationProRates() throws {
        let json = """
        {"properties":{"snowfallAmount":{"values":[{"validTime":"2026-12-27T00:00:00+00:00/PT12H","value":25.4}]}}}
        """
        let grid = try JSONDecoder().decode(NWSGridResponse.self, from: Data(json.utf8))
        let start = DateParsing.iso("2026-12-27T00:00:00+00:00")!
        let w = DateInterval(start: start, duration: 6 * 3600)
        let m = WeatherService.metrics(from: grid, window: w)
        XCTAssertEqual(m.snowWindowIn ?? -1, 0.5, accuracy: 0.001)
    }
}
