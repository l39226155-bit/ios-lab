import SwiftUI

struct ContentView: View {
    var body: some View {
        TabView {
            JailbreakView()
                .tabItem { Label("Jailbreak", systemImage: "lock.open") }

            LocationView()
                .tabItem { Label("Standort", systemImage: "location") }

            PairingView()
                .tabItem { Label("Pairing", systemImage: "link") }

            SideloadView()
                .tabItem { Label("Sideload", systemImage: "arrow.down.app") }
        }
    }
}

#Preview {
    ContentView()
}
