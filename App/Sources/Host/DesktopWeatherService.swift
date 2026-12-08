import Combine
import Foundation

// MARK: - Lightweight Local-Friendly Weather Service (Open-Meteo, No API Key Required)

struct DesktopWeatherLocation: Codable, Equatable, Identifiable, Sendable {
    var id: String { "\(name)_\(String(format: "%.3f", latitude))_\(String(format: "%.3f", longitude))" }
    let name: String
    let adminArea: String?
    let latitude: Double
    let longitude: Double
    let isAutoDetected: Bool

    var displayLabel: String {
        if let adminArea, !adminArea.isEmpty, adminArea != name {
            return "\(name) · \(adminArea)"
        }
        return name
    }
}

struct DesktopWeatherSnapshot: Codable, Equatable, Sendable {
    let cityName: String
    let temperatureC: Int
    let weatherCode: Int
    let isDay: Bool
    let updatedAt: Date

    var conditionText: String {
        switch weatherCode {
        case 0: return isDay ? "晴" : "晴夜"
        case 1: return "晴间多云"
        case 2: return "多云"
        case 3: return "阴"
        case 45, 48: return "雾"
        case 51, 53, 55: return "毛毛雨"
        case 56, 57: return "冻雨"
        case 61: return "小雨"
        case 63: return "中雨"
        case 65: return "大雨"
        case 66, 67: return "冻雨"
        case 71: return "小雪"
        case 73: return "中雪"
        case 75: return "大雪"
        case 77: return "雪粒"
        case 80, 81, 82: return "阵雨"
        case 85, 86: return "阵雪"
        case 95, 96, 99: return "雷阵雨"
        default: return "多云"
        }
    }

    var symbolName: String {
        switch weatherCode {
        case 0: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51, 53, 55, 56, 57: return "cloud.drizzle.fill"
        case 61, 63, 66, 67, 80, 81: return "cloud.rain.fill"
        case 65, 82: return "cloud.heavyrain.fill"
        case 71, 73, 75, 77, 85, 86: return "cloud.snow.fill"
        case 95, 96, 99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }
}

@MainActor
final class DesktopWeatherService: ObservableObject {
    static let shared = DesktopWeatherService()

    static let presetCities: [DesktopWeatherLocation] = [
        DesktopWeatherLocation(name: "北京", adminArea: nil, latitude: 39.9042, longitude: 116.4074, isAutoDetected: false),
        DesktopWeatherLocation(name: "上海", adminArea: nil, latitude: 31.2304, longitude: 121.4737, isAutoDetected: false),
        DesktopWeatherLocation(name: "广州", adminArea: nil, latitude: 23.1291, longitude: 113.2644, isAutoDetected: false),
        DesktopWeatherLocation(name: "深圳", adminArea: nil, latitude: 22.5431, longitude: 114.0579, isAutoDetected: false),
        DesktopWeatherLocation(name: "杭州", adminArea: nil, latitude: 30.2741, longitude: 120.1551, isAutoDetected: false),
        DesktopWeatherLocation(name: "成都", adminArea: nil, latitude: 30.5728, longitude: 104.0668, isAutoDetected: false),
        DesktopWeatherLocation(name: "南京", adminArea: nil, latitude: 32.0603, longitude: 118.7969, isAutoDetected: false),
        DesktopWeatherLocation(name: "武汉", adminArea: nil, latitude: 30.5928, longitude: 114.3055, isAutoDetected: false),
    ]

    @Published var isEnabled: Bool = true {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
            if isEnabled {
                ensureStarted()
                refreshNow()
            } else {
                refreshLoopTask?.cancel()
                refreshLoopTask = nil
            }
        }
    }

    @Published private(set) var location: DesktopWeatherLocation? = nil
    @Published private(set) var snapshot: DesktopWeatherSnapshot? = nil
    @Published private(set) var isLoading: Bool = false
    @Published private(set) var searchResults: [DesktopWeatherLocation] = []
    @Published private(set) var isSearching: Bool = false

