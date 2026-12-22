import Foundation
import Testing
@testable import Keybearer

@Suite struct EnvParserTests {
    private func dict(_ text: String) -> [String: String] {
        Dictionary(EnvImporter.parse(text).map { ($0.name, $0.value) }, uniquingKeysWith: { _, b in b })
    }

    @Test func basicSyntax() {
        let v = dict("# c\nA=1\nexport B=two\nC=\"x y\" # note\nD='it #1'\r\nE=val # note\nF=\nG=https://a.b/#frag")
        #expect(v == ["A": "1", "B": "two", "C": "x y", "D": "it #1", "E": "val", "F": "", "G": "https://a.b/#frag"])
    }

    @Test func multilineQuotedValue() {
        let v = dict("KEY=\"-----BEGIN-----\nabc\n-----END-----\"\nNEXT=1")
        #expect(v["KEY"] == "-----BEGIN-----\nabc\n-----END-----")
        #expect(v["NEXT"] == "1")
    }

    @Test func unclosedQuoteDoesNotSwallowTheRest() {
        let v = dict("BROKEN=\"abc\nNEXT=value1\nLAST=value2")
        #expect(v["NEXT"] == "value1")
        #expect(v["LAST"] == "value2")
    }

    @Test func byteOrderMark() { #expect(dict("\u{FEFF}FIRST=abc")["FIRST"] == "abc") }

    @Test func commentOnlyValueIsEmpty() { #expect(dict("A= # todo")["A"] == "") }

    @Test func base64PaddingSurvives() { #expect(dict("A=YWJjZGVmZ2g==")["A"] == "YWJjZGVmZ2g==") }

    @Test func freeText() {
        let v = EnvImporter.parseFreeText("OPENAI_API_KEY=sk-proj-abcdefgh\nOpenAI Key: sk-abcdefghij\nGroq gsk_abcdefghij\nghp_abcdefghijklmnop")
        #expect(v.map(\.name) == ["OPENAI_API_KEY", "OPENAI_KEY", "Groq", "GITHUB_TOKEN"])
    }

    @Test func freeTextKeysContainingSeparators() {
        let telegram = "123456789:" + String(repeating: "a", count: 35)
        let url = "postgres://user:pass@db.example.com/app?sslmode=require"
        let v = EnvImporter.parseFreeText("\(telegram)\nMein Bot \(telegram)\nTELEGRAM_TOKEN=\(telegram)\n\(url)")
        #expect(v.map(\.value) == [telegram, telegram, telegram, url])
        #expect(v.map(\.name) == ["TELEGRAM_BOT_TOKEN", "MEIN_BOT", "TELEGRAM_TOKEN", "POSTGRES_URL"])
    }

    @Test func freeTextBareBase64Key() {
        let key = "dGhpc2lzYXNlY3JldGtleTEyMzQ1Njc4OTA=="
        #expect(EnvImporter.parseFreeText(key).map(\.value) == [key])
        #expect(EnvImporter.parseFreeText("dGhpc2lzYXNlY3JldGtleTEyMzQ1Njc4OTA=").map(\.value) == ["dGhpc2lzYXNlY3JldGtleTEyMzQ1Njc4OTA="])
    }
}

@Suite struct ServerAddressTests {
    @Test(arguments: [
        ("root@1.2.3.4", "root", "1.2.3.4", nil),
        ("ssh deploy@host.example.com -p 2222", "deploy", "host.example.com", "2222"),
        ("ssh -p 2222 deploy@host.example.com", "deploy", "host.example.com", "2222"),
        ("ssh -i ~/.ssh/id_ed25519 root@1.2.3.4", "root", "1.2.3.4", nil),
        ("ssh://deploy@host.example.com:2200", "deploy", "host.example.com", "2200"),
        ("user@host.dev:2222", "user", "host.dev", "2222"),
        ("10.0.0.1", nil, "10.0.0.1", nil),
    ] as [(String, String?, String, String?)])
    func parses(_ raw: String, _ user: String?, _ host: String, _ port: String?) throws {
        let s = try #require(ServerAddress(raw))
        #expect(s.user == user); #expect(s.host == host); #expect(s.port == port)
    }

    @Test(arguments: ["postgres://user:pass@db.example.com", "https://abc123@sentry.example.com", "host.example.com",
                      "sk-proj-abcdef", "999.1.1.1", "root@host.dev:99999"])
    func rejects(_ raw: String) { #expect(ServerAddress(raw) == nil) }
}

@Suite struct EntryTests {
    private func key(_ value: String, env: String = "MY_KEY") -> Entry {
        var e = Entry.new(.apiKey); e.title = "Stripe Shop"; e.subtitle = "Zahlungen Test"; e.envName = env
        e.fields[0].value = value
        return e
    }

    /// Runs the generated command in a real shell: the variable must arrive unchanged.
    @Test(arguments: ["simple-Key_1.2", "a b$HOME`id`\"q\"", "it's & more; echo no", "line1\nline2"])
    func exportSurvivesTheShell(_ value: String) throws {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-f", "-c", try #require(key(value).envExport) + "\nprintf %s \"$MY_KEY\""]
        p.standardOutput = out; p.standardError = Pipe()
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        #expect(String(decoding: data, as: UTF8.self) == value)
    }

    @Test func searchMatchesAllWordsInAnyOrder() {
        let e = key("secretvalue")
        #expect(e.matches("shop stripe"))
        #expect(e.matches("test stripe"))
        #expect(!e.matches("stripe paypal"))
        #expect(!e.matches("secretvalue"), "secrets must not be searchable")
    }

    @Test func sshCommandCannotInjectShellCode() {
        var e = Entry.new(.server)
        e.fields[0].value = "host.dev; rm -rf ~"
        #expect(e.sshCommand?.contains("'") == true)
        e.fields[0].value = "host.dev"; e.fields[1].value = "2222"
        #expect(e.sshCommand == "ssh root@host.dev -p 2222")
    }

    @Test func generatedPasswords() {
        let list = (0..<300).map { _ in PasswordGenerator.generate() }
        #expect(Set(list).count == 300)
        for p in list {
            #expect(p.count == 24)
            #expect(p.contains(where: \.isNumber) && p.contains(where: \.isUppercase) && p.contains(where: \.isLowercase))
            #expect(p.contains { !$0.isLetter && !$0.isNumber })
        }
    }
}

@Suite struct CatalogTests {
    @Test func detection() {
        #expect(ServiceCatalog.detect(secret: "sk-ant-api03-abcdef")?.id == "anthropic")
        #expect(ServiceCatalog.detect(secret: "ghp_abcdefghijk")?.id == "github")
        #expect(ServiceCatalog.detect(secret: "sk-abcdefghijk") == nil)
        #expect(ServiceCatalog.identify(secret: "abcdefghijk", envName: "MY_OPENAI_KEY").service?.id == "openai")
        #expect(ServiceCatalog.detect(envName: "OPENAIRE_KEY") == nil)
    }

    /// Samples are assembled from repeated characters, so that no secret scanner mistakes them for real keys.
    private static let hex32 = String(repeating: "0a", count: 16)
    private static let uuid = "0a0a0a0a-0a0a-4a0a-8a0a-0a0a0a0a0a0a"
    private static func a(_ n: Int) -> String { String(repeating: "a", count: n) }
    private static func A(_ n: Int) -> String { String(repeating: "B", count: n) }

    @Test(arguments: [
        ("telegram", "123456789:" + a(35)), ("deepl", uuid + ":fx"), ("mailchimp", hex32 + "-us12"),
        ("elevenlabs", "sk_" + hex32 + "0a0a0a0a0a0a0a0a"), ("fal", uuid + ":" + hex32), ("firecrawl", "fc-" + hex32),
        ("openai", "sk-" + a(20) + "T3BlbkFJ" + a(20)), ("mollie", "live_" + a(30)), ("gocardless", "live_" + a(40)),
        ("alpaca", "PK" + A(18)), ("aws", "AKIA" + A(16)), ("neon", "postgresql://u:p@ep-x.eu.aws.neon.tech/db?sslmode=require"),
        ("postgres", "postgres://u:p@localhost:5432/db"), ("upstash", "rediss://default:p@x.upstash.io:6379"),
        ("supabase", "eyJ" + a(20) + ".eyJpc3MiOiJzdXBhYmFzZS" + a(20) + "." + a(20)), ("terraform", a(14) + ".atlasv1." + a(64)),
        ("clickup", "pk_12345_" + A(32)), ("klaviyo", "pk_" + hex32 + "0a"), ("stripe", "pk_live_" + a(30)),
        ("woocommerce", "ck_" + hex32 + "0a0a0a0a"), ("mailgun", "key-" + hex32), ("twilio", "AC" + hex32),
        ("ngrok", "2" + a(26) + "_" + a(21)), ("ghost", "0a0a0a0a0a0a0a0a0a0a0a0a:" + hex32 + hex32), ("gemini", "AQ." + a(40)),
        ("wordpress", "abcd EFGH 1234 abcd EFGH 1234"), ("asana", "2/1234567890123/1234567890123:" + hex32),
        ("sentry", "https://" + hex32 + "@o1.ingest.de.sentry.io/42"), ("mailersend", "mlsn." + a(40)), ("trello", "ATTA" + a(40)),
        ("slack", "https://hooks.slack.com/services/T0/B0/" + a(24)), ("cloudflare", "cfut_" + a(40)), ("vercel", "vcp_" + a(40)),
    ] as [(String, String)])
    func typicalKeyFormats(_ service: String, _ key: String) {
        #expect(ServiceCatalog.detect(secret: key)?.id == service)
    }

    @Test func keyFormatsAreValid() throws {
        for f in ServiceCatalog.keyFormats {
            #expect(ServiceCatalog.service(f.service) != nil, "\(f.service)")
            #expect(throws: Never.self) { try NSRegularExpression(pattern: f.pattern) }
        }
    }

    @Test(arguments: ["redis://localhost:6379", "https://example.com/hook", "pk_something", "standard_plan", Self.hex32, Self.uuid])
    func ambiguousValuesStayUnassigned(_ value: String) { #expect(ServiceCatalog.detect(secret: value) == nil) }

    @Test func variableNameDecidesSharedFormats() {
        func id(_ secret: String, _ env: String?) -> String? { ServiceCatalog.identify(secret: secret, envName: env).service?.id }
        let google = "AIza" + Self.a(35)
        #expect(id(google, nil) == "gcp")
        #expect(id(google, "GEMINI_API_KEY") == "gemini")
        #expect(id(google, "GOOGLE_MAPS_API_KEY") == "googlemaps")
        #expect(id("sk_test_" + Self.a(30), "CLERK_SECRET_KEY") == "clerk")
        #expect(id("sk_test_" + Self.a(30), "STRIPE_SECRET_KEY") == "stripe")
        #expect(id("sk-ant-api03-" + Self.a(30), "OPENAI_API_KEY") == "anthropic", "a longer, more specific prefix wins")
    }

    @Test func servicesAreFoundForOlderEntries() {
        func id(title: String = "Key", subtitle: String = "", env: String = "", value: String = "abcdefghijkl", service: String? = nil) -> String? {
            var e = Entry.new(.apiKey); e.title = title; e.subtitle = subtitle; e.envName = env; e.serviceID = service
            e.fields[0].value = value
            return e.withInferredService.serviceID
        }
        #expect(id(subtitle: "Kimi") == "moonshot")
        #expect(id(subtitle: "polar") == "polar")
        #expect(id(title: "Google Gemini – Privat") == "gemini")
        #expect(id(title: "OpenAI 2") == "openai")
        #expect(id(env: "HEYGEN_API_KEY") == "heygen")
        #expect(id(value: "mlsn." + Self.a(40)) == "mailersend")
        #expect(id(title: "Mein Backup") == nil)
        #expect(id(title: "OpenAI", service: "azure-openai") == "azure-openai", "an existing choice is kept")
        #expect(Entry.new(.server).withInferredService.serviceID == nil)
    }

    @Test func idsAreUniqueAndLinksValid() {
        #expect(Set(ServiceCatalog.all.map(\.id)).count == ServiceCatalog.all.count)
        for s in ServiceCatalog.all { #expect(s.docsURL?.scheme == "https", "\(s.id)") }
    }
}

@Suite struct HatchTests {
    @Test func plainExport() throws {
        let json = #"{"version":1,"servers":[{"name":"","host":"A.dev","port":22,"username":"root","password":"x"},{"name":"dup","host":"a.dev","port":22,"username":"root"}]}"#
        let servers = try HatchImporter.parse(Data(json.utf8))
        let r = HatchImporter.entries(from: servers, existing: [])
        #expect(r.new.map(\.title) == ["A.dev"]); #expect(r.skipped == 1)
    }
}
