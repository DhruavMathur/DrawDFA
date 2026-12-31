import Foundation

/// Difficulty tier derived from a minimized DFA's state count.
enum DFADifficulty: String, Codable, Equatable, Sendable {
    case easy    // 2...3 minimized states
    case medium  // 4...5 minimized states
    case hard    // 6+ minimized states

    static func from(stateCount: Int) -> DFADifficulty {
        if stateCount <= 3 { return .easy }
        if stateCount <= 5 { return .medium }
        return .hard
    }
}

/// Controls whether a generated puzzle uses a single atom, a complement, or a two-atom combination.
enum PuzzleCombinationMode: String, CaseIterable, Codable, Equatable, Sendable {
    case single
    case not
    case and
    case or

    /// Balanced shuffled bag keeping single puzzles common while mixing in complements and combos.
    static let defaultBag: [PuzzleCombinationMode] = [.single, .single, .and, .or, .not]
}

/// Supported regular-language puzzle families mapped 1:1 to `ReferenceDFA` atomic builders.
enum PuzzleArchetype: String, CaseIterable, Codable, Equatable, Sendable {
    case contains
    case forbids
    case startsWith
    case endsWith
    case countMod
    case strictAlternation
    case lexicalOrder
    case tokenPrefix
}

/// A single card drawn from `PuzzleScheduler`'s shuffled bag.
struct PuzzleCard: Equatable, Sendable {
    /// Sorted, deduplicated alphabet symbols for this puzzle.
    let alphabet: [Character]
    let archetype: PuzzleArchetype

    init(alphabet: [Character], archetype: PuzzleArchetype) {
        self.alphabet = Array(Set(alphabet)).sorted()
        self.archetype = archetype
    }

    var formattedAlphabet: String {
        "{ " + alphabet.map { String($0) }.joined(separator: ", ") + " }"
    }
}

