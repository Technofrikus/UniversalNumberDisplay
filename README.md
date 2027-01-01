# UniversalNumberDisplay

Eine macOS-Menüleisten-App steuert über einen Arduino Nano ein analoges 0–5-V-Zeigerinstrument. Sie kann unter anderem Claude- und OpenAI-Nutzung sowie Systemwerte wie CPU, RAM und Netzwerkverkehr anzeigen.

![Analoges Zeigerinstrument auf dem Schreibtisch](docs/images/zeigerinstrument.jpg)

## Hardware

- Klassischer Arduino Nano mit ATmega328P und USB-Verbindung zum Mac
- Analoges 0–5-V-Voltmeter: Plus an D9, Minus an GND
- Firmware aus [firmware/firmware.ino](firmware/firmware.ino) auf den Nano laden

Der Nano erzeugt das Signal per PWM. Die USB-Versorgung kann wegen der Schutzdiode unter 5 V liegen; dadurch erreicht der Zeiger möglicherweise nicht den vollen Skalenendwert. Details zur Hardware und Kalibrierung stehen im [Projektplan](PLAN.md).

## App bauen

Voraussetzungen sind macOS 15 oder neuer, Xcode mit Command Line Tools und [XcodeGen](https://github.com/yonaskolb/XcodeGen). Die Projektkonfiguration enthält ein Entwicklerteam und eine Developer-ID-Signatur; für einen eigenen Build gegebenenfalls die Signiereinstellungen in `app/project.yml` anpassen.

```sh
./tools/build.sh
```

Das Skript erzeugt das Xcode-Projekt, baut die Release-App und installiert sie in `~/Applications`. Vorhandene Installationen dort werden ersetzt. Die Tests starten mit:

```sh
./tools/build.sh test
```

Die App wird über die Menüleiste bedient. Datenquelle, Gerät und Glättung lassen sich in den Einstellungen auswählen. Für die Claude- beziehungsweise OpenAI-Quelle muss die jeweilige lokale Anmeldung eingerichtet sein.

## Aufbau

- `app/`: Swift- und SwiftUI-App, Datenquellen und Tests
- `firmware/`: Arduino-Firmware
- `tools/`: Build-Skript und Hilfswerkzeuge
- [PLAN.md](PLAN.md): technische Details, Projektstand und offene Punkte

Die serielle Schnittstelle arbeitet mit 115200 Baud. Ein Prozentwert wie `42.5` wird zeilenweise gesendet und mit `OK 42.5` bestätigt; `g300` setzt beispielsweise die Glättung. Beim Start meldet sich der Nano mit `READY`.
