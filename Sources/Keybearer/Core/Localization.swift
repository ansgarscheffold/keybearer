import Foundation
import Observation

enum AppLanguage: String, CaseIterable, Identifiable {
    case system, de, en
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: t("Systemsprache")
        case .de: "Deutsch"
        case .en: "English"
        }
    }
}

/// Tiny runtime-switchable localisation. German is the source language;
/// `t()` returns the English text when English is active. Views re-render
/// automatically because `language` is observed.
@Observable
final class Loc {
    static let shared = Loc()

    var language: AppLanguage = AppLanguage(rawValue: ProcessInfo.processInfo.environment["KEYBEARER_LANG"] ?? UserDefaults.standard.string(forKey: "language") ?? "") ?? .system {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: "language") }
    }

    var isEnglish: Bool {
        switch language {
        case .de: false
        case .en: true
        case .system: !(Locale.preferredLanguages.first ?? "en").hasPrefix("de")
        }
    }

    var locale: Locale { Locale(identifier: isEnglish ? "en_US" : "de_DE") }

    static let english: [String: String] = [
        // General
        "Abbrechen": "Cancel", "Alle": "All", "Allgemein": "General", "Anzeigen": "Show", "Verbergen": "Hide",
        "Bearbeiten": "Edit", "Bearbeiten …": "Edit …", "Beenden": "Quit", "Kopieren": "Copy", "Kopiert": "Copied",
        "Löschen": "Delete", "Löschen …": "Delete …", "Neu": "New", "Nie": "Never", "Sichern": "Save",
        "Sperren": "Lock", "Suchen": "Search", "Weiter": "Continue", "Zurück": "Back", "Ändern": "Change",
        "Sprache": "Language", "Systemsprache": "System language", "Version": "Version", "Tresor": "Vault",
        "Terminal": "Terminal", "Favorit": "Favorite", "Favoriten": "Favorites",

        // Kinds & fields
        "API-Key": "API Key", "API-Keys": "API Keys", "Server": "Server", "Login": "Login", "Logins": "Logins",
        "Dienst / App": "Service / App", "Beschreibung": "Description", "Website / Dienst": "Website / Service",
        "z. B. OpenAI, Stripe, Mapbox": "e.g. OpenAI, Stripe, Mapbox",
        "z. B. Hetzner VPS, Produktion": "e.g. Hetzner VPS, production",
        "z. B. github.com": "e.g. github.com", "z. B. OpenAI – Privat": "e.g. OpenAI – Personal",
        "z. B. Webserver": "e.g. Web server", "z. B. GitHub": "e.g. GitHub",
        "Host": "Host", "Port": "Port", "Benutzer": "User", "Passwort": "Password",
        "Secret": "Secret", "Feld": "Field", "SSH-Befehl": "SSH command",

        // Errors
        "Falsches Passwort.": "Wrong password.",
        "Die Tresor-Datei ist beschädigt oder unbekannt.": "The vault file is damaged or unknown.",
        "Schlüssel konnte nicht abgeleitet werden.": "Could not derive the key.",
        "Datenbankfehler: %@": "Database error: %@",
        "Schlüsselbund-Fehler (%@).": "Keychain error (%@).",
        "Der Tresor ist gesperrt.": "The vault is locked.",
        "Touch-ID-Schlüssel nicht gefunden – bitte mit Passwort entsperren.": "Touch ID key not found – please unlock with your password.",
        "Gespeicherter Schlüssel passt nicht mehr – bitte mit Passwort entsperren.": "Stored key no longer matches – please unlock with your password.",

        // Touch ID prompts (macOS shows "Keybearer wants to …")
        "den Tresor zu entsperren": "unlock the vault",
        "Touch ID für Keybearer zu aktivieren": "enable Touch ID for Keybearer",

        // Clipboard / toast
        "%@ kopiert": "%@ copied", " – wird nach %d s gelöscht": " – cleared in %d s",
        "%@ kopieren": "Copy %@", "Master-Passwort geändert": "Master password changed",

        // Onboarding
        "Willkommen bei Keybearer": "Welcome to Keybearer",
        "Deine API-Keys und Server-Zugänge – verschlüsselt auf deinem Mac und in Sekunden griffbereit.":
            "Your API keys and server credentials – encrypted on your Mac and ready in seconds.",
        "AES-256 verschlüsselt": "AES-256 encrypted",
        "Eine verschlüsselte SQLite-Datenbank – nur lokal, keine Cloud.": "An encrypted SQLite database – local only, no cloud.",
        "Touch ID": "Touch ID",
        "Entsperren mit einem Fingertipp statt Passwort.": "Unlock with a fingertip instead of a password.",
        "Ein Klick zum Kopieren": "One click to copy",
        "Die Zwischenablage leert sich danach automatisch.": "The clipboard clears itself afterwards.",
        "Los geht's": "Get started",
        "Master-Passwort festlegen": "Set a master password",
        "Damit wird dein Tresor verschlüsselt. Es wird nirgends gespeichert und kann nicht wiederhergestellt werden.":
            "It encrypts your vault. It is never stored anywhere and cannot be recovered.",
        "Master-Passwort (min. 8 Zeichen)": "Master password (min. 8 characters)",
        "Passwort wiederholen": "Repeat password",
        "Die Passwörter stimmen nicht überein.": "The passwords don't match.",
        "Schneller entsperren": "Unlock faster",
        "Tresor-Datei im Finder zeigen": "Show vault file in Finder",
        "Nur Menüleiste (kein Dock-Symbol)": "Menu bar only (no Dock icon)",
        "Wie möchtest du Keybearer nutzen?": "How do you want to use Keybearer?",
        "Du kannst das jederzeit in den Einstellungen ändern.": "You can change this anytime in Settings.",
        "Mit Dock-Symbol": "With Dock icon", "Nur Menüleiste": "Menu bar only",
        "Keybearer erscheint im Dock und öffnet sein Fenster beim Start. Das Menüleisten-Symbol bleibt zusätzlich erhalten.": "Keybearer appears in the Dock and opens its window at launch. The menu bar icon stays as well.",
        "Kein Dock-Symbol, kein Fenster beim Start. Alles läuft über das Menüleisten-Symbol: suchen, kopieren, entsperren.": "No Dock icon, no window at launch. Everything runs from the menu bar icon: search, copy, unlock.",
        "Entsperre Keybearer mit Touch ID, statt jedes Mal dein Master-Passwort einzugeben. Der Schlüssel liegt im macOS-Schlüsselbund und wird erst nach deinem Fingerabdruck freigegeben.":
            "Unlock Keybearer with Touch ID instead of typing your master password every time. The key lives in the macOS keychain and is only released after your fingerprint.",
        "Auf diesem Mac ist Touch ID gerade nicht verfügbar. Du kannst es später in den Einstellungen aktivieren.":
            "Touch ID isn't available on this Mac right now. You can enable it later in Settings.",
        "Touch ID aktivieren": "Enable Touch ID", "Tresor erstellen": "Create vault", "Nur mit Passwort": "Password only",
        "Schwach": "Weak", "Okay": "Okay", "Gut": "Good", "Stark": "Strong",

        // Lock
        "Dein Tresor ist gesperrt.": "Your vault is locked.", "Master-Passwort": "Master password",
        "Mit Touch ID entsperren": "Unlock with Touch ID",

        // Main
        "Noch leer": "Nothing here yet", "Lege deinen ersten API-Key oder Server an.": "Add your first API key or server.",
        "Ersten Eintrag anlegen": "Add first entry", "Ohne Namen": "Untitled",
        "Neuer Eintrag (⌘N)": "New entry (⌘N)", "Tresor sperren (⌘L)": "Lock vault (⌘L)",
        "SSH-Befehl kopieren": "Copy SSH command", "Aus Favoriten entfernen": "Remove from favorites", "Zu Favoriten": "Add to favorites",
        "Willkommen in deinem Tresor": "Welcome to your vault", "Wähle einen Eintrag": "Select an entry",
        "⌘N  API-Key   ·   ⇧⌘N  Server   ·   ⌘L  Sperren": "⌘N  API key   ·   ⇧⌘N  Server   ·   ⌘L  Lock",
        "Klicken zum Kopieren": "Click to copy", "Notizen": "Notes",
        "Erstellt %@ · Geändert %@": "Created %@ · Modified %@",
        "„%@“ löschen?": "Delete “%@”?",
        "Daten": "Data", "Alle Keys löschen …": "Delete all keys …", "Alle Keys löschen?": "Delete all keys?",
        "Alle löschen": "Delete all",
        "Unverschlüsselter Export": "Unencrypted export",
        "Die Datei enthält ALLE Keys und Passwörter im Klartext und ist nicht verschlüsselt. Jeder, der sie findet, kann sie lesen. Speichere sie nur an einem sicheren Ort und lösche sie danach.":
            "The file contains ALL keys and passwords in plain text and is not encrypted. Anyone who finds it can read it. Store it somewhere safe and delete it afterwards.",
        "Im Klartext exportieren": "Export as plain text", "%d Einträge exportiert": "%d entries exported",
        "JSON importieren": "Import JSON", "Datei ist kein Keybearer-Export.": "File is not a Keybearer export.",
        "%d Einträge importiert": "%d entries imported",
        "Als JSON exportieren (Klartext) …": "Export as JSON (plain text) …", "Aus JSON importieren …": "Import from JSON …",
        "Tresor löschen und neu aufsetzen …": "Delete vault and set up anew …",
        "Tresor löschen und neu aufsetzen?": "Delete vault and set up anew?", "Tresor löschen": "Delete vault",
        "Die Tresor-Datei wird endgültig gelöscht, inklusive Sicherung. Danach legst du ein neues Master-Passwort fest. Exportiere vorher, falls du die Daten behalten willst.":
            "The vault file will be deleted permanently, including the backup. You will then set a new master password. Export first if you want to keep your data.",
        "Bist du sicher? Alle Einträge werden endgültig gelöscht und können nicht wiederhergestellt werden.":
            "Are you sure? All entries will be deleted permanently and cannot be restored.",
        "Bist du sicher? Der Eintrag wird endgültig gelöscht und kann nicht wiederhergestellt werden.":
            "Are you sure? The entry will be deleted permanently and cannot be restored.",

        // Menus
        "Neuer API-Key": "New API Key", "Neuer Server": "New Server", "Neuer Login": "New Login",
        "Geheimnis kopieren": "Copy Secret", "Über Keybearer": "About Keybearer",

        // Editor
        "Neuer %@": "New %@", "Name": "Name", "Name (optional)": "Name (optional)", "Felder": "Fields", "Feld hinzufügen": "Add field",
        "Textfeld": "Text field", "Geheimes Feld": "Secret field", "Bezeichnung": "Label", "Wert": "Value",
        "Geheim (wird verborgen)": "Secret (hidden)", "Als geheim markieren": "Mark as secret",
        "Feld entfernen": "Remove field", "Sicheres Passwort generieren": "Generate secure password",

        // Settings
        "Sicherheit": "Security", "Automatisch sperren": "Auto-lock", "Zwischenablage leeren": "Clear clipboard",
        "Nach 1 Minute": "After 1 minute", "Nach 5 Minuten": "After 5 minutes", "Nach 15 Minuten": "After 15 minutes",
        "Nach 1 Stunde": "After 1 hour", "Nach 15 Sekunden": "After 15 seconds", "Nach 30 Sekunden": "After 30 seconds",
        "Nach 90 Sekunden": "After 90 seconds", "Passwort ändern …": "Change password …",
        "Speicherort": "Location", "Im Finder zeigen": "Show in Finder", "Symbol in der Menüleiste": "Show in menu bar",
        "AES-256-GCM, Schlüssel per PBKDF2-SHA256 (1 Mio. Runden) aus deinem Master-Passwort. Die SQLite-Datenbank existiert entschlüsselt nur im Arbeitsspeicher. Vor jedem Speichern wird eine Sicherung (.bak) angelegt.":
            "AES-256-GCM, key derived from your master password via PBKDF2-SHA256 (1M rounds). The SQLite database only exists decrypted in memory. A backup (.bak) is written before every save.",
        "Master-Passwort ändern": "Change master password", "Aktuelles Passwort": "Current password",
        "Neues Passwort (min. 8 Zeichen)": "New password (min. 8 characters)", "Neues Passwort wiederholen": "Repeat new password",

        // Menu bar
        "Suchen und ↩ zum Kopieren": "Search, ↩ to copy", "Noch keine Einträge.": "No entries yet.",
        "Keine Treffer": "No matches", "Keybearer öffnen": "Open Keybearer",
        "Richte Keybearer zuerst im Hauptfenster ein.": "Set up Keybearer in the main window first.",
        "Keybearer einrichten …": "Set up Keybearer …", "Keybearer ist gesperrt": "Keybearer is locked",
        "Mit Passwort entsperren …": "Unlock with password …", "Einstellungen …": "Settings …",
        "Keybearer beenden": "Quit Keybearer", "Treffer": "Results",
        "%d weitere – tippen zum Suchen": "%d more – type to search",

        // Services / quick add
        "Neuer Eintrag": "New entry", "Neuer Eintrag …": "New entry …",
        "Füge einen Key, Token oder ssh user@host ein – den Rest erkennt Keybearer.": "Paste a key, token or ssh user@host – Keybearer figures out the rest.",
        "Hier einfügen (⌘V)": "Paste here (⌘V)", "Einfügen": "Paste", "Mehr Details …": "More details …",
        "Erkannt": "Detected", "Unbekannter Dienst": "Unknown service", "Dienst": "Service",
        "Passwort (optional)": "Password (optional)", "Variablenname (optional)": "Variable name (optional)",
        "Doku": "Docs", "Website öffnen": "Open website", "Doku öffnen": "Open docs", "Keys verwalten": "Manage keys",
        "Als Umgebungsvariable": "As environment variable", "Als export kopieren": "Copy as export",
        "Umgebungsvariable": "Environment variable", "Test": "Test", "Live": "Live", "Paper": "Paper",
        "Logos": "Logos", "Fehlende Logos aus dem Internet laden": "Download missing logos from the internet",
        "Über 450 Logos sind fest eingebaut und offline. Ist diese Option an, lädt Keybearer für die übrigen Dienste einmalig das Icon direkt von deren Website und speichert es verschlüsselt im Tresor. Es wird nur die Domain des Dienstes kontaktiert, nie dein Key.":
            "Over 450 logos are built in and work offline. With this option on, Keybearer fetches the icon for the remaining services once, directly from their website, and stores it encrypted in the vault. Only the service's domain is contacted – never your key.",

        // Hatch import
        "Server aus Hatch importieren": "Import servers from Hatch", "Server aus Hatch importieren …": "Import Servers from Hatch …",
        "Wähle die in Hatch exportierte Datei (Server → Exportieren).": "Choose the file exported from Hatch (Servers → Export).",
        "Export-Passwort": "Export password", "Diese Hatch-Datei ist mit einem Passwort geschützt.": "This Hatch file is password-protected.",
        "Importieren": "Import", "%d Server importiert": "%d servers imported", "%d bereits vorhanden": "%d already present",
        "Falsches Export-Passwort.": "Wrong export password.", "Keine gültige Hatch-Exportdatei.": "Not a valid Hatch export file.",
        "Aus Hatch importiert": "Imported from Hatch",


        // .env import
        "Keys aus .env importieren …": "Import Keys from .env …", "Keys aus .env-Dateien importieren": "Import keys from .env files",
        "Keys importieren": "Import keys", "Text einfügen …": "Paste text …",
        "Mehrere Keys einfügen: als NAME=wert oder einfach untereinander, ein Key pro Zeile.": "Paste several keys: as NAME=value or simply one key per line.",
        "Keys einfügen": "Paste keys",
        "Ein Key pro Zeile. Erlaubt sind NAME=wert, Name: wert, „OpenAI sk-…“ oder nur der Key. Dienste werden am Format oder am Namen erkannt.": "One key per line. Allowed: NAME=value, Name: value, “OpenAI sk-…” or just the key. Services are recognised by format or name.",
        "Noch keine Keys erkannt.": "No keys recognised yet.", "%d Keys erkannt": "%d keys recognised",
        "Eingefügter Text": "Pasted text", "Aus eingefügtem Text importiert": "Imported from pasted text",
        "Vermutlich %@ – übernehmen": "Probably %@ – use it",
        "Alles passiert lokal auf diesem Mac, ohne Internet und ohne KI. Nichts wird verändert.": "Everything happens locally on this Mac, without internet or AI. Nothing is changed.",
        "Neue Suche": "New search", "Nur mögliche Keys anzeigen": "Show likely keys only", "%d von %d ausgewählt": "%d of %d selected",
        "%d importieren": "Import %d", "Datei auswählen …": "Choose File …", "Eine oder mehrere .env-Dateien direkt öffnen.": "Open one or more .env files directly.",
        "Ordner durchsuchen …": "Search Folder …", "Einen Projektordner samt Unterordnern nach .env-Dateien durchsuchen.": "Search a project folder and its subfolders for .env files.",
        "Home-Ordner durchsuchen": "Search Home Folder",
        "Deinen ganzen Benutzerordner durchsuchen. Kann eine Weile dauern; macOS fragt eventuell nach Zugriff auf Dokumente oder Schreibtisch.": "Search your whole user folder. This can take a while; macOS may ask for access to Documents or Desktop.",
        "Übersprungen werden u. a. node_modules, .git, Library und Vorlagen wie .env.example.": "Skipped: node_modules, .git, Library, templates like .env.example and more.",
        "Durchsuche %@ …": "Searching %@ …", "%d Ordner geprüft": "%d folders checked", "Suche abbrechen": "Stop search",
        "Keine .env-Dateien gefunden.": "No .env files found.",
        "Schon im Tresor: %@": "Already in vault: %@", "Kein Key?": "Not a key?",
        "%d Dateien": "%d files", "Alle Keys auswählen": "Select all keys", "Nichts auswählen": "Select none", "Auswahl": "Selection",
        "Filtern": "Filter", "Wähle links eine Datei.": "Choose a file on the left.", "Keine Variablen.": "No variables.",
        "In dieser Datei sieht nichts nach einem Key aus. Schalte „Nur mögliche Keys anzeigen“ aus, um alle Variablen zu sehen.": "Nothing in this file looks like a key. Turn off “Show likely keys only” to see all variables.",
        "%d Konflikte": "%d conflicts",
        "Gleicher Name oder gleiche Variable wie ein bestehender Eintrag. Siehe Hinweise an den Keys.": "Same name or variable as an existing entry. See the hints on the keys.",
        "„%@“ hat schon einen anderen Wert für %@.": "“%@” already has a different value for %@.",
        "Neu anlegen": "Create new", "Dort ersetzen": "Replace there",
        "Auch in: %@": "Also in: %@", "Variable schon vorhanden": "Variable exists", "Name schon vergeben": "Name taken",
        "%d aktualisiert": "%d updated",
        ".env-Datei auswählen": "Choose .env file", "Ordner durchsuchen": "Search folder",
        "Durchsuchen": "Search", "Importiert aus %@ (Zeile %d)": "Imported from %@ (line %d)", "%d Keys importiert": "%d keys imported",

        // .env export
        "Keys als .env exportieren …": "Export Keys as .env …", "Keys als .env exportieren": "Export keys as .env",
        "Wähle die Keys, die ein Projekt braucht.": "Choose the keys a project needs.",
        "Als .env sichern …": "Save as .env …", "%d Keys exportiert": "%d keys exported",
        "%d Keys kopieren": "Copy %d keys",
        "Doppelte Variable: %@": "Duplicate variable: %@",
        "Kein Eintrag hat einen Variablennamen. Trage ihn beim Bearbeiten ein, z. B. OPENAI_API_KEY.": "No entry has a variable name. Add one while editing, e.g. OPENAI_API_KEY.",
        "Die Datei enthält die Keys im Klartext. Nicht in Git einchecken.": "The file contains the keys in plain text. Do not commit it to Git.",
        ".env-Zeilen": ".env lines",

        // Encrypted backup
        "Sicherung": "Backup", "Verschlüsselte Sicherung speichern …": "Save Encrypted Backup …",
        "Aus verschlüsselter Sicherung importieren …": "Import from Encrypted Backup …",
        "Aus verschlüsselter Sicherung wiederherstellen …": "Restore from encrypted backup …",
        "Verschlüsselt mit deinem aktuellen Master-Passwort.": "Encrypted with your current master password.",
        "Verschlüsselte Sicherung gespeichert": "Encrypted backup saved",
        "Verschlüsselte Sicherung wählen": "Choose encrypted backup", "Wähle eine .keybearer-Datei.": "Choose a .keybearer file.",
        "Passwort der Sicherung": "Backup password",
        "Das Master-Passwort, das beim Erstellen der Sicherung galt.": "The master password that was in use when the backup was made.",
        "Tresor-Datei war beschädigt – letzte Sicherung wurde geladen": "Vault file was damaged – the last backup was loaded",
        "Änderung konnte nicht gespeichert werden": "The change could not be saved",

        // Expiry, SSH, duplicates
        "Läuft ab am": "Expires on", "Keybearer warnt %d Tage vorher.": "Keybearer warns %d days ahead.",
        "Gültig bis %@": "Valid until %@", "Abgelaufen": "Expired", "Läuft heute ab": "Expires today",
        "Läuft morgen ab": "Expires tomorrow", "Läuft in %d Tagen ab": "Expires in %d days",
        "SSH-Verbindung öffnen": "Open SSH Connection", "Verbinden": "Connect", "Duplizieren …": "Duplicate …",
        "Dieser Key ist schon im Tresor: %@": "This key is already in the vault: %@",

        // About
        "Keybearer ist kostenlos und Open Source. Wenn es dir Zeit spart, freue ich mich über einen Kaffee.": "Keybearer is free and open source. If it saves you time, a coffee is much appreciated.",
        "Spendier mir einen Kaffee": "Buy me a coffee", "Spendier mir einen Kaffee …": "Buy me a coffee …",
        "Entwickelt von": "Developed by",
    ]
}

func t(_ de: String) -> String {
    Loc.shared.isEnglish ? (Loc.english[de] ?? de) : de
}

func t(_ de: String, _ args: CVarArg...) -> String {
    String(format: t(de), arguments: args)
}
