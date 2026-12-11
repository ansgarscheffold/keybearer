#!/usr/bin/env python3
"""Bundles favicons for services without a Simple Icons logo into Resources/ServiceFavicons/<id>.png.
Fetched directly from each service's own domain (apple-touch-icon / <link rel=icon> / favicon.ico),
normalised to 64 px PNG with sips. Usage: python3 Scripts/fetch_favicons.py [--force]
"""
import os, re, subprocess, sys, tempfile, urllib.request, urllib.parse

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "Resources/ServiceFavicons")
ICONS = os.path.join(ROOT, "Resources/ServiceIcons")
UA = {"User-Agent": "Mozilla/5.0 (Macintosh) Keybearer-build"}


def get(url, limit=3_000_000):
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=10) as r:
        return r.read(limit), r.geturl()


def candidates(domain):
    base = f"https://{domain}"
    urls = []
    try:
        html, final = get(base + "/", 600_000)
        text = html.decode("utf-8", "ignore")
        for tag in re.findall(r"<link[^>]+>", text, re.I):
            rel = re.search(r'rel=["\']([^"\']+)', tag, re.I)
            href = re.search(r'href=["\']([^"\']+)', tag, re.I)
            if rel and href and "icon" in rel.group(1).lower() and "mask" not in rel.group(1).lower():
                size = re.search(r'sizes=["\'](\d+)', tag, re.I)
                prio = 0 if "apple" in rel.group(1).lower() else 1
                urls.append((prio, -(int(size.group(1)) if size else 0), urllib.parse.urljoin(final, href.group(1))))
        urls.sort()
        urls = [u[2] for u in urls]
    except Exception:
        pass
    return urls + [base + p for p in ("/apple-touch-icon.png", "/favicon.png", "/favicon.ico")]


def convert(data, dest):
    with tempfile.TemporaryDirectory() as d:
        src = os.path.join(d, "in")
        open(src, "wb").write(data)
        # sips can't take size < 16 sensibly; require real image
        r = subprocess.run(["sips", "-g", "pixelWidth", src], capture_output=True, text=True)
        m = re.search(r"pixelWidth: (\d+)", r.stdout)
        if not m or int(m.group(1)) < 16:
            return False
        tmp = os.path.join(d, "out.png")
        r = subprocess.run(["sips", "-s", "format", "png", "-z", "64", "64", src, "--out", tmp], capture_output=True)
        if r.returncode != 0 or not os.path.exists(tmp):
            return False
        os.replace(tmp, dest) if os.stat(tmp).st_dev == os.stat(os.path.dirname(dest)).st_dev else open(dest, "wb").write(open(tmp, "rb").read())
        return True


def main():
    force = "--force" in sys.argv
    os.makedirs(OUT, exist_ok=True)
    have = {f.rsplit(".", 1)[0] for f in os.listdir(ICONS)}
    ok, bad = 0, []
    for line in open(os.path.join(ROOT, "Scripts/services.txt"), encoding="utf-8"):
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        p = line.split("|")
        sid, slug, domain = p[0], p[2], p[3]
        if slug not in ("?", "-") and slug in have:
            continue
        if slug == "?" and sid in have:
            continue
        dest = os.path.join(OUT, sid + ".png")
        if os.path.exists(dest) and not force:
            ok += 1
            continue
        done = False
        for url in candidates(domain)[:6]:
            try:
                data, _ = get(url)
                if convert(data, dest):
                    done = True
                    break
            except Exception:
                continue
        if done:
            ok += 1
        else:
            bad.append(sid)
    print(f"{ok} favicons bundled; missing: {', '.join(bad) or '-'}")


main()
