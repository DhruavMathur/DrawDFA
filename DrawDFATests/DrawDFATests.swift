import XCTest
import Foundation
import CoreGraphics
@testable import DrawDFA

final class AutomatonEngineTests: XCTestCase {
    
    /// Test that an empty string (ε) correctly accepts if the start node is accepting
    func testEmptyStringOnAcceptingStartNode() {
        let q0 = StateNode(name: "q0", position: .zero, isStartState: true, isAcceptingState: true)
        let nodes = [q0]
        let transitions: [Transition] = []
        
        let (steps, status) = AutomatonEngine.generateSteps(for: "", nodes: nodes, transitions: transitions)
        
        XCTAssertEqual(status, SimulationStatus.success)
        XCTAssertEqual(steps.count, 1)
        XCTAssertEqual(steps.first?.activeNodeID, q0.id)
    }
    
    /// Test that an empty string (ε) correctly fails if the start node is non-accepting
    func testEmptyStringOnNonAcceptingStartNode() {
        let q0 = StateNode(name: "q0", position: .zero, isStartState: true, isAcceptingState: false)
        let nodes = [q0]
        let transitions: [Transition] = []
        
        let (_, status) = AutomatonEngine.generateSteps(for: "", nodes: nodes, transitions: transitions)
        
        if case .failure(let reason) = status {
            XCTAssertTrue(reason.contains("non-accepting"))
        } else {
            XCTFail("Expected failure on non-accepting start state for empty string")
        }
    }
    
    /// Test standard binary string evaluation on an "Ends in 01" DFA
    func testEndsIn01DFA() {
        let q0 = StateNode(name: "q0", position: .zero, isStartState: true, isAcceptingState: false)
        let q1 = StateNode(name: "q1", position: .zero, isStartState: false, isAcceptingState: false)
        let q2 = StateNode(name: "q2", position: .zero, isStartState: false, isAcceptingState: true)
        let nodes = [q0, q1, q2]
        
        let transitions = [
            Transition(fromNodeID: q0.id, toNodeID: q0.id, symbols: ["1"]),
            Transition(fromNodeID: q0.id, toNodeID: q1.id, symbols: ["0"]),
            Transition(fromNodeID: q1.id, toNodeID: q1.id, symbols: ["0"]),
            Transition(fromNodeID: q1.id, toNodeID: q2.id, symbols: ["1"]),
            Transition(fromNodeID: q2.id, toNodeID: q1.id, symbols: ["0"]),
            Transition(fromNodeID: q2.id, toNodeID: q0.id, symbols: ["1"])
        ]
        
        // Passing strings
        XCTAssertTrue(AutomatonEngine.evaluate(input: "01", nodes: nodes, transitions: transitions))
        XCTAssertTrue(AutomatonEngine.evaluate(input: "101", nodes: nodes, transitions: transitions))
        XCTAssertTrue(AutomatonEngine.evaluate(input: "00001", nodes: nodes, transitions: transitions))
        
        // Failing strings
        XCTAssertFalse(AutomatonEngine.evaluate(input: "10", nodes: nodes, transitions: transitions))
        XCTAssertFalse(AutomatonEngine.evaluate(input: "010", nodes: nodes, transitions: transitions))
        XCTAssertFalse(AutomatonEngine.evaluate(input: "111", nodes: nodes, transitions: transitions))
        XCTAssertFalse(AutomatonEngine.evaluate(input: "", nodes: nodes, transitions: transitions))
    }
    
    /// Test non-determinism detection (multiple transitions for symbol '0')
    func testNonDeterminismFailure() {
        let q0 = StateNode(name: "q0", position: .zero, isStartState: true, isAcceptingState: false)
        let q1 = StateNode(name: "q1", position: .zero, isStartState: false, isAcceptingState: true)
        let q2 = StateNode(name: "q2", position: .zero, isStartState: false, isAcceptingState: true)
        let nodes = [q0, q1, q2]
        
        // Two transitions for '0' from q0
        let transitions = [
            Transition(fromNodeID: q0.id, toNodeID: q1.id, symbols: ["0"]),
            Transition(fromNodeID: q0.id, toNodeID: q2.id, symbols: ["0"])
        ]
        
        let (_, status) = AutomatonEngine.generateSteps(for: "0", nodes: nodes, transitions: transitions)
        
        if case .failure(let reason) = status {
            XCTAssertTrue(reason.contains("Multiple transitions"))
        } else {
            XCTFail("Expected non-determinism failure")
        }
    }
}

final class StrictDFAValidationTests: XCTestCase {
    
    @MainActor
    func testCompleteDFAMachineValidation() {
        let vm = MachineViewModel()
        let q0 = StateNode(name: "q0", position: .zero, isStartState: true, isAcceptingState: false)
        let q1 = StateNode(name: "q1", position: .zero, isStartState: false, isAcceptingState: true)
        vm.nodes = [q0, q1]
        
        // Complete transitions: q0 has 0 and 1, q1 has 0 and 1
        vm.transitions = [
            Transition(fromNodeID: q0.id, toNodeID: q1.id, symbols: ["0"]),
            Transition(fromNodeID: q0.id, toNodeID: q0.id, symbols: ["1"]),
            Transition(fromNodeID: q1.id, toNodeID: q1.id, symbols: ["0", "1"])
        ]
        
        XCTAssertTrue(vm.validateDFAMachine())
        XCTAssertNil(vm.toastMessage)
    }
    
    @MainActor
    func testIncompleteDFAMachineValidation() {
        let vm = MachineViewModel()
        let q0 = StateNode(name: "q0", position: .zero, isStartState: true, isAcceptingState: false)
        vm.nodes = [q0]
        
        // Missing '1' transition
        vm.transitions = [
            Transition(fromNodeID: q0.id, toNodeID: q0.id, symbols: ["0"])
        ]
        
        XCTAssertFalse(vm.validateDFAMachine())
        XCTAssertNotNil(vm.toastMessage)
        XCTAssertTrue(vm.toastMessage?.contains("missing a transition for '1'") ?? false)
    }
}

final class DFAPuzzleValidatorTests: XCTestCase {
    
    func testPermissibleRules() {
        // Valid regular language descriptions
        XCTAssertTrue(DFAPuzzleValidator.isPermissibleDFARule(rule: "Strings starting with 1"))
        XCTAssertTrue(DFAPuzzleValidator.isPermissibleDFARule(rule: "Even number of 1s"))
        XCTAssertTrue(DFAPuzzleValidator.isPermissibleDFARule(rule: "Contains 010"))
        
        // Non-regular language descriptions (forbidden)
        XCTAssertFalse(DFAPuzzleValidator.isPermissibleDFARule(rule: "Equal number of 0s and 1s"))
        XCTAssertFalse(DFAPuzzleValidator.isPermissibleDFARule(rule: "Same count of 0 and 1"))
        XCTAssertFalse(DFAPuzzleValidator.isPermissibleDFARule(rule: "Palindrome strings"))
    }
    
    func testRegexEvaluationAndSynthesis() {
        let regex = "^1[01]*$" // Starts with 1
        let candidatePassing = ["1", "10", "101"]
        let candidateFailing = ["0", "01", ""]
        
        let (passing, failing, isValid) = DFAPuzzleValidator.validateAndSynthesize(
            regexPattern: regex,
            candidatePassing: candidatePassing,
            candidateFailing: candidateFailing
        )
        
        XCTAssertTrue(isValid)
        XCTAssertEqual(passing, candidatePassing)
        XCTAssertEqual(failing, candidateFailing)
    }
}

final class GameManagerBufferTests: XCTestCase {
    
    @MainActor
    func testTargetBufferSizeIsTwo() {
        let gameManager = GameManager()
        XCTAssertEqual(gameManager.targetBufferSize, 2, "targetBufferSize should be configured to 2")
    }
    
    @MainActor
    func testBufferInitializationAndPopping() async {
        let gameManager = GameManager()
        
        // Create mock levels
        let level1 = DFALevel(id: 1, title: "L1", ruleDescription: "R1", passingStrings: ["1"], failingStrings: ["0"], regexPattern: "^1$")
        let level2 = DFALevel(id: 2, title: "L2", ruleDescription: "R2", passingStrings: ["0"], failingStrings: ["1"], regexPattern: "^0$")
        
        gameManager.bufferedLevels = [level1, level2]
        
        // Present next level
        await gameManager.presentNextAILevel()
        
        // Current level should be popped level1
        XCTAssertEqual(gameManager.currentLevel?.id, 1)
        XCTAssertEqual(gameManager.bufferedLevels.count, 1)
        XCTAssertEqual(gameManager.bufferedLevels.first?.id, 2)
    }
}

final class SolutionStorageManagerTests: XCTestCase {
    
    @MainActor
    func testSingleCopyOverwriteRule() {
        let storage = SolutionStorageManager.shared
        let initialCount = storage.savedSolutions.count
        
        let testLevel = DFALevel(id: 9999, title: "Unit Test Level", ruleDescription: "Test Rule", passingStrings: ["01"], failingStrings: ["10"])
        
        let q0 = StateNode(name: "q0", position: .zero, isStartState: true, isAcceptingState: false)
        let q1 = StateNode(name: "q1", position: CGPoint(x: 100, y: 100), isStartState: false, isAcceptingState: true)
        let initialNodes = [q0, q1]
        let initialTransitions = [Transition(fromNodeID: q0.id, toNodeID: q1.id, symbols: ["0"])]
        
        // 1. Save new solution
        storage.saveOrUpdate(level: testLevel, nodes: initialNodes, transitions: initialTransitions)
        XCTAssertEqual(storage.savedSolutions.count, initialCount + 1)
        
        let saved = storage.savedSolutions.first(where: { $0.level.id == 9999 })
        XCTAssertNotNil(saved)
        XCTAssertEqual(saved?.nodes.count, 2)
        XCTAssertEqual(saved?.transitions.count, 1)
        
        // 2. Modify diagram and save again -> should OVERWRITE, not create duplicate
        let updatedNodes = [q0] // Changed to 1 node
        let updatedTransitions: [Transition] = []
        storage.saveOrUpdate(level: testLevel, nodes: updatedNodes, transitions: updatedTransitions)
        
        // Count must NOT increase
        XCTAssertEqual(storage.savedSolutions.count, initialCount + 1, "Single-copy rule: should overwrite existing solution without increasing count")
        
        let updated = storage.savedSolutions.first(where: { $0.level.id == 9999 })
        XCTAssertEqual(updated?.nodes.count, 1, "Overwritten solution should contain updated node list")
        XCTAssertEqual(updated?.transitions.count, 0, "Overwritten solution should contain updated transitions list")
        
        // Cleanup
        if let toDelete = updated {
            storage.deleteSolution(id: toDelete.id)
            XCTAssertEqual(storage.savedSolutions.count, initialCount)
        }
    }
}