/// Typed parameter bundle serving as the single source of truth for both the
/// exact `ReferenceDFA` and the formal player-facing rule description.
indirect enum PuzzleRecipe: Equatable, Sendable {
    case contains(String)
    case forbids(String)
    case startsWith(String)
    case endsWith(String)
    case countMod(symbol: Character, modulus: Int, remainder: Int)
    case strictAlternation(first: Character, second: Character)
    case lexicalOrder
    case tokenPrefix(leadingSymbols: [Character])
    case not(PuzzleRecipe)
    case and(PuzzleRecipe, PuzzleRecipe)
    case or(PuzzleRecipe, PuzzleRecipe)

    func buildDFA(alphabet: [Character]) throws -> ReferenceDFA {
        switch self {
        case .contains(let sub):
            return try ReferenceDFA.contains(sub, alphabet: alphabet)
        case .forbids(let sub):
            return try ReferenceDFA.forbids(sub, alphabet: alphabet)
        case .startsWith(let prefix):
            return try ReferenceDFA.startsWith(prefix, alphabet: alphabet)
        case .endsWith(let suffix):
            return try ReferenceDFA.endsWith(suffix, alphabet: alphabet)
        case .countMod(let symbol, let modulus, let remainder):
            return try ReferenceDFA.countMod(symbol: symbol, modulus: modulus, remainder: remainder, alphabet: alphabet)
        case .strictAlternation(let first, let second):
            return try ReferenceDFA.strictAlternation(first: first, second: second, alphabet: alphabet)
        case .lexicalOrder:
            return try ReferenceDFA.lexicalOrder(alphabet: alphabet)
        case .tokenPrefix(let leading):
            return try ReferenceDFA.tokenPrefix(leadingSymbols: leading, alphabet: alphabet)
        case .not(let inner):
            return try inner.buildDFA(alphabet: alphabet).complement()
        case .and(let left, let right):
            let lhs = try left.buildDFA(alphabet: alphabet)
            let rhs = try right.buildDFA(alphabet: alphabet)
            return try lhs.intersect(rhs)
        case .or(let left, let right):
            let lhs = try left.buildDFA(alphabet: alphabet)
            let rhs = try right.buildDFA(alphabet: alphabet)
            return try lhs.union(rhs)
        }
    }

    func defaultTitle() -> String {
        switch self {
        case .contains(let sub):
            return "Contains '\(sub)'"
        case .forbids(let sub):
            return "Forbids '\(sub)'"
        case .startsWith(let prefix):
            return "Starts with '\(prefix)'"
        case .endsWith(let suffix):
            return "Ends with '\(suffix)'"
        case .countMod(let symbol, let modulus, let remainder):
            if modulus == 2 {
                return remainder == 0 ? "Even '\(symbol)'s" : "Odd '\(symbol)'s"
            }
            return "'\(symbol)' Count mod \(modulus) = \(remainder)"
        case .strictAlternation(let first, let second):
            return "Alternating '\(first)' & '\(second)'"
        case .lexicalOrder:
            return "Lexical Order"
        case .tokenPrefix:
            return "Identifier Prefix"
        case .not(let inner):
            return "NOT (\(inner.defaultTitle()))"
        case .and(let left, let right):
            return "\(left.defaultTitle()) AND \(right.defaultTitle())"
        case .or(let left, let right):
            return "\(left.defaultTitle()) OR \(right.defaultTitle())"
        }
    }

    func formalRuleDescription(alphabet: [Character]) -> String {
        let sorted = Array(Set(alphabet)).sorted()
        let sigma = "{ " + sorted.map { String($0) }.joined(separator: ", ") + " }"

        switch self {
        case .not(let inner):
            return "Accept strings over \(sigma) that do NOT satisfy: \(inner.clauseDescription(alphabet: sorted))."
        case .and(let left, let right):
            return "Accept strings over \(sigma) that satisfy BOTH: (1) \(left.clauseDescription(alphabet: sorted)) AND (2) \(right.clauseDescription(alphabet: sorted))."
        case .or(let left, let right):
            return "Accept strings over \(sigma) that satisfy EITHER: (1) \(left.clauseDescription(alphabet: sorted)) OR (2) \(right.clauseDescription(alphabet: sorted))."
        default:
            return "Accept \(clauseDescription(alphabet: sorted))."
        }
    }

    /// Concise clause text without the leading "Accept " or trailing period for clean composition.
    private func clauseDescription(alphabet sorted: [Character]) -> String {
        switch self {
        case .contains(let sub):
            return "strings containing the substring '\(sub)'"
        case .forbids(let sub):
            return "strings that do NOT contain '\(sub)'"
        case .startsWith(let prefix):
            return "strings starting with '\(prefix)'"
        case .endsWith(let suffix):
            return "strings ending with '\(suffix)'"
        case .countMod(let symbol, let modulus, let remainder):
            if modulus == 2 {
                let parity = (remainder % 2 == 0) ? "even" : "odd"
                return "strings with an \(parity) number of '\(symbol)'s"
            }
            let normalized = ((remainder % modulus) + modulus) % modulus
            return "strings where the count of '\(symbol)' mod \(modulus) = \(normalized)"
        case .strictAlternation(let first, let second):
            return "strings using only alternating '\(first)' and '\(second)'"
        case .lexicalOrder:
            let ordered = sorted.map { "\($0)*" }.joined(separator: " ")
            return "strings in sorted order (\(ordered))"
        case .tokenPrefix(let leading):
            let leaders = leading.map { "'\($0)'" }.joined(separator: " or ")
            return "non-empty strings starting with \(leaders)"
        case .not(let inner):
            return "NOT (\(inner.clauseDescription(alphabet: sorted)))"
        case .and(let left, let right):
            return "(\(left.clauseDescription(alphabet: sorted)) AND \(right.clauseDescription(alphabet: sorted)))"
        case .or(let left, let right):
            return "(\(left.clauseDescription(alphabet: sorted)) OR \(right.clauseDescription(alphabet: sorted)))"
        }
    }
}

