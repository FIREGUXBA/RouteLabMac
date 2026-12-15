import CoreLocation
import Foundation
import MapKit

@main struct PlannerChecks {
    @MainActor static func wait(_ planner: RoutePlanner) async throws {
        let deadline = ContinuousClock.now + .seconds(30)
        while planner.planning {
            guard ContinuousClock.now < deadline else { throw Issue("路线规划超时") }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    @MainActor static func main() async throws {
        let pace = RouteRate.pace
        let speed = RouteRate.speed
        let running = pace.parse("5:30")!
        precondition(abs(3600 / running - 330) < 0.00001 && speed.text(running) == "10.9")
        precondition(pace.text(speed.parse("10")!) == "6:00")
        let faster = RouteRate.adjust(10, by: 1)!, slower = RouteRate.adjust(10, by: -1)!
        precondition(speed.text(faster) == "10.1" && pace.text(faster) == "5:56")
        precondition(speed.text(slower) == "9.9" && pace.text(slower) == "6:04")
        precondition(RouteRate.adjust(0.5, by: -1) == nil && RouteRate.adjust(200, by: 1) == nil)
        precondition(pace.parse("0:18") == 200 && pace.parse("120:00") == 0.5)
        precondition(["", "0:00", "5:60", "5:", "0:17", "120:01"].allSatisfy { pace.parse($0) == nil })
        precondition(speed.parse("10,5") == 10.5 && speed.parse("nan") == nil && speed.parse("201") == nil)
        print("PASS: pace, speed, minute rollover and limits")
        let points = (0...3).map { CLLocationCoordinate2D(latitude: 37.774 + Double($0) * 0.002, longitude: -122.419) }
        var calls = 0
        var fail = true
        let planner = RoutePlanner { a, b, _ in
            calls += 1
            if calls == 2 && fail { throw Issue("offline") }
            return [a, b]
        }
        for point in points { planner.add(point, offset: false) }
        planner.add(points[3], offset: false)
        try await wait(planner)
        precondition(planner.stops.count == 4 && planner.route == nil && planner.error != nil)
        fail = false
        planner.retry()
        try await wait(planner)
        precondition(calls == 4 && planner.route?.points.map(\.latitude) == points.map(\.latitude))
        let originalMeters = planner.route!.meters
        planner.remove(planner.stops[1].id)
        precondition(planner.planning && planner.route == nil && planner.displayMeters == originalMeters)
        try await wait(planner)
        precondition(calls == 5 && planner.route?.points.map(\.latitude) == [points[0], points[2], points[3]].map(\.latitude))
        planner.undo()
        try await wait(planner)
        precondition(planner.route?.points.map(\.latitude) == points.map(\.latitude))
        planner.add(points[0], offset: false)
        planner.clear()
        await Task.yield()
        precondition(planner.route == nil && planner.preview.isEmpty && !planner.planning)
        planner.undo()
        precondition(planner.displayMeters == nil)
        try await wait(planner)
        precondition(planner.route?.points.count == 5)
        let draft = planner.route!.id
        let original = MKCoordinateRegion(center: points[0], latitudinalMeters: 900, longitudinalMeters: 900)
        var preview = RoutePreview()
        let file = GPXRoute(name: "file.gpx", points: Array(points.prefix(2)), meters: 222)
        preview.show([file, file], from: .file, region: original)
        preview.segment = 1
        preview.show([file], from: .file, region: MKCoordinateRegion())
        precondition(preview.segment == 0 && preview.selected?.id == file.id)
        let restored = preview.dismiss()
        precondition(restored?.center.latitude == original.center.latitude && preview.source == nil && preview.routes.isEmpty)
        precondition(planner.route?.id == draft)
        planner.add(points[1], offset: false)
        precondition(planner.planning && planner.route == nil && planner.displayMeters != nil)
        let previousMeters = planner.displayMeters!
        try await wait(planner)
        precondition(planner.route?.points.count == 6)
        precondition(planner.displayMeters == planner.route?.meters && planner.displayMeters! > previousMeters)
        print("PASS: keep distance during recalculation, reset after clear and publish new totals")
        print("PASS: replace GPX, dismiss, restore viewport and extend draft")
        print("PASS: rapid picks, failure, retry, segment reuse, removal and clear")
        if CommandLine.arguments.contains("--live") {
            let live = RoutePlanner { a, b, offset in
                do { return try await RoutePlanner.walk(a, b, offset: offset) }
                catch { print(error as NSError); throw error }
            }
            // 北京王府井大街，使用国内底图的选点坐标。
            for latitude in [39.9105, 39.9122, 39.9145] {
                live.add(CLLocationCoordinate2D(latitude: latitude, longitude: 116.417).fromGCJ, offset: true)
            }
            try await wait(live)
            guard let route = live.route else { print(live.error ?? "无路线"); exit(1) }
            print("MapKit: \(route.points.count) points, \(route.meters) m")
        }
    }
}