final class CampaignProgressPersistenceTests: XCTestCase {
    
    @MainActor
    func testCampaignLevelPersistence() {
        let gameManager = GameManager()
        
        // Advance to level 1 (Level 2: Target Lock)
        gameManager.loadCampaignLevel(index: 1)
        XCTAssertEqual(gameManager.campaignIndex, 1)
        XCTAssertEqual(gameManager.currentLevel?.title, "Level 2: Target Lock (Contains '11')")
        XCTAssertFalse(gameManager.wasGeneratedByAI)
        
        // Verify saved to UserDefaults
        let saved = UserDefaults.standard.integer(forKey: "savedCampaignIndex")
        XCTAssertEqual(saved, 1)
        
        // Restore to level 0 for clean state
        gameManager.loadCampaignLevel(index: 0)
        XCTAssertEqual(gameManager.campaignIndex, 0)
    }
}

final class MultiAlphabetAutomatonTests: XCTestCase {
    
    /// Test DFA simulation over letter alphabet {a, b} (Contains "aba")
    func testContainsABAPatternOverLetters() {
        let q0 = StateNode(name: "q0", position: .zero, isStartState: true, isAcceptingState: false)
        let q1 = StateNode(name: "q1", position: .zero, isStartState: false, isAcceptingState: false)
        let q2 = StateNode(name: "q2", position: .zero, isStartState: false, isAcceptingState: false)
        let q3 = StateNode(name: "q3", position: .zero, isStartState: false, isAcceptingState: true)
        let nodes = [q0, q1, q2, q3]
        
        let transitions = [
            Transition(fromNodeID: q0.id, toNodeID: q1.id, symbols: ["a"]),
            Transition(fromNodeID: q0.id, toNodeID: q0.id, symbols: ["b"]),
            
            Transition(fromNodeID: q1.id, toNodeID: q1.id, symbols: ["a"]),
            Transition(fromNodeID: q1.id, toNodeID: q2.id, symbols: ["b"]),
            
            Transition(fromNodeID: q2.id, toNodeID: q3.id, symbols: ["a"]),
            Transition(fromNodeID: q2.id, toNodeID: q0.id, symbols: ["b"]),
            
            Transition(fromNodeID: q3.id, toNodeID: q3.id, symbols: ["a", "b"])
        ]
        
        // Passing strings
        XCTAssertTrue(AutomatonEngine.evaluate(input: "aba", nodes: nodes, transitions: transitions))
        XCTAssertTrue(AutomatonEngine.evaluate(input: "aaba", nodes: nodes, transitions: transitions))
        XCTAssertTrue(AutomatonEngine.evaluate(input: "babab", nodes: nodes, transitions: transitions))
        
        // Failing strings
        XCTAssertFalse(AutomatonEngine.evaluate(input: "ab", nodes: nodes, transitions: transitions))
        XCTAssertFalse(AutomatonEngine.evaluate(input: "ba", nodes: nodes, transitions: transitions))
        XCTAssertFalse(AutomatonEngine.evaluate(input: "bb", nodes: nodes, transitions: transitions))
        XCTAssertFalse(AutomatonEngine.evaluate(input: "", nodes: nodes, transitions: transitions))
    }
    
    /// Test DFA simulation over ternary alphabet {0, 1, 2} (Ends in '0')
    func testTernaryAlphabetDFA() {
        let q0 = StateNode(name: "q0", position: .zero, isStartState: true, isAcceptingState: false)
        let qAccept = StateNode(name: "qAccept", position: .zero, isStartState: false, isAcceptingState: true)
        let nodes = [q0, qAccept]
        
        let transitions = [
            Transition(fromNodeID: q0.id, toNodeID: qAccept.id, symbols: ["0"]),
            Transition(fromNodeID: q0.id, toNodeID: q0.id, symbols: ["1", "2"]),
            
            Transition(fromNodeID: qAccept.id, toNodeID: qAccept.id, symbols: ["0"]),
            Transition(fromNodeID: qAccept.id, toNodeID: q0.id, symbols: ["1", "2"])
        ]
        
        XCTAssertTrue(AutomatonEngine.evaluate(input: "0", nodes: nodes, transitions: transitions))
        XCTAssertTrue(AutomatonEngine.evaluate(input: "120", nodes: nodes, transitions: transitions))
        XCTAssertTrue(AutomatonEngine.evaluate(input: "210", nodes: nodes, transitions: transitions))
        
        XCTAssertFalse(AutomatonEngine.evaluate(input: "1", nodes: nodes, transitions: transitions))
        XCTAssertFalse(AutomatonEngine.evaluate(input: "2", nodes: nodes, transitions: transitions))
        XCTAssertFalse(AutomatonEngine.evaluate(input: "01", nodes: nodes, transitions: transitions))
    }
}

final class DynamicAlphabetCompletenessTests: XCTestCase {
    
    @MainActor
    func testAlphabetCompletenessValidation() {
        let vm = MachineViewModel()
        let q0 = StateNode(name: "q0", position: .zero, isStartState: true, isAcceptingState: true)
        vm.nodes = [q0]
        
        // Only has transition for 'a'
        vm.transitions = [
            Transition(fromNodeID: q0.id, toNodeID: q0.id, symbols: ["a"])
        ]
        
        // Validating against {a, b} must fail because 'b' is missing
        let isCompleteAB = vm.validateDFAMachine(alphabet: ["a", "b"])
        XCTAssertFalse(isCompleteAB, "Should fail when missing symbol 'b' on alphabet {a, b}")
        XCTAssertTrue(vm.toastMessage?.contains("'b'") ?? false)
        
        // Add 'b' transition
        vm.transitions.append(Transition(fromNodeID: q0.id, toNodeID: q0.id, symbols: ["b"]))
        let isNowComplete = vm.validateDFAMachine(alphabet: ["a", "b"])
        XCTAssertTrue(isNowComplete, "Should pass when both 'a' and 'b' have transitions")
        
        // But validating against ternary {a, b, c} must now fail on 'c'
        let isCompleteABC = vm.validateDFAMachine(alphabet: ["a", "b", "c"])
        XCTAssertFalse(isCompleteABC, "Should fail when missing symbol 'c' on alphabet {a, b, c}")
        XCTAssertTrue(vm.toastMessage?.contains("'c'") ?? false)
        
        // Out-of-alphabet typo must fail immediately with a clear toast message
        vm.transitions.append(Transition(fromNodeID: q0.id, toNodeID: q0.id, symbols: ["z"]))
        let hasInvalidSymbol = vm.validateDFAMachine(alphabet: ["a", "b", "c"])
        XCTAssertFalse(hasInvalidSymbol, "Should reject out-of-alphabet symbol 'z' immediately")
        XCTAssertTrue(vm.toastMessage?.contains("'z'") ?? false)
        XCTAssertTrue(vm.toastMessage?.contains("not in") ?? false)
    }
}

final class DynamicBFSValidatorTests: XCTestCase {
    
    func testBFSValidationOverLetters() {
        // Pattern: starts with 'a' and ends with 'b' over {a, b}
        let pattern = "^a[ab]*b$"
        let (passing, failing, isValid) = DFAPuzzleValidator.validateAndSynthesize(
            regexPattern: pattern,
            candidatePassing: ["ab"],
            candidateFailing: ["a", "ba"],
            targetCount: 3,
            alphabet: ["a", "b"]
        )
        
        XCTAssertTrue(isValid)
        XCTAssertEqual(passing.count, 3)
        XCTAssertEqual(failing.count, 3)
        
        // Every passing string must start with 'a' and end with 'b'
        for s in passing {
            XCTAssertTrue(s.hasPrefix("a") && s.hasSuffix("b"), "String '\(s)' should match pattern")
        }
        
        // No failing string may match the regex
        for s in failing {
            let matches = s.hasPrefix("a") && s.hasSuffix("b") && !s.isEmpty
            XCTAssertFalse(matches, "String '\(s)' must not match pattern")
        }
    }
    
    func testBFSValidationOverTernaryAlphabet() {
        // Pattern: contains '2' over {0, 1, 2}
        let pattern = "^[012]*2[012]*$"
        let (passing, failing, isValid) = DFAPuzzleValidator.validateAndSynthesize(
            regexPattern: pattern,
            candidatePassing: [],
            candidateFailing: [],
            targetCount: 3,
            alphabet: ["0", "1", "2"]
        )
        
        XCTAssertTrue(isValid)
        XCTAssertEqual(passing.count, 3)
        XCTAssertEqual(failing.count, 3)
        
        for s in passing {
            XCTAssertTrue(s.contains("2"))
        }
        for s in failing {
            XCTAssertFalse(s.contains("2"))
        }
    }
}

final class DFALevelCodableTests: XCTestCase {
    
    func testLevelWithReferenceDFAEncodesAndDecodesCleanly() throws {
        let refDFA = try ReferenceDFA.contains("aba", alphabet: ["a", "b"]).minimized()
        let original = DFALevel(
            id: 100,
            title: "Wake Word",
            ruleDescription: "Accept strings over { a, b } that contain the substring 'aba'.",
            passingStrings: ["aba", "aaba", "abab"],
            failingStrings: ["ab", "ba", "bb"],
            alphabet: ["a", "b"],
            flavorText: "Listen for the wake word 'aba'.",
            difficulty: DFADifficulty.from(stateCount: refDFA.stateCount),
            canonicalSignature: refDFA.canonicalSignature(),
            referenceDFA: refDFA
        )
        
        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(DFALevel.self, from: encoded)
        
        XCTAssertEqual(decoded.id, original.id)
        XCTAssertEqual(decoded.alphabet, ["a", "b"])
        XCTAssertEqual(decoded.passingStrings, ["aba", "aaba", "abab"])
        XCTAssertEqual(decoded.flavorText, "Listen for the wake word 'aba'.")
        XCTAssertEqual(decoded.difficulty, .medium)
        XCTAssertEqual(decoded.canonicalSignature, refDFA.canonicalSignature())
        XCTAssertEqual(decoded.referenceDFA, refDFA)
    }
}

