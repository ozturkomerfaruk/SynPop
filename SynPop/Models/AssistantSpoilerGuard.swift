import Foundation

nonisolated struct AssistantSpoilerGuard: Sendable {
    private struct ForbiddenPhrase: Sendable {
        let headVariants: Set<String>
        let tailTokens: [String]
    }

    private let forbiddenWords: Set<String>
    private let forbiddenPhrases: [ForbiddenPhrase]

    var isActive: Bool {
        !forbiddenWords.isEmpty || !forbiddenPhrases.isEmpty
    }

    init(lookup: AssistantTermLookup) {
        self.init(targetTerm: lookup.term, siblingTerms: lookup.siblingTerms)
    }

    init(targetTerm: SynonymTerm, siblingTerms: [SynonymTerm]) {
        guard !siblingTerms.isEmpty else {
            self.forbiddenWords = []
            self.forbiddenPhrases = []
            return
        }

        let targetTokens = Self.tokenize(targetTerm.word)
        var targetVariants: Set<String> = []
        for token in targetTokens {
            targetVariants.formUnion(Self.morphologicalVariants(of: token))
        }

        var words: Set<String> = []
        var phrases: [ForbiddenPhrase] = []

        for sibling in siblingTerms {
            let siblingTokens = Self.tokenize(sibling.word)
            guard !siblingTokens.isEmpty else { continue }

            if siblingTokens.count == 1 {
                let word = siblingTokens[0]
                if !targetVariants.contains(word) {
                    words.formUnion(Self.morphologicalVariants(of: word))
                }
                continue
            }

            Self.appendPhrase(siblingTokens, to: &phrases)
            if siblingTokens.first == "be", siblingTokens.count >= 2 {
                let withoutBe = Array(siblingTokens.dropFirst())
                if withoutBe.count == 1 {
                    let word = withoutBe[0]
                    if !targetVariants.contains(word) && !Self.lightWords.contains(word) {
                        words.formUnion(Self.morphologicalVariants(of: word))
                    }
                } else {
                    Self.appendPhrase(withoutBe, to: &phrases)
                }
            }

            for token in siblingTokens {
                guard token.count >= 3,
                      !targetVariants.contains(token),
                      !Self.lightWords.contains(token) else {
                    continue
                }
                words.formUnion(Self.morphologicalVariants(of: token))
            }
        }

        self.forbiddenWords = words.subtracting(targetVariants)
        self.forbiddenPhrases = phrases
    }

    func containsSpoiler(in text: String) -> Bool {
        guard isActive, !text.isEmpty else { return false }
        let tokens = Self.tokenize(text)
        guard !tokens.isEmpty else { return false }

        for token in tokens where forbiddenWords.contains(token) {
            return true
        }

        for phrase in forbiddenPhrases {
            let phraseLength = 1 + phrase.tailTokens.count
            guard tokens.count >= phraseLength else { continue }
            let lastStart = tokens.count - phraseLength
            for start in 0...lastStart {
                guard phrase.headVariants.contains(tokens[start]) else { continue }
                var matched = true
                for offset in 0..<phrase.tailTokens.count {
                    if tokens[start + 1 + offset] != phrase.tailTokens[offset] {
                        matched = false
                        break
                    }
                }
                if matched {
                    return true
                }
            }
        }

        return false
    }

    private static func appendPhrase(_ tokens: [String], to phrases: inout [ForbiddenPhrase]) {
        guard let first = tokens.first, tokens.count >= 2 else { return }
        phrases.append(
            ForbiddenPhrase(
                headVariants: morphologicalVariants(of: first),
                tailTokens: Array(tokens.dropFirst())
            )
        )
    }

    private static func tokenize(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        current.reserveCapacity(16)

        for scalar in text.lowercased().unicodeScalars {
            if CharacterSet.letters.contains(scalar) {
                current.unicodeScalars.append(scalar)
            } else if !current.isEmpty {
                result.append(current)
                current.removeAll(keepingCapacity: true)
            }
        }
        if !current.isEmpty {
            result.append(current)
        }
        return result
    }

    private static func morphologicalVariants(of rawToken: String) -> Set<String> {
        let token = rawToken.lowercased()
        guard !token.isEmpty else { return [] }

        var stems: Set<String> = [token]
        if let irregularGroup = irregularFamilies[token] {
            stems.formUnion(irregularGroup)
        }

        // Recover likely base stem when a sibling term itself is stored as a participle (e.g. "burdened", "scattered").
        if token.count >= 5 {
            if token.hasSuffix("ied") {
                stems.insert(String(token.dropLast(3)) + "y")
            } else if token.hasSuffix("ed") {
                let withoutEd = String(token.dropLast(2))
                stems.insert(withoutEd)
                stems.insert(String(token.dropLast(1)))
                if withoutEd.count >= 3,
                   let last = withoutEd.last,
                   withoutEd.dropLast().last == last {
                    stems.insert(String(withoutEd.dropLast()))
                }
            } else if token.hasSuffix("ing"), token.count >= 6 {
                let withoutIng = String(token.dropLast(3))
                stems.insert(withoutIng)
                stems.insert(withoutIng + "e")
            }
        }

        var variants = stems
        for stem in stems {
            if let irregularGroup = irregularFamilies[stem] {
                variants.formUnion(irregularGroup)
            }
            guard stem.count >= 2 else { continue }

            variants.insert(stem + "s")
            variants.insert(stem + "es")

            if stem.hasSuffix("e") {
                variants.insert(stem + "d")
                if stem.count >= 3 {
                    variants.insert(String(stem.dropLast()) + "ing")
                }
            } else if stem.hasSuffix("y"), stem.count >= 3, !isVowel(stem[stem.index(stem.endIndex, offsetBy: -2)]) {
                let base = String(stem.dropLast())
                variants.insert(base + "ies")
                variants.insert(base + "ied")
                variants.insert(stem + "ing")
            } else {
                variants.insert(stem + "ed")
                variants.insert(stem + "ing")
                if stem.count >= 3,
                   let last = stem.last,
                   !isVowel(last),
                   last != "w", last != "x", last != "y",
                   isVowel(stem[stem.index(stem.endIndex, offsetBy: -2)]) {
                    variants.insert(stem + String(last) + "ed")
                    variants.insert(stem + String(last) + "ing")
                }
            }
        }

        return variants
    }

    private static func isVowel(_ character: Character) -> Bool {
        switch character {
        case "a", "e", "i", "o", "u":
            return true
        default:
            return false
        }
    }

    private static let lightWords: Set<String> = [
        "a", "an", "the",
        "be", "is", "are", "was", "were", "been", "being",
        "have", "has", "had", "do", "does", "did",
        "to", "of", "in", "on", "at", "by", "for", "from", "with", "into", "onto",
        "up", "down", "out", "off", "over", "under", "away", "back", "about", "after",
        "around", "through", "across", "along", "behind", "beyond", "without", "within",
        "as", "or", "and", "but", "if", "not", "no", "nor",
        "get", "make", "take", "give", "put", "set", "go", "come", "keep", "hold",
        "turn", "run", "fall", "pull", "cut", "look", "work", "play", "move", "bring",
        "call", "hand", "head", "way", "time", "part", "thing", "one", "ones", "own",
        "person", "people", "someone", "something", "place", "state", "point", "act",
        "fact", "case", "line", "side", "end", "form", "kind", "sort", "type", "level",
        "high", "low", "big", "small", "long", "short", "full", "clear", "close", "open",
        "hard", "soft", "good", "bad", "new", "old", "very", "more", "most", "much",
        "many", "some", "any", "all", "each", "great", "major", "minor", "deep", "wide",
        "strong", "weak", "heavy", "light", "fast", "slow", "true", "real", "free",
        "right", "left", "well", "still", "even", "just", "only", "also", "then", "now",
    ]

    private static let irregularFamilies: [String: Set<String>] = {
        let groups: [Set<String>] = [
            ["be", "is", "are", "was", "were", "been", "being"],
            ["bear", "bears", "bore", "borne", "bearing"],
            ["beat", "beats", "beaten", "beating"],
            ["become", "becomes", "became", "becoming"],
            ["begin", "begins", "began", "begun", "beginning"],
            ["bend", "bends", "bent", "bending"],
            ["bind", "binds", "bound", "binding"],
            ["break", "breaks", "broke", "broken", "breaking"],
            ["bring", "brings", "brought", "bringing"],
            ["build", "builds", "built", "building"],
            ["burst", "bursts", "bursting"],
            ["catch", "catches", "caught", "catching"],
            ["choose", "chooses", "chose", "chosen", "choosing"],
            ["cling", "clings", "clung", "clinging"],
            ["come", "comes", "came", "coming"],
            ["cut", "cuts", "cutting"],
            ["deal", "deals", "dealt", "dealing"],
            ["dig", "digs", "dug", "digging"],
            ["draw", "draws", "drew", "drawn", "drawing"],
            ["drive", "drives", "drove", "driven", "driving"],
            ["fall", "falls", "fell", "fallen", "falling"],
            ["find", "finds", "found", "finding"],
            ["flee", "flees", "fled", "fleeing"],
            ["forgo", "forgoes", "forwent", "forgone", "forgoing"],
            ["get", "gets", "got", "gotten", "getting"],
            ["give", "gives", "gave", "given", "giving"],
            ["go", "goes", "went", "gone", "going"],
            ["grow", "grows", "growing", "grew", "grown"],
            ["hold", "holds", "held", "holding"],
            ["keep", "keeps", "kept", "keeping"],
            ["lay", "lays", "laid", "laying"],
            ["lead", "leads", "led", "leading"],
            ["leave", "leaves", "left", "leaving"],
            ["let", "lets", "letting"],
            ["lie", "lies", "lay", "lain", "lying"],
            ["lose", "loses", "lost", "losing"],
            ["make", "makes", "made", "making"],
            ["meet", "meets", "met", "meeting"],
            ["overcome", "overcomes", "overcame", "overcoming"],
            ["overrun", "overruns", "overran", "overrunning"],
            ["overtake", "overtakes", "overtook", "overtaken", "overtaking"],
            ["pay", "pays", "paid", "paying"],
            ["put", "puts", "putting"],
            ["rise", "rises", "rose", "risen", "rising"],
            ["run", "runs", "ran", "running"],
            ["seek", "seeks", "sought", "seeking"],
            ["send", "sends", "sent", "sending"],
            ["set", "sets", "setting"],
            ["shake", "shakes", "shook", "shaken", "shaking"],
            ["shed", "sheds", "shedding"],
            ["shrink", "shrinks", "shrank", "shrunk", "shrinking"],
            ["shut", "shuts", "shutting"],
            ["sink", "sinks", "sank", "sunk", "sinking"],
            ["split", "splits", "splitting"],
            ["spread", "spreads", "spreading"],
            ["spring", "springs", "sprang", "sprung", "springing"],
            ["stand", "stands", "stood", "standing"],
            ["stick", "sticks", "stuck", "sticking"],
            ["strike", "strikes", "struck", "striking"],
            ["strive", "strives", "strove", "striven", "striving"],
            ["sweep", "sweeps", "swept", "sweeping"],
            ["take", "takes", "took", "taken", "taking"],
            ["tear", "tears", "tore", "torn", "tearing"],
            ["throw", "throws", "threw", "thrown", "throwing"],
            ["undergo", "undergoes", "underwent", "undergone", "undergoing"],
            ["understand", "understands", "understood", "understanding"],
            ["undertake", "undertakes", "undertook", "undertaken", "undertaking"],
            ["uphold", "upholds", "upheld", "upholding"],
            ["wear", "wears", "wore", "worn", "wearing"],
            ["win", "wins", "won", "winning"],
            ["withdraw", "withdraws", "withdrew", "withdrawn", "withdrawing"],
            ["withhold", "withholds", "withheld", "withholding"],
            ["withstand", "withstands", "withstood", "withstanding"],
        ]

        var map: [String: Set<String>] = [:]
        for group in groups {
            for word in group {
                map[word, default: []].formUnion(group)
            }
        }
        return map
    }()
}
