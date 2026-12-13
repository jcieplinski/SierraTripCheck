import Foundation

/// Go / no-go heuristic. Thresholds are judgment calls, not an official standard.
enum Scoring {
    static func alertPoints(_ event: String) -> Int {
        let e = event.lowercased()
        if e.contains("blizzard") { return 6 }
        if e.contains("ice storm") { return 5 }
        if e.contains("winter storm warning") || e.contains("heavy snow warning") { return 4 }
        if e.contains("winter storm watch") { return 3 }
        if e.contains("high wind warning") { return 3 }
        if e.contains("high wind watch") { return 2 }
        if e.contains("winter weather advisory") || e.contains("freezing rain") || e.contains("lake effect snow advisory") { return 2 }
        if e.contains("wind advisory") { return 1 }
        return 0
    }

    static func isWarningClass(_ event: String) -> Bool {
        let e = event.lowercased()
        return e.contains("winter storm warning") || e.contains("heavy snow warning")
    }

    static func isHardStopAlert(_ event: String) -> Bool {
        let e = event.lowercased()
        return e.contains("blizzard") || e.contains("ice storm")
    }

    static func score(_ m: WeatherMetrics, alerts: [AlertInfo]) -> PointScore {
        guard m.covered else { return PointScore(value: nil, why: ["No forecast for this date yet"]) }
        var s = 0
        var why: [String] = []

        if let top = alerts.max(by: { alertPoints($0.event) < alertPoints($1.event) }), alertPoints(top.event) > 0 {
            let n = alertPoints(top.event)
            s += n
            why.append("\(top.event) (+\(n))")
        }

        let w = m.snowWindowIn ?? 0
        let snowPts = w < 0.5 ? 0 : w < 3 ? 1 : w < 6 ? 2 : w < 12 ? 3 : 4
        if snowPts > 0 {
            s += snowPts
            why.append(String(format: "%.1f\" snow in window (+%d)", w, snowPts))
        }

        let priorPts = m.snowPriorIn >= 18 ? 2 : m.snowPriorIn >= 6 ? 1 : 0
        if priorPts > 0 {
            s += priorPts
            why.append(String(format: "%.0f\" snow in prior 48h: refreeze and plow lag (+%d)", m.snowPriorIn, priorPts))
        }

        if let g = m.gustMaxMph {
            let gp = g >= 55 ? 3 : g >= 45 ? 2 : g >= 35 ? 1 : 0
            if gp > 0 {
                s += gp
                why.append("gusts \(Int(g.rounded())) mph (+\(gp))")
            }
        }

        if m.iceWindowIn >= 0.1 {
            s += 3
            why.append("ice accumulation (+3)")
        }

        if let t = m.tempMinF, t <= 28, m.snowPriorIn >= 1 || w > 0.1 {
            s += 1
            why.append("freezing temps after snow: black ice (+1)")
        }
        return PointScore(value: Double(s), why: why)
    }

    /// Scores one leg's points, folding any hard-stop alerts into the shared `hard`/`reasons` state.
    private static func legScore(_ points: [PointResult], label: String, hard: inout Bool, reasons: inout [String]) -> Double? {
        let scored = points.filter { $0.score.value != nil }
        guard !scored.isEmpty else { return nil }
        for p in scored {
            for a in p.alerts {
                if isHardStopAlert(a.event) {
                    hard = true
                    reasons.append("\(label): \(a.event) at \(p.point.name)")
                } else if isWarningClass(a.event), (p.metrics?.snowWindowIn ?? 0) >= 6 {
                    hard = true
                    reasons.append("\(label): \(a.event) with \(Int((p.metrics?.snowWindowIn ?? 0).rounded()))\" forecast at \(p.point.name)")
                }
            }
        }
        let vals = scored.compactMap { $0.score.value }.sorted(by: >)
        return vals[0] + 0.1 * vals.dropFirst().reduce(0, +)
    }