final class ReferenceDFATests: XCTestCase {
    
    func testContainsAndForbidsOverMultipleAlphabets() throws {
        let containsABA = try ReferenceDFA.contains("aba", alphabet: ["b", "a", "a"])
        XCTAssertEqual(containsABA.alphabet, ["a", "b"], "Alphabet should be sorted and deduplicated")
        XCTAssertTrue(containsABA.evaluate("aba"))
        XCTAssertTrue(containsABA.evaluate("aaba"))
        XCTAssertTrue(containsABA.evaluate("babab"))
        XCTAssertFalse(containsABA.evaluate(""))
        XCTAssertFalse(containsABA.evaluate("ab"))
        XCTAssertFalse(containsABA.evaluate("aaab"))
        XCTAssertFalse(containsABA.evaluate("abac"), "Out-of-alphabet symbol must reject")
        
        let forbidsABA = try ReferenceDFA.forbids("aba", alphabet: ["a", "b"])
        XCTAssertFalse(forbidsABA.evaluate("aba"))
        XCTAssertFalse(forbidsABA.evaluate("babab"))
        XCTAssertTrue(forbidsABA.evaluate(""))
        XCTAssertTrue(forbidsABA.evaluate("ab"))
        XCTAssertTrue(forbidsABA.evaluate("abbba"))
        
        let contains101 = try ReferenceDFA.contains("101", alphabet: ["0", "1", "2"])
        XCTAssertTrue(contains101.evaluate("21012"))
        XCTAssertFalse(contains101.evaluate("21021"))
    }
    
    func testStartsWithAndEndsWith() throws {
        let startsAB = try ReferenceDFA.startsWith("ab", alphabet: ["a", "b", "c"])
        XCTAssertTrue(startsAB.evaluate("ab"))
        XCTAssertTrue(startsAB.evaluate("abca"))
        XCTAssertFalse(startsAB.evaluate(""))
        XCTAssertFalse(startsAB.evaluate("a"))
        XCTAssertFalse(startsAB.evaluate("cab"))
        
        let ends01 = try ReferenceDFA.endsWith("01", alphabet: ["0", "1"])
        XCTAssertTrue(ends01.evaluate("01"))
        XCTAssertTrue(ends01.evaluate("1001"))
        XCTAssertTrue(ends01.evaluate("0101"))
        XCTAssertFalse(ends01.evaluate(""))
        XCTAssertFalse(ends01.evaluate("010"))
        XCTAssertFalse(ends01.evaluate("11"))
    }
    
    func testCountMod() throws {
        let evenOnes = try ReferenceDFA.countMod(symbol: "1", modulus: 2, remainder: 0, alphabet: ["0", "1"])
        XCTAssertTrue(evenOnes.evaluate(""))
        XCTAssertTrue(evenOnes.evaluate("000"))
        XCTAssertTrue(evenOnes.evaluate("11"))
        XCTAssertTrue(evenOnes.evaluate("01010"))
        XCTAssertFalse(evenOnes.evaluate("1"))
        XCTAssertFalse(evenOnes.evaluate("111"))
        
        let mod3Rem1 = try ReferenceDFA.countMod(symbol: "a", modulus: 3, remainder: 1, alphabet: ["a", "b", "c"])
        XCTAssertTrue(mod3Rem1.evaluate("a"))
        XCTAssertTrue(mod3Rem1.evaluate("bacbaaa"))
        XCTAssertFalse(mod3Rem1.evaluate(""))
        XCTAssertFalse(mod3Rem1.evaluate("aa"))
        XCTAssertFalse(mod3Rem1.evaluate("aaa"))
    }
    
    func testStrictAlternation() throws {
        let altAB = try ReferenceDFA.strictAlternation(first: "a", second: "b", alphabet: ["a", "b", "c"])
        XCTAssertTrue(altAB.evaluate(""))
        XCTAssertTrue(altAB.evaluate("a"))
        XCTAssertTrue(altAB.evaluate("b"))
        XCTAssertTrue(altAB.evaluate("ababa"))
        XCTAssertTrue(altAB.evaluate("babab"))
        XCTAssertFalse(altAB.evaluate("aa"))
        XCTAssertFalse(altAB.evaluate("bb"))
        XCTAssertFalse(altAB.evaluate("abc"), "Symbol outside {first, second} must trap")
    }
    
    func testLexicalOrderAndTokenPrefix() throws {
        let lex = try ReferenceDFA.lexicalOrder(alphabet: ["c", "a", "b"])
        XCTAssertTrue(lex.evaluate(""))
        XCTAssertTrue(lex.evaluate("a"))
        XCTAssertTrue(lex.evaluate("ac"))
        XCTAssertTrue(lex.evaluate("aabbcc"))
        XCTAssertFalse(lex.evaluate("ba"))
        XCTAssertFalse(lex.evaluate("cb"))
        XCTAssertFalse(lex.evaluate("aba"))
        
        let token = try ReferenceDFA.tokenPrefix(leadingSymbols: ["a", "b"], alphabet: ["a", "b", "0", "1"])
        XCTAssertTrue(token.evaluate("a"))
        XCTAssertTrue(token.evaluate("b01a"))
        XCTAssertFalse(token.evaluate(""))
        XCTAssertFalse(token.evaluate("0a"))
        XCTAssertFalse(token.evaluate("1"))
    }
    
    func testCombinatorsAndDeMorgansLaw() throws {
        let startsA = try ReferenceDFA.startsWith("a", alphabet: ["a", "b"])
        let forbidsBB = try ReferenceDFA.forbids("bb", alphabet: ["a", "b"])
        
        let both = try startsA.intersect(forbidsBB)
        let either = try startsA.union(forbidsBB)
        let deMorganLeft = both.complement()
        let deMorganRight = try startsA.complement().union(forbidsBB.complement())
        
        XCTAssertLessThanOrEqual(both.stateCount, startsA.stateCount * forbidsBB.stateCount)
        
        let samples = ["", "a", "b", "ab", "ba", "aa", "bb", "aba", "abb", "aab", "abba", "baba", "babba"]
        for s in samples {
            XCTAssertEqual(both.evaluate(s), startsA.evaluate(s) && forbidsBB.evaluate(s), "Intersect mismatch on '\(s)'")
            XCTAssertEqual(either.evaluate(s), startsA.evaluate(s) || forbidsBB.evaluate(s), "Union mismatch on '\(s)'")
            XCTAssertEqual(deMorganLeft.evaluate(s), deMorganRight.evaluate(s), "De Morgan mismatch on '\(s)'")
        }
    }
    
    func testErrorHandling() throws {
        XCTAssertThrowsError(try ReferenceDFA.contains("a", alphabet: [])) { error in
            XCTAssertEqual(error as? ReferenceDFAError, .emptyAlphabet)
        }
        XCTAssertThrowsError(try ReferenceDFA.contains("", alphabet: ["0", "1"])) { error in
            XCTAssertEqual(error as? ReferenceDFAError, .emptyPattern)
        }
        XCTAssertThrowsError(try ReferenceDFA.contains("02", alphabet: ["0", "1"])) { error in
            XCTAssertEqual(error as? ReferenceDFAError, .symbolNotInAlphabet("2"))
        }
        XCTAssertThrowsError(try ReferenceDFA.countMod(symbol: "1", modulus: 0, remainder: 0, alphabet: ["0", "1"])) { error in
            XCTAssertEqual(error as? ReferenceDFAError, .invalidModulus(0))
        }
        
        let dfaBinary = try ReferenceDFA.startsWith("0", alphabet: ["0", "1"])
        let dfaLetters = try ReferenceDFA.startsWith("a", alphabet: ["a", "b"])
        XCTAssertThrowsError(try dfaBinary.intersect(dfaLetters)) { error in
            XCTAssertEqual(error as? ReferenceDFAError, .alphabetMismatch)
        }
        
        let dfa1 = try ReferenceDFA.contains("00", alphabet: ["0", "1"])
        let dfa2 = try ReferenceDFA.contains("11", alphabet: ["0", "1"])
        XCTAssertThrowsError(try dfa1.intersect(dfa2, maxStates: 2)) { error in
            XCTAssertEqual(error as? ReferenceDFAError, .stateLimitExceeded(limit: 2))
        }
    }
}

final class DFAEquivalenceTests: XCTestCase {
    
    /// Helper for the canonical 3-state "ends in 01" canvas diagram.
    private func makeEndsIn01Canvas() -> ([StateNode], [Transition]) {
        let q0 = StateNode(name: "q0", position: .zero, isStartState: true, isAcceptingState: false)
        let q1 = StateNode(name: "q1", position: .zero, isStartState: false, isAcceptingState: false)
        let q2 = StateNode(name: "q2", position: .zero, isStartState: false, isAcceptingState: true)
        
        let transitions = [
            Transition(fromNodeID: q0.id, toNodeID: q1.id, symbols: ["0"]),
            Transition(fromNodeID: q0.id, toNodeID: q0.id, symbols: ["1"]),
            Transition(fromNodeID: q1.id, toNodeID: q1.id, symbols: ["0"]),
            Transition(fromNodeID: q1.id, toNodeID: q2.id, symbols: ["1"]),
            Transition(fromNodeID: q2.id, toNodeID: q1.id, symbols: ["0"]),
            Transition(fromNodeID: q2.id, toNodeID: q0.id, symbols: ["1"])
        ]
        return ([q0, q1, q2], transitions)
    }
    