    private var refreshLoopTask: Task<Void, Never>?
    private var fetchTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private var started = false

    private static let enabledKey = "xiaoya.weather.enabled"
    private static let locationKey = "xiaoya.weather.location"
    private static let snapshotKey = "xiaoya.weather.snapshot"
    private static let refreshIntervalSeconds: UInt64 = 30 * 60
    private static let staleCacheMaxAge: TimeInterval = 6 * 3600

    private let session: URLSession

    private init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 8
        cfg.timeoutIntervalForResource = 12
        self.session = URLSession(configuration: cfg)

        if UserDefaults.standard.object(forKey: Self.enabledKey) != nil {
            self.isEnabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        }
        if let data = UserDefaults.standard.data(forKey: Self.locationKey),
           let decoded = try? JSONDecoder().decode(DesktopWeatherLocation.self, from: data) {
            self.location = decoded
        }
        if let data = UserDefaults.standard.data(forKey: Self.snapshotKey),
           let decoded = try? JSONDecoder().decode(DesktopWeatherSnapshot.self, from: data),
           Date().timeIntervalSince(decoded.updatedAt) < Self.staleCacheMaxAge {
            self.snapshot = decoded
        }
    }

    func ensureStarted() {
        guard isEnabled, !started else { return }
        started = true
        refreshLoopTask?.cancel()
        refreshLoopTask = Task { @MainActor [weak self] in
            while let self, self.isEnabled, !Task.isCancelled {
                await self.performRefresh()
                try? await Task.sleep(for: .seconds(Self.refreshIntervalSeconds))
            }
            self?.started = false
        }
    }

    func refreshNow() {
        guard isEnabled else { return }
        fetchTask?.cancel()
        fetchTask = Task { @MainActor [weak self] in
            await self?.performRefresh()
        }
    }

    func selectLocation(_ newLocation: DesktopWeatherLocation) {
        location = newLocation
        searchResults = []
        persistLocation(newLocation)
        refreshNow()
    }

    func clearLocationAndAutoDetect() {
        location = nil
        UserDefaults.standard.removeObject(forKey: Self.locationKey)
        refreshNow()
    }

    func searchCity(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        searchTask?.cancel()
        guard !trimmed.isEmpty else {
            searchResults = []
            isSearching = false
            return
        }
        isSearching = true
        searchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isSearching = false }
            let found = await self.geocodeCity(query: trimmed)
            guard !Task.isCancelled else { return }
            self.searchResults = found
        }
    }

    // MARK: - Network Fetch (Graceful Silent Failure When Offline)

    private func performRefresh() async {
        guard isEnabled else { return }
        isLoading = true
        defer { isLoading = false }

        var target = location
        if target == nil {
            if let detected = await detectLocationByIP() {
                target = detected
                location = detected
                persistLocation(detected)
            }
        }
        guard let resolved = target else {
            pruneStaleSnapshotIfNeeded()
            return
        }
        if let fresh = await fetchOpenMeteo(for: resolved) {
            snapshot = fresh
            persistSnapshot(fresh)
        } else {
            pruneStaleSnapshotIfNeeded()
        }
    }

    private func pruneStaleSnapshotIfNeeded() {
        if let existing = snapshot, Date().timeIntervalSince(existing.updatedAt) >= Self.staleCacheMaxAge {
            snapshot = nil
            UserDefaults.standard.removeObject(forKey: Self.snapshotKey)
        }
    }

    private func detectLocationByIP() async -> DesktopWeatherLocation? {
        // Primary: GeoJS (free HTTPS, fast, no API key)
        if let url = URL(string: "https://get.geojs.io/v1/ip/geo.json"),
           let (data, response) = try? await session.data(from: url),
           (response as? HTTPURLResponse)?.statusCode == 200,
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let latStr = json["latitude"] as? String, let lat = Double(latStr),
           let lonStr = json["longitude"] as? String, let lon = Double(lonStr) {
            let rawCity = (json["city"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let cityName = (rawCity?.isEmpty == false ? rawCity! : "当前位置")
            let localizedName = await localizedChineseCityName(fallback: cityName, lat: lat, lon: lon)
            return DesktopWeatherLocation(
                name: localizedName,
                adminArea: nil,
                latitude: lat,
                longitude: lon,
                isAutoDetected: true
            )
        }

        // Secondary fallback: ipwho.is
        if let url = URL(string: "https://ipwho.is/"),
           let (data, response) = try? await session.data(from: url),
           (response as? HTTPURLResponse)?.statusCode == 200,
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           (json["success"] as? Bool) != false,
           let lat = json["latitude"] as? Double,
           let lon = json["longitude"] as? Double {
            let rawCity = (json["city"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let cityName = (rawCity?.isEmpty == false ? rawCity! : "当前位置")
            let localizedName = await localizedChineseCityName(fallback: cityName, lat: lat, lon: lon)
            return DesktopWeatherLocation(
                name: localizedName,
                adminArea: nil,
                latitude: lat,
                longitude: lon,
                isAutoDetected: true
            )
        }

        return nil
    }

    private func localizedChineseCityName(fallback: String, lat: Double, lon: Double) async -> String {
        // Check built-in Chinese presets within ~0.5 deg first for instant Chinese naming
        for preset in Self.presetCities {
            if abs(preset.latitude - lat) < 0.45 && abs(preset.longitude - lon) < 0.45 {
                return preset.name
            }
        }
        guard !fallback.isEmpty, fallback != "当前位置" else { return fallback }
        let matches = await geocodeCity(query: fallback)
        if let closest = matches.min(by: {
            hypot($0.latitude - lat, $0.longitude - lon) < hypot($1.latitude - lat, $1.longitude - lon)
        }) {
            return closest.name
        }
        return fallback
    }

    private func geocodeCity(query: String) async -> [DesktopWeatherLocation] {
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")
        components?.queryItems = [
            URLQueryItem(name: "name", value: query),
            URLQueryItem(name: "count", value: "5"),
            URLQueryItem(name: "language", value: "zh"),
            URLQueryItem(name: "format", value: "json"),
        ]
        guard let url = components?.url,
              let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let decoded = try? JSONDecoder().decode(OpenMeteoGeocodingResponse.self, from: data),
              let results = decoded.results else {
            return []
        }
        return results.map { item in
            DesktopWeatherLocation(
                name: item.name,
                adminArea: item.admin1 ?? item.country,
                latitude: item.latitude,
                longitude: item.longitude,
                isAutoDetected: false
            )
        }
    }

    private func fetchOpenMeteo(for loc: DesktopWeatherLocation) async -> DesktopWeatherSnapshot? {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        components?.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.4f", loc.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.4f", loc.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day"),
            URLQueryItem(name: "timezone", value: "auto"),
        ]
        guard let url = components?.url,
              let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let decoded = try? JSONDecoder().decode(OpenMeteoForecastResponse.self, from: data) else {
            return nil
        }
        return DesktopWeatherSnapshot(
            cityName: loc.name,
            temperatureC: Int(round(decoded.current.temperature_2m)),
            weatherCode: decoded.current.weather_code,
            isDay: decoded.current.is_day != 0,
            updatedAt: Date()
        )
    }

    private func persistLocation(_ loc: DesktopWeatherLocation) {
        if let data = try? JSONEncoder().encode(loc) {
            UserDefaults.standard.set(data, forKey: Self.locationKey)
        }
    }

    private func persistSnapshot(_ snap: DesktopWeatherSnapshot) {
        if let data = try? JSONEncoder().encode(snap) {
            UserDefaults.standard.set(data, forKey: Self.snapshotKey)
        }
    }
}

private struct OpenMeteoGeocodingResponse: Decodable {
    struct Entry: Decodable {
        let name: String
        let latitude: Double
        let longitude: Double
        let country: String?
        let admin1: String?
    }
    let results: [Entry]?
}

private struct OpenMeteoForecastResponse: Decodable {
    struct Current: Decodable {
        let temperature_2m: Double
        let weather_code: Int
        let is_day: Int
    }
    let current: Current
}
