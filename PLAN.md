# UniversalNumberDisplay – Plan

Ein analoges Zeigerinstrument (0–5 V) zeigt Werte vom Mac an.

## Machbarkeit

Gut machbar: ein Arduino Nano, das Instrument, zwei Drähte und überschaubare Software.

Der Nano gibt 5 V aus. Die Spannung wird per PWM erzeugt: Das Signal schaltet schnell ein und aus, der träge Zeiger zeigt den Mittelwert.

## Hardware

### Board: Arduino Nano (klassisch, ATmega328P)

- 5-V-Logik: kein Pegelwandler nötig
- PWM an D9 über Timer1 mit 31,25 kHz und 9 Bit Auflösung, um hörbares Fiepen zu vermeiden
- Gilt nicht für Nano 33 IoT, Nano 33 BLE und Nano ESP32, die arbeiten mit 3,3 V
- ESP32-C3 bleibt die Alternative, falls später WLAN gewünscht ist (dann mit Pegelwandler 74AHCT125)

```
Nano D9  ──> Voltmeter +
Nano GND ──> Voltmeter −
```

Strom kommt über das USB-Kabel vom Mac.

### Kalibrierung und die 5 V am USB

Beim Nano liegt zwischen USB und 5 V eine Schutzdiode. Über USB sind es deshalb oft nur etwa 4,6–4,8 V, der Zeiger erreicht den Endausschlag dann nicht ganz. Möglichkeiten:

- Die Skala passend drucken: 100 % liegt etwas vor dem Endausschlag (empfohlen)
- Den Nano zusätzlich über VIN mit 7–12 V versorgen
- Den Vorwiderstand im Instrument leicht anpassen

Die Firmware bekommt eine Kalibriertabelle (0, 25, 50, 75, 100 %).

Gemessen am 26.12.2026: Bei 100 % steht der Zeiger über USB bei etwa 91 % der Originalskala.

## Schnittstelle Mac → Nano

- **USB-Seriell**, 115200 Baud: keine WLAN-Einrichtung, das Kabel versorgt den Nano.
- **Prozent statt Volt** (0,0–100,0), eine Zeile pro Wert: `42.5\n`, Antwort `OK 42.5` oder `ERR`
- `g<ms>\n` setzt die Glättung (0–2000 ms), gilt bis zum Neustart des Nano
- Beim Öffnen des Ports startet der Nano neu und meldet `READY`
- Die Firmware kennt nur Prozent und Kalibrierung. Einheiten und Skalen kennt nur der Mac.

## Firmware (vorhanden: `firmware/firmware.ino`)

- Zeile lesen, auf 0–100 begrenzen, Ungültiges ignorieren
- Kalibrierung anwenden, PWM setzen
- Zeiger sanft zum Zielwert führen
- Der letzte Wert bleibt stehen, bis ein neuer kommt (kein Timeout)

## Mac-App (Swift, SwiftUI)

### Rahmen

- Menüleisten-App ohne Dock-Symbol (`NSStatusItem` mit `NSMenu`, `LSUIElement`). `MenuBarExtra` baut das offene Menü bei jedem neuen Wert neu auf und schließt dabei Untermenüs
- Solange das Einstellungsfenster offen ist, erscheint die App in Cmd-Tab und Dock
- App-Icon (Skala und Zeiger) erzeugt `swift tools/icon.swift`
- Ohne App-Sandbox: liest Schlüsselbund und `~/.claude`, startet `claude`
- Signiert mit eigenem Zertifikat (Developer ID, Vorschlag)
- Projekt wird mit XcodeGen erzeugt
- Löst `claude-usage.5m.sh` in SwiftBar ab; das Skript läuft bis dahin weiter
- Menüleiste zeigt wie bisher `Session%/Woche%`

### Einstellungen

- Ein Fenster mit drei nativen Tabs
- **Anzeige**: aktueller Zeigerstand, Datenquelle und direkt darunter alles, was zu ihr gehört: Wert (bei Claude Standard Woche), Intervall, „Jetzt abfragen“ bei abgefragten Quellen, dazu eigene Abschnitte, die die Quelle selbst beschreibt (`settingsSections`). Felder wie die Skala erscheinen nur bei passenden Werten (Download, Upload)
- **Gerät**: Verbindungsstatus, Anschluss, Glättung, Zeiger prüfen (Testwert, endet beim Schließen des Fensters)
- **Allgemein**: Beim Anmelden öffnen, Version
- Einstellungen jeder Quelle bleiben beim Umschalten erhalten
- Glättung: Auswahl „Sehr ruhig“, „Mittel“ oder „Schnell“ (siehe Zeiger)
- Geheimnisse (API-Keys) im Schlüsselbund (noch nicht gebraucht), alles andere in `UserDefaults`