    func testIdenticalAndRedundantEquivalentDFAs() throws {
        let reference = try ReferenceDFA.endsWith("01", alphabet: ["0", "1"])
        let (nodes, transitions) = makeEndsIn01Canvas()
        let playerDFA = try ReferenceDFA.fromCanvas(nodes: nodes, transitions: transitions, alphabet: ["0", "1"])
        
        XCTAssertEqual(try playerDFA.checkEquivalence(with: reference), .equivalent)
        XCTAssertTrue(try playerDFA.isEquivalent(to: reference))
        
        // 4-state DFA with an extra equivalent "also saw 0" state should still be equivalent.
        let q0 = StateNode(name: "q0", position: .zero, isStartState: true, isAcceptingState: false)
        let q1a = StateNode(name: "q1a", position: .zero, isStartState: false, isAcceptingState: false)
        let q1b = StateNode(name: "q1b", position: .zero, isStartState: false, isAcceptingState: false)
        let q2 = StateNode(name: "q2", position: .zero, isStartState: false, isAcceptingState: true)
        let redundantTransitions = [
            Transition(fromNodeID: q0.id, toNodeID: q1a.id, symbols: ["0"]),
            Transition(fromNodeID: q0.id, toNodeID: q0.id, symbols: ["1"]),
            Transition(fromNodeID: q1a.id, toNodeID: q1b.id, symbols: ["0"]),
            Transition(fromNodeID: q1a.id, toNodeID: q2.id, symbols: ["1"]),
            Transition(fromNodeID: q1b.id, toNodeID: q1a.id, symbols: ["0"]),
            Transition(fromNodeID: q1b.id, toNodeID: q2.id, symbols: ["1"]),
            Transition(fromNodeID: q2.id, toNodeID: q1a.id, symbols: ["0"]),
            Transition(fromNodeID: q2.id, toNodeID: q0.id, symbols: ["1"])
        ]
        let redundantDFA = try ReferenceDFA.fromCanvas(
            nodes: [q0, q1a, q1b, q2],
            transitions: redundantTransitions,
            alphabet: ["0", "1"]
        )
        XCTAssertEqual(try redundantDFA.checkEquivalence(with: reference), .equivalent)
    }
    
    func testSamplePassingButBuggyDFACatchesShortestCounterexample() throws {
        // Buggy "ends in 01": from q2 on '0' it goes to q0 instead of q1,
        // so it still passes ["01", "101", "001"] and rejects ["0", "11", "10"],
        // but fails on "0101" (expected ACCEPT, actual REJECT).
        let reference = try ReferenceDFA.endsWith("01", alphabet: ["0", "1"])
        let q0 = StateNode(name: "q0", position: .zero, isStartState: true, isAcceptingState: false)
        let q1 = StateNode(name: "q1", position: .zero, isStartState: false, isAcceptingState: false)
        let q2 = StateNode(name: "q2", position: .zero, isStartState: false, isAcceptingState: true)
        let buggyTransitions = [
            Transition(fromNodeID: q0.id, toNodeID: q1.id, symbols: ["0"]),
            Transition(fromNodeID: q0.id, toNodeID: q0.id, symbols: ["1"]),
            Transition(fromNodeID: q1.id, toNodeID: q1.id, symbols: ["0"]),
            Transition(fromNodeID: q1.id, toNodeID: q2.id, symbols: ["1"]),
            Transition(fromNodeID: q2.id, toNodeID: q0.id, symbols: ["0"]), // Bug! Should go to q1
            Transition(fromNodeID: q2.id, toNodeID: q0.id, symbols: ["1"])
        ]
        let buggyDFA = try ReferenceDFA.fromCanvas(nodes: [q0, q1, q2], transitions: buggyTransitions, alphabet: ["0", "1"])
        
        // Sanity check: all 6 classic sample strings pass!
        for s in ["01", "101", "001"] { XCTAssertTrue(buggyDFA.evaluate(s)) }
        for s in ["0", "11", "10"] { XCTAssertFalse(buggyDFA.evaluate(s)) }
        
        // Exact Grader must catch the shortest counterexample "0101".
        XCTAssertEqual(
            try buggyDFA.checkEquivalence(with: reference),
            .counterexample(input: "0101", expectedAccepted: true, actualAccepted: false)
        )
        XCTAssertFalse(try buggyDFA.isEquivalent(to: reference))
    }
    
    func testFalseAcceptAndEmptyStringCounterexamples() throws {
        // False accept: accepts everything vs ends in "1" -> shortest false accept is ""
        let acceptAll = ReferenceDFA(
            alphabet: ["0", "1"],
            stateCount: 1,
            startState: 0,
            acceptingStates: [true],
            transitions: [0, 0]
        )
        let ends1 = try ReferenceDFA.endsWith("1", alphabet: ["0", "1"])
        XCTAssertEqual(
            try acceptAll.checkEquivalence(with: ends1),
            .counterexample(input: "", expectedAccepted: false, actualAccepted: true)
        )
        
        // Start state matches, length 1 disagrees: accepts "a" or "b" vs forbids "b"
        let forbidsB = try ReferenceDFA.forbids("b", alphabet: ["a", "b"])
        XCTAssertEqual(
            try ReferenceDFA(
                alphabet: ["a", "b"],
                stateCount: 1,
                startState: 0,
                acceptingStates: [true],
                transitions: [0, 0]
            ).checkEquivalence(with: forbidsB),
            .counterexample(input: "b", expectedAccepted: false, actualAccepted: true)
        )
    }
    
    func testMultiSymbolBundledCanvasConversion() throws {
        let reference = try ReferenceDFA.tokenPrefix(leadingSymbols: ["a", "b"], alphabet: ["a", "b", "0", "1"])
        let start = StateNode(name: "q0", position: .zero, isStartState: true, isAcceptingState: false)
        let accept = StateNode(name: "q1", position: .zero, isStartState: false, isAcceptingState: true)
        let trap = StateNode(name: "trap", position: .zero, isStartState: false, isAcceptingState: false)
        
        let transitions = [
            Transition(fromNodeID: start.id, toNodeID: accept.id, symbols: ["a", "b"]),
            Transition(fromNodeID: start.id, toNodeID: trap.id, symbols: ["0", "1"]),
            Transition(fromNodeID: accept.id, toNodeID: accept.id, symbols: ["a", "b", "0", "1"]),
            Transition(fromNodeID: trap.id, toNodeID: trap.id, symbols: ["a", "b", "0", "1"])
        ]
        
        let playerDFA = try ReferenceDFA.fromCanvas(
            nodes: [start, accept, trap],
            transitions: transitions,
            alphabet: ["a", "b", "0", "1"]
        )
        XCTAssertEqual(try playerDFA.checkEquivalence(with: reference), .equivalent)
    }
    
    func testFromCanvasAndEquivalenceErrors() throws {
        let q0 = StateNode(name: "q0", position: .zero, isStartState: true, isAcceptingState: false)
        let q1 = StateNode(name: "q1", position: .zero, isStartState: false, isAcceptingState: true)
        let qStart2 = StateNode(name: "q2", position: .zero, isStartState: true, isAcceptingState: false)
        
        // Missing start state
        XCTAssertThrowsError(try ReferenceDFA.fromCanvas(nodes: [q1], transitions: [], alphabet: ["0", "1"])) {
            XCTAssertEqual($0 as? ReferenceDFAError, .missingStartState)
        }
        
        // Multiple start states
        XCTAssertThrowsError(try ReferenceDFA.fromCanvas(nodes: [q0, qStart2], transitions: [], alphabet: ["0", "1"])) {
            XCTAssertEqual($0 as? ReferenceDFAError, .multipleStartStates)
        }
        
        // Unknown transition target
        let ghost = UUID()
        let badTarget = [Transition(fromNodeID: q0.id, toNodeID: ghost, symbols: ["0"])]
        XCTAssertThrowsError(try ReferenceDFA.fromCanvas(nodes: [q0], transitions: badTarget, alphabet: ["0", "1"])) {
            XCTAssertEqual($0 as? ReferenceDFAError, .unknownTransitionTarget)
        }
        
        // Out-of-alphabet symbol
        let badSymbol = [Transition(fromNodeID: q0.id, toNodeID: q0.id, symbols: ["c"])]
        XCTAssertThrowsError(try ReferenceDFA.fromCanvas(nodes: [q0], transitions: badSymbol, alphabet: ["a", "b"])) {
            XCTAssertEqual($0 as? ReferenceDFAError, .symbolNotInAlphabet("c"))
        }
        
        // Non-deterministic (duplicate transition for '0')
        let dup = [
            Transition(fromNodeID: q0.id, toNodeID: q0.id, symbols: ["0"]),
            Transition(fromNodeID: q0.id, toNodeID: q1.id, symbols: ["0"])
        ]
        XCTAssertThrowsError(try ReferenceDFA.fromCanvas(nodes: [q0, q1], transitions: dup, alphabet: ["0", "1"])) {
            XCTAssertEqual($0 as? ReferenceDFAError, .nonDeterministic(stateName: "q0", symbol: "0"))
        }
        
        // Missing transition for '1'
        let incomplete = [Transition(fromNodeID: q0.id, toNodeID: q0.id, symbols: ["0"])]
        XCTAssertThrowsError(try ReferenceDFA.fromCanvas(nodes: [q0], transitions: incomplete, alphabet: ["0", "1"])) {
            XCTAssertEqual($0 as? ReferenceDFAError, .missingTransition(stateName: "q0", symbol: "1"))
        }
        
        // Alphabet mismatch on checkEquivalence
        let binary = try ReferenceDFA.endsWith("1", alphabet: ["0", "1"])
        let letters = try ReferenceDFA.endsWith("a", alphabet: ["a", "b"])
        XCTAssertThrowsError(try binary.checkEquivalence(with: letters)) {
            XCTAssertEqual($0 as? ReferenceDFAError, .alphabetMismatch)
        }
    }
}

final class DFAMinimizationTests: XCTestCase {
    
    func testUnreachableStateRemovalAndRedundantMerging() throws {
        let canonical = try ReferenceDFA.endsWith("01", alphabet: ["0", "1"]).minimized()
        XCTAssertEqual(canonical.stateCount, 3)
        
        // 5-state "ends in 01" DFA: duplicated q1a/q1b + unreachable garbage state.
        let bloated = ReferenceDFA(
            alphabet: ["0", "1"],
            stateCount: 5,
            startState: 0,
            acceptingStates: [false, false, false, true, true],
            transitions: [
                // 0 (q0): 0 -> 1 (q1a), 1 -> 0
                1, 0,
                // 1 (q1a): 0 -> 2 (q1b), 1 -> 3 (q2)
                2, 3,
                // 2 (q1b): 0 -> 1 (q1a), 1 -> 3 (q2)
                1, 3,
                // 3 (q2): 0 -> 1 (q1a), 1 -> 0
                1, 0,
                // 4 (unreachable): self-loops
                4, 4
            ]
        )
        
        let min = bloated.minimized()
        XCTAssertEqual(min.stateCount, 3)
        XCTAssertEqual(min.startState, 0)
        XCTAssertEqual(min, canonical)
        XCTAssertEqual(try min.checkEquivalence(with: bloated), .equivalent)
    }
    
