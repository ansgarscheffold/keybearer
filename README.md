<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="Keybearer icon">
</p>

<h1 align="center">Keybearer</h1>

<p align="center">
  <b><i>One vault to hold them all.</i></b><br>
  Bearer of your API keys and server credentials.<br>
  A small, native macOS vault: encrypted on your Mac, searchable from the menu bar, <b>100% offline</b>.
</p>

<p align="center">
  <a href="https://keybearer.ansgarscheffold.com"><img src="https://img.shields.io/badge/Website-keybearer.ansgarscheffold.com-111?style=flat" alt="Website"></a>
  <a href="https://github.com/ansgarscheffold/keybearer/releases/latest"><img src="https://img.shields.io/github/v/release/ansgarscheffold/keybearer?style=flat&label=Download" alt="Download"></a>
  <img src="https://img.shields.io/badge/100%25-offline-14b8a6?style=flat" alt="100% offline">
  <img src="https://img.shields.io/badge/macOS-15%2B-blue?style=flat" alt="macOS 15+">
  <img src="https://img.shields.io/badge/license-MIT-green?style=flat" alt="MIT">
  <a href="https://buymeacoffee.com/ansgarscheffold"><img src="https://img.shields.io/badge/Buy%20me%20a%20coffee-☕-FFDD00?style=flat" alt="Buy me a coffee"></a>
</p>

<p align="center">
  <img src="docs/keybearer-1.webp" width="820" alt="Keybearer main window">
</p>

---

Opening a password manager, searching for the provider and copying the key – for every single key, many times a day. **Keybearer turns that into a single keystroke.** Like every API request carries `Authorization: Bearer …`, Keybearer carries your keys – safely, until the moment you need them. Type a few letters in the menu bar, press <kbd>↩</kbd>, and the secret is on your clipboard (and cleared again a few seconds later).

## Features

- **100% offline** – no account, no cloud, no sync, no telemetry. Keybearer works without any network connection; your secrets never leave your Mac.
- **Menu bar search** – a native macOS menu. Type, <kbd>↩</kbd> copies. Hold <kbd>⌥</kbd> to copy `export VAR=…` or the SSH command, <kbd>⌘</kbd> to open the docs.
- **Paste instead of typing** – press <kbd>⌘V</kbd> with a key on the clipboard. Keybearer detects the service, logo, live/test environment and variable name.
- **200+ services built in** – Anthropic, OpenAI, Stripe, GitHub, Cloudflare, Hugging Face, Groq, Mollie, Brevo, Firecrawl and many more, with docs and “manage keys” links. All logos ship with the app.
- **Servers, too** – paste `ssh root@host -p 22` and host, user and port are split up.
- **Import from `.env` files** – pick a file, a project folder or scan your home folder. Every file and every variable is listed with the detected service; you choose what to keep and can rename it first. Runs fully offline and never changes your files.
- **Export to `.env`** – tick the keys a project needs and copy them as `.env` lines or save the file.
- **Expiry dates** – give a token an expiry date and Keybearer warns you 14 days ahead, in the list and in the menu bar.
- **Encrypted backups** – save a copy of the vault, merge it into another one or use it to move to a new Mac.
- **Terminal-ready** – copy any key as `export OPENAI_API_KEY=…` (safely quoted) or open an SSH connection with one click.
- **Touch ID**, auto-lock, clipboard clearing, German & English, import from [Hatch](https://hatch.ansgarscheffold.com).
- **Native and tiny** – SwiftUI + AppKit, no Electron, no third-party dependencies.

<p align="center">
  <img src="docs/keybearer-2.webp" width="560" alt="Paste a key – Keybearer detects the service">
  &nbsp;
  <img src="docs/keybearer-3.webp" width="200" alt="Menu bar search">
</p>

## Security

| | |
|---|---|
| **Network** | **100% offline.** Keybearer makes no network requests. The only exception is an opt-in setting (off by default) that fetches missing logos from the service’s own website – never with your keys. |
| **Storage** | One file: `~/Library/Application Support/Keybearer/vault.keybearer` (mode `0600`), plus a `.bak` of the previous version, which takes over automatically if the file is ever damaged. |
| **Encryption** | AES-256-GCM over the whole vault. The file header is authenticated, so tampering is detected. |
| **Master key** | PBKDF2-HMAC-SHA256, 1,000,000 rounds, random 16-byte salt. The master password itself is never stored. |
| **Database** | SQLite lives only in memory (`sqlite3_deserialize` / `sqlite3_serialize`). There is no plain text on disk. |
| **Touch ID** | Optional. The derived key is kept in the macOS keychain and released only after Touch ID / Apple Watch. |
| **Hygiene** | Auto-lock on idle, sleep and screen lock. Copied secrets are marked as concealed, kept off Universal Clipboard and cleared from the clipboard, also on quit. |

If you forget your master password, the vault cannot be recovered. That is the point.

## Install

Download the latest `Keybearer-x.y.zip` from [Releases](https://github.com/ansgarscheffold/keybearer/releases/latest) or the [website](https://keybearer.ansgarscheffold.com), unzip and move `Keybearer.app` to *Applications*.

> Keybearer is not notarized yet. On first launch macOS will refuse to open it – go to **System Settings → Privacy & Security** and click **Open Anyway**.

## Build from source

No Xcode needed – only the Command Line Tools (`xcode-select --install`), macOS 15+.

```bash
./build.sh            # → build/Keybearer.app
./build.sh install    # also copies it to /Applications
./build.sh test       # runs the unit tests
```

The service catalog lives in [`Scripts/services.txt`](Scripts/services.txt). After editing it, regenerate the Swift data file (and download logos) with:

```bash
python3 Scripts/gen_catalog.py path/to/simple-icons.json --download
```

## Keyboard shortcuts

| Shortcut | Action |
|---|---|
| <kbd>⌘N</kbd> / <kbd>⇧⌘N</kbd> | New API key (paste-first) / new server |
| <kbd>⇧⌘C</kbd> | Copy the selected entry’s secret |
| <kbd>⌘E</kbd> | Edit |
| <kbd>⌘F</kbd> | Search |
| <kbd>⇧⌘T</kbd> | Open an SSH connection to the selected server |
| <kbd>⇧⌘I</kbd> / <kbd>⇧⌘E</kbd> | Import / export `.env` |
| <kbd>⌘L</kbd> | Lock |

## Deutsch

Keybearer ist ein kleiner, nativer macOS-Tresor für API-Keys und Server-Zugänge: **100 % offline**, verschlüsselt auf deinem Mac (AES-256-GCM, PBKDF2 mit 1 Mio. Runden), durchsuchbar über die Menüleiste – kein Konto, keine Cloud, kein Tracking. Die App ist komplett auf Deutsch und Englisch verfügbar, umschaltbar in den Einstellungen.

## Support

Keybearer is free and will stay free. If it saves you time, a coffee is much appreciated:

<a href="https://buymeacoffee.com/ansgarscheffold"><img src="https://img.shields.io/badge/Buy%20me%20a%20coffee-☕-FFDD00?style=for-the-badge" alt="Buy me a coffee"></a>

## Credits & license

- Service logos: [Simple Icons](https://simpleicons.org) (CC0 1.0). All brand names and logos are trademarks of their respective owners.
- Made by Dr. med. Ansgar Scheffold · [Scheffold Digital Systems](https://www.ansgarscheffold.com)
- Released under the [MIT License](LICENSE).
