import EffectAppKit
import SwiftUI

private struct SearchProps: Decodable { let initialCity: String }
private struct SearchEvent: Encodable { let city: String; let fahrenheit: Bool }
private struct ReportProps: Decodable, Hashable { let city: String; let fahrenheit: Bool; let request: Int }

@MainActor
let weatherSearch = NativeViewRegistration(name: "WeatherSearch") {
    (props: SearchProps, emit: @escaping @MainActor (SearchEvent) -> Void) in
    WeatherSearch(initialCity: props.initialCity, emit: emit)
}

@MainActor
let weatherReport = NativeViewRegistration(name: "WeatherReport") {
    (props: ReportProps, _: @escaping @MainActor (Never) -> Void) in
    // A revision gets fresh display state and cancels the previous view's loading task.
    WeatherReport(props: props).id(props)
}

private extension View {
    func weatherCard() -> some View {
        padding(18)
            .frame(width: 488)
            .background(LinearGradient(colors: [Color(red: 0.10, green: 0.17, blue: 0.23),
                                                Color(red: 0.07, green: 0.10, blue: 0.14)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.14)))
            .environment(\.colorScheme, .dark)
    }
}

@MainActor
private struct WeatherSearch: View {
    @State private var city: String
    @State private var fahrenheit = false
    let emit: @MainActor (SearchEvent) -> Void

    init(initialCity: String, emit: @escaping @MainActor (SearchEvent) -> Void) {
        _city = State(initialValue: initialCity)
        self.emit = emit
    }

    private var query: String { city.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func submit() {
        guard !query.isEmpty else { return }
        emit(SearchEvent(city: query, fahrenheit: fahrenheit))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "sun.horizon.fill")
                    .font(.title).foregroundStyle(.orange).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Weather Desk").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text(query.isEmpty ? "Enter a city name to search." : "Local conditions and outlook")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Picker("Temperature unit", selection: $fahrenheit) {
                    Text("°C").tag(false).accessibilityLabel("Celsius")
                    Text("°F").tag(true).accessibilityLabel("Fahrenheit")
                }
                .labelsHidden().pickerStyle(.segmented).frame(width: 78)
                .accessibilityLabel("Temperature unit")
            }
            HStack(spacing: 8) {
                TextField("City name", text: $city)
                    .accessibilityLabel("City name")
                    .textFieldStyle(.roundedBorder).onSubmit(submit)
                Button("Get Forecast", action: submit)
                    .buttonStyle(.borderedProminent).disabled(query.isEmpty)
                    .help("Load or refresh the forecast for this city and unit")
            }
            .controlSize(.large)
        }
        .weatherCard()
    }
}

@MainActor
private struct WeatherReport: View {
    enum Phase {
        case loading, ready(WeatherForecast), failed(String)
    }

    let props: ReportProps
    @State private var phase = Phase.loading

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Group {
                switch phase {
                case .loading:
                    VStack(spacing: 10) {
                        ProgressView().controlSize(.small).accessibilityHidden(true)
                        Text("Fetching forecast for \(props.city)…").font(.headline).lineLimit(2)
                    }
                case .failed(let message):
                    VStack(spacing: 8) {
                        Image(systemName: "cloud.slash").font(.largeTitle).foregroundStyle(.orange).accessibilityHidden(true)
                        Text("No forecast for \(props.city)").font(.title3.bold()).lineLimit(2)
                        Text(message).foregroundStyle(.secondary).lineLimit(4)
                        Text("Choose Get Forecast to retry, or search another city.").font(.callout)
                    }
                case .ready(let forecast):
                    forecastBody(forecast)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 278)

            Divider()
            Link(destination: URL(string: "https://open-meteo.com/")!) {
                Label("Weather data by Open-Meteo", systemImage: "arrow.up.right.square")
            }
            .font(.caption).foregroundStyle(.cyan)
        }
        .weatherCard()
        .task {
            do {
                let forecast = try await WeatherForecast.load(city: props.city, fahrenheit: props.fahrenheit)
                try Task.checkCancellation()
                phase = .ready(forecast)
            } catch {
                guard !Task.isCancelled else { return }
                phase = .failed(error.localizedDescription)
            }
        }
    }

    private func forecastBody(_ forecast: WeatherForecast) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("CURRENT CONDITIONS").font(.caption.weight(.semibold)).tracking(1.5).foregroundStyle(.cyan)
                    Text(forecast.location).font(.title2.bold()).lineLimit(2).multilineTextAlignment(.leading)
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(forecast.temperature).font(.system(size: 46, weight: .medium, design: .rounded))
                        Text(forecast.condition).font(.headline).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: forecast.symbol)
                    .font(.system(size: 44)).symbolRenderingMode(.hierarchical).foregroundStyle(.cyan)
                    .accessibilityHidden(true)
            }
            HStack {
                metric("Feels like", forecast.feelsLike)
                metric("Humidity", forecast.humidity)
                metric("Wind", forecast.wind)
            }
            Divider()
            Text("DAILY OUTLOOK").font(.caption.weight(.semibold)).tracking(1.5).foregroundStyle(.cyan)
            HStack(alignment: .top, spacing: 4) {
                ForEach(forecast.days) { day in
                    VStack(spacing: 3) {
                        Text(day.label).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        Image(systemName: day.symbol).font(.title3).foregroundStyle(.cyan).frame(height: 23)
                        Text("High \(day.high)").font(.callout.bold())
                        Text("Low \(day.low)").font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .help("\(day.condition) · High \(day.high), low \(day.low)")
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(day.label), \(day.condition), high \(day.high), low \(day.low)")
                }
            }
        }
    }

    private func metric(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
