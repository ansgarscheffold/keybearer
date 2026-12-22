import Foundation

/// Fictional sample data, only used with `KEYBEARER_DEMO=1` (screenshots). None of these keys are real.
enum DemoData {
    private static func key(_ title: String, _ service: String, _ env: String, _ value: String,
                            fav: Bool = false, notes: String = "", expiresIn days: Int? = nil) -> Entry {
        var e = Entry.new(.apiKey)
        e.title = title
        e.serviceID = service
        e.subtitle = ServiceCatalog.service(service)?.name ?? ""
        e.envName = env
        e.fields[0].value = value
        e.favorite = fav
        e.notes = notes
        e.expires = days.flatMap { Calendar.current.date(byAdding: .day, value: $0, to: Date()) }
        return e
    }

    private static func server(_ title: String, _ desc: String, _ host: String, _ port: String,
                               _ user: String, _ pw: String, fav: Bool = false, notes: String = "") -> Entry {
        var e = Entry.new(.server)
        e.title = title
        e.subtitle = desc
        e.fields[0].value = host
        e.fields[1].value = port
        e.fields[2].value = user
        e.fields[3].value = pw
        e.favorite = fav
        e.notes = notes
        return e
    }

    static var entries: [Entry] {
        let en = Loc.shared.isEnglish
        func l(_ de: String, _ en_: String) -> String { en ? en_ : de }
        return [
            key(l("Claude – Produktion", "Claude – Production"), "anthropic", "ANTHROPIC_API_KEY",
                "sk-ant-api03-Xq7mN2vB8kL4pR9tW1zY6cH3dF5gJ0aS-demo-Qe8uI2oP7lK", fav: true,
                notes: l("Workspace „Agents“, Limit 500 $/Monat", "Workspace “Agents”, limit $500/month")),
            key("OpenAI", "openai", "OPENAI_API_KEY", "sk-proj-T4nV8bQ2mX6cL9pR1wZ5yH7kD3fG-demo-Ja0sE4uI"),
            key("Groq", "groq", "GROQ_API_KEY", "gsk_8Hn3Vq2Lm7Xc4Rp9Tz1Wb6Ky5Df0Gj-demo", fav: true),
            key("Hugging Face", "huggingface", "HF_TOKEN", "hf_kQ4mN8vX2bL6pR9tW3zY7cH1dF5gJ-demo"),
            key("Stripe – Test", "stripe", "STRIPE_SECRET_KEY", "sk_test_51Hq8mN2vB4kL7pR9tW1zY6cH3dF5gJ-demo"),
            key("Mollie – Live", "mollie", "MOLLIE_API_KEY", "live_Xq7mN2vB8kL4pR9tW1zY6cH3dF5g-demo"),
            key("Cloudflare DNS", "cloudflare", "CLOUDFLARE_API_TOKEN", "Zq8mN2vB4kL7pR9tW1zY6cH3dF5gJ0aS-demo-Q"),
            key("GitHub CLI", "github", "GITHUB_TOKEN", "ghp_4mN8vX2bL6pR9tW3zY7cH1dF5gJ0aSq-demo", fav: true, expiresIn: 6),
            key("Firecrawl", "firecrawl", "FIRECRAWL_API_KEY", "fc-7e3b9a1c4d8f2e6b0a5c9d3f7e1b-demo"),
            key(l("Brevo Transaktional", "Brevo Transactional"), "brevo", "BREVO_API_KEY", "xkeysib-3f8a2c7e1b9d4f6a0c5e8b2d7f1a-demo"),
            key("Finnhub", "finnhub", "FINNHUB_API_KEY", "cq4mn8vx2bl6pr9tw3zy-demo"),
            key("Context7", "context7", "CONTEXT7_API_KEY", "ctx7sk-9a1c4d8f-2e6b-0a5c-demo"),
            key("ngrok", "ngrok", "NGROK_AUTHTOKEN", "2Xq7mN2vB8kL4pR9tW1zY6cH3dF_demo5gJ0aS"),
            server("Webserver", l("Hetzner CX22 · Produktion", "Hetzner CX22 · Production"), "203.0.113.24", "22", "root", "Kx8!mP2#vQ9z-demo",
                   fav: true, notes: "Nginx, Node 22, PM2"),
            server(l("Datenbank", "Database"), "PostgreSQL 17", "db.example.dev", "5432", "postgres", "N7$qW3@rT5y-demo"),
            server("Staging", "netcup VPS", "198.51.100.7", "2222", "deploy", "Hd4%sL8^fJ1-demo"),
            server("Home Lab", "Raspberry Pi 5", "192.168.1.40", "22", "pi", "raspberry-demo"),
        ]
    }
}
