import Foundation

#if canImport(FoundationModels)
import FoundationModels
#endif

/// Runtime availability status of Apple's on-device language model.
enum ModelAvailabilityStatus: Equatable, Sendable {
    /// Model is ready for generation right now.
    case available
    /// Model assets are still downloading; callers should fall back for now and check again later.
    case notReady
    /// Device ineligible, Apple Intelligence disabled, or framework unavailable in this build.
    case unavailable
}

/// Framework-independent payload mirroring `SinglePuzzleDraft` so parameter validation
/// can be unit-tested on every simulator/device without requiring Apple Intelligence.
struct PuzzleDraftPayload: Equatable, Sendable {
    var pattern: String
    var targetSymbol: String
    var modulus: Int
    var remainder: Int
    var secondSymbol: String
    var title: String
    var flavor: String

    init(
        pattern: String = "",
        targetSymbol: String = "",
        modulus: Int = 2,
        remainder: Int = 0,
        secondSymbol: String = "",
        title: String = "",
        flavor: String = ""
    ) {
        self.pattern = pattern
        self.targetSymbol = targetSymbol
        self.modulus = modulus
        self.remainder = remainder
        self.secondSymbol = secondSymbol
        self.title = title
        self.flavor = flavor
    }
}

/// Result of validating an on-device model's proposed parameters before assembling a puzzle.
enum ParameterValidationResult: Equatable, Sendable {
    case valid(recipe: PuzzleRecipe, title: String, flavor: String?)
    /// Concise 1-line feedback passed into the next retry attempt's prompt.
    case invalid(reason: String)
}

/// Pure Swift, deterministic validator for on-device model puzzle drafts.
/// Guarantees that no out-of-alphabet symbol, invalid modulus, duplicate language,
/// or out-of-range DFA ever reaches the player.
struct PuzzleParameterValidator: Sendable {
    let minStates: Int
    let maxStates: Int

    init(minStates: Int = 2, maxStates: Int = 8) {
        self.minStates = minStates
        self.maxStates = maxStates
    }

