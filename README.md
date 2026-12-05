# ios-lab — Dopamine-Architektur ohne Exploit

**Was das ist:** eine baubare, sideloadbare IPA, die den *Userspace* eines
Jailbreaks nachbaut, plus ein Swift-Package mit der gesamten Versions- und
Bootstrap-Logik — kompiliert und getestet, nicht nur gelintet.

**Was das nicht ist:** ein Jailbreak. Die eine Funktion, die Dopamine von dieser
App unterscheidet, ist `obtainKernelAccess()`. Sie gibt immer `nil` zurück, weil
es für iOS 27.2.1 (24B156) auf A13 keinen öffentlichen Kernel-Bug gibt.

## Aufbau

```
JailbreakCore/                  Swift-Package, kein UIKit/SwiftUI
  Sources/JailbreakCore/
    Version.swift               iOSVersion: parsen, numerisch sortieren
    Support.swift               SupportedWindow + SupportDatabase (Dopamine-Matrix)
    Bootstrap.swift             FileSystemProbe, RootlessBootstrap, Report
    Location.swift              Coordinate, Katalog, welche Location-Kanäle offen sind
    Pairing.swift               PairingRecord prüfen, PairingState, PairingMode
    Zip.swift                   ZIP-Central-Directory lesen, ohne Fremdbibliothek
    IPA.swift                   Payload/Info.plist -> Name, Bundle ID, Version
    Repository.swift            Quellen-JSON, HTTPS-Pflicht, Update-Vergleich
    Provisioning.swift          embedded.mobileprovision -> ExpirationDate, Team
    License.swift               Resttage und Zustand aus einem Datum
    Inflate.swift               Raw Deflate über Apples Compression (nur Darwin)
    Install.swift               InstallVerdict (UDID/Profil) + OTA-Manifest
  Tests/JailbreakCoreTests/     77 XCTest-Fälle (80 mit dem macOS-Inflater-Test)
JailbreakLab/                   iOS-App-Target, nutzt das Package
  KernelPrimitives.swift        KernelAccess, ExploitProvider (der leere Hohlraum)
  JailbreakController.swift     Stage-Machine wie Dopamine
  ExploitChain.swift            sechs Primitive als echte Systemproben
  TweakInjection.swift          ElleKit-Bedingungen
  LocationSpoofer.swift         Standort-Kanäle, DelegatedLocation
  PairingController.swift       Pairing-Zustand der Oberfläche
  SideloadStore.swift           IPA-Bibliothek, Quellen, Downloads, Persistenz
  InstallServer.swift           Loopback-Server für itms-services, Install-Aufruf
  InstallSheet.swift            UDID abfragen, Installierbarkeit prüfen, installieren
  ContentView.swift             TabView: Jailbreak / Standort / Pairing / Sideload
  JailbreakView.swift           Jailbreak-Bildschirm
  LocationView.swift            Standort-Wechsler
  PairingView.swift             Pairing-Modus
  SideloadView.swift            Sideload X im App-Store-Layout, Upload oben links
build-ipa.sh                    .app -> .ipa; --selftest überall lauffähig
test-core.sh                    Tests mit erreichbarer Toolchain (nativ oder WSL)
tools/
  assert-tests-ran.sh           von beiden Test-Skripten eingebunden: leerer Lauf = Exit 1
  run-core-tests.sh             Testlauf innerhalb von WSL/Linux
  fetch-toolchain-deps.sh       fehlende Sonames privat nachziehen (kein sudo)
  pack_ipa.py, check_structure.py
```

## Testergebnis (wirklich ausgeführt)

```
Swift version 6.4.3 (swift-6.4.3-RELEASE), Target: x86_64-unknown-linux-gnu
Build complete!
Test Suite 'All tests' passed
  Executed 77 tests, with 0 failures (0 unexpected) in 0.019 seconds
    BootstrapTests     6 tests, 0 failures
    IPATests           9 tests, 0 failures
    LicenseTests       6 tests, 0 failures
    LocationTests      9 tests, 0 failures
    PairingTests      13 tests, 0 failures
    ProvisioningTests  8 tests, 0 failures
    RepositoryTests    6 tests, 0 failures
    SupportTests       7 tests, 0 failures
    VersionTests       6 tests, 0 failures
    ZipTests           7 tests, 0 failures
```

Auf dem macOS-Runner kommen drei Fälle dazu (80 insgesamt): sie erzeugen eine
deflate-komprimierte Info.plist und lesen sie durch den echten Inflater. Unter
Linux sind sie per `#if canImport(Compression)` nicht kompiliert.