    func testTextbookMinimalStateCounts() throws {
        let ends01 = try ReferenceDFA.endsWith("01", alphabet: ["0", "1"]).minimized()
        XCTAssertEqual(ends01.stateCount, 3)
        
        let containsABA = try ReferenceDFA.contains("aba", alphabet: ["a", "b"]).minimized()
        XCTAssertEqual(containsABA.stateCount, 4)
        
        let evenOnes = try ReferenceDFA.countMod(symbol: "1", modulus: 2, remainder: 0, alphabet: ["0", "1"]).minimized()
        XCTAssertEqual(evenOnes.stateCount, 2)
    }
    
    func testTrivialLanguagesCollapseToOneState() {
        let allAccept = ReferenceDFA(
            alphabet: ["0", "1"],
            stateCount: 3,
            startState: 1,
            acceptingStates: [true, true, true],
            transitions: [1, 2, 2, 0, 0, 1]
        ).minimized()
        XCTAssertEqual(allAccept.stateCount, 1)
        XCTAssertEqual(allAccept.acceptingStates, [true])
        XCTAssertEqual(allAccept.transitions, [0, 0])
        
        let allReject = ReferenceDFA(
            alphabet: ["a", "b"],
            stateCount: 2,
            startState: 0,
            acceptingStates: [false, false],
            transitions: [1, 0, 0, 1]
        ).minimized()
        XCTAssertEqual(allReject.stateCount, 1)
        XCTAssertEqual(allReject.acceptingStates, [false])
        XCTAssertEqual(allReject.transitions, [0, 0])
    }
    
    func testCanonicalSignatureDeduplication() throws {
        let forbids11A = try ReferenceDFA.forbids("11", alphabet: ["0", "1"])
        let forbids11B = try ReferenceDFA.contains("11", alphabet: ["0", "1"]).complement()
        XCTAssertEqual(forbids11A.canonicalSignature(), forbids11B.canonicalSignature())
        
        let forbids00 = try ReferenceDFA.forbids("00", alphabet: ["0", "1"])
        XCTAssertNotEqual(forbids11A.canonicalSignature(), forbids00.canonicalSignature())
        
        // Same "ends in 01" DFA built with reordered canvas node IDs/order must share the same signature.
        let q2 = StateNode(name: "end", position: .zero, isStartState: false, isAcceptingState: true)
        let q0 = StateNode(name: "start", position: .zero, isStartState: true, isAcceptingState: false)
        let q1 = StateNode(name: "mid", position: .zero, isStartState: false, isAcceptingState: false)
        let transitions = [
            Transition(fromNodeID: q0.id, toNodeID: q1.id, symbols: ["0"]),
            Transition(fromNodeID: q0.id, toNodeID: q0.id, symbols: ["1"]),
            Transition(fromNodeID: q1.id, toNodeID: q1.id, symbols: ["0"]),
            Transition(fromNodeID: q1.id, toNodeID: q2.id, symbols: ["1"]),
            Transition(fromNodeID: q2.id, toNodeID: q1.id, symbols: ["0"]),
            Transition(fromNodeID: q2.id, toNodeID: q0.id, symbols: ["1"])
        ]
        let fromCanvas = try ReferenceDFA.fromCanvas(nodes: [q2, q0, q1], transitions: transitions, alphabet: ["0", "1"])
        let refEnds01 = try ReferenceDFA.endsWith("01", alphabet: ["0", "1"])
        XCTAssertEqual(fromCanvas.canonicalSignature(), refEnds01.canonicalSignature())
    }
    
    func testGenerateExamplesAcrossAlphabetsAndEdgeCases() throws {
        let dfas: [ReferenceDFA] = [
            try ReferenceDFA.contains("aba", alphabet: ["a", "b"]),
            try ReferenceDFA.endsWith("01", alphabet: ["0", "1"]),
            try ReferenceDFA.tokenPrefix(leadingSymbols: ["a", "b"], alphabet: ["a", "b", "0", "1"])
        ]
        
        for dfa in dfas {
            let (passing, failing) = dfa.generateExamples(passingCount: 3, failingCount: 3)
            XCTAssertEqual(passing.count, 3)
            XCTAssertEqual(failing.count, 3)
            XCTAssertEqual(Set(passing).count, 3, "Passing examples must be unique")
            XCTAssertEqual(Set(failing).count, 3, "Failing examples must be unique")
            for s in passing { XCTAssertTrue(dfa.evaluate(s), "Expected '\(s)' to pass") }
            for s in failing { XCTAssertFalse(dfa.evaluate(s), "Expected '\(s)' to fail") }
        }
        
        // Universal language: 0 failing strings, returns cleanly without hanging.
        let acceptAll = ReferenceDFA(
            alphabet: ["0", "1"],
            stateCount: 1,
            startState: 0,
            acceptingStates: [true],
            transitions: [0, 0]
        )
        let (allPass, allPassFail) = acceptAll.generateExamples(passingCount: 3, failingCount: 3)
        XCTAssertEqual(allPass.count, 3)
        XCTAssertTrue(allPassFail.isEmpty)
        
        // Exact ε-only language: must include "" as fallback passing string.
        let epsilonOnly = ReferenceDFA(
            alphabet: ["0", "1"],
            stateCount: 2,
            startState: 0,
            acceptingStates: [true, false],
            transitions: [1, 1, 1, 1]
        )
        let (epsPass, epsFail) = epsilonOnly.generateExamples(passingCount: 3, failingCount: 3)
        XCTAssertEqual(epsPass, [""])
        XCTAssertEqual(epsFail.count, 3)
        for s in epsFail { XCTAssertFalse(epsilonOnly.evaluate(s)) }
    }
}

final class PuzzleGeneratorTests: XCTestCase {
    
    /// Simple deterministic SplitMix64 RNG so tests are 100% reproducible.
    private struct SeededRNG: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9e3779b97f4a7c15
            var z = state
            z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
            z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
            return z ^ (z >> 31)
        }
    }
    
    func testShuffledBagDealsEveryValidCardOncePerCycle() {
        var scheduler = PuzzleScheduler()
        var rng = SeededRNG(state: 42)
        let cycleSize = scheduler.cycleSize
        
        // 5 alphabets × 7 universal archetypes + 1 mixed alphabet × tokenPrefix = 36 cards.
        XCTAssertEqual(cycleSize, 36)
        
        var seen = Set<String>()
        for _ in 0..<cycleSize {
            let card = scheduler.nextCard(using: &rng)
            if card.archetype == .tokenPrefix {
                XCTAssertTrue(card.alphabet.contains { $0.isLetter } && card.alphabet.contains { $0.isNumber })
            }
            let key = "\(String(card.alphabet))|\(card.archetype.rawValue)"
            XCTAssertTrue(seen.insert(key).inserted, "Card \(key) should not repeat within one cycle")
        }
        XCTAssertEqual(seen.count, cycleSize)
        
        // Next card starts a fresh cycle without crashing.
        let nextCycleCard = scheduler.nextCard(using: &rng)
        XCTAssertFalse(nextCycleCard.alphabet.isEmpty)
    }
    
    func testRecentSignatureTrackerEnforcesBoundedFIFO() {
        var tracker = RecentSignatureTracker(maxCount: 3)
        tracker.record("s1")
        tracker.record("s2")
        tracker.record("s3")
        XCTAssertEqual(tracker.count, 3)
        XCTAssertTrue(tracker.contains("s1"))
        
        // Recording a duplicate should not evict existing entries.
        tracker.record("s2")
        XCTAssertEqual(tracker.count, 3)
        XCTAssertTrue(tracker.contains("s1"))
        
        // Recording a new entry evicts oldest ("s1").
        tracker.record("s4")
        XCTAssertEqual(tracker.count, 3)
        XCTAssertFalse(tracker.contains("s1"))
        XCTAssertTrue(tracker.contains("s2"))
        XCTAssertTrue(tracker.contains("s3"))
        XCTAssertTrue(tracker.contains("s4"))
    }
    
    func testProceduralGenerationProduces40VerifiedPuzzles() {
        var scheduler = PuzzleScheduler()
        let source = ProceduralPuzzleSource()
        var tracker = RecentSignatureTracker(maxCount: 30)
        var rng = SeededRNG(state: 12345)
        
        for _ in 0..<40 {
            let card = scheduler.nextCard(using: &rng)
            let mode = scheduler.nextCombinationMode(using: &rng)
            guard let puzzle = source.generate(for: card, mode: mode, avoiding: tracker, using: &rng) else {
                XCTFail("Failed to generate puzzle for card \(card) mode \(mode)")
                continue
            }
            
            XCTAssertTrue((2...8).contains(puzzle.referenceDFA.stateCount), "State count out of range for \(puzzle.title): \(puzzle.referenceDFA.stateCount)")
            XCTAssertEqual(puzzle.passingStrings.count, 3)
            XCTAssertEqual(puzzle.failingStrings.count, 3)
            XCTAssertEqual(puzzle.canonicalSignature, puzzle.referenceDFA.canonicalSignature())
            XCTAssertEqual(puzzle.difficulty, DFADifficulty.from(stateCount: puzzle.referenceDFA.stateCount))
            XCTAssertFalse(puzzle.formalRule.isEmpty)
            
            for s in puzzle.passingStrings {
                XCTAssertTrue(puzzle.referenceDFA.evaluate(s), "Expected '\(s)' to pass for \(puzzle.title)")
            }
            for s in puzzle.failingStrings {
                XCTAssertFalse(puzzle.referenceDFA.evaluate(s), "Expected '\(s)' to fail for \(puzzle.title)")
            }
            
            tracker.record(puzzle.canonicalSignature)
        }
    }
    
    func testCombinationModesAndModeBag() throws {
        var scheduler = PuzzleScheduler()
        var rng = SeededRNG(state: 999)
        
        var counts = [PuzzleCombinationMode: Int]()
        for _ in 0..<PuzzleCombinationMode.defaultBag.count {
            let mode = scheduler.nextCombinationMode(using: &rng)
            counts[mode, default: 0] += 1
        }
        XCTAssertEqual(counts[.single], 2)
        XCTAssertEqual(counts[.and], 1)
        XCTAssertEqual(counts[.or], 1)
        XCTAssertEqual(counts[.not], 1)
        
        let source = ProceduralPuzzleSource()
        let tracker = RecentSignatureTracker(maxCount: 10)
        let card = PuzzleCard(alphabet: ["a", "b"], archetype: .startsWith)
        
        for mode in PuzzleCombinationMode.allCases {
            let puzzle = try XCTUnwrap(source.generate(for: card, mode: mode, avoiding: tracker, using: &rng))
            XCTAssertTrue((2...8).contains(puzzle.referenceDFA.stateCount))
            XCTAssertEqual(puzzle.passingStrings.count, 3)
            XCTAssertEqual(puzzle.failingStrings.count, 3)
            for s in puzzle.passingStrings { XCTAssertTrue(puzzle.referenceDFA.evaluate(s)) }
            for s in puzzle.failingStrings { XCTAssertFalse(puzzle.referenceDFA.evaluate(s)) }
        }
        
        // Verify explicit `.and` / `.or` / `.not` recipe composition rules and titles.
        let startsA = PuzzleRecipe.startsWith("a")
        let evenB = PuzzleRecipe.countMod(symbol: "b", modulus: 2, remainder: 0)
        let combo = PuzzleRecipe.and(startsA, evenB)
        XCTAssertTrue(combo.formalRuleDescription(alphabet: ["a", "b"]).contains("BOTH"))
        XCTAssertTrue(combo.defaultTitle().contains("AND"))
        let comboDFA = try combo.buildDFA(alphabet: ["a", "b"])
        XCTAssertTrue(comboDFA.evaluate("abb"))
        XCTAssertFalse(comboDFA.evaluate("ab"))
        XCTAssertFalse(comboDFA.evaluate("bb"))
    }
    
    func testProceduralSourceAvoidsRecentDuplicateSignatures() throws {
        let source = ProceduralPuzzleSource(minStates: 2, maxStates: 6)
        var tracker = RecentSignatureTracker(maxCount: 10)
        var rng = SeededRNG(state: 7)
        
        let blocked = try ReferenceDFA.forbids("11", alphabet: ["0", "1"]).canonicalSignature()
        tracker.record(blocked)
        
        let card = PuzzleCard(alphabet: ["0", "1"], archetype: .forbids)
        let generated = try XCTUnwrap(source.generate(for: card, avoiding: tracker, maxAttempts: 24, using: &rng))
        XCTAssertNotEqual(generated.canonicalSignature, blocked, "Should avoid recently recorded canonical signature")
    }
}