    func validate(
        payload: PuzzleDraftPayload,
        card: PuzzleCard,
        mode: PuzzleCombinationMode,
        avoiding recentSignatures: RecentSignatureTracker
    ) -> ParameterValidationResult {
        let sigma = card.alphabet
        let baseRecipe: PuzzleRecipe

        switch card.archetype {
        case .contains, .forbids, .startsWith, .endsWith:
            let cleaned = payload.pattern.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (2...3).contains(cleaned.count) else {
                return .invalid(reason: "Pattern length must be 2 or 3 symbols.")
            }
            for char in cleaned where !sigma.contains(char) {
                return .invalid(reason: "Symbol '\(char)' is not in alphabet \(card.formattedAlphabet).")
            }
            switch card.archetype {
            case .contains: baseRecipe = .contains(cleaned)
            case .forbids: baseRecipe = .forbids(cleaned)
            case .startsWith: baseRecipe = .startsWith(cleaned)
            default: baseRecipe = .endsWith(cleaned)
            }

        case .countMod:
            guard let symbol = singleSymbol(from: payload.targetSymbol, in: sigma) else {
                return .invalid(reason: "targetSymbol must be a single symbol in \(card.formattedAlphabet).")
            }
            guard (2...3).contains(payload.modulus) else {
                return .invalid(reason: "Modulus must be 2 or 3.")
            }
            guard (0..<payload.modulus).contains(payload.remainder) else {
                return .invalid(reason: "Remainder must be between 0 and \(payload.modulus - 1).")
            }
            baseRecipe = .countMod(symbol: symbol, modulus: payload.modulus, remainder: payload.remainder)

        case .strictAlternation:
            guard let first = singleSymbol(from: payload.targetSymbol, in: sigma) else {
                return .invalid(reason: "targetSymbol must be a single symbol in \(card.formattedAlphabet).")
            }
            guard let second = singleSymbol(from: payload.secondSymbol, in: sigma) else {
                return .invalid(reason: "secondSymbol must be a single symbol in \(card.formattedAlphabet).")
            }
            guard first != second else {
                return .invalid(reason: "targetSymbol and secondSymbol must be different symbols.")
            }
            baseRecipe = .strictAlternation(first: first, second: second)

        case .lexicalOrder:
            baseRecipe = .lexicalOrder

        case .tokenPrefix:
            let letters = sigma.filter { $0.isLetter }
            guard !letters.isEmpty else {
                return .invalid(reason: "tokenPrefix requires at least one letter symbol in \(card.formattedAlphabet).")
            }
            baseRecipe = .tokenPrefix(leadingSymbols: letters)
        }

        // Apply `.not` complement only when it doesn't redundantly double-negate `forbids` / `contains`.
        let finalRecipe: PuzzleRecipe
        if mode == .not && card.archetype != .forbids && card.archetype != .contains {
            finalRecipe = .not(baseRecipe)
        } else {
            finalRecipe = baseRecipe
        }

        guard let rawDFA = try? finalRecipe.buildDFA(alphabet: sigma) else {
            return .invalid(reason: "Parameters could not build a valid DFA.")
        }

        let minimizedDFA = rawDFA.minimized()
        guard (minStates...maxStates).contains(minimizedDFA.stateCount) else {
            return .invalid(reason: "DFA state count \(minimizedDFA.stateCount) is outside \(minStates)...\(maxStates).")
        }

        let signature = minimizedDFA.canonicalSignature()
        if recentSignatures.contains(signature) {
            return .invalid(reason: "Puzzle already seen recently; pick a different pattern.")
        }

        let trimmedTitle = payload.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmedTitle.isEmpty ? finalRecipe.defaultTitle() : trimmedTitle
        let trimmedFlavor = payload.flavor.trimmingCharacters(in: .whitespacesAndNewlines)
        let flavor: String? = trimmedFlavor.isEmpty ? nil : trimmedFlavor

        return .valid(recipe: finalRecipe, title: title, flavor: flavor)
    }

    private func singleSymbol(from raw: String, in alphabet: [Character]) -> Character? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 1, let char = trimmed.first, alphabet.contains(char) else {
            return nil
        }
        return char
    }
}

/// On-device Apple Foundation Models source for creative puzzle parameters, story framing,
/// and counterexample-driven hints — with bounded retries and silent procedural fallback.
struct FoundationModelsPuzzleSource: Sendable {
    let proceduralSource: ProceduralPuzzleSource
    let validator: PuzzleParameterValidator
    let maxRetries: Int

    init(
        proceduralSource: ProceduralPuzzleSource = ProceduralPuzzleSource(),
        maxRetries: Int = 2
    ) {
        self.proceduralSource = proceduralSource
        self.validator = PuzzleParameterValidator(
            minStates: proceduralSource.minStates,
            maxStates: proceduralSource.maxStates
        )
        self.maxRetries = max(0, maxRetries)
    }