Reproduzieren: `./test-core.sh`. Auf einem Mac mit Xcode genügt
`cd JailbreakCore && swift test`. Dieselben Fälle laufen im CI mit
Xcode 26.6 auf macOS durch, bevor dort gebaut wird.

`swift test` endet mit Exit 0, wenn ein Filter auf nichts passt. `./test-core.sh`
und `tools/run-core-tests.sh` lesen deshalb die Zahl aus `Executed N tests` und
verlangen N > 0; ein leerer Lauf ist Exit 1. An der Warnzeile hängt die Prüfung
bewusst nicht — die Formulierung kann sich ändern, die Zahl nicht.

Abgedeckt sind unter anderem: numerische statt lexikalische Versionsordnung
(`18.7.1 < 18.7.10`, `9.3.5 < 18.0`), inklusive Fenstergrenzen, dass 27.2.1 und
der gesamte 27.x-Bereich unversorgt bleiben, dass A13 *nicht* bei 17.3.1 endet
(das ist die A14-Grenze), dass Bootstrap-Lookalikes wie `/var/jbx/...` nicht
mitzählen, und dass die Fenster disjunkt und aufsteigend sind.

## Standort-Wechsler und Pairing-Modus

Beide Bildschirme sind eingebaut und tun, was ohne Jailbreak möglich ist:

- **Standort** — eine MapKit-Karte mit einer Nadel: ein Tipp auf die Karte
  setzt sie auf die getroffene Koordinate (`MapReader` + `convert(_:from:)`),
  ziehen verschiebt sie (Delta-Umrechnung im benannten CoordinateSpace, damit
  die Nadel nicht unter den Finger springt),
  sieben Voreinstellungen zentrieren die Karte, und die Felder bleiben synchron.
  Fällt der Pin beim Tippen aus dem Ausschnitt, holt ihn die Karte nach 450 ms
  ins Bild - entprellt, damit nicht jeder Tastendruck die Kamera zieht.
  Geprüft wird trotzdem (Bereich, NaN, `,` als Dezimaltrenner). Eine Position
  setzen können genau zwei Mechanismen: `com.apple.dt.simulatelocation` über das
  Developer Disk Image, das nur ein Host über usbmuxd anspricht, oder ein Tweak,
  der `CLLocationManager` patcht. Keiner der beiden ist hier vorhanden, und der
  Bildschirm nennt den Kanal, der greifen würde, samt Grund.
- **Pairing** — eine `.mobiledevicepairing`-Datei einlesen (XML, binär oder
  Base64) und prüfen: Pflichtschlüssel, UDID-Form (40 Hex oder `8661-…`), HostID.
  Erzeugen kann die App keine; dafür bräuchte es eine Sitzung auf
  `/var/run/usbmuxd`, die der Sandbox nicht erlaubt. Der Host-Teil (JitterbugPair
  oder AltServer) bleibt draußen.

## Sideload X (vierter Reiter)

Der Reiter sieht aus wie die App-Liste des App Store: abgerundetes Icon (Farbton
aus einer Skalar-Summe des Bundle Identifier, nicht aus `hashValue`, das pro
Prozess wechselt), Name über Untertitel, rechts eine Kapsel. Genau dort sitzt
der Unterschied: statt „LADEN" steht in der Bibliothek die Restlaufzeit der
Signatur — `7 TAGE`, `1 TAG`, `ABGELAUFEN` oder `UNSIGNIERT`, darunter das
konkrete Datum mit Teamname.

Oben links sitzt der Upload-Knopf für eine neue IPA; ohne Einträge führt auch
die leere Karte dorthin. Darunter **Aus Quellen** (was die Repositories
anbieten, Kapsel `LADEN`) und **Quellen** (HTTPS-URL hinzufügen, aktualisieren,
entfernen).

Was wirklich läuft: `ZipArchive` liest das Central Directory selbst — kein
Fremdpaket, dafür 200 Zeilen Parsing und Tests gegen handgebaute Archive.
`IPA` sucht `Payload/<App>.app/Info.plist` (genau drei Pfadteile, damit ein
verschachteltes Helper-Bundle nicht gewinnt) und liest Name, Bundle Identifier,
Version und Build. `Repository` validiert das Quellen-JSON und verlangt HTTPS
auch für jede Download-URL, nicht nur für die Quelle. Entpackt wird über Apples
`Compression` mit `COMPRESSION_ZLIB`, das genau den headerlosen Deflate-Strom
erwartet, den ZIP speichert.

