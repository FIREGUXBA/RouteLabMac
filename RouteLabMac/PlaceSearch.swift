import MapKit
import Observation

@MainActor @Observable final class PlaceSearch: NSObject, @MainActor MKLocalSearchCompleterDelegate {
    struct Result: Identifiable {
        let title: String
        let address: String
        let item: MKMapItem?
        let suggestion: MKLocalSearchCompletion?
        var id: String { title + "\n" + address }
    }

    var query = ""
    private(set) var status = ""
    private var suggestions: [Result] = []
    private var places: [Result] = []
    private var completer: MKLocalSearchCompleter?
    private var task: Task<Void, Never>?

    var results: [Result] {
        var keys = Set<String>()
        let extra = places.filter { place in
            !suggestions.contains { match in
                match.title == place.title && !match.address.isEmpty && place.address.contains(match.address)
            }
        }
        return (suggestions + extra).filter { keys.insert($0.id).inserted }
    }

    func dismiss() {
        task?.cancel()
        completer?.cancel()
        completer = nil
        suggestions = []
        places = []
        status = ""
    }

    func search(_ text: String, near region: MKCoordinateRegion?, submit: Bool = false) {
        dismiss()
        query = text
        let term = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        status = "搜索中…"
        task = Task {
            if !submit { try? await Task.sleep(for: .milliseconds(280)) }
            guard !Task.isCancelled else { return }
            let source = MKLocalSearchCompleter()
            let request = MKLocalSearch.Request()
            if let region {
                let city = MKCoordinateRegion(center: region.center, latitudinalMeters: 30000, longitudinalMeters: 30000)
                source.region = city
                request.region = city
            }
            completer = source
            source.delegate = self
            source.resultTypes = [.pointOfInterest, .address]
            source.queryFragment = term
            request.naturalLanguageQuery = term
            do {
                let response = try await MKLocalSearch(request: request).start()
                guard !Task.isCancelled else { return }
                places = response.mapItems.map {
                    Result(title: $0.name ?? "地点", address: $0.address?.fullAddress ?? "", item: $0, suggestion: nil)
                }
                status = results.isEmpty ? "未找到地点" : ""
            } catch {
                if !Task.isCancelled && suggestions.isEmpty { status = "未找到地点，请换个关键词或按回车重试" }
            }
        }
    }

    func completerDidUpdateResults(_ sender: MKLocalSearchCompleter) {
        guard sender === completer else { return }
        suggestions = sender.results.map { Result(title: $0.title, address: $0.subtitle, item: nil, suggestion: $0) }
        if !suggestions.isEmpty { status = "" }
    }

    func choose(_ result: Result, select: @escaping (CLLocationCoordinate2D) -> Void) {
        task?.cancel()
        completer?.cancel()
        completer = nil
        if let item = result.item {
            query = result.title
            select(item.location.coordinate)
        } else if let suggestion = result.suggestion {
            status = "正在定位…"
            task = Task {
                let response = try? await MKLocalSearch(request: .init(completion: suggestion)).start()
                guard !Task.isCancelled else { return }
                guard let item = response?.mapItems.first else { status = "无法定位，请选择其他地点"; return }
                query = result.title
                select(item.location.coordinate)
            }
        }
    }
}
