import Foundation

#if canImport(FoundationModels)
import FoundationModels

/// Legacy pre-Stage-6 structured output schema preserved behind `GameManager.useLegacyPuzzleGenerator`.
@available(iOS 26.0, *)
@Generable
struct AIDFALevel {
    @Guide(description: "A short, catchy title for the question")
    var title: String

    @Guide(description: "A simple, mathematically rigorous rule for strings over the specified alphabet (e.g., 'contains aba', 'ends with 01', 'all a precede b')")
    var ruleDescription: String

    @Guide(description: "A standard regular expression anchored with ^ and $ matching all strings over the specified alphabet that satisfy the rule.")
    var regexPattern: String

    @Guide(description: "Before generating the strings, write out a brief step-by-step proof explaining exactly why your chosen passing strings mathematically satisfy the rule, and why your failing strings fail.")
    var stepByStepProof: String

    @Guide(description: "3 unique strings using ONLY symbols from the specified alphabet that 100% satisfy the rule and match the regex.", .count(3))
    var passingStrings: [String]

    @Guide(description: "3 unique strings using ONLY symbols from the specified alphabet that absolutely DO NOT satisfy the rule and do NOT match the regex.", .count(3))
    var failingStrings: [String]

    func toDFALevel(id: Int, alphabet: [Character] = ["0", "1"]) -> DFALevel {
        DFALevel(
            id: id,
            title: title,
            ruleDescription: ruleDescription,
            passingStrings: passingStrings,
            failingStrings: failingStrings,
            regexPattern: regexPattern,
            alphabet: alphabet
        )
    }
}
#endif

/// Legacy pre-Stage-6 Endless AI pipeline (`AIDFALevel` + `CloudLLMService` + regex validator + mock fallbacks).
/// Preserved behind `GameManager.useLegacyPuzzleGenerator` (default `false`).
@MainActor
final class LegacyPuzzleGenerator {
    private var recentPuzzles: [String] = []

    private let puzzleCategories = [
        "Substring & Sequence Tracking: Must contain or not contain a specific pattern (e.g. contains 'aba', contains '101', contains 'abc', does NOT contain 'aa', does NOT contain '00')",
        "Lexical & Symbol Ordering: Symbols must appear in a specific progression or order (e.g. all 'a's must precede all 'b's [^a*b*$], or no symbol 'c' can appear before 'a')",
        "Alternating Patterns: Symbols must alternate strictly (e.g. alternating 'ab', alternating '01', no two consecutive identical symbols)",
        "Boundary & Enclosure: Strings that start with symbol X and end with symbol Y (e.g. starts with 'a' and ends with 'b', starts and ends with the same symbol)",
        "Parity & Modulo: The total count of a specific symbol modulo K has a remainder (e.g. count of 'a's is even, count of '1's is a multiple of 3, total length is divisible by 2)",
        "Token / Identifier Syntax: Mimics programming language tokens (e.g. starts with a letter 'a' or 'b' followed by digits '0' or '1')"
    ]

    func generateLevel() async -> DFALevel {
        var draftTitle: String? = nil
        var draftRule: String? = nil
        var draftRegex: String? = nil
        var draftPassing: [String] = []
        var draftFailing: [String] = []

        var activeAlphabet: [Character] = AlphabetProfile.profiles.randomElement()?.symbols ?? ["a", "b"]
        let selectedCategory = puzzleCategories.randomElement()
        let alphabetSymbols = activeAlphabet.map { String($0) }
        let alphabetDisplay = "{ " + alphabetSymbols.joined(separator: ", ") + " }"
        let alphabetCharClass = "[" + alphabetSymbols.joined() + "]"
        let exclusionText = recentPuzzles.isEmpty ? "None" : recentPuzzles.map { "• \($0)" }.joined(separator: "\n")

        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if SystemLanguageModel.default.availability == .available {
                do {
                    let categoryText = selectedCategory ?? "Choose a creative regular-language pattern: substring containment, forbidden sequence, lexical ordering, alternation, or boundary matching."
                    let session = LanguageModelSession {
                        "You are an expert puzzle game designer and theoretical computer scientist creating Deterministic Finite Automaton (DFA) logic puzzles."
                        "The DFA alphabet for this puzzle is strictly: \(alphabetDisplay). Every string and regex MUST use ONLY symbols from \(alphabetDisplay)."
                        "PATTERN FOCUS: \(categoryText)"
                        "AVOID REPETITION: Do NOT generate anything similar to these recent puzzles:\n\(exclusionText)"
                        "The rule MUST define a REGULAR language solvable by a finite state machine."
                        "DO NOT propose non-regular languages like equal symbol counts, palindromes, or a^n b^n / 0^n 1^n. Those are impossible for a DFA."
                        "You MUST generate: 1) question title, 2) player-facing rule over \(alphabetDisplay), 3) standard anchored regexPattern (^...$) using symbols from \(alphabetCharClass), 4) step-by-step proof, 5) 3 unique passing strings matching regex, 6) 3 unique failing strings not matching regex."
                    }

                    let response = try await session.respond(
                        to: "Generate a fresh, unambiguous DFA logic puzzle over \(alphabetDisplay) with an anchored regexPattern and candidate test cases.",
                        generating: AIDFALevel.self
                    )

                    let aiLevel = response.content
                    draftTitle = aiLevel.title
                    draftRule = aiLevel.ruleDescription
                    draftRegex = aiLevel.regexPattern
                    draftPassing = aiLevel.passingStrings
                    draftFailing = aiLevel.failingStrings
                } catch {
                    print("On-Device AI Draft Failed: \(error.localizedDescription)")
                }
            } else {
                print("SystemLanguageModel not currently available on device.")
            }
        }
        #endif

