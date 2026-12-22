#!/usr/bin/env python3
"""Bundles favicons for services without a Simple Icons logo into Resources/ServiceFavicons/<id>.png.
Fetched directly from each service's own domain (apple-touch-icon / <link rel=icon> / favicon.ico),
normalised to a square PNG (128 px, or 64 px for small sources) with sips; SVG icons need rsvg-convert.
Usage: python3 Scripts/fetch_favicons.py [--force] [id …]
"""
import os, re, shutil, subprocess, sys, tempfile, urllib.request, urllib.parse
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "Resources/ServiceFavicons")
ICONS = os.path.join(ROOT, "Resources/ServiceIcons")
LOGOS = os.path.join(ROOT, "Resources/ServiceLogos")
UA = {"User-Agent": "Mozilla/5.0 (Macintosh) Keybearer-build"}
# Services whose homepage has no usable icon: another official source (docs, the company's GitHub organisation).
ICON_URLS = {
    "bitvavo": "https://github.com/bitvavo.png?size=128",
    "gematik": "https://github.com/gematik.png?size=128",
    "inngest": "https://github.com/inngest.png?size=128",
    "leonardo": "https://docs.leonardo.ai/favicon.ico",
    "maxmind": "https://github.com/maxmind.png?size=128",
    "openweather": "https://github.com/openweathermap.png?size=128",
    "oracle": "https://github.com/oracle.png?size=128",
    "paystack": "https://github.com/PaystackHQ.png?size=128",
    "pipedrive": "https://github.com/pipedrive.png?size=128",
    "stytch": "https://github.com/stytchauth.png?size=128",
    "telnyx": "https://github.com/team-telnyx.png?size=128",
}
# Drop symbol cropped by hand from the official logo; the site's favicon is unreadable at this size.
MANUAL = {"weatherapi"}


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
            # Attribute values may be unquoted in minified HTML.
            rel = re.search(r'\brel=["\']?([^"\'>]+)', tag, re.I)
            href = re.search(r'\bhref=(?:["\']([^"\']+)|([^\s"\'>]+))', tag, re.I)
            if rel and href and "icon" in rel.group(1).lower() and "mask" not in rel.group(1).lower():
                size = re.search(r'sizes=["\'](\d+)', tag, re.I)
                prio = 0 if "apple" in rel.group(1).lower() else 1
                urls.append((prio, -(int(size.group(1)) if size else 0), urllib.parse.urljoin(final, href.group(1) or href.group(2))))
        urls.sort()
        urls = [u[2] for u in urls]
    except Exception:
        pass
    return urls + [base + p for p in ("/apple-touch-icon.png", "/favicon.png", "/favicon.ico")]


def convert(data, dest):
    with tempfile.TemporaryDirectory() as d:
        src = os.path.join(d, "in")
        open(src, "wb").write(data)
        if b"<svg" in data[:2000]:
            if not shutil.which("rsvg-convert"):
                return False
            svg, src = src, os.path.join(d, "svg.png")
            subprocess.run(["rsvg-convert", "-w", "128", "-h", "128", "-a", svg, "-o", src], capture_output=True)
        # sips can't take size < 16 sensibly; require real image
        r = subprocess.run(["sips", "-g", "pixelWidth", src], capture_output=True, text=True)
        m = re.search(r"pixelWidth: (\d+)", r.stdout)
        if not m or int(m.group(1)) < 16:
            return False
        tmp = os.path.join(d, "out.png")
        size = "128" if int(m.group(1)) >= 128 else "64"
        r = subprocess.run(["sips", "-s", "format", "png", "-z", size, size, src, "--out", tmp], capture_output=True)
        if r.returncode != 0 or not os.path.exists(tmp):
            return False
        os.replace(tmp, dest) if os.stat(tmp).st_dev == os.stat(os.path.dirname(dest)).st_dev else open(dest, "wb").write(open(tmp, "rb").read())
        return True


def fetch(job):
    sid, domain = job
    for url in [ICON_URLS[sid]] if sid in ICON_URLS else candidates(domain)[:6]:
        try:
            if convert(get(url)[0], os.path.join(OUT, sid + ".png")):
                return sid, True
        except Exception:
            continue
    return sid, False


def main():
    force = "--force" in sys.argv
    only = {a for a in sys.argv[1:] if not a.startswith("-")}
    os.makedirs(OUT, exist_ok=True)
    have = {f.rsplit(".", 1)[0] for f in os.listdir(ICONS)}
    logos = {f.rsplit(".", 1)[0] for f in os.listdir(LOGOS)}
    jobs = []
    for line in open(os.path.join(ROOT, "Scripts/services.txt"), encoding="utf-8"):
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        p = line.split("|")
        sid, slug, domain = p[0], p[2], p[3]
        if only and sid not in only:
            continue
        if slug in have or (slug == "?" and sid in have) or sid in logos or sid in MANUAL:
            continue
        if force or not os.path.exists(os.path.join(OUT, sid + ".png")):
            jobs.append((sid, domain))
    with ThreadPoolExecutor(12) as pool:
        results = list(pool.map(fetch, jobs))
    bad = [sid for sid, ok in results if not ok]
    print(f"{len(results) - len(bad)} favicons fetched; missing: {', '.join(bad) or '-'}")


main()
