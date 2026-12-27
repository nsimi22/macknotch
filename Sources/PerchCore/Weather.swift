import Foundation

public struct WeatherPlace: Codable, Equatable, Sendable {
    public var name: String
    public var latitude: Double
    public var longitude: Double

    public init(name: String, latitude: Double, longitude: Double) {
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// A forecast from open-meteo.com, which needs no account.
public struct WeatherReport: Equatable, Sendable {
    public struct Hour: Equatable, Identifiable, Sendable {
        public var date: Date
        public var temperature: Double
        public var code: Int
        public var isDay = true
        public var id: Date { date }
    }

    public struct Day: Equatable, Identifiable, Sendable {
        public var date: Date
        public var high: Double
        public var low: Double
        public var code: Int
        public var id: Date { date }
    }

    public var temperature: Double
    public var feelsLike: Double
    public var humidity: Double
    public var wind: Double
    public var code: Int
    public var isDay: Bool
    public var hours: [Hour]
    public var days: [Day]
    /// The place's own time zone, for showing its hours and days.
    public var timeZone: TimeZone
}

public enum OpenMeteo {
    public static func searchURL(for city: String) -> URL? {
        var parts = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")
        parts?.queryItems = [URLQueryItem(name: "name", value: city), URLQueryItem(name: "count", value: "1")]
        return parts?.url
    }

    public static func forecastURL(for place: WeatherPlace, fahrenheit: Bool) -> URL? {
        var parts = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        parts?.queryItems = [
            URLQueryItem(name: "latitude", value: String(place.latitude)),
            URLQueryItem(name: "longitude", value: String(place.longitude)),
            URLQueryItem(
                name: "current",
                value: "temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code,is_day"
            ),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,is_day"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min,weather_code"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "6"),
            URLQueryItem(name: "temperature_unit", value: fahrenheit ? "fahrenheit" : "celsius"),
            URLQueryItem(name: "wind_speed_unit", value: fahrenheit ? "mph" : "kmh"),
        ]
        return parts?.url
    }

    public static func place(from data: Data) throws -> WeatherPlace? {
        struct Response: Decodable {
            struct Result: Decodable {
                var name: String
                var latitude: Double
                var longitude: Double
            }
            var results: [Result]?
        }
        let first = try JSONDecoder().decode(Response.self, from: data).results?.first
        return first.map { WeatherPlace(name: $0.name, latitude: $0.latitude, longitude: $0.longitude) }
    }

    /// Keeps the hours from `now` on.
    public static func report(from data: Data, now: Date) throws -> WeatherReport {
        struct Response: Decodable {
            struct Current: Decodable {
                var temperature_2m: Double
                var apparent_temperature: Double
                var relative_humidity_2m: Double
                var wind_speed_10m: Double
                var weather_code: Int
                var is_day: Int
            }
            struct Hourly: Decodable {
                var time: [Double]
                var temperature_2m: [Double?]
                var weather_code: [Int?]
                var is_day: [Int?]
            }
            struct Daily: Decodable {
                var time: [Double]
                var temperature_2m_max: [Double?]
                var temperature_2m_min: [Double?]
                var weather_code: [Int?]
            }
            var utc_offset_seconds: Int
            var current: Current
            var hourly: Hourly
            var daily: Daily
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        let hourly = response.hourly
        let hours = zip(hourly.time, zip(hourly.temperature_2m, zip(hourly.weather_code, hourly.is_day)))
            .compactMap { time, values -> WeatherReport.Hour? in
                guard let temperature = values.0, let code = values.1.0, time + 3600 > now.timeIntervalSince1970
                else { return nil }
                return .init(
                    date: Date(timeIntervalSince1970: time), temperature: temperature, code: code,
                    isDay: values.1.1 != 0
                )
            }
        let daily = response.daily
        let days = zip(daily.time, zip(daily.weather_code, zip(daily.temperature_2m_max, daily.temperature_2m_min)))
            .compactMap { time, values -> WeatherReport.Day? in
                guard let code = values.0, let high = values.1.0, let low = values.1.1 else { return nil }
                return .init(date: Date(timeIntervalSince1970: time), high: high, low: low, code: code)
            }
        return WeatherReport(
            temperature: response.current.temperature_2m,
            feelsLike: response.current.apparent_temperature,
            humidity: response.current.relative_humidity_2m,
            wind: response.current.wind_speed_10m,
            code: response.current.weather_code,
            isDay: response.current.is_day == 1,
            hours: hours,
            days: days,
            timeZone: TimeZone(secondsFromGMT: response.utc_offset_seconds) ?? .current
        )
    }

    /// Words and icon for a WMO weather code.
    public static func condition(for code: Int, isDay: Bool = true) -> (text: String, symbol: String) {
        let (text, symbol) = englishCondition(for: code, isDay: isDay)
        return (localized(text), symbol)
    }

    private static func englishCondition(for code: Int, isDay: Bool) -> (String, String) {
        switch code {
        case 0: ("Clear sky", isDay ? "sun.max.fill" : "moon.stars.fill")
        case 1, 2: ("Partly cloudy", isDay ? "cloud.sun.fill" : "cloud.moon.fill")
        case 3: ("Cloudy", "cloud.fill")
        case 45, 48: ("Fog", "cloud.fog.fill")
        case 51...57: ("Drizzle", "cloud.drizzle.fill")
        case 61...67, 80...82: ("Rain", "cloud.rain.fill")
        case 71...77, 85, 86: ("Snow", "cloud.snow.fill")
        case 95...99: ("Thunderstorm", "cloud.bolt.rain.fill")
        default: ("Unknown", "cloud")
        }
    }
}
