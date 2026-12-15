// Weather from Open-Meteo (open-meteo.com): no account, no key. Only the place name you enter leaves the Mac.
import Foundation

struct Weather: Equatable {
    var place: String
    var temp: Double, low: Double, high: Double
    var rain: Int // chance of rain today, percent
    var code: Int // WMO weather code
    var at = Date()

    var symbol: String { describeWeather(code).symbol }
    var text: String { describeWeather(code).text }
    private func deg(_ v: Double) -> String { "\(Int(v.rounded()))°" }
    var range: String { "\(Int(low.rounded()))–\(deg(high))" }
    /// One line (about 27 characters fit) for the overview card: "⛅️ 7° · 3–9° · 💧40 %"
    var line: String { "\(symbol) \(deg(temp)) · \(range)" + (rain >= 30 ? " · 💧\(rain) %" : "") }
}

func describeWeather(_ code: Int) -> (symbol: String, text: String) {
    switch code {
    case 0: return ("☀️", "klar")
    case 1: return ("🌤️", "heiter")
    case 2: return ("⛅️", "wolkig")
    case 3: return ("☁️", "bedeckt")
    case 45, 48: return ("🌫️", "Nebel")
    case 51...57: return ("🌦️", "Nieselregen")
    case 61...67: return ("🌧️", "Regen")
    case 71...77: return ("❄️", "Schnee")
    case 80...82: return ("🌦️", "Schauer")
    case 85, 86: return ("🌨️", "Schneeschauer")
    case 95...99: return ("⛈️", "Gewitter")
    default: return ("🌡️", "")
    }
}

func parsePlace(_ data: Data) throws -> (name: String, lat: Double, lon: Double) {
    struct Reply: Decodable {
        struct Result: Decodable { var name: String, latitude: Double, longitude: Double }
        var results: [Result]?
    }
    guard let r = try JSONDecoder().decode(Reply.self, from: data).results?.first else { throw Failure("Ort nicht gefunden") }
    return (r.name, r.latitude, r.longitude)
}

func parseWeather(_ data: Data, place: String) throws -> Weather {
    struct Reply: Decodable {
        struct Current: Decodable { var temperature_2m: Double, weather_code: Int }
        struct Daily: Decodable { var temperature_2m_max: [Double], temperature_2m_min: [Double], precipitation_probability_max: [Int?] }
        var current: Current, daily: Daily
    }
    let r = try JSONDecoder().decode(Reply.self, from: data)
    guard let high = r.daily.temperature_2m_max.first, let low = r.daily.temperature_2m_min.first else { throw Failure("Wetterdaten unvollständig") }
    return Weather(place: place, temp: r.current.temperature_2m, low: low, high: high,
                   rain: r.daily.precipitation_probability_max.first.flatMap { $0 } ?? 0, code: r.current.weather_code)
}

/// Looks the place up once, then refreshes every 30 minutes (5 after an error). Call reload() freely.
final class WeatherStore {
    private(set) var report: Weather?
    private(set) var message = ""
    var onChange: (() -> Void)?
    private var city = ""
    private var place: (name: String, lat: Double, lon: Double)?
    private var nextTry = Date.distantPast
    private var loading = false

    func reload(city rawCity: String, force: Bool = false) {
        let city = rawCity.trimmingCharacters(in: .whitespacesAndNewlines)
        if city != self.city { self.city = city; place = nil; report = nil; message = ""; nextTry = .distantPast; onChange?() }
        guard !city.isEmpty, !loading, force || Date() >= nextTry else { return }
        loading = true
        func finish(_ error: Error?) {
            loading = false
            nextTry = Date() + (error == nil ? 1800 : 300)
            message = error.map { ($0 as? Failure)?.description ?? "Wetterdienst nicht erreichbar" } ?? ""
            onChange?()
        }
        func forecast(_ p: (name: String, lat: Double, lon: Double)) {
            var url = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
            url.queryItems = [.init(name: "latitude", value: "\(p.lat)"), .init(name: "longitude", value: "\(p.lon)"),
                              .init(name: "current", value: "temperature_2m,weather_code"),
                              .init(name: "daily", value: "temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
                              .init(name: "timezone", value: "auto"), .init(name: "forecast_days", value: "1")]
            get(url.url!) { result in
                do { self.report = try parseWeather(result.get(), place: p.name); finish(nil) } catch { finish(error) }
            }
        }
        if let place { return forecast(place) }
        var url = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        url.queryItems = [.init(name: "name", value: city), .init(name: "count", value: "1"),
                          .init(name: "language", value: "de"), .init(name: "format", value: "json")]
        get(url.url!) { result in
            do { let p = try parsePlace(result.get()); self.place = p; forecast(p) } catch { finish(error) }
        }
    }

    private func get(_ url: URL, _ done: @escaping (Result<Data, Error>) -> Void) {
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("AnkerHubDisplay", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                if let data, (response as? HTTPURLResponse)?.statusCode == 200 { done(.success(data)) }
                else { done(.failure(error ?? Failure("Wetterdienst antwortet nicht"))) }
            }
        }.resume()
    }
}
