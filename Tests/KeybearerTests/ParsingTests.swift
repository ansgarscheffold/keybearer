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