### Datenquellen (Plugin-Prinzip)

Keine nachladbaren Plugins. Jede Quelle ist eine Swift-Datei, die ein gemeinsames Protokoll erfüllt und in einer Liste eingetragen wird.

```swift
protocol DataSource {
    var id: String { get }
    var name: String { get }
    var settingsSections: [SettingSection] { get } // eigene Abschnitte der Einstellungen
    var minimumInterval: Duration { get }
    func fetch(_ settings: SourceSettings) async throws -> [Metric]
}

struct Metric {
    let id: String          // "session", "week", "download"
    let label: String
    let value: Double
    let range: ClosedRange<Double>   // entspricht 0–100 % am Zeiger
    let resetsAt: Date?
}
```

Die App kümmert sich für alle Quellen gemeinsam um Intervall, Wartezeiten, Cache, Umrechnung (linear/log), Anzeige und Nano. Eine Quelle „Befehl ausführen, Zahl lesen“ kann später eigene Skripte ohne Neubau anbinden.

Reihenfolge: Claude, dann OpenAI, Systemwerte (Download, CPU, RAM). Google (Antigravity, `agy usage --json`) später, derzeit kein Abo. OpenRouter entfällt.

### Claude-Abfrage

Ausgangspunkt ist das SwiftBar-Skript, ergänzt um Ideen aus CodexBar (MIT; bei übernommenem Code Lizenzhinweis beilegen).

- Token aus dem Schlüsselbund (`Claude Code-credentials`), `GET https://api.anthropic.com/api/oauth/usage` mit `anthropic-beta: oauth-2025-04-20` (undokumentiert, kann sich ändern)
- Nach „429“ die Wartezeit aus `Retry-After` befolgen, sonst 5 Minuten, bei Wiederholung länger; über Neustarts merken
- Intervall „Automatisch“: etwa 5 Minuten, solange sich `~/.claude/projects/` ändert, sonst seltener (auszuprobieren)
- Nach dem Zurücksetzen eines Fensters sofort neu fragen
- Token abgelaufen: `claude` mit `/status` starten (noch zu prüfen: erneuert es zuverlässig, ohne Kontingent zu verbrauchen?), ersatzweise `claude -p "ping"`
- Das Programm erneuert Tokens nie selbst

### OpenAI-Abfrage

- Über `codex app-server` (JSON-RPC, `account/rateLimits/read`); Codex verwaltet den Login selbst, die App liest keine Tokens
- Programm aus der ChatGPT-App oder eigene Installation; Login mit `codex login`

### Schnelle Quellen

Die Systemwerte laufen live (1–30 s, je Quelle einstellbar) ohne Cache; Abo-Limits bleiben bei 5 Minuten aufwärts.

### Zeiger

- Die App sendet bei neuem Wert und nach jedem `READY`; beim Beenden sendet sie `0`
- Bei Abfragefehlern bleibt der letzte Wert stehen, die Menüleiste zeigt `!`
- Port selbst finden: bei „Automatisch“ alle seriellen Ports probieren (andere Geräte können dabei neu starten), der Zeiger meldet `READY` und `OK g…`; ohne Treffer nach 30 s oder bei neuem Port erneut. Nach Abziehen und Ruhezustand neu verbinden
- Die gewählte Glättung speichern und nach jedem `READY` senden

| Glättung in der GUI | Befehl | Verhalten am Zeiger (am Gerät erprobt) |
|---|---|---|
| Sehr ruhig | `g450` | sehr weich, kein Wippen |
| Mittel (Standard) | `g300` | Mittelweg |
| Schnell | `g200` | Minimum, darunter nicht anbieten |

## Schritte

1. ~~Instrument prüfen, Firmware schreiben, Testwerkzeug (`tools/zeiger.py`)~~
2. ~~Kalibrieren~~: gedruckte Skala am Gerät angepasst, `CAL` bleibt linear.
3. ~~App-Gerüst: Menüleiste, Einstellungen, Verbindung zum Nano.~~
4. ~~Claude-Quelle~~ (Token-Erneuerung noch im Betrieb zu prüfen).
5. ~~Weitere Quellen~~: OpenAI, System (Download und Upload in Mbit/s, CPU, RAM, Speicherdruck; Netzwerk wahlweise logarithmisch über drei Zehnerstufen, Standard linear). Google später.
6. Komfort: ~~Autostart~~, Gehäuse.

## Offene Punkte

- Welches Instrument ist es (Typ, Aufdruck)?
