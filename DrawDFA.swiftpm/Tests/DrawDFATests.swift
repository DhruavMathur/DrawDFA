import XCTest
import Foundation
import CoreGraphics
@testable import AppModule

typealias Transition = AppModule.Transition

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

final class DFALevelCodableBackwardsCompatibilityTests: XCTestCase {
    
    func testLegacyJSONWithoutAlphabetDefaultsToBinary() throws {
        let legacyJSON = """
        {
            "id": 42,
            "title": "Legacy Level",
            "ruleDescription": "Legacy description",
            "passingStrings": ["01"],
            "failingStrings": ["10"],
            "regexPattern": "^[01]*01$"
        }
        """.data(using: .utf8)!
        
        let level = try JSONDecoder().decode(DFALevel.self, from: legacyJSON)
        XCTAssertEqual(level.alphabet, ["0", "1"], "Legacy levels should default to binary alphabet")
    }
    
    func testMultiSymbolLevelEncodesAndDecodesCleanly() throws {
        let original = DFALevel(
            id: 100,
            title: "Letters Level",
            ruleDescription: "Over letters {a, b, c}",
            passingStrings: ["abc"],
            failingStrings: ["cba"],
            regexPattern: "^abc$",
            alphabet: ["a", "b", "c"]
        )
        
        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(DFALevel.self, from: encoded)
        
        XCTAssertEqual(decoded.id, original.id)
        XCTAssertEqual(decoded.alphabet, ["a", "b", "c"])
        XCTAssertEqual(decoded.passingStrings, ["abc"])
    }
}