    /// Current runtime availability of Apple's on-device language model.
    var availabilityStatus: ModelAvailabilityStatus {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return .available
            case .unavailable(.modelNotReady):
                return .notReady
            case .unavailable(.deviceNotEligible), .unavailable(.appleIntelligenceNotEnabled):
                return .unavailable
            @unknown default:
                return .unavailable
            }
        }
        #endif
        return .unavailable
    }

    /// Prewarms the on-device model when Endless AI Mode opens so the first puzzle feels snappy.
    func prewarm() {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), availabilityStatus == .available {
            let session = LanguageModelSession(instructions: Self.puzzleInstructions)
            session.prewarm()
        }
        #endif
    }

    /// Generates a mathematically verified puzzle for `card` and `mode`.
    /// Falls back silently to `proceduralSource` when unavailable, cancelled, or retries are exhausted.
    func generate(
        for card: PuzzleCard,
        mode: PuzzleCombinationMode,
        avoiding recentSignatures: RecentSignatureTracker
    ) async -> GeneratedPuzzle? {
        if Task.isCancelled {
            return nil
        }

        // For `.and` / `.or` combo modes, Swift guarantees a valid combined recipe first,
        // and Foundation Models optionally writes a playful title + 1-sentence story framing.
        if mode == .and || mode == .or {
            guard let base = proceduralSource.generate(for: card, mode: mode, avoiding: recentSignatures) else {
                return nil
            }
            guard availabilityStatus == .available, !Task.isCancelled else {
                return base
            }
            if let flavor = await generateFlavor(for: base) {
                return proceduralSource.assemblePuzzle(
                    card: card,
                    recipe: base.recipe,
                    titleOverride: flavor.title,
                    flavorText: flavor.flavor
                ) ?? base
            }
            return base
        }

        // For `.single` / `.not` modes, try on-device parameter generation with bounded retries.
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), availabilityStatus == .available {
            var lastError: String?

            for _ in 0...maxRetries {
                if Task.isCancelled {
                    return nil
                }

                do {
                    // Always create a fresh session per attempt to prevent transcript bloat & anchoring.
                    let session = LanguageModelSession(instructions: Self.puzzleInstructions)
                    let prompt = Self.buildPuzzlePrompt(card: card, mode: mode, retryReason: lastError)
                    let options = GenerationOptions(temperature: 0.8, maximumResponseTokens: 160)
                    let response = try await session.respond(
                        to: prompt,
                        generating: SinglePuzzleDraft.self,
                        options: options
                    )

                    let payload = PuzzleDraftPayload(
                        pattern: response.content.pattern,
                        targetSymbol: response.content.targetSymbol,
                        modulus: response.content.modulus,
                        remainder: response.content.remainder,
                        secondSymbol: response.content.secondSymbol,
                        title: response.content.title,
                        flavor: response.content.flavor
                    )

                    switch validator.validate(payload: payload, card: card, mode: mode, avoiding: recentSignatures) {
                    case .valid(let recipe, let title, let flavor):
                        if let assembled = proceduralSource.assemblePuzzle(
                            card: card,
                            recipe: recipe,
                            titleOverride: title,
                            flavorText: flavor
                        ) {
                            return assembled
                        }
                        lastError = "Parameters could not assemble a valid puzzle."
                    case .invalid(let reason):
                        lastError = reason
                    }
                } catch is CancellationError {
                    return nil
                } catch {
                    // Transient rate limit, context overflow, guardrail violation, locale error, etc.
                    // Stop retrying and fall back cleanly to the procedural source.
                    break
                }
            }
        }
        #endif

        return proceduralSource.generate(for: card, mode: mode, avoiding: recentSignatures)
    }

    /// Generates a friendly, non-spoilery 1-sentence hint grounded in the Exact Grader's shortest counterexample.
    /// Returns `nil` when unavailable or on any error so the UI can show the raw counterexample directly.
    func generateHint(
        formalRule: String,
        counterexample input: String,
        expectedAccepted: Bool,
        actualAccepted: Bool
    ) async -> String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), availabilityStatus == .available, !Task.isCancelled {
            do {
                let session = LanguageModelSession(
                    instructions: "You are a concise, encouraging automata tutor. Give a single-sentence hint without revealing the full state diagram."
                )
                let shownInput = input.isEmpty ? "ε (empty string)" : "'\(input)'"
                let expected = expectedAccepted ? "ACCEPT" : "REJECT"
                let actual = actualAccepted ? "ACCEPT" : "REJECT"
                let prompt = """
                Rule: \(formalRule)
                Student's DFA failed on \(shownInput): expected \(expected), got \(actual).
                Write one short hint helping the student trace \(shownInput) and fix the transition or accept state.
                """
                let options = GenerationOptions(temperature: 0.5, maximumResponseTokens: 80)
                let response = try await session.respond(
                    to: prompt,
                    generating: CounterexampleHintDraft.self,
                    options: options
                )
                let trimmed = response.content.hint.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : trimmed
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }

    private func generateFlavor(for puzzle: GeneratedPuzzle) async -> (title: String, flavor: String)? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), availabilityStatus == .available, !Task.isCancelled {
            do {
                let session = LanguageModelSession(
                    instructions: "Write playful, crisp puzzle titles and one-sentence real-world story framings for computer science puzzles."
                )
                let prompt = "Rule: \(puzzle.formalRule)\nWrite a short title (max 5 words) and one-sentence story framing."
                let options = GenerationOptions(temperature: 0.8, maximumResponseTokens: 100)
                let response = try await session.respond(
                    to: prompt,
                    generating: PuzzleFlavorDraft.self,
                    options: options
                )
                let title = response.content.title.trimmingCharacters(in: .whitespacesAndNewlines)
                let flavor = response.content.flavor.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty, !flavor.isEmpty else { return nil }
                return (title, flavor)
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }

    private static let puzzleInstructions = """
    Choose valid parameters and creative framing for a Deterministic Finite Automaton (DFA) puzzle.
    Use ONLY symbols from the requested alphabet. Do NOT write regexes or test strings.

    Examples:
    - Alphabet {0, 1}, archetype contains: pattern="101", title="Signal Lock", flavor="Unlock the radio when '101' passes through."
    - Alphabet {a, b, c}, archetype countMod: targetSymbol="a", modulus=3, remainder=1, title="Echo Count", flavor="Accept logs whose 'a' count leaves remainder 1 modulo 3."
    - Alphabet {a, b}, archetype strictAlternation: targetSymbol="a", secondSymbol="b", title="Ping-Pong Stream", flavor="Accept packets that strictly bounce between 'a' and 'b'."
    """

    private static func buildPuzzlePrompt(
        card: PuzzleCard,
        mode: PuzzleCombinationMode,
        retryReason: String?
    ) -> String {
        let modeNote = (mode == .not && card.archetype != .forbids && card.archetype != .contains)
            ? "Note: The player will solve the COMPLEMENT (NOT) of this pattern."
            : "Mode: \(mode.rawValue)."
        let retryNote = retryReason.map { "\nPrevious attempt was rejected: \($0) Pick valid parameters now." } ?? ""

        return """
        Alphabet: \(card.formattedAlphabet)
        Archetype: \(card.archetype.rawValue)
        \(modeNote)\(retryNote)
        Return valid parameters for this archetype, a short title (max 5 words), and one-sentence story framing.
        """
    }
}

