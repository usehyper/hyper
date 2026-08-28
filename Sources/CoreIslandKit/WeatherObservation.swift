import Foundation

public struct WeatherObservation: Equatable, Sendable {
    public let temperature: Double
    public let apparentTemperature: Double
    public let relativeHumidity: Int
    public let precipitation: Double
    public let weatherCode: Int
    public let windSpeed: Double
    public let windGusts: Double
    public let isDay: Bool
    public let temperatureUnit: String
    public let windSpeedUnit: String
    public let precipitationUnit: String
    public let timezone: String
    public let provider: String
    public let observedAt: Date

    public init(
        temperature: Double,
        apparentTemperature: Double,
        relativeHumidity: Int,
        precipitation: Double,
        weatherCode: Int,
        windSpeed: Double,
        windGusts: Double,
        isDay: Bool,
        temperatureUnit: String,
        windSpeedUnit: String,
        precipitationUnit: String,
        timezone: String,
        provider: String,
        observedAt: Date
    ) {
        self.temperature = temperature
        self.apparentTemperature = apparentTemperature
        self.relativeHumidity = relativeHumidity
        self.precipitation = precipitation
        self.weatherCode = weatherCode
        self.windSpeed = windSpeed
        self.windGusts = windGusts
        self.isDay = isDay
        self.temperatureUnit = temperatureUnit
        self.windSpeedUnit = windSpeedUnit
        self.precipitationUnit = precipitationUnit
        self.timezone = timezone
        self.provider = provider
        self.observedAt = observedAt
    }

    public var condition: String {
        switch weatherCode {
        case 0: "Clear"
        case 1: "Mainly clear"
        case 2: "Partly cloudy"
        case 3: "Overcast"
        case 45, 48: "Fog"
        case 51, 53, 55: "Drizzle"
        case 56, 57: "Freezing drizzle"
        case 61, 63: "Rain"
        case 65: "Heavy rain"
        case 66, 67: "Freezing rain"
        case 71, 73: "Snow"
        case 75: "Heavy snow"
        case 77: "Snow grains"
        case 80, 81: "Rain showers"
        case 82: "Violent rain showers"
        case 85, 86: "Snow showers"
        case 95: "Thunderstorm"
        case 96, 99: "Thunderstorm with hail"
        default: "Unknown conditions"
        }
    }

    public var requiresVisualAttention: Bool {
        [56, 57, 65, 66, 67, 75, 82, 86, 95, 96, 99].contains(weatherCode) ||
            windGusts >= 35
    }

    public var activitySurface: IslandActivitySurface? {
        guard requiresVisualAttention else { return nil }
        return IslandActivitySurface(
            id: "weather-current",
            app: "Weather",
            title: condition,
            detail: "\(formatted(temperature))\(temperatureUnit) · Gusts \(formatted(windGusts)) \(windSpeedUnit)",
            metadata: signalData.merging([
                "attention_priority": "90",
                "status": "hazard",
            ]) { _, new in new }
        )
    }

    public var signalData: [String: String] {
        [
            "application": "Weather",
            "condition": condition,
            "weather_code": String(weatherCode),
            "temperature": formatted(temperature),
            "apparent_temperature": formatted(apparentTemperature),
            "temperature_unit": temperatureUnit,
            "relative_humidity_percent": String(relativeHumidity),
            "precipitation": formatted(precipitation, precision: 2),
            "precipitation_unit": precipitationUnit,
            "wind_speed": formatted(windSpeed),
            "wind_gusts": formatted(windGusts),
            "wind_speed_unit": windSpeedUnit,
            "is_day": isDay ? "true" : "false",
            "timezone": timezone,
            "provider": provider,
            "observed_at": observedAt.ISO8601Format(),
            "summary": "Current weather is \(condition.lowercased()), \(formatted(temperature))\(temperatureUnit), feels like \(formatted(apparentTemperature))\(temperatureUnit), with wind at \(formatted(windSpeed)) \(windSpeedUnit).",
        ]
    }

    public var projectionFingerprint: String {
        [
            String(weatherCode),
            String(Int(temperature.rounded())),
            String(Int(apparentTemperature.rounded())),
            String((relativeHumidity / 5) * 5),
            String(Int(windSpeed.rounded())),
            String(Int(windGusts.rounded())),
            precipitation >= 0.01 ? "precipitating" : "dry",
            isDay ? "day" : "night",
            timezone,
        ].joined(separator: "|")
    }

    private func formatted(_ value: Double, precision: Int = 0) -> String {
        value.formatted(.number.precision(.fractionLength(precision)))
    }
}
