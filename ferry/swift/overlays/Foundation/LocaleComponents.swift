// SPDX-License-Identifier: GPL-3.0-or-later
//
// Locale's parts as values (freemac 1.287, CotEditor): Locale.LanguageCode,
// Locale.Script and Locale.Region, the codes BCP 47 gives them; and
// Locale.Language, a language with its script and region, which fills the
// parts it leaves out from a short table of the usual ones for each language
// (the "likely subtags" of Unicode's CLDR). Written for Ferry from Apple's
// documentation of these types.

extension Locale {
    /// A language's code, such as "en" or "ja".
    public struct LanguageCode: Hashable, Codable, Sendable, ExpressibleByStringLiteral, CustomDebugStringConvertible {
        public let identifier: String
        public init(_ identifier: String) { self.identifier = identifier }
        public init(stringLiteral value: String) { self.init(value) }
        public var debugDescription: String { identifier }
        public var isISOLanguage: Bool { Locale._isoLanguages.contains(identifier) }
        public static var isoLanguageCodes: [LanguageCode] { Locale._isoLanguages.map { LanguageCode($0) } }

        public static let unidentified = LanguageCode("und")
        public static let english = LanguageCode("en")
        public static let japanese = LanguageCode("ja")
        public static let chinese = LanguageCode("zh")
        public static let korean = LanguageCode("ko")
        public static let french = LanguageCode("fr")
        public static let german = LanguageCode("de")
        public static let spanish = LanguageCode("es")
        public static let italian = LanguageCode("it")
        public static let portuguese = LanguageCode("pt")
        public static let russian = LanguageCode("ru")
        public static let arabic = LanguageCode("ar")
        public static let hebrew = LanguageCode("he")
    }

    /// A writing system's code, such as "Latn" or "Hans".
    public struct Script: Hashable, Codable, Sendable, ExpressibleByStringLiteral, CustomDebugStringConvertible {
        public let identifier: String
        public init(_ identifier: String) { self.identifier = identifier }
        public init(stringLiteral value: String) { self.init(value) }
        public var debugDescription: String { identifier }
        public var isISOScript: Bool { identifier.count == 4 }

        public static let unknown = Script("Zzzz")
        public static let latin = Script("Latn")
        public static let cyrillic = Script("Cyrl")
        public static let greek = Script("Grek")
        public static let arabic = Script("Arab")
        public static let hebrew = Script("Hebr")
        public static let japanese = Script("Jpan")
        public static let korean = Script("Kore")
        public static let hanSimplified = Script("Hans")
        public static let hanTraditional = Script("Hant")
    }

    /// A country's or area's code, such as "US" or "419".
    public struct Region: Hashable, Codable, Sendable, ExpressibleByStringLiteral, CustomDebugStringConvertible {
        public let identifier: String
        public init(_ identifier: String) { self.identifier = identifier }
        public init(stringLiteral value: String) { self.init(value) }
        public var debugDescription: String { identifier }
        public var isISORegion: Bool { identifier.count == 2 && identifier.allSatisfy { $0.isASCII && $0.isUppercase } }
        public static var isoRegions: [Region] { Locale._isoRegions.map { Region($0) } }

        public static let unknown = Region("ZZ")
        public static let world = Region("001")
        public static let unitedStates = Region("US")
        public static let unitedKingdom = Region("GB")
        public static let japan = Region("JP")
        public static let chinaMainland = Region("CN")
        public static let taiwan = Region("TW")
        public static let germany = Region("DE")
        public static let france = Region("FR")
    }

    /// A language, with the script it's written in and where it's spoken.
    public struct Language: Hashable, Codable, Sendable {
        public struct Components: Hashable, Codable, Sendable {
            public var languageCode: LanguageCode?
            public var script: Script?
            public var region: Region?
            public init(languageCode: LanguageCode? = nil, script: Script? = nil, region: Region? = nil) {
                self.languageCode = languageCode
                self.script = script
                self.region = region
            }
            public init(identifier: String) {
                var parts = identifier.split(whereSeparator: { $0 == "-" || $0 == "_" }).map(String.init)
                if let l = parts.first, l.count >= 2, l.count <= 3, l.allSatisfy(\.isLetter) {
                    languageCode = LanguageCode(l.lowercased())
                    parts.removeFirst()
                }
                if let s = parts.first, s.count == 4, s.allSatisfy(\.isLetter) {
                    script = Script(s.prefix(1).uppercased() + s.dropFirst().lowercased())
                    parts.removeFirst()
                }
                if let r = parts.first, (r.count == 2 && r.allSatisfy(\.isLetter)) || (r.count == 3 && r.allSatisfy(\.isNumber)) {
                    region = Region(r.uppercased())
                }
            }
        }

