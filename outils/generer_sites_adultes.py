#!/usr/bin/env python3
"""Régénère app/src/main/assets/sites_adultes.bin.

Source : StevenBlack/hosts, extension « porn » (licence MIT).
    curl -sSLo hosts.txt https://raw.githubusercontent.com/StevenBlack/hosts/master/alternates/porn-only/hosts
    python3 outils/generer_sites_adultes.py hosts.txt

Le fichier ne contient pas les noms des sites, seulement leurs empreintes
FNV-1a 64 bits triées (entiers signés, gros-boutistes), lues par Sites.kt.
"""
import re, struct, sys

# Faux positifs repérés dans la source.
EXCLUS = {"btc.com", "live.tv", "afrobarometro.org"}
SORTIE = "app/src/main/assets/sites_adultes.bin"

def empreinte(h):
    x = 0xcbf29ce484222325
    for o in h.encode("ascii"):
        x = ((x ^ o) * 0x100000001b3) & 0xffffffffffffffff
    return x - (1 << 64) if x >> 63 else x

domaines = set()
for ligne in open(sys.argv[1], encoding="utf-8", errors="ignore"):
    p = ligne.split("#")[0].split()
    if len(p) != 2 or p[0] != "0.0.0.0":
        continue
    h = p[1].lower().strip(".")
    if h.startswith("www.") and h.count(".") > 1:
        h = h[4:]
    if re.fullmatch(r"[a-z0-9_.-]+\.[a-z0-9-]+", h) and not re.fullmatch(r"[\d.]+", h):
        domaines.add(h)
domaines = {h for h in domaines
            if not re.search(r"(^|[.-])pornic", h) and h not in EXCLUS}
# Un sous-domaine est inutile si son domaine parent est déjà dans la liste.
domaines = {h for h in domaines
            if not any(".".join(h.split(".")[i:]) in domaines for i in range(1, h.count(".")))}
valeurs = sorted({empreinte(h) for h in domaines})
open(SORTIE, "wb").write(struct.pack(">%dq" % len(valeurs), *valeurs))
print(len(valeurs), "sites")
