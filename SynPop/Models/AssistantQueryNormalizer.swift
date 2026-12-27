import Foundation

enum AssistantQueryNormalizer {
    private static let maxTermLength = 48
    private static let maxWordCount = 4
    private static let maxHintWordCount = 4

    private static let lookupSuffixes = [
        " kelimesi ne demek",
        " kelimesi nedir",
        " ifadesi ne demek",
        " ifadesi nedir",
        " ne anlama geliyor",
        " ne anlama gelir",
        " anlamı nedir",
        " anlamı ne",
        " anlami nedir",
        " anlami ne",
        " ne demek",
        " anlamı",
        " anlami",
        " nedir",
    ]

    private static let lookupPrefixes = [
        "what is the meaning of ",
        "meaning of ",
        "define ",
    ]

    private static let singleWordStopWords: Set<String> = [
        "merhaba", "selam", "evet", "hayir", "tamam", "tesekkur", "tesekkurler", "sagol",
        "neden", "nasil", "nedir", "ornek", "cumle", "anlat", "fark", "farki",
        "baska", "daha", "tekrar", "turkce", "ingilizce", "anlami", "demek",
        "hello", "hi", "hey", "thanks", "thank", "please", "yes", "no", "ok", "okay",
    ]

    private static let multiWordStopWords: Set<String> = [
        "merhaba", "selam", "evet", "hayir", "tamam", "tesekkur", "tesekkurler", "sagol",
        "neden", "nasil", "nedir", "ornek", "cumle", "anlat", "fark", "farki",
        "baska", "daha", "basit", "kisa", "uzun", "tekrar", "turkce", "ingilizce",
        "anlami", "demek", "ver", "yaz", "soyle", "misin", "musun", "mi", "mu",
        "bu", "bunu", "bunun", "su", "onu", "onun", "bir", "icin", "ile", "gibi",
        "cok", "az", "gecmis", "gelecek", "simdi", "zaman", "fiil", "isim", "sifat", "zarf",
        "hangi", "ne",
        "hello", "hi", "hey", "thanks", "thank", "please", "yes", "no", "ok", "okay",
        "why", "how", "what", "when", "where", "who",
        "can", "could", "would", "should", "you", "your", "me", "my",
        "this", "these", "those",
        "explain", "difference", "example", "examples", "sentence", "sentences",
        "translate", "translation", "synonym", "synonyms", "antonym", "antonyms",
        "another", "simpler", "shorter", "longer",
    ]

    static func cacheKey(
        for term: SynonymTerm,
        languageCode: String,
        groupID: String? = nil
    ) -> String {
        let base = "\(languageCode)|\(canonicalTermString(for: term))"
        if let groupID, !groupID.isEmpty {
            return "\(base)|\(groupID)"
        }
        return base
    }

    static func cacheKey(
        for lookup: AssistantTermLookup,
        languageCode: String
    ) -> String {
        cacheKey(for: lookup.term, languageCode: languageCode, groupID: lookup.groupID)
    }

    static func canonicalTermString(for term: SynonymTerm) -> String {
        let normalizedWord = normalizeSegment(term.word)
        if let hint = term.hint {
            let normalizedHint = normalizeSegment(hint)
            if !normalizedHint.isEmpty {
                return "\(normalizedWord) (\(normalizedHint))"
            }
        }
        return normalizedWord
    }

    static func resolveLookupTerm(
        from rawInput: String,
        visibleTerms: [SynonymTerm]
    ) -> SynonymTerm? {
        let (candidateText, wasExplicitLookup) = extractCandidate(from: rawInput)
        guard !candidateText.isEmpty else { return nil }

        let parsedCandidate = SynonymTerm(raw: candidateText)
        let candidateFull = canonicalTermString(for: parsedCandidate)

        if let exactVisible = visibleTerms.first(where: { canonicalTermString(for: $0) == candidateFull }) {
            return exactVisible
        }

        if parsedCandidate.hint == nil {
            let candidateWord = normalizeSegment(parsedCandidate.word)
            let matchingVisible = visibleTerms.filter { normalizeSegment($0.word) == candidateWord }
            if matchingVisible.count == 1 {
                return matchingVisible[0]
            }
        }

        guard isValidStandaloneVocabularyTerm(parsedCandidate, wasExplicitLookup: wasExplicitLookup) else {
            return nil
        }

        return SynonymTerm(raw: canonicalDisplayTerm(for: parsedCandidate))
    }

