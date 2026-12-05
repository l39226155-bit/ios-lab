import Foundation
import JailbreakCore
import MapKit
import SwiftUI

struct LocationView: View {
    private static let start = CLLocationCoordinate2D(latitude: 52.5163, longitude: 13.3777)
    private static let startSpan = MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
    /// Named so a drag on the pin can be converted into map coordinates without
    /// going through the annotation's own frame.
    private static let mapSpace = "standort-karte"

    @State private var pin = LocationView.start
    @State private var camera: MapCameraPosition = .region(
        MKCoordinateRegion(center: LocationView.start, span: LocationView.startSpan)
    )
    /// What the map currently shows. Updated when a gesture ends, not per frame,
    /// so the check below never fights a camera animation.
    @State private var visibleRegion: MKCoordinateRegion? = MKCoordinateRegion(
        center: LocationView.start, span: LocationView.startSpan
    )
    @State private var latitudeText = "52.5163"
    @State private var longitudeText = "13.3777"
    @State private var outcome: String?
    @State private var outcomeIsError = false
    @State private var isDraggingPin = false

    /// Where the finger went down inside the pin, and where the pin stood then.
    /// Converting the delta instead of the finger position keeps the pin from
    /// jumping to the finger on the first frame of the drag.
    @State private var dragAnchor: CLLocationCoordinate2D?
    @State private var dragAnchorPoint: CGPoint?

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
                            Annotation("Simulation", coordinate: pin, anchor: .bottom) {
                                MapPin(isDragging: isDraggingPin)
                                    .highPriorityGesture(dragGesture(proxy))
                            }
                        }
                        .mapStyle(.standard)
                        .frame(height: 260)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .coordinateSpace(.named(LocationView.mapSpace))
                        .onMapCameraChange(frequency: .onEnd) { context in
                            visibleRegion = context.region
                        }
                        .onTapGesture { position in
                            guard let location = proxy.convert(position, from: .local) else { return }
                            movePin(to: location)
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))

                    Text("Tippe auf die Karte oder ziehe die Nadel.")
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
            // Restarting the task on every keystroke is the debounce: the sleep
            // is cancelled and begins again, so the map only moves once typing
            // has settled. Without it a five-digit latitude would fire five
            // camera animations while the user is still typing.
            .task(id: coordinate?.description) {
                guard let coordinate else { return }
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled else { return }
                recenterIfOffscreen(coordinate)
            }
        }
    }

    // MARK: - Dragging

    private func dragGesture(_ proxy: MapProxy) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named(LocationView.mapSpace))
            .onChanged { value in
                if dragAnchor == nil {
                    dragAnchor = pin
                    dragAnchorPoint = value.startLocation
                    isDraggingPin = true
                }
                guard let anchor = dragAnchor,
                      let anchorPoint = dragAnchorPoint,
                      let from = proxy.convert(anchorPoint, from: .named(LocationView.mapSpace)),
                      let to = proxy.convert(value.location, from: .named(LocationView.mapSpace)) else {
                    return
                }
                let latitude = anchor.latitude + (to.latitude - from.latitude)
                let longitude = anchor.longitude + (to.longitude - from.longitude)
                // Rejects the poles and anything the map cannot express, so a
                // long drag stops at the edge instead of producing NaN.
                guard Coordinate(latitude, longitude) != nil else { return }
                movePin(to: CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
            }
            .onEnded { _ in
                dragAnchor = nil
                dragAnchorPoint = nil
                isDraggingPin = false
                if let value = coordinate {
                    recenterIfOffscreen(value)
                }
            }
    }

    // MARK: - State

    private func movePin(to location: CLLocationCoordinate2D, recenter: Bool = false) {
        pin = location
        // The fields are the source of truth for validation; keep them in step
        // with the pin so both show the same place.
        latitudeText = String(format: "%.6f", location.latitude)
        longitudeText = String(format: "%.6f", location.longitude)
        outcome = nil
        if recenter {
            withAnimation(.easeInOut(duration: 0.35)) {
                camera = .region(MKCoordinateRegion(center: location, span: visibleSpan))
            }
        }
    }

    private func syncPinFromFields() {
        // While dragging the pin *is* the input; rewriting it from the rounded
        // text would fight the finger.
        guard !isDraggingPin, let value = coordinate else { return }
        pin = CLLocationCoordinate2D(latitude: value.latitude, longitude: value.longitude)
        outcome = nil
    }

    /// Centres only when the pin would be invisible, so typing a coordinate
    /// that is already on screen leaves the map alone.
    private func recenterIfOffscreen(_ value: Coordinate) {
        guard !isDraggingPin else { return }
        let target = CLLocationCoordinate2D(latitude: value.latitude, longitude: value.longitude)
        guard !isVisible(target) else { return }
        withAnimation(.easeInOut(duration: 0.4)) {
            camera = .region(MKCoordinateRegion(center: target, span: visibleSpan))
        }
    }

    private func isVisible(_ target: CLLocationCoordinate2D) -> Bool {
        guard let region = visibleRegion else { return false }
        let halfLatitude = abs(region.span.latitudeDelta) / 2
        let halfLongitude = abs(region.span.longitudeDelta) / 2
        return abs(target.latitude - region.center.latitude) <= halfLatitude
            && abs(target.longitude - region.center.longitude) <= halfLongitude
    }

    /// Keeps the zoom the user chose; the recentre should move, not re-zoom.
    private var visibleSpan: MKCoordinateSpan {
        visibleRegion?.span ?? LocationView.startSpan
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

/// The marker. Drawn rather than an SF Symbol: a white ring with a gradient
/// disc and a tip, so it reads as a map pin at a glance and sits exactly on the
/// coordinate (.bottom anchor).
struct MapPin: View {
    let isDragging: Bool

    private var gradient: LinearGradient {
        LinearGradient(
            colors: [
                Color(red: 1.00, green: 0.38, blue: 0.34),
                Color(red: 0.76, green: 0.09, blue: 0.16),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var body: some View {
        VStack(spacing: -2) {
            ZStack {
                Circle()
                    .fill(.white)
                    .frame(width: 36, height: 36)
                    .shadow(color: .black.opacity(0.30), radius: 4, y: 3)
                Circle()
                    .fill(gradient)
                    .frame(width: 29, height: 29)
                Circle()
                    .fill(.white)
                    .frame(width: 9, height: 9)
            }
            PinTip()
                .fill(gradient)
                .frame(width: 13, height: 10)
                .shadow(color: .black.opacity(0.20), radius: 2, y: 2)
        }
        .scaleEffect(isDragging ? 1.18 : 1, anchor: .bottom)
        .animation(.spring(response: 0.28, dampingFraction: 0.72), value: isDragging)
        .accessibilityLabel("Simulierter Standort")
    }
}

struct PinTip: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.closeSubpath()
        return path
    }
}
