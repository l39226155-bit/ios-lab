import Foundation
import JailbreakCore
import SwiftUI

struct LocationView: View {
    @State private var latitude = "52.5163"
    @State private var longitude = "13.3777"
    @State private var outcome: String?
    @State private var outcomeIsError = false

    private var provider: LocationProvider { LocationSimulation.current }
    private var coordinate: Coordinate? { Coordinate("\(latitude), \(longitude)") }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(LocationSimulation.summary())
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Kanal")
                }

                Section("Voreinstellungen") {
                    ForEach(LocationCatalog.presets, id: \.name) { preset in
                        Button {
                            guard let value = preset.coordinate else { return }
                            latitude = String(format: "%.4f", value.latitude)
                            longitude = String(format: "%.4f", value.longitude)
                            outcome = nil
                        } label: {
                            HStack {
                                Text(preset.name)
                                    .foregroundStyle(.primary)
                                Spacer()
                                Text(preset.coordinate?.description ?? "—")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section {
                    HStack {
                        TextField("Breite", text: $latitude)
                            .keyboardType(.numbersAndPunctuation)
                            .font(.body.monospaced())
                        Divider()
                        TextField("Länge", text: $longitude)
                            .keyboardType(.numbersAndPunctuation)
                            .font(.body.monospaced())
                    }

                    Text(coordinate?.description ?? "Keine gültige Koordinate (Breite -90…90, Länge -180…180)")
                        .font(.caption)
                        .foregroundStyle(coordinate == nil ? Color.red : Color.secondary)

                    Button {
                        apply()
                    } label: {
                        HStack {
                            Spacer()
                            Text("Anwenden").font(.headline)
                            Spacer()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(coordinate == nil)
                } header: {
                    Text("Koordinaten")
                } footer: {
                    Text("Wird als WGS-84 an CoreLocation übergeben - so, wie Xcode eine Position simuliert.")
                }

                if let outcome {
                    Section("Ergebnis") {
                        Text(outcome)
                            .font(.caption)
                            .foregroundStyle(outcomeIsError ? Color.red : Color.primary)
                    }
                }

                Section {
                    Text(provider.name).font(.caption.monospaced())
                    Text(provider.delegation)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Was dahinter liegt")
                }
            }
            .navigationTitle("Standort")
        }
    }

    private func apply() {
        guard let coordinate else { return }
        switch provider.apply(coordinate) {
        case .applied(let text):
            outcome = text
            outcomeIsError = false
        case .unavailable(let text):
            outcome = "\(coordinate) nicht gesetzt. \(text)"
            outcomeIsError = true
        }
    }
}
