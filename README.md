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
  Tests/JailbreakCoreTests/     19 XCTest-Fälle
JailbreakLab/                   iOS-App-Target, nutzt das Package
  KernelPrimitives.swift        KernelAccess, ExploitProvider (der leere Hohlraum)
  JailbreakController.swift     Stage-Machine wie Dopamine
  ExploitChain.swift            sechs Primitive als echte Systemproben
  TweakInjection.swift          ElleKit-Bedingungen
  ContentView.swift             UI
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
  Executed 19 tests, with 0 failures (0 unexpected) in 0.004 seconds
    BootstrapTests  6 tests, 0 failures
    SupportTests    7 tests, 0 failures
    VersionTests    6 tests, 0 failures
```

Reproduzieren: `./test-core.sh`. Auf einem Mac mit Xcode genügt
`cd JailbreakCore && swift test`. Dieselben 19 Tests laufen im CI mit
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
