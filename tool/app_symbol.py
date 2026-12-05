"""Erzeugt das App-Symbol der Finanzplanung (Figma: „Bausteine / App-Symbol“):

  * windows/runner/resources/app_icon.ico – Programmdatei, Fenster und Taskleiste
  * assets/symbol.png                     – Symbol in den Windows-Benachrichtigungen

Das Zeichen ist dasselbe wie in der Seitenleiste: eine Kachel in Primär-Container mit drei
Balken in Auf Primär-Container. Jede Größe wird eigens gezeichnet und liegt auf ganzen
Pixeln, damit die Balken auch bei 16 Pixeln scharf bleiben.

Aufruf (im Projektordner):  python tool/app_symbol.py        (braucht das Paket Pillow)
"""
import io
import math
import pathlib
import struct

from PIL import Image, ImageDraw

KACHEL = (0xA8, 0xEF, 0xE2, 255)  # AppFarben.primaerContainer
BALKEN = (0x00, 0x20, 0x1C, 255)  # AppFarben.aufPrimaerContainer

# Die Größen, die Windows für Titelleiste, Taskleiste, Explorer und Kacheln abruft.
GROESSEN = [16, 20, 24, 32, 40, 48, 64, 128, 256]

# So fein wird gezeichnet, bevor auf die Zielgröße verkleinert wird (glättet die Rundungen).
FEINHEIT = 8

WURZEL = pathlib.Path(__file__).resolve().parent.parent


def runde(x):
    """Kaufmännisch runden – wie Math.round im Figma-Entwurf."""
    return math.floor(x + 0.5)


def masse(s):
    """Lage von Kachel und Balken für die Kantenlänge s, in ganzen Pixeln."""
    rand = runde(s * 0.0625)
    kachel = s - 2 * rand
    breite = max(2, runde(0.14 * kachel))
    luecke = max(2, runde(0.085 * kachel))
    links = rand + (kachel - 3 * breite - 2 * luecke) // 2
    hoehen = [runde(0.39 * kachel), runde(0.56 * kachel), runde(0.24 * kachel)]
    unten = rand + (kachel + hoehen[1]) // 2
    return {
        'rand': rand,
        'kachel': kachel,
        'radius': kachel * 0.22,
        'breite': breite,
        'luecke': luecke,
        'links': links,
        'hoehen': hoehen,  # mittel, hoch, niedrig
        'unten': unten,
        # Schmale Balken bleiben eckig, sonst verschwimmen sie.
        'balkenradius': runde(0.035 * kachel) if breite >= 4 else 0,
    }


def zeichne(s):
    """Das Symbol mit der Kantenlänge s als Bild mit durchsichtigem Grund."""
    m = masse(s)
    f = FEINHEIT
    bild = Image.new('RGBA', (s * f, s * f), (0, 0, 0, 0))
    stift = ImageDraw.Draw(bild)
    a, b = m['rand'] * f, (m['rand'] + m['kachel']) * f - 1
    stift.rounded_rectangle([a, a, b, b], radius=m['radius'] * f, fill=KACHEL)
    for i, hoehe in enumerate(m['hoehen']):
        x = m['links'] + i * (m['breite'] + m['luecke'])
        feld = [x * f, (m['unten'] - hoehe) * f, (x + m['breite']) * f - 1, m['unten'] * f - 1]
        if m['balkenradius']:
            stift.rounded_rectangle(
                feld,
                radius=m['balkenradius'] * f,
                fill=BALKEN,
                corners=(True, True, False, False),
            )
        else:
            stift.rectangle(feld, fill=BALKEN)
    return bild.reduce(f)


def eintrag(bild):
    """Die Bilddaten eines ICO-Eintrags: 256 Pixel als PNG, kleinere als Bitmap."""
    puffer = io.BytesIO()
    if bild.width >= 256:
        bild.save(puffer, format='PNG', optimize=True)
        return puffer.getvalue()
    bild.save(puffer, format='ICO', sizes=[bild.size], bitmap_format='bmp')
    daten = puffer.getvalue()
    laenge, ab = struct.unpack_from('<II', daten, 6 + 8)
    return daten[ab:ab + laenge]


def schreibe_ico(pfad, bilder):
    eintraege = [(bild.width, eintrag(bild)) for bild in bilder]
    kopf = struct.pack('<HHH', 0, 1, len(eintraege))
    ab = len(kopf) + 16 * len(eintraege)
    verzeichnis = b''
    for s, daten in eintraege:
        kante = s if s < 256 else 0  # 0 steht im Verzeichnis für 256
        verzeichnis += struct.pack('<BBBBHHII', kante, kante, 0, 0, 1, 32, len(daten), ab)
        ab += len(daten)
    pfad.write_bytes(kopf + verzeichnis + b''.join(daten for _, daten in eintraege))


def main():
    bilder = [zeichne(s) for s in GROESSEN]
    ico = WURZEL / 'windows' / 'runner' / 'resources' / 'app_icon.ico'
    schreibe_ico(ico, bilder)
    png = WURZEL / 'assets' / 'symbol.png'
    bilder[-1].save(png, format='PNG', optimize=True)
    for pfad in (ico, png):
        print(f'{pfad.relative_to(WURZEL)}: {pfad.stat().st_size} Bytes')


if __name__ == '__main__':
    main()
