#!/usr/bin/env python3
"""Erzeugt das App-Symbol (1024×1024 PNG): aufgefächerte Seiten, die wie Blätter aussehen.
Aufruf: python3 werkzeuge/app-symbol.py  (braucht Pillow)"""
import math
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

G = 1024
S = 4  # Überabtastung für glatte Kanten
N = G * S
ZIEL = Path(__file__).resolve().parent.parent / "Blaetterwerk/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png"

def verlauf(oben, unten):
    bild = Image.new("RGB", (N, N))
    d = ImageDraw.Draw(bild)
    for y in range(N):
        t = y / (N - 1)
        d.line([(0, y), (N, y)], fill=tuple(int(oben[i] + (unten[i] - oben[i]) * t) for i in range(3)))
    return bild

def blatt(laenge, breite):
    """Blattform (Spitzbogen) als Punktliste, Stiel unten bei (0,0), Spitze bei (0,-laenge)."""
    pkt = []
    for i in range(0, 181):
        t = i / 180
        y = -laenge * t
        x = breite * math.sin(math.pi * t) ** 0.8 * (1 - 0.25 * t)
        pkt.append((x, y))
    return pkt + [(-x, y) for x, y in reversed(pkt)]

def drehe(pkt, winkel, ursprung):
    w = math.radians(winkel)
    ox, oy = ursprung
    return [(ox + x * math.cos(w) - y * math.sin(w), oy + x * math.sin(w) + y * math.cos(w)) for x, y in pkt]

bild = verlauf((22, 78, 70), (10, 34, 40)).convert("RGBA")
ursprung = (N * 0.5, N * 0.76)
farben = [(233, 196, 106), (244, 162, 97), (250, 244, 228), (168, 218, 181), (233, 196, 106)]
winkel = [-50, -25, 0, 25, 50]
form = blatt(N * 0.50, N * 0.12)

schatten = Image.new("RGBA", (N, N), (0, 0, 0, 0))
ds = ImageDraw.Draw(schatten)
for w in winkel:
    ds.polygon(drehe(form, w, (ursprung[0], ursprung[1] + N * 0.012)), fill=(0, 0, 0, 90))
bild = Image.alpha_composite(bild, schatten.filter(ImageFilter.GaussianBlur(N * 0.012)))

d = ImageDraw.Draw(bild)
reihenfolge = [0, 4, 1, 3, 2]  # Mitte zuletzt, liegt oben
for i in reihenfolge:
    p = drehe(form, winkel[i], ursprung)
    d.polygon(p, fill=farben[i] + (255,))
    # Mittelrippe wie Buchseiten-Falz
    spitze = drehe([(0, -N * 0.42)], winkel[i], ursprung)[0]
    rippe = tuple(int(c * 0.82) for c in farben[i]) + (255,)
    d.line([ursprung, spitze], fill=rippe, width=int(N * 0.005))
d.ellipse([ursprung[0] - N * 0.03, ursprung[1] - N * 0.03, ursprung[0] + N * 0.03, ursprung[1] + N * 0.03], fill=(250, 244, 228, 255))

ZIEL.parent.mkdir(parents=True, exist_ok=True)
bild.convert("RGB").resize((G, G), Image.LANCZOS).save(ZIEL)
print("geschrieben:", ZIEL)
