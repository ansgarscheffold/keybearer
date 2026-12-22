#!/usr/bin/env python3
"""Fetches full-colour vector logos (SVG) for services without a Simple Icons logo into
Resources/ServiceLogos/<id>.svg. Sources: gilbarbara/logos (CC0) and devicon (MIT) via api.iconify.design,
LobeHub Icons (MIT) via jsdelivr for AI services. Existing files are kept.
Usage: python3 Scripts/fetch_logos.py [--force]
"""
import json, os, re, sys, urllib.request
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "Resources/ServiceLogos")
ICONS = os.path.join(ROOT, "Resources/ServiceIcons")
API = "https://api.iconify.design"
LOBE = "https://cdn.jsdelivr.net/npm/@lobehub/icons-static-svg@1.107.0/icons"
UA = {"User-Agent": "Keybearer-build"}
# Checked by hand: service id → LobeHub icon.
LOBE_ICONS = {
    "ai21": "ai21", "sambanova": "sambanova-color", "deepinfra": "deepinfra-color", "novita": "novita-color",
    "hyperbolic": "hyperbolic-color", "nebius": "nebius", "baseten": "baseten", "siliconflow": "siliconcloud-color",
    "lambdalabs": "lambda", "venice": "venice-color", "bfl": "bfl", "ideogram": "ideogram", "recraft": "recraft",
    "luma": "luma-color", "kling": "kling-color", "llamacloud": "llamaindex-color", "unstructured": "unstructured-color",
    "meshy": "meshy-color", "tripo": "tripo-color", "browserless": "browserless", "ibmcloud": "ibm",
}
# Name clashes (Polygon.io vs. Polygon chain, Kraken exchange vs. another "kraken") and pure wordmarks,
# which are unreadable on a small tile. These get a favicon instead.
SKIP = {"polygon", "kraken", "oracle", "pipedrive", "stytch", "telnyx"}


def get(url):
    with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=15) as r:
        return r.read()


def fix_size(svg: bytes) -> bytes:
    """NSImage can't parse `em` sizes: use the viewBox size in px instead."""
    t = svg.decode("utf-8")
    m = re.search(r'viewBox="[\d.\-]+ [\d.\-]+ ([\d.]+) ([\d.]+)"', t)
    if m:
        head = re.match(r"<svg[^>]*>", t).group(0)
        new = re.sub(r'\s(width|height|style)="[^"]*"', "", head)
        new = new.replace("<svg", f'<svg width="{m.group(1)}" height="{m.group(2)}"', 1)
        t = t.replace(head, new, 1)
    return t.encode("utf-8")


def norm(s):
    return re.sub(r"[^a-z0-9]", "", s.lower())


def names(prefix):
    d = json.loads(get(f"{API}/collection?prefix={prefix}"))
    out = set(d.get("uncategorized", []))
    for v in d.get("categories", {}).values():
        out.update(v)
    return out


def find(row, sets):
    """Name match in the iconify sets → (prefix, icon) or None."""
    sid, name, slug, domain = row
    keys = []
    for c in (sid, name.split("(")[0], name, domain.split(".")[0], slug):
        n = norm(c)
        if n and n not in keys:
            keys.append(n)
    for prefix in ("logos", "devicon"):
        by_norm = {}
        for n in sorted(sets[prefix], key=len):
            by_norm.setdefault(norm(n), n)
        for k in keys:
            # prefer square glyph variants
            for cand in (k + "icon", k):
                if cand in by_norm and "wordmark" not in by_norm[cand]:
                    return prefix, by_norm[cand]
    return None


def main():
    os.makedirs(OUT, exist_ok=True)
    force = "--force" in sys.argv
    sets = {p: names(p) for p in ("logos", "devicon")}
    slugs = {f[:-4] for f in os.listdir(ICONS)}
    jobs, missing = {}, []
    for line in open(os.path.join(ROOT, "Scripts/services.txt"), encoding="utf-8"):
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        p = line.split("|")
        sid, slug = p[0], p[2]
        if sid in SKIP or slug in slugs or (slug == "?" and sid in slugs):
            continue
        if os.path.exists(os.path.join(OUT, sid + ".svg")) and not force:
            continue
        if sid in LOBE_ICONS:
            jobs[sid] = f"{LOBE}/{LOBE_ICONS[sid]}.svg"
        elif hit := find(p[:4], sets):
            jobs[sid] = f"{API}/{hit[0]}/{hit[1]}.svg"
        else:
            missing.append(sid)

    def load(job):
        try:
            return job[0], fix_size(get(job[1]))
        except Exception:
            return job[0], None

    with ThreadPoolExecutor(8) as pool:
        for sid, svg in pool.map(load, jobs.items()):
            if svg is None:
                missing.append(sid)
                continue
            with open(os.path.join(OUT, sid + ".svg"), "wb") as f:
                f.write(svg)
            print(f"{sid} = {jobs[sid]}")
    print(len(missing), "without:", ", ".join(missing))


main()