Woher die Tage kommen: `Provisioning` schneidet aus dem CMS-Umschlag der
`embedded.mobileprovision` den XML-Block zwischen `<?xml` und `</plist>` heraus
und liest `ExpirationDate`, `TeamName` und `Name` — die DER-Bytes der Signatur
stören dabei nicht. `License` rechnet daraus ganze Tage, aufgerundet: vier
Stunden Restzeit sind ein Tag, nicht null. Fehlt das Profil in der Datei, gibt
es kein Datum, und dann steht `UNSIGNIERT` statt einer erfundenen Zahl. Ein
Helper-Bundle (`.../PlugIns/X.app/...`) kann mit seinem Profil nicht einspringen,
weil der Pfad wie bei der Info.plist genau drei Teile haben muss. Bibliotheken
aus der Zeit vor dieser Änderung werden beim Start einmal nachgelesen.

## Installieren einer fertig signierten IPA

Ein Eintrag in der Bibliothek ist antippbar: der Dialog holt die UDID aus der
zuletzt im Pairing-Reiter geprüften `.mobiledevicepairing` (`PairingVault`
schreibt sie normalisiert in die UserDefaults) und sagt vorher, ob ein Install
überhaupt möglich ist. Eintippen bleibt als Rückfall, wenn keine Datei vorliegt —
eine Sandbox-App kann die UDID nicht selbst lesen. `Install.verdict` prüft in
dieser Reihenfolge: Profil vorhanden, Profil nicht abgelaufen,
`application-identifier` gehört zur Bundle ID (Wildcards wie `dev.local.*`
zählen, `dev.loc*` nicht), `TeamIdentifier` stimmt mit dem Team aus dem
Identifier überein, Gerät zugelassen (`ProvisionedDevices` oder
`ProvisionsAllDevices`). Erst bei `ready` wird der Knopf aktiv — eine IPA, deren Profil das Gerät nicht nennt, lehnt iOS ohnehin ab,
und davor steht es hier im Klartext.

Der Install selbst geht über `itms-services://?action=download-manifest`. Weil
eine Sandbox-App nichts von außen erreichbar hosten kann, startet sie einen
`NWListener` auf `127.0.0.1` mit zufälligem Port und liefert dort
`/manifest.plist` und `/app.ipa` aus; das Manifest wird mit
`PropertyListSerialization` gebaut und im Test gegen seine Form geprüft
(Bundle Identifier, Bundle-Version, `software-package`-Asset).

Die IPA liegt dabei nicht im Speicher: der Server liest sie in 256-KB-Blöcken
aus der Datei und schickt den nächsten erst, wenn der vorige an den Transport
übergeben ist. Danach wird der Strom halb geschlossen (`isComplete: true`) und
auf das Schließen durch den Client gewartet — ein `cancel()` direkt nach dem
letzten Block könnte den Rest verwerfen und iOS eine abgeschnittene IPA geben.

**Grenze, die ich nicht überschreiten kann:** Nachgesehen, nicht geraten —
veröffentlichte On-Device-Signer schreiben, dass ein lokales Manifest auf iOS 18
`Associated Domains`, `Custom Network Protocol`, `MDM Managed Associated Domains`
und `Network Extensions` im Profil braucht (RyukSign-README); ForgeSign behilft
sich entsprechend mit einem **entfernten HTTPS-Manifest**, während die IPA lokal
bleibt. Unser Profil hat keine dieser Entitlements, also ist der Knopf ein
Versuch: der Dialog schreibt hin, was `UIApplication.open` zurückgegeben hat.

## Warum das nicht „genau wie SideStore" ist

SideStore macht drei Dinge, die diese App nicht kann, und keine davon ist eine
UI-Frage:

1. **Neu signieren** mit deinem Apple-ID-Zertifikat. Dafür braucht es Anisette
   (Apple gibt es nur an echte Macs/iOS-Geräte) und die Developer-API.
2. **Lockdownd ansprechen.** SideStore redet über `minimuxer` und `LocalDevVPN`
   mit `lockdownd`/AFC und lädt die IPA nach `/PublicStaging/`. Dafür muss die
   App selbst mit `NetworkExtensions`-Entitlements signiert sein, und `LocalDevVPN`
   ist ein eigener App-Store-App mit diesen Rechten — nicht etwas, das eine
   Sandbox-App nachbauen kann.
