import JailbreakCore
import SwiftUI

struct ContentView: View {
    @StateObject private var controller = JailbreakController()
    @State private var showDetail = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(controller.stage.title)
                            .font(.title2.bold())
                        Text(controller.statusLine)
                            .font(.footnote)
                            .foregroundStyle(.secondary)

                        Button {
                            Task { await controller.run() }
                        } label: {
                            HStack {
                                Spacer()
                                if controller.stage.isRunning {
                                    ProgressView()
                                } else {
                                    Text("Jailbreak")
                                        .font(.headline)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(controller.stage.isRunning || controller.stage.isBlocked)

                        if controller.stage.isBlocked {
                            Text("Auf diesem Build gibt es nichts auszuführen. Der Schalter ist aus, damit du siehst: hier fehlt der Exploit, nicht die App.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }

                if !controller.log.isEmpty {
                    Section("Protokoll") {
                        ForEach(controller.log) { line in
                            Text(line.text)
                                .font(.caption.monospaced())
                                .foregroundStyle(line.isError ? Color.red : Color.primary)
                        }
                        Button("Zurücksetzen") { controller.reset() }
                            .disabled(controller.stage.isRunning)
                    }
                }

                Section {
                    LabeledContent("Gerät", value: controller.deviceName)
                    LabeledContent("System", value: "iOS \(controller.version.description)")
                    LabeledContent("Bootstrap", value: RootlessBootstrap.summary())
                } header: {
                    Text("Zustand")
                }

                Section {
                    DisclosureGroup("Exploit-Kette", isExpanded: $showDetail) {
                        ForEach(ExploitChain.run()) { probe in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Image(systemName: probe.working ? "checkmark.circle.fill" : "xmark.circle")
                                        .foregroundStyle(probe.working ? .green : .secondary)
                                    Text(probe.primitive.title).font(.subheadline.weight(.semibold))
                                }
                                Text(probe.detail)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text("Braucht: \(probe.primitive.requires)")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } footer: {
                    Text("Sechs Primitive. Fehlt eines, gibt es kein Jailbreak - unabhängig davon, was eine App behauptet.")
                }

                Section {
                    ForEach(RootlessBootstrap.layout, id: \.path) { item in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.path).font(.caption.monospaced())
                            Text(item.purpose).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Rootless-Layout (/var/jb)")
                } footer: {
                    Text("Die Struktur, die Dopamine anlegt. Anlegen kann sie nur, wer /var/jb beschreiben darf.")
                }

                Section("Tweaks") {
                    Text(TweakInjection.probe())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(TweakInjection.requirements, id: \.self) { requirement in
                        Text("• \(requirement)")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .navigationTitle("Jailbreak Lab")
        }
    }
}

#Preview {
    ContentView()
}