/// A mathematically verified, ready-to-play puzzle produced by `ProceduralPuzzleSource`
/// (and optionally enriched with title/flavor text by Apple Foundation Models in Stage 5).
struct GeneratedPuzzle: Equatable, Sendable {
    let title: String
    let formalRule: String
    let flavorText: String?
    let alphabet: [Character]
    let archetype: PuzzleArchetype
    let recipe: PuzzleRecipe
    /// Minimized, canonically ordered reference DFA.
    let referenceDFA: ReferenceDFA
    let canonicalSignature: String
    let difficulty: DFADifficulty
    let passingStrings: [String]
    let failingStrings: [String]
}

/// Bounded FIFO tracker of recently generated canonical DFA signatures.
/// Uses a `Set` for `O(1)` duplicate checks and evicts the oldest entry when full
/// so memory stays constant even over very long Endless AI sessions.
struct RecentSignatureTracker: Sendable {
    let maxCount: Int
    private var order: [String]
    private var lookup: Set<String>

    init(maxCount: Int = 30, initialSignatures: [String] = []) {
        self.maxCount = max(1, maxCount)
        self.order = []
        self.lookup = []
        self.order.reserveCapacity(self.maxCount)
        self.lookup.reserveCapacity(self.maxCount)
        for signature in initialSignatures {
            self.record(signature)
        }
    }

    var count: Int { order.count }
    var signatures: [String] { order }

    func contains(_ signature: String) -> Bool {
        lookup.contains(signature)
    }

    mutating func record(_ signature: String) {
        guard !lookup.contains(signature) else { return }
        if order.count >= maxCount {
            let evicted = order.removeFirst()
            lookup.remove(evicted)
        }
        order.append(signature)
        lookup.insert(signature)
    }
}

/// Shuffled-bag scheduler that deals valid `(alphabet, archetype)` cards evenly
/// without repeating any card until the entire deck has been exhausted.
struct PuzzleScheduler: Sendable {
    static let defaultAlphabets: [[Character]] = [
        ["0", "1"],
        ["0", "1", "2"],
        ["a", "b"],
        ["a", "b", "c"],
        ["0", "1", "a", "b"]
    ]

    let alphabets: [[Character]]
    private var bag: [PuzzleCard]
    private var modeBag: [PuzzleCombinationMode]

    init(alphabets: [[Character]] = PuzzleScheduler.defaultAlphabets) {
        self.alphabets = alphabets.isEmpty ? PuzzleScheduler.defaultAlphabets : alphabets
        self.bag = []
        self.modeBag = []
    }

    /// Total number of valid `(alphabet, archetype)` cards in one full cycle.
    var cycleSize: Int {
        makeFullDeck().count
    }

    mutating func nextCard() -> PuzzleCard {
        var rng = SystemRandomNumberGenerator()
        return nextCard(using: &rng)
    }

    mutating func nextCard(using rng: inout some RandomNumberGenerator) -> PuzzleCard {
        if bag.isEmpty {
            bag = makeFullDeck()
            bag.shuffle(using: &rng)
        }
        return bag.removeLast()
    }

    mutating func nextCombinationMode() -> PuzzleCombinationMode {
        var rng = SystemRandomNumberGenerator()
        return nextCombinationMode(using: &rng)
    }

    mutating func nextCombinationMode(using rng: inout some RandomNumberGenerator) -> PuzzleCombinationMode {
        if modeBag.isEmpty {
            modeBag = PuzzleCombinationMode.defaultBag
            modeBag.shuffle(using: &rng)
        }
        return modeBag.removeLast()
    }

