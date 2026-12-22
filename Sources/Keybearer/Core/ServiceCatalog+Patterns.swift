import Foundation

extension ServiceCatalog {
    /// Key formats that are typical for one service but can't be told from a prefix alone (length, separators,
    /// suffix, host). Every pattern describes the whole value and is checked before the prefixes; first match wins.
    static let keyFormats: [(service: String, pattern: String)] = [
        // AI
        ("openai", #"^sk-[\w-]*T3BlbkFJ[\w-]+$"#),
        ("elevenlabs", #"^sk_[0-9a-f]{48}$"#),
        ("fal", #"^\#(uuid):[0-9a-f]{32}$"#),
        ("gemini", #"^AQ\.[\w-]{30,}$"#),
        ("voyage", #"^pa-[\w-]{40,}$"#),
        ("firecrawl", #"^fc-[0-9a-f]{32}$"#),
        ("mem0", #"^m0-[A-Za-z0-9]{30,}$"#),
        ("lambdalabs", #"^secret_[a-z0-9][a-z0-9-]*_[0-9a-f]{32}\.[A-Za-z0-9]{32}$"#),
        ("azure-openai", #"^[A-Za-z0-9]{52}JQQJ99[A-Za-z0-9]*ACOG[A-Za-z0-9]*$"#),
        ("brave-search", #"^BSA[\w-]{24,}$"#),
        // Payment
        ("mollie", #"^(live|test)_[A-Za-z0-9]{30}$"#),
        ("gocardless", #"^(live|sandbox)_[\w-]{40}$"#),
        ("adyen", #"^AQE[A-Za-z0-9+/=]{40,}-\S+$"#),
        ("square", #"^EAAA[\w-]{60}$"#),
        ("ebay", #"^([A-Za-z0-9]+-)+(PRD|SBX)-[0-9a-f]{9}-[0-9a-f]{8}$"#),
        ("ebay", #"^(PRD|SBX)-[0-9a-f]{12}-[0-9a-f-]{15,}$"#),
        ("amazon-sp", #"^Atz[ar]\|\S{50,}$"#),
        // Finance
        ("alpaca", #"^(?!AKIA)[PA]K([A-Z0-9]{18}|[A-Z2-7]{24})$"#),
        ("coinbase", #"^organizations/\#(uuid)/apiKeys/\#(uuid)$"#),
        ("databento", #"^db-[A-Za-z0-9]{29}$"#),
        // Databases: the host names the provider, the scheme only the database
        ("supabase", #"^postgres(ql)?://\S+@\S+\.supabase\.(co|com)\b\S*$"#),
        ("neon", #"^postgres(ql)?://\S+@\S+\.neon\.tech\b\S*$"#),
        ("cockroachdb", #"^postgres(ql)?://\S+@\S+\.cockroachlabs\.cloud\b\S*$"#),
        ("planetscale", #"^(mysql|postgres(ql)?)://\S+@\S+\.psdb\.cloud\b\S*$"#),
        ("upstash", #"^rediss?://\S+@\S+\.upstash\.io\b\S*$"#),
        ("railway", #"^\w+://\S+@\S+\.(rlwy\.net|railway\.internal)\b\S*$"#),
        ("render", #"^\w+://\S+@\S+-postgres\.render\.com\b\S*$"#),
        ("digitalocean", #"^\w+://\S+@\S+\.db\.ondigitalocean\.com\b\S*$"#),
        ("aws", #"^\w+://\S+@\S+\.amazonaws\.com\b\S*$"#),
        ("mongodb", #"^mongodb(\+srv)?://\S+@\S+$"#),
        ("redis", #"^rediss?://\S+@\S+$"#),
        ("postgres", #"^postgres(ql)?://\S+@\S+$"#),
        ("mysql", #"^(mysql|mariadb)://\S+@\S+$"#),
        ("rabbitmq", #"^amqps?://\S+@\S+$"#),
        ("prisma", #"^prisma(\+postgres)?://\S*api_key=\S+$"#),
        ("supabase", #"^eyJ[\w-]+\.eyJpc3MiOiJzdXBhYmFzZS[\w-]+\.[\w-]+$"#),
        ("convex", #"^(prod|dev|preview|project):[a-z0-9:-]+\|[\w+/=-]{20,}$"#),
        ("clickhouse", #"^4b1d[A-Za-z0-9]{38}$"#),
        ("airtable", #"^pat[A-Za-z0-9]{14}\.[0-9a-f]{64}$"#),
        // Cloud
        ("azure", #"^[A-Za-z0-9+/]{52}JQQJ99\S+$"#),
        ("azure", #"^[\w~.]{3}\dQ~[\w~.-]{31,34}$"#),
        ("azure", #"^DefaultEndpointsProtocol=\S*AccountKey=\S+$"#),
        ("scaleway", #"^SCW[A-Z0-9]{17}$"#),
        ("backblaze", #"^K00\d[A-Za-z0-9+/]{27}$"#),
        ("gcp", #"^\s*\{[\s\S]*"type"\s*:\s*"service_account""#),
        ("googledrive", #"^\d+-[a-z0-9]+\.apps\.googleusercontent\.com$"#),
        // Dev & monitoring
        ("terraform", #"^[A-Za-z0-9]{14}\.atlasv1\.[\w=-]{60,}$"#),
        ("ngrok", #"^[23][A-Za-z0-9]{26}_[A-Za-z0-9]{21}$"#),
        ("sentry", #"^https://[0-9a-f]{32}(:[0-9a-f]{32})?@\S*sentry\.io/\d+$"#),
        ("datadog", #"^pub[0-9a-f]{32}$"#),
        ("newrelic", #"^([0-9a-f]{32}|eu01xx[0-9a-f]{26})FFFFNRAL$"#),
        ("uptimerobot", #"^(ur|u|m)\d{5,}-[0-9a-f]{20,}$"#),
        ("checkly", #"^cu_[0-9a-f]{32}$"#),
        ("honeycomb", #"^hc[a-z]ik_[a-z0-9]{50,}$"#),
        ("cratesio", #"^cio[A-Za-z0-9]{32}$"#),
        ("nuget", #"^oy2[a-z0-9]{43}$"#),
        ("infisical", #"^st\.[0-9a-f-]{24,36}\.[0-9a-f]{32}(\.[0-9a-f]{32})?$"#),
        ("launchdarkly", #"^(sdk|mob|api)-\#(uuid)$"#),
        ("jetbrains", #"^perm-[A-Za-z0-9+/=]+\.[A-Za-z0-9+/=]+\.[A-Za-z0-9]+$"#),
        ("okta", #"^00[\w-]{40}$"#),
        ("hcaptcha", #"^ES_[0-9a-f]{32}$"#),
        ("recaptcha", #"^6L[\w-]{38}$"#),
        ("ably", #"^[\w-]{6}\.[\w-]{6}:[\w-]{20,}$"#),
        ("bitwarden", #"^0\.\#(uuid)\.[A-Za-z0-9]{20,}:[A-Za-z0-9+/=]+$"#),
        ("googleanalytics", #"^G-[A-Z0-9]{10}$"#),
        // Tools
        ("clickup", #"^pk_\d+_[A-Z0-9]{32}$"#),
        ("asana", #"^\d/\d{10,}(/\d{10,})?:[0-9a-f]{32}$"#),
        ("deepl", #"^\#(uuid):fx$"#),
        ("maxmind", #"^[A-Za-z0-9]{6}_[A-Za-z0-9]{29}_mmk$"#),
        ("locationiq", #"^pk\.[0-9a-f]{32}$"#),
        ("wordpress", #"^[A-Za-z0-9]{4}( [A-Za-z0-9]{4}){5}$"#),
        ("woocommerce", #"^c[ks]_[0-9a-f]{40}$"#),
        ("ghost", #"^[0-9a-f]{24}:[0-9a-f]{64}$"#),
        ("sanity", #"^sk[A-Za-z0-9]{100,}$"#),
        ("zoho", #"^1000\.[A-Za-z0-9]{20,}(\.[A-Za-z0-9]+)?$"#),
        ("make", #"^https://hook\.[a-z0-9.]*make\.com/\S+$"#),
        // Mail & messaging
        ("mailgun", #"^key-[0-9a-f]{32}$"#),
        ("mailgun", #"^[0-9a-f]{32}-[0-9a-f]{8}-[0-9a-f]{8}$"#),
        ("mailchimp", #"^[0-9a-f]{32}-us\d{1,2}$"#),
        ("mailchimp", #"^md-[\w-]{22}$"#),
        ("smtp2go", #"^api-[0-9A-F]{32}$"#),
        ("klaviyo", #"^pk_([A-Za-z0-9]{6}_)?[0-9a-f]{34}$"#),
        ("twilio", #"^(AC|SK)[0-9a-f]{32}$"#),
        ("telnyx", #"^KEY0[0-9A-F]{28,}_\w+$"#),
        ("telegram", #"^\d{8,10}:[\w-]{35}$"#),
        ("discord", #"^[MNO][\w-]{23,27}\.[\w-]{6}\.[\w-]{27,}$"#),
        ("microsoft365", #"^https://\S+\.webhook\.office\.com/\S+$"#),
        ("meta", #"^EAA[A-Za-z0-9]{90,}$"#),
        ("xtwitter", #"^A{20,}[A-Za-z0-9%]{50,}$"#),
        ("intercom", #"^dG9rO[\w+/=-]{40,}$"#),
        ("hubspot", #"^pat-[a-z]{2}\d-\#(uuid)$"#),
    ]

    private static let uuid = "[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"

    private static let formatTable: [(regex: NSRegularExpression, service: Service)] = keyFormats.compactMap { f in
        guard let regex = try? NSRegularExpression(pattern: f.pattern), let s = byID[f.service] else { return nil }
        return (regex, s)
    }

    /// Service whose complete key format the value has.
    static func matchFormat(_ key: String) -> Service? {
        guard key.utf16.count <= 8192 else { return nil }
        let range = NSRange(location: 0, length: key.utf16.count)
        return formatTable.first { $0.regex.firstMatch(in: key, range: range) != nil }?.service
    }
}
