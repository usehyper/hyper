import CoreIslandKit
import Foundation

protocol WeatherProviding: Sendable {
    func currentWeather(latitude: Double, longitude: Double) async throws -> WeatherObservation
}

actor OpenMeteoWeatherProvider: WeatherProviding {
    private struct Response: Decodable {
        struct Current: Decodable {
            let time: String
            let temperature2m: Double
            let apparentTemperature: Double
            let relativeHumidity2m: Int
            let precipitation: Double
            let weatherCode: Int
            let windSpeed10m: Double
            let windGusts10m: Double
            let isDay: Int

            enum CodingKeys: String, CodingKey {
                case time
                case temperature2m = "temperature_2m"
                case apparentTemperature = "apparent_temperature"
                case relativeHumidity2m = "relative_humidity_2m"
                case precipitation
                case weatherCode = "weather_code"
                case windSpeed10m = "wind_speed_10m"
                case windGusts10m = "wind_gusts_10m"
                case isDay = "is_day"
            }
        }

        struct Units: Decodable {
            let temperature2m: String
            let precipitation: String
            let windSpeed10m: String

            enum CodingKeys: String, CodingKey {
                case temperature2m = "temperature_2m"
                case precipitation
                case windSpeed10m = "wind_speed_10m"
            }
        }

        let timezone: String
        let current: Current
        let currentUnits: Units

        enum CodingKeys: String, CodingKey {
            case timezone, current
            case currentUnits = "current_units"
        }
    }

    func currentWeather(latitude: Double, longitude: Double) async throws -> WeatherObservation {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(latitude)),
            URLQueryItem(name: "longitude", value: String(longitude)),
            URLQueryItem(
                name: "current",
                value: "temperature_2m,apparent_temperature,relative_humidity_2m,precipitation,weather_code,wind_speed_10m,wind_gusts_10m,is_day"
            ),
            URLQueryItem(name: "temperature_unit", value: "fahrenheit"),
            URLQueryItem(name: "wind_speed_unit", value: "mph"),
            URLQueryItem(name: "precipitation_unit", value: "inch"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "1"),
        ]
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 12
        request.setValue("CoreIsland/0.1 (weather context)", forHTTPHeaderField: "user-agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let decoded = try JSONDecoder().decode(Response.self, from: data)
        let current = decoded.current
        return WeatherObservation(
            temperature: current.temperature2m,
            apparentTemperature: current.apparentTemperature,
            relativeHumidity: current.relativeHumidity2m,
            precipitation: current.precipitation,
            weatherCode: current.weatherCode,
            windSpeed: current.windSpeed10m,
            windGusts: current.windGusts10m,
            isDay: current.isDay == 1,
            temperatureUnit: decoded.currentUnits.temperature2m,
            windSpeedUnit: decoded.currentUnits.windSpeed10m,
            precipitationUnit: decoded.currentUnits.precipitation,
            timezone: decoded.timezone,
            provider: "Open-Meteo",
            observedAt: Date()
        )
    }
}
