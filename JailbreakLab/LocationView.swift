import Foundation
import JailbreakCore
import MapKit
import SwiftUI

struct LocationView: View {
    @State private var pin = CLLocationCoordinate2D(latitude: 52.5163, longitude: 13.3777)
    @State private var camera: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 52.5163, longitude: 13.3777),
            span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
        )
    )
    @State private var latitudeText = "52.5163"
    @State private var longitudeText = "13.3777"
    @State private var outcome: String?
    @State private var outcomeIsError = false

    private var provider: LocationProvider { LocationSimulation.current }

    /// Built from the two fields, so a half-typed or out-of-range pair is simply
    /// nil and the apply button stays off.
    private var coordinate: Coordinate? {
        guard let latitude = Double(latitudeText.replacingOccurrences(of: ",", with: ".")),
              let longitude = Double(longitudeText.replacingOccurrences(of: ",", with: ".")) else {
            return nil
        }
        return Coordinate(latitude, longitude)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    MapReader { proxy in
                        Map(position: $camera) {
                            Annotation("Simulation", coordinate: pin) {
                                Image(systemName: "mappin.circle.fill")
                                    .font(.title)
                                    .foregroundStyle(.red)
                                    .shadow(radius: 2)
                            }
                        }
                        .mapStyle(.standard)
                        .frame(height: 260)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .onTapGesture { position in
                            guard let location = proxy.convert(position, from: .local) else { return }
                            movePin(to: location)
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))

                    Text("Tippe auf die Karte, um die Nadel zu setzen.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Karte")
                }

                Section("Voreinstellungen") {
                    ForEach(LocationCatalog.presets, id: \.name) { preset in
                        Button {
                            guard let value = preset.coordinate else { return }
                            movePin(
                                to: CLLocationCoordinate2D(
                                    latitude: value.latitude, longitude: value.longitude
                                ),
                                recenter: true
                            )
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
                        TextField("Breite", text: $latitudeText)
                            .keyboardType(.numbersAndPunctuation)
                            .font(.body.monospaced())
                            .onChange(of: latitudeText) { _, _ in syncPinFromFields() }
                        Divider()
                        TextField("Länge", text: $longitudeText)
                            .keyboardType(.numbersAndPunctuation)
                            .font(.body.monospaced())
                            .onChange(of: longitudeText) { _, _ in syncPinFromFields() }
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
                    Text("Koordinate")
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
                    Text(LocationSimulation.summary())
                        .font(.footnote)
                        .foregroundStyle(.secondary)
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

    private func movePin(to location: CLLocationCoordinate2D, recenter: Bool = false) {
        pin = location
        // The fields are the source of truth for validation; keep them in step
        // with the pin so both show the same place.
        latitudeText = String(format: "%.6f", location.latitude)
        longitudeText = String(format: "%.6f", location.longitude)
        outcome = nil
        if recenter {
            camera = .region(
                MKCoordinateRegion(
                    center: location,
                    span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
                )
            )
        }
    }

    private func syncPinFromFields() {
        guard let value = coordinate else { return }
        pin = CLLocationCoordinate2D(latitude: value.latitude, longitude: value.longitude)
        outcome = nil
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