final class FoundationModelsValidationTests: XCTestCase {
    
    func testValidParameterDraftsAcrossArchetypes() {
        let validator = PuzzleParameterValidator(minStates: 2, maxStates: 8)
        let tracker = RecentSignatureTracker(maxCount: 10)
        
        // contains over {a, b}
        let containsResult = validator.validate(
            payload: PuzzleDraftPayload(pattern: " aba ", title: "Wake Word", flavor: "Listen for 'aba'."),
            card: PuzzleCard(alphabet: ["a", "b"], archetype: .contains),
            mode: .single,
            avoiding: tracker
        )
        XCTAssertEqual(containsResult, .valid(recipe: .contains("aba"), title: "Wake Word", flavor: "Listen for 'aba'."))
        
        // endsWith with `.not` complement
        let notEndsResult = validator.validate(
            payload: PuzzleDraftPayload(pattern: "01", title: "No Echo", flavor: "Block ending '01'."),
            card: PuzzleCard(alphabet: ["0", "1"], archetype: .endsWith),
            mode: .not,
            avoiding: tracker
        )
        XCTAssertEqual(notEndsResult, .valid(recipe: .not(.endsWith("01")), title: "No Echo", flavor: "Block ending '01'."))
        
        // countMod over {a, b, c}
        let modResult = validator.validate(
            payload: PuzzleDraftPayload(targetSymbol: "a", modulus: 3, remainder: 1, title: "Triplet"),
            card: PuzzleCard(alphabet: ["a", "b", "c"], archetype: .countMod),
            mode: .single,
            avoiding: tracker
        )
        XCTAssertEqual(modResult, .valid(recipe: .countMod(symbol: "a", modulus: 3, remainder: 1), title: "Triplet", flavor: nil))
        
        // strictAlternation
        let altResult = validator.validate(
            payload: PuzzleDraftPayload(targetSymbol: "a", secondSymbol: "b", title: "Ping Pong"),
            card: PuzzleCard(alphabet: ["a", "b"], archetype: .strictAlternation),
            mode: .single,
            avoiding: tracker
        )
        XCTAssertEqual(altResult, .valid(recipe: .strictAlternation(first: "a", second: "b"), title: "Ping Pong", flavor: nil))
        
        // lexicalOrder & tokenPrefix
        let lexResult = validator.validate(
            payload: PuzzleDraftPayload(title: "Sorted"),
            card: PuzzleCard(alphabet: ["a", "b", "c"], archetype: .lexicalOrder),
            mode: .single,
            avoiding: tracker
        )
        XCTAssertEqual(lexResult, .valid(recipe: .lexicalOrder, title: "Sorted", flavor: nil))
        
        let tokenResult = validator.validate(
            payload: PuzzleDraftPayload(title: "Identifier"),
            card: PuzzleCard(alphabet: ["0", "1", "a", "b"], archetype: .tokenPrefix),
            mode: .single,
            avoiding: tracker
        )
        XCTAssertEqual(tokenResult, .valid(recipe: .tokenPrefix(leadingSymbols: ["a", "b"]), title: "Identifier", flavor: nil))
    }
    
    func testRejectsInvalidSymbolsLengthsModuliAndDuplicates() throws {
        let validator = PuzzleParameterValidator(minStates: 2, maxStates: 8)
        var tracker = RecentSignatureTracker(maxCount: 10)
        
        // Out-of-alphabet symbol
        let badSym = validator.validate(
            payload: PuzzleDraftPayload(pattern: "ac"),
            card: PuzzleCard(alphabet: ["a", "b"], archetype: .contains),
            mode: .single,
            avoiding: tracker
        )
        if case .invalid(let reason) = badSym {
            XCTAssertTrue(reason.contains("'c'"))
        } else {
            XCTFail("Expected invalid symbol rejection")
        }
        
        // Bad pattern lengths
        for badPattern in ["", "a", "abab"] {
            let result = validator.validate(
                payload: PuzzleDraftPayload(pattern: badPattern),
                card: PuzzleCard(alphabet: ["a", "b"], archetype: .contains),
                mode: .single,
                avoiding: tracker
            )
            if case .invalid = result {
                // Expected
            } else {
                XCTFail("Expected invalid length rejection for '\(badPattern)'")
            }
        }
        
        // Bad countMod modulus & remainder
        let badMod = validator.validate(
            payload: PuzzleDraftPayload(targetSymbol: "0", modulus: 5, remainder: 0),
            card: PuzzleCard(alphabet: ["0", "1"], archetype: .countMod),
            mode: .single,
            avoiding: tracker
        )
        if case .invalid = badMod {} else { XCTFail("Expected invalid modulus rejection") }
        
        let badRem = validator.validate(
            payload: PuzzleDraftPayload(targetSymbol: "0", modulus: 2, remainder: 2),
            card: PuzzleCard(alphabet: ["0", "1"], archetype: .countMod),
            mode: .single,
            avoiding: tracker
        )
        if case .invalid = badRem {} else { XCTFail("Expected invalid remainder rejection") }
        
        // Identical symbols for strictAlternation
        let sameAlt = validator.validate(
            payload: PuzzleDraftPayload(targetSymbol: "a", secondSymbol: "a"),
            card: PuzzleCard(alphabet: ["a", "b"], archetype: .strictAlternation),
            mode: .single,
            avoiding: tracker
        )
        if case .invalid = sameAlt {} else { XCTFail("Expected identical alternation symbol rejection") }
        
        // Duplicate canonical signature rejected
        let sig = try ReferenceDFA.forbids("11", alphabet: ["0", "1"]).canonicalSignature()
        tracker.record(sig)
        let dup = validator.validate(
            payload: PuzzleDraftPayload(pattern: "11"),
            card: PuzzleCard(alphabet: ["0", "1"], archetype: .forbids),
            mode: .single,
            avoiding: tracker
        )
        if case .invalid(let reason) = dup {
            XCTAssertTrue(reason.lowercased().contains("recently"))
        } else {
            XCTFail("Expected duplicate canonical signature rejection")
        }
    }
    
    func testSourceFallsBackCleanlyWhenUnavailableOrCancelled() async throws {
        let source = FoundationModelsPuzzleSource()
        let tracker = RecentSignatureTracker(maxCount: 10)
        let card = PuzzleCard(alphabet: ["a", "b"], archetype: .contains)
        
        // Must always return a valid puzzle (via FM if available on host, else procedural fallback).
        let puzzle = await source.generate(for: card, mode: .single, avoiding: tracker)
        let unwrapped = try XCTUnwrap(puzzle)
        XCTAssertTrue((2...8).contains(unwrapped.referenceDFA.stateCount))
        XCTAssertEqual(unwrapped.passingStrings.count, 3)
        XCTAssertEqual(unwrapped.failingStrings.count, 3)
        
        // Combo mode also succeeds cleanly.
        let comboPuzzle = await source.generate(for: card, mode: .and, avoiding: tracker)
        XCTAssertNotNil(comboPuzzle)
    }
}

final class Stage6IntegrationTests: XCTestCase {
    
    @MainActor
    func testDefaultPipelineUsesNewOnDeviceGenerator() async {
        let manager = GameManager()
        XCTAssertFalse(manager.useLegacyPuzzleGenerator, "New on-device pipeline must be the default")
        
        let level = await manager.generateSingleLevel()
        XCTAssertNotNil(level.referenceDFA)
        XCTAssertNotNil(level.canonicalSignature)
        XCTAssertNotNil(level.difficulty)
        XCTAssertEqual(level.passingStrings.count, 3)
        XCTAssertEqual(level.failingStrings.count, 3)
        if let ref = level.referenceDFA {
            XCTAssertTrue((2...8).contains(ref.stateCount))
            for s in level.passingStrings { XCTAssertTrue(ref.evaluate(s)) }
            for s in level.failingStrings { XCTAssertFalse(ref.evaluate(s)) }
        }
        manager.cancelPrefetchTasks()
    }
    