    private func makeFullDeck() -> [PuzzleCard] {
        var deck = [PuzzleCard]()
        deck.reserveCapacity(alphabets.count * PuzzleArchetype.allCases.count)

        for alphabet in alphabets {
            let hasLetter = alphabet.contains { $0.isLetter }
            let hasDigit = alphabet.contains { $0.isNumber }
            let isMixed = hasLetter && hasDigit

            for archetype in PuzzleArchetype.allCases {
                if archetype == .tokenPrefix && !isMixed {
                    continue
                }
                if (archetype == .strictAlternation || archetype == .lexicalOrder) && alphabet.count < 2 {
                    continue
                }
                deck.append(PuzzleCard(alphabet: alphabet, archetype: archetype))
            }
        }
        return deck
    }
}

/// Offline, zero-cost, always-available procedural puzzle generator built on `ReferenceDFA`.
struct ProceduralPuzzleSource: Sendable {
    let minStates: Int
    let maxStates: Int

    init(minStates: Int = 2, maxStates: Int = 8) {
        self.minStates = minStates
        self.maxStates = maxStates
    }

    func generate(
        for card: PuzzleCard,
        mode: PuzzleCombinationMode = .single,
        avoiding recentSignatures: RecentSignatureTracker,
        maxAttempts: Int = 16
    ) -> GeneratedPuzzle? {
        var rng = SystemRandomNumberGenerator()
        return generate(for: card, mode: mode, avoiding: recentSignatures, maxAttempts: maxAttempts, using: &rng)
    }

    func generate(
        for card: PuzzleCard,
        mode: PuzzleCombinationMode = .single,
        avoiding recentSignatures: RecentSignatureTracker,
        maxAttempts: Int = 16,
        using rng: inout some RandomNumberGenerator
    ) -> GeneratedPuzzle? {
        let attempts = max(1, maxAttempts)
        var lastValidFallback: GeneratedPuzzle?

        for _ in 0..<attempts {
            guard let recipe = sampleCombinedRecipe(for: card, mode: mode, using: &rng),
                  let puzzle = assemblePuzzle(card: card, recipe: recipe) else {
                continue
            }

            if puzzle.referenceDFA.stateCount < minStates || puzzle.referenceDFA.stateCount > maxStates {
                continue
            }

            if !recentSignatures.contains(puzzle.canonicalSignature) {
                return puzzle
            }
            lastValidFallback = puzzle
        }

        if let lastValidFallback {
            return lastValidFallback
        }

        // If no combined puzzle fit within `minStates...maxStates`, fall back cleanly to `.single`.
        if mode != .single {
            return generate(for: card, mode: .single, avoiding: recentSignatures, maxAttempts: maxAttempts, using: &rng)
        }
        return nil
    }