    private static func extractCandidate(from rawInput: String) -> (candidate: String, wasExplicitLookup: Bool) {
        var text = sanitizeSurface(rawInput)
        var wasExplicitLookup = false
        let trLocale = Locale(identifier: "tr_TR")

        if let prefixRange = text.range(
            of: "what does ",
            options: [.anchored, .caseInsensitive],
            locale: trLocale
        ),
           let suffixRange = text.range(
               of: " mean",
               options: [.anchored, .backwards, .caseInsensitive],
               locale: trLocale
           ),
           prefixRange.upperBound < suffixRange.lowerBound {
            text = sanitizeSurface(String(text[prefixRange.upperBound..<suffixRange.lowerBound]))
            wasExplicitLookup = true
        } else {
            for prefix in lookupPrefixes {
                if let range = text.range(
                    of: prefix,
                    options: [.anchored, .caseInsensitive],
                    locale: trLocale
                ) {
                    text = sanitizeSurface(String(text[range.upperBound...]))
                    wasExplicitLookup = true
                    break
                }
            }

            if !wasExplicitLookup {
                for suffix in lookupSuffixes {
                    if let range = text.range(
                        of: suffix,
                        options: [.anchored, .backwards, .caseInsensitive],
                        locale: trLocale
                    ) {
                        text = sanitizeSurface(String(text[..<range.lowerBound]))
                        wasExplicitLookup = true
                        break
                    }
                }
            }
        }

        return (text, wasExplicitLookup)
    }

    private static func sanitizeSurface(_ input: String) -> String {
        var text = collapseWhitespace(normalizePunctuation(input))

        let trailingMarks = CharacterSet(charactersIn: "?!.:")
        while let last = text.unicodeScalars.last, trailingMarks.contains(last) {
            text.removeLast()
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let quotePairs: [(Character, Character)] = [
            ("\"", "\""),
            ("'", "'"),
            ("“", "”"),
            ("‘", "’"),
        ]
        var strippedQuote = true
        while strippedQuote, text.count >= 2 {
            strippedQuote = false
            for (open, close) in quotePairs where text.first == open && text.last == close {
                text = String(text.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
                strippedQuote = true
                break
            }
        }

        return collapseWhitespace(text)
    }

    private static func isValidStandaloneVocabularyTerm(
        _ term: SynonymTerm,
        wasExplicitLookup: Bool
    ) -> Bool {
        let word = collapseWhitespace(normalizePunctuation(term.word))
        guard !word.isEmpty, word.count <= maxTermLength else { return false }
        guard isAllowedASCIIVocabularySegment(word) else { return false }

        let tokens = word
            .split(separator: " ")
            .map { $0.lowercased() }
        guard !tokens.isEmpty, tokens.count <= maxWordCount else { return false }

        if let hint = term.hint {
            let normalizedHint = collapseWhitespace(normalizePunctuation(hint))
            guard !normalizedHint.isEmpty, normalizedHint.count <= maxTermLength else { return false }
            guard isAllowedASCIIVocabularySegment(normalizedHint) else { return false }
            let hintTokens = normalizedHint.split(separator: " ")
            guard !hintTokens.isEmpty, hintTokens.count <= maxHintWordCount else { return false }
        }

        if !wasExplicitLookup {
            if tokens.count == 1 {
                if singleWordStopWords.contains(tokens[0]) {
                    return false
                }
            } else if tokens.contains(where: { multiWordStopWords.contains($0) }) {
                return false
            }
        }

        return true
    }

    private static func isAllowedASCIIVocabularySegment(_ segment: String) -> Bool {
        var hasLetter = false
        for scalar in segment.unicodeScalars {
            let value = scalar.value
            let isUpper = (65...90).contains(value)
            let isLower = (97...122).contains(value)
            if isUpper || isLower {
                hasLetter = true
                continue
            }
            if scalar == " " || scalar == "-" || scalar == "'" {
                continue
            }
            return false
        }
        return hasLetter
    }

    private static func canonicalDisplayTerm(for term: SynonymTerm) -> String {
        let word = collapseWhitespace(normalizePunctuation(term.word))
        if let hint = term.hint {
            let cleanHint = collapseWhitespace(normalizePunctuation(hint))
            if !cleanHint.isEmpty {
                return "\(word) (\(cleanHint))"
            }
        }
        return word
    }

    private static func normalizeSegment(_ segment: String) -> String {
        collapseWhitespace(normalizePunctuation(segment)).lowercased()
    }

    private static func normalizePunctuation(_ text: String) -> String {
        text
            .replacing("’", with: "'")
            .replacing("‘", with: "'")
    }

    private static func collapseWhitespace(_ text: String) -> String {
        text
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}
