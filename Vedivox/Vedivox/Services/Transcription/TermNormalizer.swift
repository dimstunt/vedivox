import Foundation

/// Post-processing for ASR output: restores the letter «ё» and rewrites
/// transliterated technical terms back to their canonical spelling.
///
/// Two independent fixes, both cheap and model-free.
///
/// **1. The «ё» fix.** Parakeet TDT v3's vocabulary has 8192 tokens, 1161 of
/// them containing Cyrillic — and not a single one contains «ё». Even the rare
/// hard sign «ъ» is there (28 tokens); «ё» is not. So every «ё» the model hears
/// falls into token id 0, which is `<unk>`, and that literal leaks into the
/// transcript: `Вс<unk>` for «Всё», `ещ<unk>` for «ещё», `ч<unk>` for «чё».
/// Measured on the production database: 126 literal `<unk>` occurrences and
/// **zero** «ё» across 109 310 segments / 4 million characters.
///
/// **2. Term normalization.** The same model transliterates English technical
/// terms into Cyrillic: «дашборд» for dashboard, «гитхаб» for GitHub, «майлстоун»
/// for milestone. Measured over the production corpus, several terms come out
/// latin **0 %** of the time (dashboard 0/84, milestone 0/28).
///
/// FluidAudio ships CTC vocabulary boosting that looks like it should fix this,
/// but it does not: its candidate matching is plain Levenshtein over normalized
/// strings, so `similarity("малстоуны", "milestones") == 0` and the candidate is
/// rejected before any acoustic check runs. Adding Cyrillic aliases to *its*
/// dictionary makes matters far worse — verified by running it — because the
/// acoustic guard degenerates (Cyrillic tokenizes to `<unk>`, scoring −inf, so
/// "replace" always wins) and unrelated Russian words get overwritten with
/// dictionary terms («рабочее», «графики»). Hence this local, auditable pass instead.
enum TermNormalizer {

    // MARK: - Vocabulary

    /// One canonical term plus the misspellings that should collapse into it.
    struct Term: Sendable, Equatable {
        let canonical: String
        /// Normalized match forms — the canonical spelling and every alias.
        let forms: [String]
        /// Aliases of 2–3 letters: matched exactly, never fuzzily. Only plain
        /// words, or an alias «VM+» would rewrite every «vm».
        let shortForms: Set<String>
        /// The canonical spelling when it is several words, else nil.
        let canonicalPhrase: Phrase?
        /// Aliases of several words, matched as a sequence.
        let aliasPhrases: [Phrase]

        init(canonical: String, aliases: [String]) {
            self.canonical = canonical
            forms = ([canonical] + aliases).map(TermNormalizer.normalizeForMatching)
            shortForms = Set(aliases.map { $0.lowercased() }.filter {
                (2 ..< TermNormalizer.minimumWordLength).contains($0.count)
                    && $0.allSatisfy { $0.isLetter || $0.isNumber }
            })
            canonicalPhrase = Phrase(canonical)
            aliasPhrases = aliases.compactMap(Phrase.init)
        }
    }

    /// Text cut into words and what stands around them: `gaps[i]` precedes
    /// `words[i]`, the last gap ends the text.
    struct Tokens: Sendable, Equatable {
        private(set) var words: [String] = []
        private(set) var gaps = [""]

        init(_ text: String) {
            var inWord = false
            for character in text {
                if character.isLetter || character.isNumber {
                    if !inWord {
                        words.append("")
                        gaps.append("")
                    }
                    words[words.count - 1].append(character)
                    inWord = true
                } else {
                    gaps[gaps.count - 1].append(character)
                    inWord = false
                }
            }
        }
    }

    /// A vocabulary form of two or more words.
    struct Phrase: Sendable, Equatable {
        let words: [String]
        /// What the vocabulary has between the words: `gaps[i]` follows `words[i]`.
        let gaps: [String]

        init?(_ form: String) {
            let tokens = Tokens(form.lowercased())
            guard tokens.words.count > 1 else { return nil }
            words = tokens.words
            gaps = Array(tokens.gaps[1 ..< tokens.words.count])
        }
    }

    struct Vocabulary: Sendable, Equatable {
        let terms: [Term]
        /// Lines with no term before the colon.
        var skippedLines = 0

        static let empty = Vocabulary(terms: [])
        var isEmpty: Bool { terms.isEmpty }