    /// Assembles a verified `GeneratedPuzzle` from an explicit `PuzzleCard` and `PuzzleRecipe`.
    /// Also reused by Stage 5 (Apple Foundation Models) once parameters are validated.
    func assemblePuzzle(
        card: PuzzleCard,
        recipe: PuzzleRecipe,
        titleOverride: String? = nil,
        flavorText: String? = nil
    ) -> GeneratedPuzzle? {
        guard let rawDFA = try? recipe.buildDFA(alphabet: card.alphabet) else {
            return nil
        }

        let minimizedDFA = rawDFA.minimized()
        let signature = minimizedDFA.canonicalSignature()
        let difficulty = DFADifficulty.from(stateCount: minimizedDFA.stateCount)
        let examples = minimizedDFA.generateExamples(passingCount: 3, failingCount: 3)

        let title = (titleOverride?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? recipe.defaultTitle()

        return GeneratedPuzzle(
            title: title,
            formalRule: recipe.formalRuleDescription(alphabet: card.alphabet),
            flavorText: flavorText,
            alphabet: card.alphabet,
            archetype: card.archetype,
            recipe: recipe,
            referenceDFA: minimizedDFA,
            canonicalSignature: signature,
            difficulty: difficulty,
            passingStrings: examples.passing,
            failingStrings: examples.failing
        )
    }

    private func sampleCombinedRecipe(
        for card: PuzzleCard,
        mode: PuzzleCombinationMode,
        using rng: inout some RandomNumberGenerator
    ) -> PuzzleRecipe? {
        guard let primary = sampleRecipe(for: card, using: &rng) else {
            return nil
        }

        switch mode {
        case .single:
            return primary
        case .not:
            // Avoid redundant double-negation of `forbids` / `contains` where simpler equivalents exist.
            if card.archetype == .forbids || card.archetype == .contains {
                let candidates = validPartnerArchetypes(for: card.alphabet, excluding: [.forbids, .contains])
                guard let pick = candidates.randomElement(using: &rng),
                      let alt = sampleRecipe(for: PuzzleCard(alphabet: card.alphabet, archetype: pick), using: &rng) else {
                    return .not(primary)
                }
                return .not(alt)
            }
            return .not(primary)
        case .and, .or:
            let partners = validPartnerArchetypes(for: card.alphabet, excluding: [card.archetype])
            guard let partnerArchetype = partners.randomElement(using: &rng),
                  let secondary = sampleRecipe(
                    for: PuzzleCard(alphabet: card.alphabet, archetype: partnerArchetype),
                    using: &rng
                  ) else {
                return primary
            }
            return (mode == .and) ? .and(primary, secondary) : .or(primary, secondary)
        }
    }

    private func validPartnerArchetypes(
        for alphabet: [Character],
        excluding excluded: Set<PuzzleArchetype>
    ) -> [PuzzleArchetype] {
        let isMixed = alphabet.contains { $0.isLetter } && alphabet.contains { $0.isNumber }
        return PuzzleArchetype.allCases.filter { archetype in
            if excluded.contains(archetype) { return false }
            if archetype == .tokenPrefix && !isMixed { return false }
            if (archetype == .strictAlternation || archetype == .lexicalOrder) && alphabet.count < 2 { return false }
            return true
        }
    }

    private func sampleRecipe(for card: PuzzleCard, using rng: inout some RandomNumberGenerator) -> PuzzleRecipe? {
        let sigma = card.alphabet
        guard !sigma.isEmpty else { return nil }

        switch card.archetype {
        case .contains:
            return .contains(randomPattern(lengthRange: 2...3, from: sigma, using: &rng))
        case .forbids:
            return .forbids(randomPattern(lengthRange: 2...3, from: sigma, using: &rng))
        case .startsWith:
            return .startsWith(randomPattern(lengthRange: 2...3, from: sigma, using: &rng))
        case .endsWith:
            return .endsWith(randomPattern(lengthRange: 2...3, from: sigma, using: &rng))
        case .countMod:
            guard let symbol = sigma.randomElement(using: &rng) else { return nil }
            let modulus = Int.random(in: 2...3, using: &rng)
            let remainder = Int.random(in: 0..<modulus, using: &rng)
            return .countMod(symbol: symbol, modulus: modulus, remainder: remainder)
        case .strictAlternation:
            guard sigma.count >= 2 else { return nil }
            let shuffled = sigma.shuffled(using: &rng)
            return .strictAlternation(first: shuffled[0], second: shuffled[1])
        case .lexicalOrder:
            return .lexicalOrder
        case .tokenPrefix:
            let letters = sigma.filter { $0.isLetter }
            guard !letters.isEmpty else { return nil }
            return .tokenPrefix(leadingSymbols: letters)
        }
    }

    private func randomPattern(
        lengthRange: ClosedRange<Int>,
        from alphabet: [Character],
        using rng: inout some RandomNumberGenerator
    ) -> String {
        let length = Int.random(in: lengthRange, using: &rng)
        var chars = [Character]()
        chars.reserveCapacity(length)
        for _ in 0..<length {
            if let next = alphabet.randomElement(using: &rng) {
                chars.append(next)
            }
        }
        return String(chars)
    }
}