3. **Einmal einen Computer.** `iloader`/AltServer signieren und installieren die
   erste Kopie und legen die `.mobiledevicepairing` an, die danach alles trägt.

Der ehrliche Vergleich: SideStore signiert und installiert; diese App prüft und
zeigt. Der Install-Knopf bleibt drin, weil er den echten Aufruf macht und das
erklärt, was passiert — aber er wird nicht als funktionierend ausgegeben.

Was **nicht** läuft und im Reiter unter „Was diese App kann" steht: Signieren mit
Apple-ID. Dafür bräuchte es Anisette-Daten (Apple gibt sie nur an echte Macs und
iOS-Geräte), einen Zertifikatsantrag über die Developer-API und einen
Codesign-Lauf im Prozess. Fremde oder geleakte Zertifikate sind keine Option:
sie gehören jemand anderem, und ein Profil gilt nur für die UDIDs, für die es
ausgestellt wurde — auf einem fremden Gerät installiert es nichts.

## Was der Lint nicht konnte, der Compiler schon

Beim ersten echten Build fielen zwei Fehler auf, die `check_structure.py`
prinzipiell nicht sehen kann: `Bootstrap.swift` und `Version.swift` fehlte
`import Foundation` (`FileManager`, `trimmingCharacters`). Danach zwei falsche
Test-Erwartungen: ein Vergleich relativer mit absoluten Pfaden und `17.3.2` in
der Liste der unversorgten Versionen. Alle vier sind behoben.

## Toolchain auf dieser Maschine

Kein Swift auf Windows, kein Docker-Daemon. Der Lauf nutzt deshalb WSL/Ubuntu:

```bash
wsl.exe -d Ubuntu -- bash tools/fetch-toolchain-deps.sh   # einmalig
./test-core.sh
```

`fetch-toolchain-deps.sh` holt die Debian-Pakete für `libncurses.so.6`,
`libxml2.so.2` und ICU 72 und legt sie in das rpath-Verzeichnis der Toolchain;
`run-core-tests.sh` setzt zusätzlich `LD_LIBRARY_PATH` darauf, weil `swift-build`
ICU nicht über den rpath findet. Nötig ist das, weil Ubuntu 26.04 andere Sonames
hat. Kein `sudo`, nichts systemweit installiert. Die Toolchain selbst
(Swift 6.4.3, ~3,5 GB) liegt unter `~/.swift-tc`.

## IPA bauen

```bash
brew install xcodegen && ./build-ipa.sh     # macOS: build/JailbreakLab.ipa
./build-ipa.sh --selftest                   # überall: Packstufe prüfen
```

Ohne eigenen Mac baut `.github/workflows/build-ipa.yml` sie auf einem
github-gehosteten macOS-Runner (`macos-latest`, Xcode 26.6) und hängt sie als
Artefakt `JailbreakLab-ipa` an den Lauf. `codemagic.yaml` macht dasselbe auf
Codemagic, für den Fall, dass GitHub keine macOS-Runner zuteilt.

Ergebnis des grünen Laufs `47516935855`:

```
Payload/JailbreakLab.app/Info.plist          923 B
Payload/JailbreakLab.app/JailbreakLab    335.904 B   Mach-O 0xfeedfacf, arm64, MH_EXECUTE
Payload/JailbreakLab.app/PkgInfo               8 B
```

`tools/pack_ipa.py verify` bestätigt Bundle `dev.local.jailbreaklab`, Executable
`JailbreakLab`, `MinimumOSVersion 17.0`, `iPhoneOS`, `UIDeviceFamily [1]`.

Installation auf einem **nicht** jailbroken Gerät braucht eine echte Signatur
(AltStore/SideStore mit eigener Apple-ID). Unsigned startet nichts.

**Nicht geprüft:** Die App lief nie auf einem Gerät oder Simulator. Kompiliert
und gepackt ist sie (siehe oben); wie sie sich auf iOS 27.2.1 verhält, ist aus
dem Code abgeleitet, nicht beobachtet.

## Was du nach dem Sideload siehst

`Nicht unterstützt`, Button deaktiviert, Protokoll:

```
Gerät: iPhone 11 (iPhone12,1 / n104ap)
System: iOS 27.2.1
Kein Exploit-Fenster. Kette endet hier, wie bei jeder IPA.
Bootstrap: 0 / 9 Bootstrap-Pfade vorhanden
Injection: /var/jb/usr/lib/libellekit.dylib fehlt - ohne Bootstrap keine Injection.
```
