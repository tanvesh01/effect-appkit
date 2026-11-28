import Foundation

struct WeatherForecast {
    struct Day: Identifiable {
        let id, label, symbol, condition, high, low: String
    }

    let location, temperature, condition, symbol, feelsLike, humidity, wind: String
    let days: [Day]

    static func load(city: String, fahrenheit: Bool) async throws -> WeatherForecast {
        let query = city.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { throw ForecastError.noCity }
        let matches: CitySearch = try await fetch(host: "geocoding-api.open-meteo.com", path: "/v1/search", items: [
            .init(name: "name", value: query), .init(name: "count", value: "1")
        ])
        guard let place = matches.results?.first else { throw ForecastError.noCity }

        let forecast: ForecastResponse = try await fetch(host: "api.open-meteo.com", path: "/v1/forecast", items: [
            .init(name: "latitude", value: String(place.latitude)), .init(name: "longitude", value: String(place.longitude)),
            .init(name: "current", value: "temperature_2m,relative_humidity_2m,apparent_temperature,is_day,weather_code,wind_speed_10m"),
            .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min"),
            .init(name: "forecast_days", value: "3"), .init(name: "timezone", value: "auto"),
            .init(name: "temperature_unit", value: fahrenheit ? "fahrenheit" : "celsius"),
            .init(name: "wind_speed_unit", value: fahrenheit ? "mph" : "kmh")
        ])
        let daily = forecast.daily, current = forecast.current
        guard daily.time.count == 3, daily.weather_code.count == 3,
              daily.temperature_2m_max.count == 3, daily.temperature_2m_min.count == 3 else { throw ForecastError.badResponse }
        let degrees = fahrenheit ? "°F" : "°C"
        func temperature(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0))) + degrees }

        // These are calendar dates at the forecast location, not instants in the Mac's time zone.
        let dateParser = DateFormatter()
        dateParser.locale = Locale(identifier: "en_US_POSIX")
        dateParser.timeZone = TimeZone(secondsFromGMT: 0)
        dateParser.dateFormat = "yyyy-MM-dd"
        let weekday = DateFormatter()
        weekday.timeZone = dateParser.timeZone
        weekday.setLocalizedDateFormatFromTemplate("EEE")
        let days = try daily.time.indices.map { index -> Day in
            let id = daily.time[index]
            guard let date = dateParser.date(from: id) else { throw ForecastError.badResponse }
            let (condition, symbol) = weather(daily.weather_code[index], day: true)
            return Day(id: id, label: index == 0 ? "Today" : index == 1 ? "Tomorrow" : weekday.string(from: date),
                       symbol: symbol, condition: condition, high: temperature(daily.temperature_2m_max[index]),
                       low: temperature(daily.temperature_2m_min[index]))
        }
        let (condition, symbol) = weather(current.weather_code, day: current.is_day == 1)
        return WeatherForecast(location: [place.name, place.country].compactMap { $0 }.joined(separator: ", "),
                               temperature: temperature(current.temperature_2m), condition: condition, symbol: symbol,
                               feelsLike: temperature(current.apparent_temperature), humidity: "\(current.relative_humidity_2m)%",
                               wind: current.wind_speed_10m.formatted(.number.precision(.fractionLength(0))) + (fahrenheit ? " mph" : " km/h"),
                               days: days)
    }
}

private struct CitySearch: Decodable {
    struct Place: Decodable {
        let latitude, longitude: Double
        let name: String
        let country: String?
    }
    let results: [Place]?
}

private struct ForecastResponse: Decodable {
    struct Current: Decodable {
        let temperature_2m, apparent_temperature, wind_speed_10m: Double
        let relative_humidity_2m, weather_code, is_day: Int
    }
    struct Daily: Decodable {
        let time: [String]
        let weather_code: [Int]
        let temperature_2m_max, temperature_2m_min: [Double]
    }
    let current: Current
    let daily: Daily
}

private enum ForecastError: LocalizedError {
    case noCity, offline, network, provider(Int), badResponse

    var errorDescription: String? {
        switch self {
        case .noCity: return "No matching city found. Try another spelling or a nearby city."
        case .offline: return "You appear to be offline. Reconnect and try again."
        case .network: return "Couldn't reach Open-Meteo. Check your connection and try again."
        case .provider(let status): return "Open-Meteo returned an error (HTTP \(status)). Try again later."
        case .badResponse: return "Open-Meteo returned incomplete weather data. Try again later."
        }
    }
}

private let weatherSession: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.httpShouldSetCookies = false
    configuration.httpCookieStorage = nil
    configuration.urlCredentialStorage = nil
    return URLSession(configuration: configuration)
}()

private func fetch<T: Decodable>(host: String, path: String, items: [URLQueryItem]) async throws -> T {
    try Task.checkCancellation()
    var components = URLComponents()
    components.scheme = "https"
    components.host = host
    components.path = path
    components.queryItems = items
    // URLComponents permits literal '+', which a form-style query decoder reads as a space.
    components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
    guard let url = components.url else { throw ForecastError.badResponse }
    let data: Data, response: URLResponse
    do {
        (data, response) = try await weatherSession.data(from: url)
    } catch let error as URLError {
        if Task.isCancelled || error.code == .cancelled { throw CancellationError() }
        throw error.code == .notConnectedToInternet ? ForecastError.offline : ForecastError.network
    }
    try Task.checkCancellation()
    guard let http = response as? HTTPURLResponse else { throw ForecastError.badResponse }
    guard (200..<300).contains(http.statusCode) else { throw ForecastError.provider(http.statusCode) }
    do { return try JSONDecoder().decode(T.self, from: data) }
    catch { throw ForecastError.badResponse }
}

private func weather(_ code: Int, day: Bool) -> (String, String) {
    switch code {
    case 0: return ("Clear sky", day ? "sun.max.fill" : "moon.stars.fill")
    case 1: return ("Mostly clear", day ? "sun.max.fill" : "moon.fill")
    case 2: return ("Partly cloudy", day ? "cloud.sun.fill" : "cloud.moon.fill")
    case 3: return ("Overcast", "cloud.fill")
    case 45, 48: return ("Fog", "cloud.fog.fill")
    case 51, 53, 55: return ("Drizzle", "cloud.drizzle.fill")
    case 56, 57: return ("Freezing drizzle", "cloud.sleet.fill")
    case 61, 63, 65: return ("Rain", "cloud.rain.fill")
    case 66, 67: return ("Freezing rain", "cloud.sleet.fill")
    case 71, 73, 75, 77: return ("Snow", "cloud.snow.fill")
    case 80, 81, 82: return ("Rain showers", "cloud.heavyrain.fill")
    case 85, 86: return ("Snow showers", "cloud.snow.fill")
    case 95: return ("Thunderstorm", "cloud.bolt.rain.fill")
    case 96, 99: return ("Thunderstorm with hail", "cloud.hail.fill")
    default: return ("Unknown conditions", "questionmark.circle")
    }
}