    @MainActor
    func testExactGraderRejectsSamplePassingBuggyDFA() throws {
        let manager = GameManager()
        let ref = try ReferenceDFA.endsWith("01", alphabet: ["0", "1"]).minimized()
        let level = DFALevel(
            id: 777,
            title: "Ends in 01",
            ruleDescription: "Accept strings ending in '01'.",
            passingStrings: ["01", "101", "001"],
            failingStrings: ["0", "11", "10"],
            alphabet: ["0", "1"],
            difficulty: .easy,
            canonicalSignature: ref.canonicalSignature(),
            referenceDFA: ref
        )
        
        // Buggy DFA: q2 on '0' goes to q0 instead of q1 (passes all 6 sample strings!)
        let q0 = StateNode(name: "q0", position: .zero, isStartState: true, isAcceptingState: false)
        let q1 = StateNode(name: "q1", position: .zero, isStartState: false, isAcceptingState: false)
        let q2 = StateNode(name: "q2", position: .zero, isStartState: false, isAcceptingState: true)
        let buggy = [
            Transition(fromNodeID: q0.id, toNodeID: q1.id, symbols: ["0"]),
            Transition(fromNodeID: q0.id, toNodeID: q0.id, symbols: ["1"]),
            Transition(fromNodeID: q1.id, toNodeID: q1.id, symbols: ["0"]),
            Transition(fromNodeID: q1.id, toNodeID: q2.id, symbols: ["1"]),
            Transition(fromNodeID: q2.id, toNodeID: q0.id, symbols: ["0"]),
            Transition(fromNodeID: q2.id, toNodeID: q0.id, symbols: ["1"])
        ]
        
        let passed = manager.runExactGrader(for: level, nodes: [q0, q1, q2], transitions: buggy)
        XCTAssertFalse(passed)
        XCTAssertEqual(manager.exactGraderCounterexample?.input, "0101")
        XCTAssertEqual(manager.exactGraderCounterexample?.expectedAccepted, true)
        XCTAssertEqual(manager.exactGraderCounterexample?.actualAccepted, false)
        manager.cancelPrefetchTasks()
    }
    
    @MainActor
    func testSolutionStorageOverwritesByCanonicalSignature() throws {
        let storage = SolutionStorageManager.shared
        let initialCount = storage.savedSolutions.count
        let ref = try ReferenceDFA.forbids("11", alphabet: ["0", "1"]).minimized()
        let sig = ref.canonicalSignature()
        
        let levelA = DFALevel(
            id: 5001,
            title: "No Double Ones",
            ruleDescription: "Forbid '11'.",
            passingStrings: ["0", "1", "10"],
            failingStrings: ["11", "011", "110"],
            alphabet: ["0", "1"],
            difficulty: .easy,
            canonicalSignature: sig,
            referenceDFA: ref
        )
        let levelB = DFALevel(
            id: 5002,
            title: "Avoid 11",
            ruleDescription: "Different wording, same language.",
            passingStrings: ["0", "1", "10"],
            failingStrings: ["11", "011", "110"],
            alphabet: ["0", "1"],
            difficulty: .easy,
            canonicalSignature: sig,
            referenceDFA: ref
        )
        
        let q0 = StateNode(name: "q0", position: .zero, isStartState: true, isAcceptingState: true)
        storage.saveOrUpdate(level: levelA, nodes: [q0], transitions: [])
        XCTAssertEqual(storage.savedSolutions.count, initialCount + 1)
        
        storage.saveOrUpdate(level: levelB, nodes: [q0], transitions: [])
        XCTAssertEqual(storage.savedSolutions.count, initialCount + 1, "Same canonicalSignature must overwrite, not duplicate")
        
        // Cleanup
        if let saved = storage.savedSolutions.first(where: { $0.level.canonicalSignature == sig }) {
            XCTAssertEqual(saved.level.referenceDFA, ref)
            storage.deleteSolution(id: saved.id)
        }
        XCTAssertEqual(storage.savedSolutions.count, initialCount)
    }
    
