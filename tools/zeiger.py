#!/usr/bin/env python3
"""Testwerkzeug fuer den Zeiger.

  zeiger.py             Werte eintippen (Prozent), Ende mit Strg-D
  zeiger.py 42.5        einen Wert halten, Ende mit Strg-C
  zeiger.py demo        0-25-50-75-100 und zurueck

Port ueber die Umgebungsvariable ZEIGER_PORT aendern.
"""
import os
import sys
import time

import serial  # pyserial

PORT = os.environ.get("ZEIGER_PORT", "/dev/cu.usbserial-114220")


def send(nano, value):
    nano.write(f"{value}\n".encode())
    return nano.readline().decode(errors="replace").strip()


def main():
    with serial.Serial(PORT, 115200, timeout=2) as nano:
        # Das Oeffnen des Ports startet den Nano neu
        if nano.readline().strip() != b"READY":
            sys.exit("Kein READY vom Nano")

        arg = sys.argv[1] if len(sys.argv) > 1 else None
        if arg == "demo":
            for value in (0, 25, 50, 75, 100, 75, 50, 25, 0):
                print(value, "->", send(nano, value))
                time.sleep(3)
        elif arg is not None:
            print(send(nano, arg))
            while True:  # Wert vor Ablauf des Timeouts erneuern
                time.sleep(5)
                send(nano, arg)
        else:
            # Hinweis: nach 30 s ohne Eingabe geht der Zeiger auf 0
            while True:
                print(send(nano, input("Prozent> ").strip()))


if __name__ == "__main__":
    try:
        main()
    except (KeyboardInterrupt, EOFError):
        print()
