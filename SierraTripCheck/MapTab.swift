import SwiftUI
import MapKit

// MARK: - Route stops

struct MapStop: Identifiable {
    let id: String
    let name: String
    let coordinate: CLLocationCoordinate2D
    /// Stops handed to Apple Maps as waypoints. The rest are just markers on our map; passing every
    /// point would clutter the Maps itinerary (and Maps caps the number of stops).
    let isWaypoint: Bool
}

enum TripMapRoute {
    static let sanFrancisco = MapStop(id: "sf", name: "San Francisco",
                                      coordinate: .init(latitude: 37.7749, longitude: -122.4194), isWaypoint: true)
    static let deathValley = MapStop(id: "dv", name: "Death Valley (Furnace Creek)",
                                     coordinate: .init(latitude: 36.4614, longitude: -116.8661), isWaypoint: true)

    static let reno = MapStop(id: "reno", name: "Reno",
                              coordinate: .init(latitude: 39.5296, longitude: -119.8138), isWaypoint: true)

    private static let waypointIDs: Set<String> = ["echo", "min", "bri", "lonepine"]

    /// Points only visited on the US-50 route over Echo Summit and Lake Tahoe.
    private static let us50OnlyIDs: Set<String> = ["plv", "echo", "slt", "spo"]

    private static func stop(_ p: RoutePoint, waypoint: Bool? = nil) -> MapStop {
        MapStop(id: p.id, name: p.name, coordinate: .init(latitude: p.latitude, longitude: p.longitude),
                isWaypoint: waypoint ?? waypointIDs.contains(p.id))
    }

    /// Full trip in driving order. Outbound is San Francisco to Death Valley; the return is the same
    /// road run backwards. With `viaDonner`, the Sierra crossing is I-80 over Donner Summit to Reno,
    /// then US-395 south through Carson Valley, instead of US-50 over Echo Summit.
    static func stops(reversed: Bool, viaDonner: Bool) -> [MapStop] {
        let crossing: [MapStop]
        if viaDonner {
            let rest = RouteCatalog.core.filter { !us50OnlyIDs.contains($0.id) }.map { stop($0) }
            crossing = [stop(RouteCatalog.donner, waypoint: true), reno] + rest
        } else {
            crossing = RouteCatalog.core.map { stop($0) }
        }
        let outbound = [sanFrancisco] + crossing + RouteCatalog.southbound.map { stop($0) } + [deathValley]
        return reversed ? outbound.reversed() : outbound
    }
}

// MARK: - Tab

struct MapTab: View {
    let vm: TripViewModel

    @State private var segments: [[CLLocationCoordinate2D]] = []
    @State private var isRouting = false

    private var stops: [MapStop] { TripMapRoute.stops(reversed: vm.reversed, viaDonner: vm.includeDonner) }
    private var title: String {
        let base = vm.reversed ? "Death Valley to San Francisco" : "San Francisco to Death Valley"
        return vm.includeDonner ? base + " via I-80 / Reno" : base
    }

    var body: some View {
        NavigationStack {
            Map {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, coords in
                    MapPolyline(coordinates: coords)
                        .stroke(.blue, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                }
                ForEach(stops) { s in
                    Marker(s.name, systemImage: s.isWaypoint ? "flag.fill" : "mappin", coordinate: s.coordinate)
                        .tint(s.isWaypoint ? .red : .blue)
                }
            }
            .mapStyle(.standard(elevation: .realistic))
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Button(action: openInMaps) {
                        Label("Directions in Apple Maps", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                .padding()
                .background(.regularMaterial)
            }
            .overlay(alignment: .top) {
                if isRouting {
                    ProgressView().padding(8).background(.regularMaterial, in: Capsule()).padding(.top, 8)
                }
            }
            .navigationTitle("Map")
            .navigationBarTitleDisplayMode(.inline)
        }
        .task(id: "\(vm.reversed)-\(vm.includeDonner)") { await loadRoute() }
    }

    // MARK: Routing

    private func loadRoute() async {
        let pts = stops.map(\.coordinate)
        guard pts.count > 1 else { return }
        isRouting = true
        defer { isRouting = false }

        let result: [[CLLocationCoordinate2D]] = await withTaskGroup(of: (Int, [CLLocationCoordinate2D]).self) { group in
            for i in 0..<(pts.count - 1) {
                let a = pts[i], b = pts[i + 1]
                group.addTask { (i, await Self.drivingPath(from: a, to: b)) }
            }
            var acc: [(Int, [CLLocationCoordinate2D])] = []
            for await item in group { acc.append(item) }
            return acc.sorted { $0.0 < $1.0 }.map { $0.1 }
        }
        if !Task.isCancelled { segments = result }
    }

    /// Road-following path between two points; falls back to a straight line if routing fails.
    private static func drivingPath(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) async -> [CLLocationCoordinate2D] {
        let req = MKDirections.Request()
        req.source = MKMapItem(placemark: MKPlacemark(coordinate: a))
        req.destination = MKMapItem(placemark: MKPlacemark(coordinate: b))
        req.transportType = .automobile
        do {
            let response = try await MKDirections(request: req).calculate()
            guard let poly = response.routes.first?.polyline else { return [a, b] }
            var coords = [CLLocationCoordinate2D](repeating: CLLocationCoordinate2D(), count: poly.pointCount)
            poly.getCoordinates(&coords, range: NSRange(location: 0, length: poly.pointCount))
            return coords
        } catch {
            return [a, b]
        }
    }

    // MARK: Apple Maps

    private func openInMaps() {
        let items = stops.filter(\.isWaypoint).map { s -> MKMapItem in
            let item = MKMapItem(placemark: MKPlacemark(coordinate: s.coordinate))
            item.name = s.name
            return item
        }
        MKMapItem.openMaps(with: items, launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }
}
