import Foundation

public struct Pronunciation: Sendable, Hashable {
    /// The dictionary form, with syllables separated by "·".
    public let headword: String
    public let partOfSpeech: String?
    /// Merriam-Webster respelling or IPA, depending on the dictionary.
    public let text: String
}

public enum MerriamWebster {
    public enum Dictionary: String, Sendable {
        /// Written in Merriam-Webster's own symbols.
        case collegiate
        /// Written in IPA.
        case learners
    }

    /// Pronunciations of a single word; empty when the dictionary does not have it.
    /// Each answer is saved in `cache` and never requested again.
    public static func lookUp(_ word: String, in dictionary: Dictionary, key: String,
                              cache: URL) async throws -> [Pronunciation] {
        let name = word.lowercased().replacingOccurrences(of: "/", with: "_")
        let file = cache.appending(path: "\(dictionary.rawValue)-\(name).json")
        if let saved = try? Data(contentsOf: file), let known = try? parse(saved, word: word) { return known }

        var url = URL(string: "https://www.dictionaryapi.com/api/v3/references/\(dictionary.rawValue)/json")!
        url.append(path: word.lowercased())
        url.append(queryItems: [URLQueryItem(name: "key", value: key)])
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw SpeechError.service("Merriam-Webster is not available right now.")
        }
        // Parse first: a wrong key also answers with status 200 and must not be saved.
        let found = try parse(data, word: word)
        try save(data, to: file)
        return found
    }

    private static func save(_ data: Data, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
    }

    /// Splits a phrase into words to look up, keeping apostrophes and hyphens inside words.
    public static func words(in phrase: String) -> [String] {
        phrase.replacingOccurrences(of: "’", with: "'")
            .split { !($0.isLetter || $0.isNumber || $0 == "'" || $0 == "-") }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "'-")) }
            .filter { !$0.isEmpty }
    }

    static func parse(_ data: Data, word: String) throws -> [Pronunciation] {
        // An unknown word returns a list of spelling suggestions instead of entries.
        if (try? JSONDecoder().decode([String].self, from: data)) != nil { return [] }
        guard let entries = try? JSONDecoder().decode([Entry].self, from: data) else {
            // A wrong key returns a plain sentence with status 200.
            let message = String(decoding: data.prefix(200), as: UTF8.self)
            throw SpeechError.service("Merriam-Webster: \(message)")
        }

        func plain(_ s: String) -> String { s.replacingOccurrences(of: "*", with: "").lowercased() }
        let target = word.lowercased()
        func collect(_ spelling: String, _ sounds: [Sound]?, _ kind: String?) -> [Pronunciation] {
            (sounds ?? []).compactMap { sound in
                guard let text = sound.ipa ?? sound.mw else { return nil }
                return Pronunciation(headword: spelling.replacingOccurrences(of: "*", with: "·"),
                                     partOfSpeech: kind, text: text)
            }
        }

        // Best first: the word itself, then an inflected or derived form ("caches"),
        // then the base word it belongs to.
        var found = entries.filter { plain($0.hwi.hw) == target }
            .flatMap { collect($0.hwi.hw, $0.hwi.prs, $0.fl) }
        if found.isEmpty {
            found = entries.flatMap { entry in
                (entry.ins ?? []).filter { plain($0.form ?? "") == target }
                    .flatMap { collect($0.form ?? "", $0.prs, entry.fl) }
                + (entry.uros ?? []).filter { plain($0.ure) == target }
                    .flatMap { collect($0.ure, $0.prs, $0.fl) }
            }
        }
        if found.isEmpty {
            found = entries.first { $0.meta.stems.contains { $0.lowercased() == target } && $0.hwi.prs != nil }
                .map { collect($0.hwi.hw, $0.hwi.prs, $0.fl) } ?? []
        }
        // A noun and a verb that sound the same need only one line.
        var seen = Set<String>()
        return found.filter { seen.insert($0.text).inserted }
    }

    private struct Entry: Decodable {
        struct Meta: Decodable { let stems: [String] }
        struct Headword: Decodable { let hw: String; let prs: [Sound]? }
        struct Inflection: Decodable {
            let form: String?
            let prs: [Sound]?
            enum CodingKeys: String, CodingKey { case form = "if", prs }
        }
        struct RunOn: Decodable { let ure: String; let fl: String?; let prs: [Sound]? }
        let meta: Meta
        let hwi: Headword
        let fl: String?
        let ins: [Inflection]?
        let uros: [RunOn]?
    }

    private struct Sound: Decodable {
        let mw: String?
        let ipa: String?
    }
}