        public var components: Components

        public init(components: Components) { self.components = components }
        public init(identifier: String) { components = Components(identifier: identifier) }
        public init(languageCode: LanguageCode? = nil, script: Script? = nil, region: Region? = nil) {
            components = Components(languageCode: languageCode, script: script, region: region)
        }

        public var languageCode: LanguageCode? { components.languageCode }
        public var script: Script? { components.script }
        public var region: Region? { components.region }

        /// The parts it names, joined as BCP 47 writes them.
        public var minimalIdentifier: String {
            [components.languageCode?.identifier, components.script?.identifier, components.region?.identifier]
                .compactMap { $0 }.joined(separator: "-")
        }

        /// Every part, the ones left out filled with the usual ones.
        public var maximalIdentifier: String {
            let code = components.languageCode?.identifier ?? "und"
            let likely = Language._likely[code]
            var script = components.script?.identifier ?? likely?.0
            var region = components.region?.identifier ?? likely?.1
            if code == "zh" {
                if components.script == nil, let r = components.region?.identifier {
                    script = ["TW", "HK", "MO"].contains(r) ? "Hant" : "Hans"
                }
                if components.region == nil, script == "Hant" { region = "TW" }
            }
            return [code, script, region].compactMap { $0 }.joined(separator: "-")
        }

        public var parent: Language? {
            guard components.region != nil || components.script != nil else { return nil }
            var c = components
            if c.region != nil { c.region = nil } else { c.script = nil }
            return Language(components: c)
        }

        public func hasCommonParent(with language: Language) -> Bool {
            languageCode == language.languageCode
        }

        public func isEquivalent(to language: Language) -> Bool {
            maximalIdentifier == language.maximalIdentifier
        }

        public static var systemLanguages: [Language] {
            Locale.preferredLanguages.map { Language(identifier: $0) }
        }

        static let _likely: [String: (String, String)] = [
            "en": ("Latn", "US"), "ja": ("Jpan", "JP"), "zh": ("Hans", "CN"), "ko": ("Kore", "KR"),
            "fr": ("Latn", "FR"), "de": ("Latn", "DE"), "es": ("Latn", "ES"), "it": ("Latn", "IT"),
            "pt": ("Latn", "BR"), "ru": ("Cyrl", "RU"), "uk": ("Cyrl", "UA"), "ar": ("Arab", "EG"),
            "he": ("Hebr", "IL"), "fa": ("Arab", "IR"), "el": ("Grek", "GR"), "tr": ("Latn", "TR"),
            "nl": ("Latn", "NL"), "sv": ("Latn", "SE"), "nb": ("Latn", "NO"), "da": ("Latn", "DK"),
            "fi": ("Latn", "FI"), "pl": ("Latn", "PL"), "cs": ("Latn", "CZ"), "hu": ("Latn", "HU"),
            "th": ("Thai", "TH"), "vi": ("Latn", "VN"), "id": ("Latn", "ID"), "hi": ("Deva", "IN"),
            "ca": ("Latn", "ES"), "ro": ("Latn", "RO"), "sk": ("Latn", "SK"), "hr": ("Latn", "HR"),
            "bg": ("Cyrl", "BG"), "sr": ("Cyrl", "RS"), "ms": ("Latn", "MY"), "und": ("Latn", "US"),
        ]
    }

    static var _isoLanguages: [String] { (NSLocale.isoLanguageCodes() as? [String]) ?? [] }
    static var _isoRegions: [String] { [] }

    public var language: Language { Language(identifier: identifier) }

    public var region: Region? {
        let r = regionCode ?? Language.Components(identifier: identifier).region?.identifier
        return r.map { Region($0) }
    }

    public var script: Script? { Language.Components(identifier: identifier).script }

    public init(languageCode: LanguageCode? = nil, script: Script? = nil, languageRegion: Region? = nil) {
        self.init(identifier: Language(languageCode: languageCode, script: script, region: languageRegion)
            .minimalIdentifier.replacingOccurrences(of: "-", with: "_"))
    }

    public init(components: Locale.Language.Components) {
        self.init(languageCode: components.languageCode, script: components.script, languageRegion: components.region)
    }
}
