#!/usr/bin/env python3
"""Fetches full-colour vector logos (SVG) for services without a Simple Icons logo into
Resources/ServiceLogos/<id>.svg. Sources via api.iconify.design: gilbarbara/logos (CC0), devicon (MIT).
Usage: python3 Scripts/fetch_logos.py
"""
import json, os, re, urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "Resources/ServiceLogos")
ICONS = os.path.join(ROOT, "Resources/ServiceIcons")
API = "https://api.iconify.design"
UA = {"User-Agent": "Keybearer-build"}
SKIP = {"polygon", "kraken"}  # name clashes: Polygon.io vs. Polygon chain; Kraken exchange vs. other "kraken" project


def get(url):
    with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=15) as r:
        return r.read()


def fix_size(svg: bytes) -> bytes:
    """NSImage can't parse `em` sizes: use the viewBox size in px instead."""
    t = svg.decode("utf-8")
    m = re.search(r'viewBox="[\d.\-]+ [\d.\-]+ ([\d.]+) ([\d.]+)"', t)
    if m:
        t = re.sub(r'(<svg[^>]*?) width="[^"]*" height="[^"]*"', rf'\1 width="{m.group(1)}" height="{m.group(2)}"', t, count=1)
    return t.encode("utf-8")


def norm(s):
    return re.sub(r"[^a-z0-9]", "", s.lower())


def names(prefix):
    d = json.loads(get(f"{API}/collection?prefix={prefix}"))
    out = set(d.get("uncategorized", []))
    for v in d.get("categories", {}).values():
        out.update(v)
    return out


def main():
    os.makedirs(OUT, exist_ok=True)
    sets = {p: names(p) for p in ("logos", "devicon")}
    slugs = {f[:-4] for f in os.listdir(ICONS)}
    found, missing = [], []
    for line in open(os.path.join(ROOT, "Scripts/services.txt"), encoding="utf-8"):
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        p = line.split("|")
        sid, name, slug, domain = p[0], p[1], p[2], p[3]
        if sid in SKIP:
            continue
        if slug in slugs or (slug == "?" and sid in slugs):
            continue
        keys = []
        for c in (sid, name.split("(")[0], name, domain.split(".")[0], slug):
            n = norm(c)
            if n and n not in keys and n != "-" and n != "":
                keys.append(n)
        hit = None
        for prefix in ("logos", "devicon"):
            by_norm = {}
            for n in sorted(sets[prefix], key=len):
                by_norm.setdefault(norm(n), n)
            for k in keys:
                # prefer square glyph variants
                for cand in (k + "icon", k):
                    if cand in by_norm and "wordmark" not in by_norm[cand]:
                        hit = (prefix, by_norm[cand]); break
                if hit: break
            if hit: break
        if not hit:
            missing.append(sid); continue
        try:
            svg = get(f"{API}/{hit[0]}/{hit[1]}.svg")
            open(os.path.join(OUT, sid + ".svg"), "wb").write(fix_size(svg))
            found.append(f"{sid}={hit[0]}:{hit[1]}")
        except Exception:
            missing.append(sid)
    print(len(found), "logos:", ", ".join(found))
    print(len(missing), "without:", ", ".join(missing))


main()