    @MainActor
    func testEndlessAIMarksWasGeneratedByAIAndPersistsSignatures() async {
        let key = "recentCanonicalSignatures"
        let previous = UserDefaults.standard.stringArray(forKey: key)
        defer {
            if let previous {
                UserDefaults.standard.set(previous, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        
        UserDefaults.standard.set(["seed_sig_1", "seed_sig_2"], forKey: key)
        let tracker = RecentSignatureTracker(maxCount: 30, initialSignatures: UserDefaults.standard.stringArray(forKey: key) ?? [])
        XCTAssertTrue(tracker.contains("seed_sig_1"))
        XCTAssertTrue(tracker.contains("seed_sig_2"))
        XCTAssertEqual(tracker.signatures, ["seed_sig_1", "seed_sig_2"])
        
        let manager = GameManager()
        await manager.presentNextAILevel()
        XCTAssertTrue(manager.wasGeneratedByAI, "wasGeneratedByAI must be true for every Endless AI level (including procedural)")
        
        let persisted = UserDefaults.standard.stringArray(forKey: key) ?? []
        XCTAssertTrue(persisted.contains("seed_sig_1"))
        if let sig = manager.currentLevel?.canonicalSignature {
            XCTAssertTrue(persisted.contains(sig), "Generated signature should persist to UserDefaults across launches")
        }
        manager.cancelPrefetchTasks()
    }
    
    @MainActor
    func testParallelEvaluationPassesOnEquivalentDFA() async throws {
        let storage = SolutionStorageManager.shared
        let initialCount = storage.savedSolutions.count
        let manager = GameManager()
        let vm = MachineViewModel()
        
        let ref = try ReferenceDFA.endsWith("1", alphabet: ["0", "1"]).minimized()
        let level = DFALevel(
            id: 8881,
            title: "Parallel Pass Test",
            ruleDescription: "Accept strings ending in '1'.",
            passingStrings: ["1"],
            failingStrings: ["0"],
            alphabet: ["0", "1"],
            difficulty: .easy,
            canonicalSignature: ref.canonicalSignature(),
            referenceDFA: ref
        )
        
        let q0 = StateNode(name: "q0", position: .zero, isStartState: true, isAcceptingState: false)
        let q1 = StateNode(name: "q1", position: .zero, isStartState: false, isAcceptingState: true)
        vm.nodes = [q0, q1]
        vm.transitions = [
            Transition(fromNodeID: q0.id, toNodeID: q0.id, symbols: ["0"]),
            Transition(fromNodeID: q0.id, toNodeID: q1.id, symbols: ["1"]),
            Transition(fromNodeID: q1.id, toNodeID: q0.id, symbols: ["0"]),
            Transition(fromNodeID: q1.id, toNodeID: q1.id, symbols: ["1"])
        ]
        
        manager.currentLevel = level
        let didPass = await manager.runTestsSequentially(vm: vm)
        
        XCTAssertTrue(didPass)
        XCTAssertNil(manager.exactGraderCounterexample)
        XCTAssertNil(manager.exactGraderError)
        XCTAssertTrue(manager.testResults.values.allSatisfy { $0 == .passed })
        
        // Clean up saved solution created by passing run.
        if let saved = storage.savedSolutions.first(where: { $0.level.id == 8881 }) {
            storage.deleteSolution(id: saved.id)
        }
        XCTAssertEqual(storage.savedSolutions.count, initialCount)
        manager.cancelPrefetchTasks()
    }
    
    @MainActor
    func testParallelEvaluationCatchesBuggySamplePassingDFA() async throws {
        let storage = SolutionStorageManager.shared
        let initialCount = storage.savedSolutions.count
        let manager = GameManager()
        let vm = MachineViewModel()
        
        let ref = try ReferenceDFA.endsWith("01", alphabet: ["0", "1"]).minimized()
        let level = DFALevel(
            id: 8882,
            title: "Parallel Counterexample Test",
            ruleDescription: "Accept strings ending in '01'.",
            passingStrings: ["01"],
            failingStrings: ["0"],
            alphabet: ["0", "1"],
            difficulty: .easy,
            canonicalSignature: ref.canonicalSignature(),
            referenceDFA: ref
        )
        
        // Buggy DFA: q2 on '0' goes to q0 instead of q1 (passes visible "01" and "0", fails "0101").
        let q0 = StateNode(name: "q0", position: .zero, isStartState: true, isAcceptingState: false)
        let q1 = StateNode(name: "q1", position: .zero, isStartState: false, isAcceptingState: false)
        let q2 = StateNode(name: "q2", position: .zero, isStartState: false, isAcceptingState: true)
        vm.nodes = [q0, q1, q2]
        vm.transitions = [
            Transition(fromNodeID: q0.id, toNodeID: q1.id, symbols: ["0"]),
            Transition(fromNodeID: q0.id, toNodeID: q0.id, symbols: ["1"]),
            Transition(fromNodeID: q1.id, toNodeID: q1.id, symbols: ["0"]),
            Transition(fromNodeID: q1.id, toNodeID: q2.id, symbols: ["1"]),
            Transition(fromNodeID: q2.id, toNodeID: q0.id, symbols: ["0"]),
            Transition(fromNodeID: q2.id, toNodeID: q0.id, symbols: ["1"])
        ]
        
        manager.currentLevel = level
        let didPass = await manager.runTestsSequentially(vm: vm)
        
        XCTAssertFalse(didPass, "Parallel Exact Grader must reject buggy DFA even when visible strings pass")
        XCTAssertTrue(manager.testResults.values.allSatisfy { $0 == .passed })
        XCTAssertEqual(manager.exactGraderCounterexample?.input, "0101")
        XCTAssertEqual(manager.exactGraderCounterexample?.expectedAccepted, true)
        XCTAssertEqual(manager.exactGraderCounterexample?.actualAccepted, false)
        XCTAssertNil(manager.exactGraderError)
        XCTAssertEqual(storage.savedSolutions.count, initialCount, "Must not save a false win")
        manager.cancelPrefetchTasks()
    }
    
    @MainActor
    func testClearCanvasResetsNodeCounterAndHintRemainsHiddenUntilTapped() async {
        let vm = MachineViewModel()
        vm.addNode(at: .zero)
        vm.addNode(at: .zero)
        vm.addNode(at: .zero)
        XCTAssertEqual(vm.nodes.map(\.name), ["q0", "q1", "q2"])
        
        vm.clearCanvas()
        XCTAssertTrue(vm.nodes.isEmpty)
        vm.addNode(at: .zero)
        XCTAssertEqual(vm.nodes.first?.name, "q0", "clearCanvas() must reset state numbering back to q0")
        
        // Deleting the last node manually also resets next added node to q0.
        if let id = vm.nodes.first?.id {
            vm.deleteNode(id: id)
        }
        vm.addNode(at: .zero)
        XCTAssertEqual(vm.nodes.first?.name, "q0", "Empty canvas must start state numbering at q0")
        
        // Programmatically loading nodes + syncNodeCounter() prevents duplicate q0 names.
        vm.clearCanvas()
        vm.nodes = [
            StateNode(name: "q0", position: .zero, isStartState: true),
            StateNode(name: "q2", position: .zero)
        ]
        vm.syncNodeCounter()
        vm.addNode(at: .zero)
        XCTAssertEqual(vm.nodes.last?.name, "q3", "syncNodeCounter() must advance past highest existing q<N>")
        
        // Precomputed hint stays hidden until user taps Get Hint (then reveals immediately).
        let manager = GameManager()
        manager.exactGraderCounterexample = (input: "0101", expectedAccepted: true, actualAccepted: false)
        manager.currentHint = "Trace '0101' after reading '01'."
        manager.isHintRevealed = false
        XCTAssertFalse(manager.exactGraderPassed)
        XCTAssertFalse(manager.isHintRevealed)
        manager.revealHint()
        XCTAssertTrue(manager.isHintRevealed)
        XCTAssertEqual(manager.currentHint, "Trace '0101' after reading '01'.")
        manager.cancelPrefetchTasks()
    }
    
    @MainActor
    func testRemoveSingleSymbolDeletesTransitionWhenEmpty() {
        let vm = MachineViewModel()
        vm.addNode(at: .zero)
        let q0 = vm.nodes[0]
        vm.addTransition(from: q0.id, to: q0.id, symbols: ["a", "b"])
        XCTAssertEqual(vm.transitions.count, 1)
        let transitionID = vm.transitions[0].id
        
        vm.removeSymbol("a", from: transitionID)
        XCTAssertEqual(vm.transitions.count, 1)
        XCTAssertEqual(vm.transitions[0].symbols, ["b"])
        
        vm.removeSymbol("b", from: transitionID)
        XCTAssertTrue(vm.transitions.isEmpty, "Transition must be deleted once its last symbol is removed")
    }
}

final class InfiniteCanvasCameraTests: XCTestCase {
    
    func testClampCanvasScaleEnforcesBounds() {
        XCTAssertEqual(MachineViewModel.clampCanvasScale(0.1), MachineViewModel.minCanvasScale)
        XCTAssertEqual(MachineViewModel.clampCanvasScale(1.0), 1.0)
        XCTAssertEqual(MachineViewModel.clampCanvasScale(1.75), 1.75)
        XCTAssertEqual(MachineViewModel.clampCanvasScale(5.0), MachineViewModel.maxCanvasScale)
    }
    
    func testScreenToWorldAccountsForOffsetAndScale() {
        let screenPoint = CGPoint(x: 350, y: 260)
        let offset = CGSize(width: 50, height: -40)
        let scale: CGFloat = 2.0
        
        let world = MachineViewModel.screenToWorld(screenPoint, offset: offset, scale: scale)
        XCTAssertEqual(world.x, 150, accuracy: 0.001)
        XCTAssertEqual(world.y, 150, accuracy: 0.001)
    }
    
    func testZoomedOffsetKeepsAnchorPointStationary() {
        let initialOffset = CGSize(width: 40, height: -20)
        let initialScale: CGFloat = 1.0
        let newScale: CGFloat = 1.8
        let anchor = CGPoint(x: 300, y: 250)
        
        let worldBefore = MachineViewModel.screenToWorld(anchor, offset: initialOffset, scale: initialScale)
        let adjustedOffset = MachineViewModel.zoomedOffset(
            from: initialOffset,
            currentScale: initialScale,
            newScale: newScale,
            anchor: anchor
        )
        let worldAfter = MachineViewModel.screenToWorld(anchor, offset: adjustedOffset, scale: newScale)
        
        XCTAssertEqual(worldAfter.x, worldBefore.x, accuracy: 0.001)
        XCTAssertEqual(worldAfter.y, worldBefore.y, accuracy: 0.001)
    }
    
    @MainActor
    func testClearAndRecenterResetOffsetAndScale() {
        let vm = MachineViewModel()
        vm.canvasOffset = CGSize(width: 120, height: -80)
        vm.canvasScale = 1.6
        XCTAssertTrue(vm.isCanvasTransformed)
        
        vm.recenterCanvas()
        XCTAssertEqual(vm.canvasOffset, .zero)
        XCTAssertEqual(vm.canvasScale, 1.0)
        XCTAssertFalse(vm.isCanvasTransformed)
        
        vm.canvasOffset = CGSize(width: -200, height: 150)
        vm.canvasScale = 0.6
        XCTAssertTrue(vm.isCanvasTransformed)
        
        vm.clearCanvas()
        XCTAssertEqual(vm.canvasOffset, .zero)
        XCTAssertEqual(vm.canvasScale, 1.0)
        XCTAssertFalse(vm.isCanvasTransformed)
    }
    
    @MainActor
    func testIsCanvasTransformedTracksPanAndZoomIndependently() {
        let vm = MachineViewModel()
        XCTAssertFalse(vm.isCanvasTransformed)
        
        vm.canvasOffset = CGSize(width: 10, height: 0)
        XCTAssertTrue(vm.isCanvasTransformed)
        
        vm.canvasOffset = .zero
        XCTAssertFalse(vm.isCanvasTransformed)
        
        vm.canvasScale = 1.25
        XCTAssertTrue(vm.isCanvasTransformed)
        
        vm.canvasScale = 1.0
        XCTAssertFalse(vm.isCanvasTransformed)
    }
    
    @MainActor
    func testAppendDiagramIntoEmptyCanvasPreservesStartAndRenamesFromZero() {
        let vm = MachineViewModel()
        vm.canvasOffset = CGSize(width: 120, height: -40)
        vm.canvasScale = 1.5
        
        let s0 = StateNode(name: "q2", position: CGPoint(x: 100, y: 200), isStartState: false, isAcceptingState: false)
        let s1 = StateNode(name: "q5", position: CGPoint(x: 260, y: 200), isStartState: true, isAcceptingState: true)
        let t0 = Transition(fromNodeID: s0.id, toNodeID: s1.id, symbols: ["1"])
        
        vm.appendDiagram(nodes: [s0, s1], transitions: [t0])
        
        XCTAssertEqual(vm.nodes.map(\.name), ["q0", "q1"])
        XCTAssertEqual(vm.canvasOffset, .zero)
        XCTAssertEqual(vm.canvasScale, 1.0)
        XCTAssertEqual(vm.nodes.filter(\.isStartState).count, 1)
        XCTAssertTrue(vm.nodes[1].isStartState)
        XCTAssertTrue(vm.nodes[1].isAcceptingState)
        XCTAssertEqual(vm.transitions.count, 1)
        XCTAssertNotEqual(vm.nodes[0].id, s0.id)
        XCTAssertNotEqual(vm.transitions[0].id, t0.id)
        XCTAssertEqual(vm.transitions[0].fromNodeID, vm.nodes[0].id)
        XCTAssertEqual(vm.transitions[0].toNodeID, vm.nodes[1].id)
    }
    
    @MainActor
    func testAppendDiagramOntoExistingCanvasRenumbersShiftsAndKeepsSingleStartState() {
        let vm = MachineViewModel()
        for i in 0..<4 {
            vm.addNode(at: CGPoint(x: CGFloat(100 + i * 80), y: 300))
        }
        let existingMaxX = vm.nodes.map(\.position.x).max() ?? 0
        let existingStartID = vm.nodes.first(where: \.isStartState)?.id
        
        let saved: [StateNode] = (0..<5).map { (i: Int) -> StateNode in
            let x = CGFloat(50 + i * 70)
            return StateNode(
                name: "q\(i)",
                position: CGPoint(x: x, y: 100),
                isStartState: i == 0,
                isAcceptingState: i == 4
            )
        }
        let savedTransition = Transition(fromNodeID: saved[0].id, toNodeID: saved[4].id, symbols: ["0", "1"])
        
        vm.appendDiagram(nodes: saved, transitions: [savedTransition])
        
        XCTAssertEqual(vm.nodes.count, 9)
        XCTAssertEqual(vm.nodes.suffix(5).map(\.name), ["q4", "q5", "q6", "q7", "q8"])
        XCTAssertEqual(vm.nodes.filter(\.isStartState).count, 1)
        XCTAssertEqual(vm.nodes.first(where: \.isStartState)?.id, existingStartID)
        
        let appendedMinX = vm.nodes.suffix(5).map(\.position.x).min() ?? 0
        XCTAssertGreaterThan(appendedMinX, existingMaxX)
        
        XCTAssertEqual(vm.transitions.count, 1)
        XCTAssertEqual(vm.transitions[0].fromNodeID, vm.nodes[4].id)
        XCTAssertEqual(vm.transitions[0].toNodeID, vm.nodes[8].id)
        
        vm.addNode(at: CGPoint(x: 900, y: 300))
        XCTAssertEqual(vm.nodes.last?.name, "q9")
    }
    
    @MainActor
    func testAppendSameDiagramTwiceCreatesIndependentCopies() {
        let vm = MachineViewModel()
        let a = StateNode(name: "q0", position: CGPoint(x: 100, y: 100), isStartState: true, isAcceptingState: false)
        let b = StateNode(name: "q1", position: CGPoint(x: 200, y: 100), isStartState: false, isAcceptingState: true)
        let t = Transition(fromNodeID: a.id, toNodeID: b.id, symbols: ["a"])
        
        vm.appendDiagram(nodes: [a, b], transitions: [t])
        vm.appendDiagram(nodes: [a, b], transitions: [t])
        
        XCTAssertEqual(vm.nodes.map(\.name), ["q0", "q1", "q2", "q3"])
        XCTAssertEqual(Set(vm.nodes.map(\.id)).count, 4)
        XCTAssertEqual(Set(vm.transitions.map(\.id)).count, 2)
        XCTAssertEqual(vm.nodes.filter(\.isStartState).count, 1)
    }
}


