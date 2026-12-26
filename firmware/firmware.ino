// UniversalNumberDisplay - Arduino Nano (ATmega328P)
// Analoges Voltmeter an D9 (+) und GND (-).
//
// Seriell, 115200 Baud, eine Zeile pro Wert: Prozent 0..100, z. B. "42.5"
// Antwort: "OK 42.5" oder "ERR"
// Glaettung zum Ausprobieren: "g150" (Zeitkonstante in ms, 0 = Sprung)

const uint8_t METER_PIN = 9;                // OC1A, Timer1
const uint16_t PWM_TOP = 16383;             // 14 Bit, ca. 977 Hz
const unsigned long TIMEOUT_MS = 30000;     // ohne neuen Wert zurueck auf 0
const unsigned long STEP_MS = 10;           // Takt der Zeigerbewegung

// Kalibrierung: PWM-Aussteuerung (%) fuer die Anzeige 0, 25, 50, 75, 100 %
const float CAL[] = {0.0, 25.0, 50.0, 75.0, 100.0};

float target = 0;
float stage = 0;                            // Zwischenstufe der Glaettung
float shown = 0;
float smoothingMs = 300;                    // je Stufe, gilt bis zum Neustart
unsigned long lastValue = 0;
unsigned long lastStep = 0;

char line[16];
uint8_t len = 0;
bool overflow = false;

void writeMeter(float percent) {
  uint8_t i = percent >= 100 ? 3 : (uint8_t)(percent / 25);
  float duty = CAL[i] + (CAL[i + 1] - CAL[i]) * (percent - i * 25) / 25;
  duty = constrain(duty, 0.0, 100.0);
  OCR1A = (uint16_t)(duty / 100 * PWM_TOP + 0.5);
}

void handleLine() {
  bool isSmoothing = line[0] == 'g';
  const char *text = line + (isSmoothing ? 1 : 0);
  char *end;
  float value = strtod(text, &end);
  if (overflow || end == text || *end != '\0' || !isfinite(value)) {
    Serial.println(F("ERR"));
    return;
  }
  if (isSmoothing) {
    smoothingMs = constrain(value, 0.0, 2000.0);
    Serial.print(F("OK g"));
    Serial.println(smoothingMs, 0);
    return;
  }
  target = constrain(value, 0.0, 100.0);
  lastValue = millis();
  Serial.print(F("OK "));
  Serial.println(target, 1);
}

void setup() {
  pinMode(METER_PIN, OUTPUT);
  // Fast PWM, TOP = ICR1, kein Vorteiler, nicht invertiert auf OC1A
  TCCR1A = _BV(COM1A1) | _BV(WGM11);
  TCCR1B = _BV(WGM13) | _BV(WGM12) | _BV(CS10);
  ICR1 = PWM_TOP;
  OCR1A = 0;

  Serial.begin(115200);
  Serial.println(F("READY"));
}

void loop() {
  while (Serial.available()) {
    char c = Serial.read();
    if (c == '\n' || c == '\r') {
      if (len > 0 || overflow) {
        line[len] = '\0';
        handleLine();
      }
      len = 0;
      overflow = false;
    } else if (len < sizeof(line) - 1) {
      line[len++] = c;
    } else {
      overflow = true;
    }
  }

  unsigned long now = millis();
  if (now - lastValue > TIMEOUT_MS) target = 0;

  if (now - lastStep >= STEP_MS) {
    lastStep = now;
    // Zwei Stufen hintereinander: die Bewegung faehrt weich an und weich aus
    float a = STEP_MS / (smoothingMs + STEP_MS);
    stage += (target - stage) * a;
    shown += (stage - shown) * a;
    writeMeter(shown);
  }
}
