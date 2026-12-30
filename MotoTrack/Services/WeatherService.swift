import Foundation
import CoreLocation
import Combine

/// Fetches district-level reverse geocoding (CLGeocoder) and real-time weather
/// via Open-Meteo HTTPS API (free, zero API key, works on self-signed builds).
final class WeatherService: ObservableObject {
    @Published var currentWeather: RideWeatherSnapshot?

    private let geocoder = CLGeocoder()
    private var lastFetchedLocation: CLLocation?
    private var lastFetchTime: Date?
    private var isFetching = false

    func updateIfNeeded(location: CLLocation, onUpdate: ((RideWeatherSnapshot) -> Void)? = nil) {
        guard !isFetching else { return }

        let now = Date()
        if let lastLoc = lastFetchedLocation, let lastTime = lastFetchTime {
            let elapsed = now.timeIntervalSince(lastTime)
            let moved = location.distance(from: lastLoc)
            if elapsed < 600 && moved < 5000 {
                return
            }
        }

        isFetching = true
        lastFetchedLocation = location
        lastFetchTime = now

        Task {
            let region = await reverseGeocodeDistrict(location: location)
            let weather = await fetchOpenMeteo(location: location)
            await MainActor.run {
                self.isFetching = false
                if let w = weather {
                    let snapshot = RideWeatherSnapshot(
                        district: region.district,
                        city: region.city,
                        temperatureC: w.tempC,
                        windSpeedKmh: w.windKmh,
                        precipitationMm: w.precipMm,
                        weatherCode: w.code,
                        conditionText: w.condition,
                        badgeTitle: w.badge,
                        isSevere: w.isSevere,
                        updatedAt: Date()
                    )
                    self.currentWeather = snapshot
                    onUpdate?(snapshot)
                }
            }
        }
    }

    private func reverseGeocodeDistrict(location: CLLocation) async -> (district: String?, city: String?) {
        await withCheckedContinuation { continuation in
            geocoder.reverseGeocodeLocation(location) { placemarks, _ in
                let place = placemarks?.first
                continuation.resume(returning: (place?.subLocality, place?.locality))
            }
        }
    }

    private struct OpenMeteoResponse: Decodable {
        struct Current: Decodable {
            let temperature_2m: Double
            let weather_code: Int
            let wind_speed_10m: Double
            let precipitation: Double
        }
        let current: Current
    }

    private func fetchOpenMeteo(location: CLLocation) async -> (tempC: Double, windKmh: Double, precipMm: Double, code: Int, condition: String, badge: String, isSevere: Bool)? {
        let lat = String(format: "%.4f", location.coordinate.latitude)
        let lon = String(format: "%.4f", location.coordinate.longitude)
        let urlString = "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=temperature_2m,weather_code,wind_speed_10m,precipitation&timezone=auto"
        guard let url = URL(string: urlString) else { return nil }

        do {
            var req = URLRequest(url: url, timeoutInterval: 8.0)
            req.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            let decoded = try JSONDecoder().decode(OpenMeteoResponse.self, from: data)
            let c = decoded.current
            let classified = Self.classifyWeather(
                code: c.weather_code,
                tempC: c.temperature_2m,
                windKmh: c.wind_speed_10m,
                precipMm: c.precipitation
            )
            return (c.temperature_2m, c.wind_speed_10m, c.precipitation, c.weather_code, classified.condition, classified.badge, classified.isSevere)
        } catch {
            return nil
        }
    }

    static func classifyWeather(code: Int, tempC: Double, windKmh: Double, precipMm: Double) -> (condition: String, badge: String, isSevere: Bool) {
        if code >= 95 {
            return ("雷暴", "雷暴穿行", true)
        }
        if [63, 65, 81, 82].contains(code) || precipMm >= 2.5 {
            return ("大雨", "风雨无阻", true)
        }
        if [66, 67, 71, 73, 75, 77, 85, 86].contains(code) {
            return ("降雪", "踏雪而行", true)
        }
        if (51...61).contains(code) || code == 80 || precipMm > 0.1 {
            return ("降雨", "雨中骑士", true)
        }
        if code == 45 || code == 48 {
            return ("大雾", "破雾前行", true)
        }
        if windKmh >= 38.0 {
            return ("大风", "逆风破浪", true)
        }
        if tempC >= 35.0 {
            return ("高温", "烈日当头", true)
        }
        if tempC <= 5.0 {
            return ("严寒", "寒风铁骑", true)
        }
        if code == 0 || code == 1 {
            return ("晴", "晴空巡航", false)
        }
        if code == 2 {
            return ("多云", "微风正好", false)
        }
        return ("阴", "阴天漫游", false)
    }
}
