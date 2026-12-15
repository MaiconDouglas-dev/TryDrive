"""Seleciona locais com endereço no OSM (referência independente para o benchmark de geocodificação).
Uso: python3 -I osm_reference.py <entrada.geojsonseq> <saida.tsv> [public|commerce]
- public (padrão): escolas, saúde, órgãos públicos… (amostra usada na calibração do ciclo 2.4)
- commerce: estabelecimentos comerciais (lojas, farmácias, bancos…) — amostra NOVA, nunca usada para calibrar (2.5.6)"""
import json, sys, unicodedata, re

PUBLIC_AMENITY = {"school", "kindergarten", "college", "university", "hospital", "clinic", "police", "fire_station",
                  "library", "townhall", "community_centre", "courthouse", "post_office", "social_facility",
                  "marketplace", "bus_station", "arts_centre", "theatre", "public_building", "prison"}

def fold(s):
    s = unicodedata.normalize("NFD", s or "")
    s = "".join(c for c in s if not unicodedata.combining(c))
    return re.sub(r"[^A-Z0-9]+", " ", s.upper()).strip()

def centroid(geom):
    if geom["type"] == "Point":
        return geom["coordinates"]
    ring = geom["coordinates"][0] if geom["type"] == "Polygon" else geom["coordinates"][0][0]
    xs = [p[0] for p in ring[:-1]] or [ring[0][0]]
    ys = [p[1] for p in ring[:-1]] or [ring[0][1]]
    return [sum(xs) / len(xs), sum(ys) / len(ys)]

COMMERCE_AMENITY = {"pharmacy", "bank", "restaurant", "cafe", "fast_food", "fuel", "bar", "dentist", "veterinary"}

src, dst = sys.argv[1], sys.argv[2]
mode = sys.argv[3] if len(sys.argv) > 3 else "public"
kept = 0
with open(src, encoding="utf-8") as f, open(dst, "w", encoding="utf-8") as out:
    out.write("kind\tstreet\tnumber\tpostcode\tcity\tlat\tlon\n")
    for line in f:
        line = line.lstrip("\x1e").strip()
        if not line:
            continue
        feat = json.loads(line)
        p = feat.get("properties", {})
        kind = None
        if mode == "commerce":
            if p.get("shop"):
                kind = "shop=" + p["shop"]
            elif p.get("amenity") in COMMERCE_AMENITY:
                kind = "amenity=" + p["amenity"]
        elif p.get("amenity") in PUBLIC_AMENITY:
            kind = "amenity=" + p["amenity"]
        elif p.get("office") == "government":
            kind = "office=government"
        elif p.get("building") in {"public", "school", "hospital", "government"}:
            kind = "building=" + p["building"]
        if not kind:
            continue
        street, number = p.get("addr:street"), p.get("addr:housenumber")
        if not street or not number or not re.match(r"^\d+", number.strip()):
            continue
        city = fold(p.get("addr:city", ""))
        if city not in {"SAO PAULO", "CAMPINAS"}:
            continue
        lon, lat = centroid(feat["geometry"])
        clean = lambda s: (s or "").replace("\t", " ").strip()
        out.write("\t".join([kind, clean(street), clean(number), clean(p.get("addr:postcode")), city.title(),
                             f"{lat:.6f}", f"{lon:.6f}"]) + "\n")
        kept += 1
print("locais (" + mode + ") com endereço e cidade na cobertura:", kept)