        /// Parses the on-disk format: one term per line, `#` starts a comment,
        /// aliases follow a colon and are comma-separated.
        ///
        ///     milestone: майлстоун, малстоун
        ///     dashboard: дашборд
        static func parse(_ contents: String) -> Vocabulary {
            var terms: [Term] = []
            var skippedLines = 0
            for rawLine in contents.split(separator: "\n", omittingEmptySubsequences: false) {
                let line = rawLine.trimmingCharacters(in: .whitespaces)
                guard !line.isEmpty, !line.hasPrefix("#") else { continue }

                let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).map {
                    $0.trimmingCharacters(in: .whitespaces)
                }
                guard let canonical = parts.first, !canonical.isEmpty else {
                    skippedLines += 1
                    continue
                }

                let aliases: [String]
                if parts.count > 1 {
                    aliases = parts[1]
                        .split(separator: ",")
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                        .filter { !$0.isEmpty }
                } else {
                    aliases = []
                }
                terms.append(Term(canonical: canonical, aliases: aliases))
            }
            return Vocabulary(terms: terms, skippedLines: skippedLines)
        }

        static func load(from url: URL) -> Vocabulary {
            guard let contents = try? String(contentsOf: url, encoding: .utf8) else {
                return .empty
            }
            return parse(contents)
        }
    }

    // MARK: - On-disk vocabulary

    /// `~/Library/Application Support/Vedivox/vocabulary/terms.txt`
    ///
    /// A plain file rather than a table: `DatabaseManager` runs with
    /// `eraseDatabaseOnSchemaChange` in DEBUG, which would wipe a hand-curated
    /// word list on every schema tweak. A file also stays editable in any
    /// editor and diffable in git.
    static var vocabularyDirectory: URL { DataDirectory.vocabulary }

    static var vocabularyURL: URL {
        vocabularyDirectory.appendingPathComponent("terms.txt")
    }

    /// Loads the user's vocabulary, seeding the file on first run.
    static func loadVocabulary() -> Vocabulary {
        let url = vocabularyURL
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(
                at: vocabularyDirectory, withIntermediateDirectories: true
            )
            try? seedContents.write(to: url, atomically: true, encoding: .utf8)
        }
        return Vocabulary.load(from: url)
    }

    /// What a new user's file starts as: instructions and examples that are
    /// commented out. Live entries apply to every transcript and to dictated
    /// text pasted into other apps, so a term the user did not choose rewrote
    /// their speech until they found the file.
    static let seedContents = """
        # Vedivox term vocabulary — fixes how terms and names are spelled in
        # transcripts and in dictation.
        #
        # Format:  canonical: alias1, alias2
        # Lines starting with # are ignored. Aliases are optional.
        #
        # Matching is fuzzy, so word forms need not be listed: «дашборды» is
        # pulled to the alias «дашборд» by itself. Short words are the
        # exception (6 letters or fewer are matched strictly): list their
        # forms one by one, as Docker does below. Aliases of 2–3 letters work
        # too, as whole words only; a single letter is ignored.
        #
        # A term or an alias may be several words. They match one after another,
        # with a space or a hyphen between them, each by the rules above.
        #
        # Careful with short and frequent words: an alias that looks like an
        # ordinary word rewrites normal speech. Do not add «прод», «релиз», «баг».
        #
        # Examples — remove the leading "# " to switch one on:
        #
        # Docker: докер, докера, докеру, докере, докером
        # GitHub: гитхаб, гитхап, гидхаб
        # dashboard: дашборд, дэшборд
        # Kubernetes: кубернетес, кубернетис
        # PostgreSQL: постгрес, постгре
        # API: апи, эй пи ай
        # pull request: пулл реквест, пул реквест

        """

    // MARK: - Thresholds

    /// Minimum similarity for a replacement. Deliberately stricter than
    /// FluidAudio's 0.50–0.60: there is no acoustic verification here, so the
    /// string threshold is the only guard.
    static let similarityThreshold: Float = 0.80

    /// Short words are far likelier to collide with ordinary Russian — at 0.80
    /// «покер» matches the Docker alias «докер» (one edit out of five). Words
    /// this short must match nearly exactly.
    static let shortWordLength = 6
    static let shortWordThreshold: Float = 0.92

    /// Words shorter than this match an alias exactly or not at all.
    static let minimumWordLength = 4

    /// Common Russian words that are never technical terms. Without this,
    /// single-edit neighbours of an alias get rewritten.
    static let protectedWords: Set<String> = [
        "стена", "стены", "стене", "арена", "антенна", "работа", "рабочее",
        "задача", "задачи", "задачу", "график", "графики", "графике",
        "сейчас", "значит", "конечно", "сергей", "елена", "алена", "афины",
        "машина", "причина", "картина", "команда", "минута", "минуты",
    ]

    // MARK: - Public API

    /// Applies both fixes to a segment list, preserving the pre-normalization
    /// text in `originalText` so the change stays reversible.
    ///
    /// `isEdited` is deliberately left alone: it drives the "edited by hand"
    /// badge in the transcript UI, and an automatic rewrite is not a hand edit.
    static func apply(
        to segments: [TranscriptSegment],
        vocabulary: Vocabulary
    ) -> [TranscriptSegment] {
        var replacements = 0
        let result = segments.map { segment in
            let (rewritten, count) = rewrite(segment.text, vocabulary: vocabulary)
            replacements += count
            guard rewritten != segment.text else { return segment }

            var updated = segment
            if updated.originalText == nil {
                updated.originalText = segment.text
            }
            updated.text = rewritten
            return updated
        }
        Log.info(summary(vocabulary: vocabulary, replacements: replacements))
        return result
    }

    /// The log line of one pass: shows whether the file was read and whether
    /// its terms did anything. «ё» restoration is not counted.
    static func summary(vocabulary: Vocabulary, replacements: Int) -> String {
        let skipped = vocabulary.skippedLines > 0 ? " (\(vocabulary.skippedLines) unreadable lines skipped)" : ""
        return "vocabulary: \(vocabulary.terms.count) terms\(skipped), \(replacements) replacements"
    }

    /// Runs the «ё» restoration followed by vocabulary normalization.
    static func normalize(_ text: String, vocabulary: Vocabulary) -> String {
        rewrite(text, vocabulary: vocabulary).text
    }

    /// `normalize`, plus how many vocabulary replacements it made.
    static func rewrite(_ text: String, vocabulary: Vocabulary) -> (text: String, replacements: Int) {
        let withYo = restoreYo(in: text)
        guard !vocabulary.isEmpty else { return (withYo, 0) }
        return normalizeTerms(in: withYo, vocabulary: vocabulary)
    }

    // MARK: - «ё» restoration

    /// Replaces the literal `<unk>` token with «ё».
    ///
    /// Capitalization is inferred from position: `<unk>` opening a sentence
    /// becomes «Ё», everywhere else «ё». In practice the model emits it
    /// mid-word («Вс<unk>», «ещ<unk>»), where lowercase is always right.
    ///
    /// **This is the whole of it, deliberately.** The model does not always emit
    /// `<unk>` where «ё» belongs — it sometimes emits a plain «е», and «еще»,
    /// «Че», «Все» come out of a dictation unfixed. Going further would mean a
    /// dictionary of words whose «ё»-less spelling is never valid, and the user
    /// decided against it (2026-08-10): the gain is cosmetic and the risk is
    /// not, because «все» and «всё» are different words and a rewrite would
    /// change meaning. Do not «finish» this by adding fuzzy ёфикация.
    static func restoreYo(in text: String) -> String {
        guard text.contains("<unk>") else { return text }

        var result = ""
        result.reserveCapacity(text.count)
        var remainder = Substring(text)

        while let range = remainder.range(of: "<unk>") {
            result += remainder[remainder.startIndex ..< range.lowerBound]
            let after = remainder[range.upperBound...].first
            // Only inside a Russian word: the model emits `<unk>` for other
            // letters it lacks too (#3).
            if isCyrillic(result.last) || isCyrillic(after) {
                result.append(startsSentence(result) ? "Ё" : "ё")
            } else {
                result += "<unk>"
            }
            remainder = remainder[range.upperBound...]
        }
        result += remainder
        return result
    }

    private static func isCyrillic(_ character: Character?) -> Bool {
        character?.unicodeScalars.first.map { (0x0400 ... 0x04FF).contains($0.value) } ?? false
    }

    /// True when the text so far ends at a sentence boundary.
    private static func startsSentence(_ textSoFar: String) -> Bool {
        for character in textSoFar.reversed() {
            if character.isWhitespace { continue }
            return character == "." || character == "!" || character == "?"
        }
        return true // nothing before it — start of the segment
    }

    // MARK: - Term normalization

    private static func normalizeTerms(
        in text: String, vocabulary: Vocabulary
    ) -> (text: String, replacements: Int) {
        let tokens = Tokens(text)
        let normalized = tokens.words.map(normalizeForMatching)
        var result = tokens.gaps[0]
        result.reserveCapacity(text.count)
        var replacements = 0
        var index = 0

        while index < tokens.words.count {
            var length = 1
            var replacement: String?
            if let phrase = phraseMatch(at: index, normalized: normalized, gaps: tokens.gaps, vocabulary: vocabulary) {
                length = phrase.length
                replacement = phrase.replacement
            } else if !isContractionPart(index, tokens: tokens) {
                replacement = bestReplacement(for: tokens.words[index], vocabulary: vocabulary)
            }

            if let replacement {
                result += replacement
                replacements += 1
            } else {
                result += tokens.words[index]
                for next in index + 1 ..< index + length {
                    result += tokens.gaps[next] + tokens.words[next]
                }
            }
            index += length
            result += tokens.gaps[index]
        }
        return (result, replacements)
    }

    /// The «ve» of «we've» is not a word a short alias may claim.
    private static func isContractionPart(_ index: Int, tokens: Tokens) -> Bool {
        guard tokens.words[index].count < minimumWordLength else { return false }
        let apostrophes = ["'", "’"]
        return (index > 0 && apostrophes.contains(tokens.gaps[index]))
            || (index + 1 < tokens.words.count && apostrophes.contains(tokens.gaps[index + 1]))
    }

    /// The longest vocabulary phrase starting at `index`. A nil `replacement`
    /// means the words are already canonical and stay as they are.
    private static func phraseMatch(
        at index: Int, normalized: [String], gaps: [String], vocabulary: Vocabulary
    ) -> (length: Int, replacement: String?)? {
        var best: (length: Int, replacement: String?, score: Float)?

        func consider(_ phrase: Phrase, replacement: String?) {
            let length = phrase.words.count
            guard index + length <= normalized.count, length >= best?.length ?? 0 else { return }

            var total: Float = 0
            for offset in 0 ..< length {
                if offset > 0 {
                    // Not across a comma or a full stop, unless the form has one («Node.js»).
                    let gap = gaps[index + offset]
                    guard gap == "-" || gap == phrase.gaps[offset - 1] || gap.allSatisfy(\.isWhitespace)
                    else { return }
                }
                let word = normalized[index + offset]
                let form = phrase.words[offset]
                if word == form {
                    total += 1
                    continue
                }
                // The canonical spelling only shields itself: fuzzily, it would
                // turn «pull requests» into «pull request».
                guard replacement != nil, word.count >= minimumWordLength, !protectedWords.contains(word)
                else { return }
                let score = similarity(word, form)
                guard score >= threshold(for: word) else { return }
                total += score
            }

            let score = total / Float(length)
            if let best, best.length == length, best.score >= score { return }
            best = (length, replacement, score)
        }

        // Canonical spellings first: on a tie they win.
        for term in vocabulary.terms {
            if let phrase = term.canonicalPhrase { consider(phrase, replacement: nil) }
        }
        for term in vocabulary.terms {
            for phrase in term.aliasPhrases { consider(phrase, replacement: term.canonical) }
        }
        return best.map { ($0.length, $0.replacement) }
    }

    private static func threshold(for word: String) -> Float {
        word.count <= shortWordLength ? shortWordThreshold : similarityThreshold
    }

    /// Returns the canonical spelling when `word` is a close enough match to one
    /// of the vocabulary forms, otherwise nil.
    static func bestReplacement(for word: String, vocabulary: Vocabulary) -> String? {
        let normalized = normalizeForMatching(word)
        guard normalized.count >= minimumWordLength else {
            if vocabulary.terms.contains(where: { $0.forms.first == normalized }) { return nil }
            return vocabulary.terms.first { $0.shortForms.contains(normalized) }?.canonical
        }
        guard !protectedWords.contains(normalized) else { return nil }

        let threshold = Self.threshold(for: normalized)

        var best: (canonical: String, score: Float)?
        for term in vocabulary.terms {
            // Already spelled canonically — nothing to do.
            if normalized == normalizeForMatching(term.canonical) { return nil }
            for form in term.forms {
                let score = similarity(normalized, form)
                guard score >= threshold else { continue }
                if best == nil || score > best!.score {
                    best = (term.canonical, score)
                }
            }
        }
        return best?.canonical
    }

    // MARK: - String similarity

    /// Letters and digits only, lowercased.
    static func normalizeForMatching(_ word: String) -> String {
        String(word.lowercased().filter { $0.isLetter || $0.isNumber })
    }

    /// `1 - distance / max(len)`, the same shape FluidAudio uses.
    static func similarity(_ lhs: String, _ rhs: String) -> Float {
        if lhs == rhs { return 1.0 }
        if lhs.isEmpty || rhs.isEmpty { return 0.0 }
        let distance = levenshtein(Array(lhs), Array(rhs))
        return 1.0 - Float(distance) / Float(max(lhs.count, rhs.count))
    }

    static func levenshtein(_ lhs: [Character], _ rhs: [Character]) -> Int {
        if lhs.isEmpty { return rhs.count }
        if rhs.isEmpty { return lhs.count }

        var previous = Array(0 ... rhs.count)
        var current = [Int](repeating: 0, count: rhs.count + 1)

        for i in 1 ... lhs.count {
            current[0] = i
            for j in 1 ... rhs.count {
                let substitution = previous[j - 1] + (lhs[i - 1] == rhs[j - 1] ? 0 : 1)
                current[j] = min(previous[j] + 1, current[j - 1] + 1, substitution)
            }
            swap(&previous, &current)
        }
        return previous[rhs.count]
    }
}