        if let rule = draftRule, !DFAPuzzleValidator.isPermissibleDFARule(rule: rule) {
            print("Semantic guardrail caught non-regular rule: '\(rule)'. Discarding draft for regeneration...")
            draftTitle = nil
            draftRule = nil
            draftRegex = nil
            draftPassing = []
            draftFailing = []
        }

        if CloudLLMService.shared.isConfigured {
            do {
                let cloudResult = try await CloudLLMService.shared.verifyAndGenerateTestCases(
                    proposedTitle: draftTitle,
                    proposedRule: draftRule,
                    categoryHint: selectedCategory,
                    alphabet: activeAlphabet,
                    recentTitles: recentPuzzles
                )

                if let returnedAlphabet = cloudResult.alphabet, !returnedAlphabet.isEmpty {
                    let chars = returnedAlphabet.compactMap { $0.first }
                    if !chars.isEmpty {
                        activeAlphabet = chars
                    }
                }

                draftTitle = cloudResult.refinedTitle
                draftRule = cloudResult.refinedRule
                draftRegex = cloudResult.regexPattern
                draftPassing = cloudResult.passingStrings
                draftFailing = cloudResult.failingStrings
            } catch {
                print("Cloud LLM Verification Error: \(error.localizedDescription)")
            }
        }

        if let title = draftTitle, let rule = draftRule, let regex = draftRegex {
            let (verifiedPassing, verifiedFailing, isValid) = DFAPuzzleValidator.validateAndSynthesize(
                regexPattern: regex,
                candidatePassing: draftPassing,
                candidateFailing: draftFailing,
                alphabet: activeAlphabet
            )

            if isValid && !verifiedPassing.isEmpty && !verifiedFailing.isEmpty {
                recentPuzzles.append(title)
                if recentPuzzles.count > 6 {
                    recentPuzzles.removeFirst()
                }

                return DFALevel(
                    id: Int.random(in: 1000...9000),
                    title: title,
                    ruleDescription: rule,
                    passingStrings: verifiedPassing,
                    failingStrings: verifiedFailing,
                    regexPattern: regex,
                    alphabet: activeAlphabet
                )
            }
        }

        return fallbackLevel()
    }

    private func fallbackLevel() -> DFALevel {
        let mockLevels = [
            DFALevel(
                id: 99,
                title: "Pattern: Contains 'aba'",
                ruleDescription: "Draw a DFA that accepts strings containing the substring 'aba'.",
                passingStrings: ["aba", "aaba", "abab"],
                failingStrings: ["ab", "ba", "bb"],
                regexPattern: "^[ab]*aba[ab]*$",
                alphabet: ["a", "b"]
            ),
            DFALevel(
                id: 100,
                title: "Order: Lexical (a*b*c*)",
                ruleDescription: "Draw a DFA where all 'a's precede all 'b's, which precede all 'c's.",
                passingStrings: ["abc", "aabbcc", "ac"],
                failingStrings: ["ba", "cba", "bca"],
                regexPattern: "^a*b*c*$",
                alphabet: ["a", "b", "c"]
            ),
            DFALevel(
                id: 101,
                title: "Alternating: Strict 'ab'",
                ruleDescription: "Draw a DFA that accepts strings of strictly alternating 'a' and 'b'.",
                passingStrings: ["ab", "abab", "ababa"],
                failingStrings: ["aa", "bb", "aab"],
                regexPattern: "^(ab)*a?$|^(ba)*b?$",
                alphabet: ["a", "b"]
            ),
            DFALevel(
                id: 102,
                title: "Ternary: Ends in '0'",
                ruleDescription: "Draw a DFA that accepts ternary strings ending with '0'.",
                passingStrings: ["0", "10", "20"],
                failingStrings: ["1", "2", "12"],
                regexPattern: "^[012]*0$",
                alphabet: ["0", "1", "2"]
            ),
            DFALevel(
                id: 103,
                title: "Tokens: Identifier Prefix",
                ruleDescription: "Draw a DFA that starts with a letter ('a' or 'b') followed by any symbols.",
                passingStrings: ["a0", "b1", "a"],
                failingStrings: ["0a", "1b", "0"],
                regexPattern: "^[ab][ab01]*$",
                alphabet: ["a", "b", "0", "1"]
            ),
            DFALevel(
                id: 104,
                title: "Parity: Even 1s",
                ruleDescription: "Draw a DFA that accepts binary strings with an even number of 1s.",
                passingStrings: ["11", "00", "0101"],
                failingStrings: ["1", "111", "01"],
                regexPattern: "^0*(10*10*)*$",
                alphabet: ["0", "1"]
            )
        ]

        return mockLevels.randomElement()!
    }
}