    static func verdict(points: [PointResult], roads: RoadSnapshot?, live: Bool, manualClosure: Bool,
                        day1Label: String, day2Label: String) -> Verdict {
        var reasons: [String] = []
        var hard = false
        var floorCaution = false

        // Weather: day 1 and day 2 are scored separately so a clean travel day can't mask a bad
        // day on the other leg, or vice versa, then combined into one trip-level score.
        let day1 = points.filter { $0.day == 1 }
        let day2 = points.filter { $0.day == 2 }
        let score1 = legScore(day1, label: "Day 1 (\(day1Label))", hard: &hard, reasons: &reasons)
        let score2 = legScore(day2, label: "Day 2 (\(day2Label))", hard: &hard, reasons: &reasons)
        let legScores = [score1, score2].compactMap { $0 }.sorted(by: >)
        var score = 0.0
        if !legScores.isEmpty {
            score = legScores[0] + 0.25 * legScores.dropFirst().reduce(0, +)
        }

        // Roads
        if manualClosure {
            hard = true
            reasons.append("You reported a closure or hold on your route")
        }
        if let r = roads {
            for c in r.closures where c.blocksTravel {
                hard = true
                reasons.append("Full closure on \(Fmt.route(c.route)) near \(c.from) (\(Fmt.when(c.start)) to \(c.end.map { Fmt.when($0) } ?? "indefinite"))")
            }
            if live {
                let signLevels = r.chain.map { ($0.level, "\(Fmt.route($0.route)) \($0.location)") }
                let nvLevels = r.nv.map { ($0.level, "NV \($0.roadway) \($0.location)") }
                let all = signLevels + nvLevels
                for (lvl, name) in all where lvl.isHard {
                    hard = true
                    reasons.append("\(lvl.label): \(name)")
                }
                if let worst = all.map({ $0.0 }).filter({ $0 >= .r1 && $0 <= .r3 }).max() {
                    score += worst.bonus
                    floorCaution = true
                    reasons.append("\(worst.label) chain control posted on your route"
                                   + (worst.bonus > 0 ? " (+\(Int(worst.bonus)))" : ""))
                }
                let chainFeedsDown = r.errors.keys.contains { $0.contains("chain control") }
                if chainFeedsDown {
                    floorCaution = true
                    reasons.append("A Caltrans chain-control feed failed to load: check QuickMap before leaving")
                }
                if r.report.contains(where: { $0.isClosure && $0.route != "I-80" }) {
                    floorCaution = true
                    reasons.append("Caltrans text report lists closure notices on your corridor: read them below")
                }
            }
        }

        // Worst weather points, for the explanation
        let worstPoints = (day1 + day2).filter { ($0.score.value ?? 0) > 0 }
            .sorted { ($0.score.value ?? 0) > ($1.score.value ?? 0) }
            .prefix(4)
        for p in worstPoints {
            let dayLabel = p.day == 1 ? "Day 1" : "Day 2"
            reasons.append("\(dayLabel), \(p.point.name): \(p.score.why.joined(separator: "; "))")
        }

        let rounded = (score * 10).rounded() / 10
        if legScores.isEmpty && !hard {
            if !points.isEmpty && points.allSatisfy({ $0.error != nil }) {
                reasons.insert("Weather data failed to load for every point: check your connection and pull to refresh.", at: 0)
            } else if reasons.isEmpty {
                reasons.append("NWS forecasts only reach about 7 days out. Check again on or after Dec 20, then at 72, 24 and 0 hours before you leave.")
            }
            return Verdict(level: .unknown, title: "NO FORECAST YET", score: nil, reasons: reasons,
                           advice: "Weather scoring starts once your date is inside the NWS forecast window.")
        }
        if hard || score >= 6 {
            return Verdict(level: .noGo, title: "NO-GO", score: rounded, reasons: reasons,
                           advice: "Shift to a clear day before or after the storm and allow 24 to 48 hours for US-395 to reopen, Bridgeport to Lone Pine. Do not start either leg if closure or whiteout notices are posted anywhere on the corridor.")
        }
        if score >= 3 || floorCaution {
            return Verdict(level: .caution, title: "GO WITH CAUTION", score: rounded, reasons: reasons,
                           advice: "Leave early, carry chains, confirm a lodging fallback along the corridor (Bishop, Mammoth, South Lake Tahoe or Carson Valley), and re-check both legs within 24 hours of each departure.")
        }
        return Verdict(level: .go, title: "GO", score: rounded, reasons: reasons,
                       advice: "Still carry chains and re-check road status the morning of each leg before you leave.")
    }
}