// MARK: - On-Device Generable Schemas (iOS 26+)

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
private struct SinglePuzzleDraft {
    @Guide(description: "2 or 3 character substring using only symbols from the alphabet (for contains/forbids/startsWith/endsWith).")
    var pattern: String

    @Guide(description: "Single character from the alphabet (for countMod or first symbol of strictAlternation).")
    var targetSymbol: String

    @Guide(description: "Modulus for countMod (2 or 3).", .range(2...3))
    var modulus: Int

    @Guide(description: "Remainder for countMod (0 to modulus - 1).", .range(0...2))
    var remainder: Int

    @Guide(description: "Second distinct character from the alphabet (for strictAlternation).")
    var secondSymbol: String

    @Guide(description: "Playful puzzle title, maximum 5 words.")
    var title: String

    @Guide(description: "One-sentence real-world story framing for the rule.")
    var flavor: String
}

@available(iOS 26.0, *)
@Generable
private struct PuzzleFlavorDraft {
    @Guide(description: "Playful puzzle title, maximum 5 words.")
    var title: String

    @Guide(description: "One-sentence real-world story framing for the rule.")
    var flavor: String
}

@available(iOS 26.0, *)
@Generable
private struct CounterexampleHintDraft {
    @Guide(description: "One short, encouraging sentence helping the student fix their DFA without spoiling the full solution.")
    var hint: String
}
#endif
