import Foundation

/// Errors thrown when constructing or combining a `ReferenceDFA`.
enum ReferenceDFAError: Error, Equatable, Sendable {
    case emptyAlphabet
    case symbolNotInAlphabet(Character)
    case emptyPattern
    case invalidModulus(Int)
    case alphabetMismatch
    case stateLimitExceeded(limit: Int)
    case missingStartState
    case multipleStartStates
    case unknownTransitionTarget
    case missingTransition(stateName: String, symbol: Character)
    case nonDeterministic(stateName: String, symbol: Character)
}

/// Result of comparing a player's DFA against a target `ReferenceDFA`.
enum EquivalenceResult: Equatable, Sendable {
    /// Both DFAs accept the exact same language over their shared alphabet.
    case equivalent
    /// The shortest string on which the two DFAs disagree.
    case counterexample(input: String, expectedAccepted: Bool, actualAccepted: Bool)
}

/// Memory-efficient, immutable value-type representation of a complete Deterministic Finite Automaton.
///
/// Storage layout:
/// - `alphabet` is kept sorted and deduplicated so symbol lookups avoid allocating a dictionary.
/// - `transitions` is a flat row-major contiguous array (`transitions[state * alphabet.count + symbolIndex]`)
///   to keep all transitions in a single heap allocation.
/// - `acceptingStates` is a compact `[Bool]` buffer (1 byte per state) with `O(1)` lookup.
struct ReferenceDFA: Equatable, Hashable, Sendable, Codable {
    let alphabet: [Character]
    let stateCount: Int
    let startState: Int
    let acceptingStates: [Bool]
    /// Flat row-major transition table: `transitions[state * alphabet.count + symbolIndex]`.
    let transitions: [Int]

    enum CodingKeys: String, CodingKey {
        case alphabetStrings, stateCount, startState, acceptingStates, transitions
    }

    init(
        alphabet: [Character],
        stateCount: Int,
        startState: Int = 0,
        acceptingStates: [Bool],
        transitions: [Int]
    ) {
        self.alphabet = alphabet
        self.stateCount = stateCount
        self.startState = startState
        self.acceptingStates = acceptingStates
        self.transitions = transitions
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let strings = try container.decode([String].self, forKey: .alphabetStrings)
        self.alphabet = strings.compactMap { $0.first }
        self.stateCount = try container.decode(Int.self, forKey: .stateCount)
        self.startState = try container.decode(Int.self, forKey: .startState)
        self.acceptingStates = try container.decode([Bool].self, forKey: .acceptingStates)
        self.transitions = try container.decode([Int].self, forKey: .transitions)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(alphabet.map { String($0) }, forKey: .alphabetStrings)
        try container.encode(stateCount, forKey: .stateCount)
        try container.encode(startState, forKey: .startState)
        try container.encode(acceptingStates, forKey: .acceptingStates)
        try container.encode(transitions, forKey: .transitions)
    }

    var alphabetCount: Int { alphabet.count }

    @inline(__always)
    func nextState(from state: Int, symbolIndex: Int) -> Int {
        transitions[state * alphabet.count + symbolIndex]
    }

    /// Returns the index of `symbol` in the sorted alphabet using a zero-allocation linear scan.
    /// For small alphabets (2–7 symbols), this avoids dictionary heap overhead.
    @inline(__always)
    func symbolIndex(of symbol: Character) -> Int? {
        alphabet.firstIndex(of: symbol)
    }

    @inline(__always)
    func isAccepting(_ state: Int) -> Bool {
        acceptingStates[state]
    }

    /// Evaluates whether `input` is accepted by this DFA.
    /// Any character outside `alphabet` immediately rejects the input.
    func evaluate(_ input: String) -> Bool {
        var state = startState
        let width = alphabet.count
        for char in input {
            guard let index = alphabet.firstIndex(of: char) else {
                return false
            }
            state = transitions[state * width + index]
        }
        return acceptingStates[state]
    }
}

// MARK: - Canvas Conversion

extension ReferenceDFA {
    /// Converts a player's canvas diagram (`nodes` + `transitions`) into a compact `ReferenceDFA`.
    /// Uses a single `-1` sentinel table to detect both non-determinism and missing transitions.
    static func fromCanvas(
        nodes: [StateNode],
        transitions: [Transition],
        alphabet: [Character]
    ) throws -> ReferenceDFA {
        let sigma = try normalizeAlphabet(alphabet)
        guard !nodes.isEmpty else {
            throw ReferenceDFAError.missingStartState
        }

        var startIndex: Int?
        var nodeIndexByID = [UUID: Int](minimumCapacity: nodes.count)
        var accepting = [Bool]()
        accepting.reserveCapacity(nodes.count)

        for (index, node) in nodes.enumerated() {
            nodeIndexByID[node.id] = index
            accepting.append(node.isAcceptingState)
            if node.isStartState {
                if startIndex != nil {
                    throw ReferenceDFAError.multipleStartStates
                }
                startIndex = index
            }
        }

        guard let resolvedStart = startIndex else {
            throw ReferenceDFAError.missingStartState
        }

        let width = sigma.count
        var table = Array(repeating: -1, count: nodes.count * width)

        for transition in transitions {
            guard let fromIdx = nodeIndexByID[transition.fromNodeID],
                  let toIdx = nodeIndexByID[transition.toNodeID] else {
                throw ReferenceDFAError.unknownTransitionTarget
            }

            let rowOffset = fromIdx * width
            for symbol in transition.symbols {
                guard let symIdx = sigma.firstIndex(of: symbol) else {
                    throw ReferenceDFAError.symbolNotInAlphabet(symbol)
                }
                let slot = rowOffset + symIdx
                if table[slot] != -1 {
                    throw ReferenceDFAError.nonDeterministic(stateName: nodes[fromIdx].name, symbol: symbol)
                }
                table[slot] = toIdx
            }
        }

        for state in 0..<nodes.count {
            let rowOffset = state * width
            for symIdx in 0..<width {
                if table[rowOffset + symIdx] == -1 {
                    throw ReferenceDFAError.missingTransition(stateName: nodes[state].name, symbol: sigma[symIdx])
                }
            }
        }

        return ReferenceDFA(
            alphabet: sigma,
            stateCount: nodes.count,
            startState: resolvedStart,
            acceptingStates: accepting,
            transitions: table
        )
    }
}

// MARK: - Equivalence Checking (Exact Grader)

extension ReferenceDFA {
    /// Returns `true` if `self` (actual/player DFA) accepts the exact same language as `reference`.
    func isEquivalent(to reference: ReferenceDFA) throws -> Bool {
        if case .equivalent = try checkEquivalence(with: reference) {
            return true
        }
        return false
    }

    /// Compares `self` (actual/player DFA) against `reference` (expected DFA) over every possible string.
    /// Uses BFS with parent pointers so no `String` copies are allocated unless a counterexample is found.
    func checkEquivalence(with reference: ReferenceDFA) throws -> EquivalenceResult {
        guard alphabet == reference.alphabet else {
            throw ReferenceDFAError.alphabetMismatch
        }

        let width = alphabet.count
        let refCount = reference.stateCount
        let initialCapacity = max(8, stateCount + refCount)

        var visited = Set<Int>(minimumCapacity: initialCapacity)
        var queueActual = [Int]()
        var queueRef = [Int]()
        var parentIndex = [Int]()
        var parentSymbol = [Character]()
        queueActual.reserveCapacity(initialCapacity)
        queueRef.reserveCapacity(initialCapacity)
        parentIndex.reserveCapacity(initialCapacity)
        parentSymbol.reserveCapacity(initialCapacity)

        let startKey = startState * refCount + reference.startState
        visited.insert(startKey)
        queueActual.append(startState)
        queueRef.append(reference.startState)
        parentIndex.append(-1)
        parentSymbol.append("\0")

        var head = 0
        while head < queueActual.count {
            let actual = queueActual[head]
            let ref = queueRef[head]

            let actualAccepts = acceptingStates[actual]
            let expectedAccepts = reference.acceptingStates[ref]
            if actualAccepts != expectedAccepts {
                var reversed = [Character]()
                var cursor = head
                while parentIndex[cursor] != -1 {
                    reversed.append(parentSymbol[cursor])
                    cursor = parentIndex[cursor]
                }
                reversed.reverse()
                return .counterexample(
                    input: String(reversed),
                    expectedAccepted: expectedAccepts,
                    actualAccepted: actualAccepts
                )
            }

            let actualRow = actual * width
            let refRow = ref * width
            for symIdx in 0..<width {
                let nextActual = transitions[actualRow + symIdx]
                let nextRef = reference.transitions[refRow + symIdx]
                let key = nextActual * refCount + nextRef

                if visited.insert(key).inserted {
                    queueActual.append(nextActual)
                    queueRef.append(nextRef)
                    parentIndex.append(head)
                    parentSymbol.append(alphabet[symIdx])
                }
            }

            head += 1
        }

        return .equivalent
    }
}

// MARK: - Minimization & Canonical Signature

extension ReferenceDFA {
    /// Returns the minimal, canonically ordered equivalent DFA (`startState == 0`).
    ///
    /// Steps:
    /// 1. Remove states unreachable from `startState`.
    /// 2. Collapse trivial all-accepting / all-rejecting DFAs to 1 state.
    /// 3. Merge indistinguishable states using Moore partition refinement.
    /// 4. Relabel states via BFS over the sorted alphabet for a unique canonical form.
    func minimized() -> ReferenceDFA {
        let reachable = removeUnreachable()

        // Fast path for universal or empty languages.
        var hasAccepting = false
        var hasRejecting = false
        for isAcc in reachable.acceptingStates {
            if isAcc { hasAccepting = true } else { hasRejecting = true }
            if hasAccepting && hasRejecting { break }
        }
        if !hasAccepting || !hasRejecting {
            return ReferenceDFA(
                alphabet: reachable.alphabet,
                stateCount: 1,
                startState: 0,
                acceptingStates: [hasAccepting],
                transitions: Array(repeating: 0, count: reachable.alphabet.count)
            )
        }

        let width = reachable.alphabet.count
        let n = reachable.stateCount

        // Initial partition: 0 = rejecting, 1 = accepting.
        var group = [Int](repeating: 0, count: n)
        for state in 0..<n {
            group[state] = reachable.acceptingStates[state] ? 1 : 0
        }
        var groupCount = 2

        var newGroup = [Int](repeating: 0, count: n)
        var representative = [Int]()
        representative.reserveCapacity(n)

        // Moore partition refinement using flat per-state integer transition signatures.
        var signatureMap = [[Int]: Int](minimumCapacity: n)
        var keyBuffer = [Int](repeating: 0, count: width + 1)

        while true {
            signatureMap.removeAll(keepingCapacity: true)
            representative.removeAll(keepingCapacity: true)
            var nextGroupCount = 0

            for state in 0..<n {
                keyBuffer[0] = group[state]
                let row = state * width
                for symIdx in 0..<width {
                    keyBuffer[symIdx + 1] = group[reachable.transitions[row + symIdx]]
                }

                if let existing = signatureMap[keyBuffer] {
                    newGroup[state] = existing
                } else {
                    signatureMap[keyBuffer] = nextGroupCount
                    representative.append(state)
                    newGroup[state] = nextGroupCount
                    nextGroupCount += 1
                }
            }

            if nextGroupCount == groupCount {
                break
            }
            swap(&group, &newGroup)
            groupCount = nextGroupCount
        }

        // Build minimized DFA from one representative per equivalence class.
        var minAccepting = [Bool]()
        minAccepting.reserveCapacity(groupCount)
        var minTransitions = [Int]()
        minTransitions.reserveCapacity(groupCount * width)

        for g in 0..<groupCount {
            let rep = representative[g]
            minAccepting.append(reachable.acceptingStates[rep])
            let row = rep * width
            for symIdx in 0..<width {
                minTransitions.append(group[reachable.transitions[row + symIdx]])
            }
        }

        let compact = ReferenceDFA(
            alphabet: reachable.alphabet,
            stateCount: groupCount,
            startState: group[reachable.startState],
            acceptingStates: minAccepting,
            transitions: minTransitions
        )

        return compact.canonicalizeOrder()
    }

    /// Produces a unique string fingerprint for this DFA's language over its sorted alphabet.
    /// Two DFAs over the same alphabet share a signature iff they accept the exact same language.
    func canonicalSignature() -> String {
        let min = minimized()
        var result = String()
        result.reserveCapacity(min.alphabet.count + min.stateCount + min.transitions.count * 2 + 4)

        for char in min.alphabet {
            result.append(char)
        }
        result.append("|")
        for isAcc in min.acceptingStates {
            result.append(isAcc ? "1" : "0")
        }
        result.append("|")
        for (idx, next) in min.transitions.enumerated() {
            if idx > 0 { result.append(",") }
            result.append(String(next))
        }
        return result
    }

    /// Removes states unreachable from `startState` using BFS with a `head` cursor.
    private func removeUnreachable() -> ReferenceDFA {
        let width = alphabet.count
        var mapping = [Int](repeating: -1, count: stateCount)
        var queue = [Int]()
        queue.reserveCapacity(stateCount)

        mapping[startState] = 0
        queue.append(startState)

        var head = 0
        while head < queue.count {
            let state = queue[head]
            head += 1
            let row = state * width
            for symIdx in 0..<width {
                let next = transitions[row + symIdx]
                if mapping[next] == -1 {
                    mapping[next] = queue.count
                    queue.append(next)
                }
            }
        }

        if queue.count == stateCount && startState == 0 {
            return self
        }

        var newAccepting = [Bool]()
        newAccepting.reserveCapacity(queue.count)
        var newTransitions = [Int]()
        newTransitions.reserveCapacity(queue.count * width)

        for oldState in queue {
            newAccepting.append(acceptingStates[oldState])
            let row = oldState * width
            for symIdx in 0..<width {
                newTransitions.append(mapping[transitions[row + symIdx]])
            }
        }

        return ReferenceDFA(
            alphabet: alphabet,
            stateCount: queue.count,
            startState: 0,
            acceptingStates: newAccepting,
            transitions: newTransitions
        )
    }

    /// Relabels states in deterministic BFS discovery order over the sorted alphabet.
    private func canonicalizeOrder() -> ReferenceDFA {
        removeUnreachable()
    }
}

// MARK: - Example Generation

extension ReferenceDFA {
    /// Generates short, guaranteed-consistent passing and failing strings using bounded parent-pointer BFS.
    /// Non-empty strings are prioritized; empty string `ε` is appended only if needed.
    func generateExamples(
        passingCount: Int = 3,
        failingCount: Int = 3,
        maxExpansions: Int = 4096
    ) -> (passing: [String], failing: [String]) {
        guard passingCount > 0 || failingCount > 0 else {
            return ([], [])
        }

        var hasAccepting = false
        var hasRejecting = false
        for isAcc in acceptingStates {
            if isAcc { hasAccepting = true } else { hasRejecting = true }
            if hasAccepting && hasRejecting { break }
        }

        let targetPassing = hasAccepting ? max(0, passingCount) : 0
        let targetFailing = hasRejecting ? max(0, failingCount) : 0

        let width = alphabet.count
        let initialCapacity = min(max(16, targetPassing + targetFailing * 2), max(16, maxExpansions))

        var queueState = [Int]()
        var parentIndex = [Int]()
        var parentSymbol = [Character]()
        queueState.reserveCapacity(initialCapacity)
        parentIndex.reserveCapacity(initialCapacity)
        parentSymbol.reserveCapacity(initialCapacity)

        queueState.append(startState)
        parentIndex.append(-1)
        parentSymbol.append("\0")

        var passing = [String]()
        var failing = [String]()
        passing.reserveCapacity(targetPassing)
        failing.reserveCapacity(targetFailing)

        let emptyAccepts = acceptingStates[startState]
        var head = 0

        while head < queueState.count {
            let state = queueState[head]

            if head > 0 {
                let isAcc = acceptingStates[state]
                if isAcc && passing.count < targetPassing {
                    passing.append(reconstructString(at: head, parentIndex: parentIndex, parentSymbol: parentSymbol))
                } else if !isAcc && failing.count < targetFailing {
                    failing.append(reconstructString(at: head, parentIndex: parentIndex, parentSymbol: parentSymbol))
                }
            }

            if passing.count >= targetPassing && failing.count >= targetFailing {
                break
            }

            if queueState.count < maxExpansions {
                let row = state * width
                for symIdx in 0..<width {
                    guard queueState.count < maxExpansions else { break }
                    queueState.append(transitions[row + symIdx])
                    parentIndex.append(head)
                    parentSymbol.append(alphabet[symIdx])
                }
            }

            head += 1
        }

        // Fallback to empty string ε only if fewer than requested non-empty examples were found.
        if passing.count < targetPassing && emptyAccepts {
            passing.append("")
        }
        if failing.count < targetFailing && !emptyAccepts {
            failing.append("")
        }

        return (passing, failing)
    }

    private func reconstructString(
        at index: Int,
        parentIndex: [Int],
        parentSymbol: [Character]
    ) -> String {
        var reversed = [Character]()
        var cursor = index
        while parentIndex[cursor] != -1 {
            reversed.append(parentSymbol[cursor])
            cursor = parentIndex[cursor]
        }
        reversed.reverse()
        return String(reversed)
    }
}

// MARK: - Combinators

extension ReferenceDFA {
    /// Returns a DFA accepting the complement language (flips accepting and non-accepting states).
    func complement() -> ReferenceDFA {
        var flipped = [Bool]()
        flipped.reserveCapacity(acceptingStates.count)
        for isAcc in acceptingStates {
            flipped.append(!isAcc)
        }
        return ReferenceDFA(
            alphabet: alphabet,
            stateCount: stateCount,
            startState: startState,
            acceptingStates: flipped,
            transitions: transitions
        )
    }

    /// Returns a DFA accepting strings accepted by both `self` and `other` (intersection / AND).
    func intersect(_ other: ReferenceDFA, maxStates: Int = 64) throws -> ReferenceDFA {
        try product(with: other, maxStates: maxStates) { $0 && $1 }
    }

    /// Returns a DFA accepting strings accepted by either `self` or `other` (union / OR).
    func union(_ other: ReferenceDFA, maxStates: Int = 64) throws -> ReferenceDFA {
        try product(with: other, maxStates: maxStates) { $0 || $1 }
    }

    /// Reachable-only BFS product construction over `(stateA, stateB)` pairs.
    /// Uses a `head` cursor for `O(1)` queue dequeue and dense state IDs assigned on discovery.
    private func product(
        with other: ReferenceDFA,
        maxStates: Int,
        combineAccept: (Bool, Bool) -> Bool
    ) throws -> ReferenceDFA {
        guard alphabet == other.alphabet else {
            throw ReferenceDFAError.alphabetMismatch
        }
        guard maxStates >= 1 else {
            throw ReferenceDFAError.stateLimitExceeded(limit: maxStates)
        }

        let width = alphabet.count
        let otherCount = other.stateCount
        let startPairKey = startState * otherCount + other.startState

        let initialCapacity = min(maxStates, max(4, stateCount + otherCount))
        var pairToID = [Int: Int](minimumCapacity: initialCapacity)
        var queue = [(Int, Int)]()
        queue.reserveCapacity(initialCapacity)
        var accepting = [Bool]()
        accepting.reserveCapacity(initialCapacity)
        var table = [Int]()
        table.reserveCapacity(initialCapacity * width)

        pairToID[startPairKey] = 0
        queue.append((startState, other.startState))
        accepting.append(combineAccept(acceptingStates[startState], other.acceptingStates[other.startState]))

        var head = 0
        while head < queue.count {
            let (stateA, stateB) = queue[head]
            head += 1

            let rowOffsetA = stateA * width
            let rowOffsetB = stateB * width

            for symIdx in 0..<width {
                let nextA = transitions[rowOffsetA + symIdx]
                let nextB = other.transitions[rowOffsetB + symIdx]
                let pairKey = nextA * otherCount + nextB

                let nextID: Int
                if let existingID = pairToID[pairKey] {
                    nextID = existingID
                } else {
                    if queue.count >= maxStates {
                        throw ReferenceDFAError.stateLimitExceeded(limit: maxStates)
                    }
                    nextID = queue.count
                    pairToID[pairKey] = nextID
                    queue.append((nextA, nextB))
                    accepting.append(combineAccept(acceptingStates[nextA], other.acceptingStates[nextB]))
                }
                table.append(nextID)
            }
        }

        return ReferenceDFA(
            alphabet: alphabet,
            stateCount: queue.count,
            startState: 0,
            acceptingStates: accepting,
            transitions: table
        )
    }
}

// MARK: - Atomic Builders

extension ReferenceDFA {
    /// Accepts strings containing `substring` at least once.
    /// Uses the KMP prefix-function table for exact mismatch fallback transitions.
    static func contains(_ substring: String, alphabet: [Character]) throws -> ReferenceDFA {
        let sigma = try normalizeAlphabet(alphabet)
        let pattern = try validatePattern(substring, in: sigma)
        let m = pattern.count
        let width = sigma.count
        let stateCount = m + 1
        let lps = computeLPS(pattern)

        var transitions = Array(repeating: 0, count: stateCount * width)
        var accepting = Array(repeating: false, count: stateCount)
        accepting[m] = true

        for state in 0..<m {
            let row = state * width
            for symIdx in 0..<width {
                transitions[row + symIdx] = nextPrefixLength(
                    after: state,
                    char: sigma[symIdx],
                    pattern: pattern,
                    lps: lps
                )
            }
        }

        // Accepting state self-loops on every symbol.
        let acceptRow = m * width
        for symIdx in 0..<width {
            transitions[acceptRow + symIdx] = m
        }

        return ReferenceDFA(
            alphabet: sigma,
            stateCount: stateCount,
            startState: 0,
            acceptingStates: accepting,
            transitions: transitions
        )
    }

    /// Accepts strings that do NOT contain `substring`.
    static func forbids(_ substring: String, alphabet: [Character]) throws -> ReferenceDFA {
        try contains(substring, alphabet: alphabet).complement()
    }

    /// Accepts strings beginning with `prefix`.
    static func startsWith(_ prefix: String, alphabet: [Character]) throws -> ReferenceDFA {
        let sigma = try normalizeAlphabet(alphabet)
        let pattern = try validatePattern(prefix, in: sigma)
        let m = pattern.count
        let width = sigma.count
        let trapState = m + 1
        let stateCount = m + 2

        var transitions = Array(repeating: trapState, count: stateCount * width)
        var accepting = Array(repeating: false, count: stateCount)
        accepting[m] = true

        for state in 0..<m {
            let row = state * width
            for symIdx in 0..<width {
                transitions[row + symIdx] = (sigma[symIdx] == pattern[state]) ? (state + 1) : trapState
            }
        }

        // Accepting state loops on all symbols; trap state already defaults to trapState.
        let acceptRow = m * width
        for symIdx in 0..<width {
            transitions[acceptRow + symIdx] = m
        }

        return ReferenceDFA(
            alphabet: sigma,
            stateCount: stateCount,
            startState: 0,
            acceptingStates: accepting,
            transitions: transitions
        )
    }

    /// Accepts strings ending with `suffix`.
    /// Reuses the KMP prefix-function table for exact fallback transitions.
    static func endsWith(_ suffix: String, alphabet: [Character]) throws -> ReferenceDFA {
        let sigma = try normalizeAlphabet(alphabet)
        let pattern = try validatePattern(suffix, in: sigma)
        let m = pattern.count
        let width = sigma.count
        let stateCount = m + 1
        let lps = computeLPS(pattern)

        var transitions = Array(repeating: 0, count: stateCount * width)
        var accepting = Array(repeating: false, count: stateCount)
        accepting[m] = true

        for state in 0...m {
            let row = state * width
            for symIdx in 0..<width {
                transitions[row + symIdx] = nextPrefixLength(
                    after: state,
                    char: sigma[symIdx],
                    pattern: pattern,
                    lps: lps
                )
            }
        }

        return ReferenceDFA(
            alphabet: sigma,
            stateCount: stateCount,
            startState: 0,
            acceptingStates: accepting,
            transitions: transitions
        )
    }

    /// Accepts strings where `(count of symbol) mod modulus == normalizedRemainder`.
    static func countMod(
        symbol: Character,
        modulus: Int,
        remainder: Int,
        alphabet: [Character]
    ) throws -> ReferenceDFA {
        let sigma = try normalizeAlphabet(alphabet)
        guard let targetIdx = sigma.firstIndex(of: symbol) else {
            throw ReferenceDFAError.symbolNotInAlphabet(symbol)
        }
        guard modulus >= 1 else {
            throw ReferenceDFAError.invalidModulus(modulus)
        }

        let width = sigma.count
        let normalizedRemainder = ((remainder % modulus) + modulus) % modulus
        var transitions = Array(repeating: 0, count: modulus * width)
        var accepting = Array(repeating: false, count: modulus)
        accepting[normalizedRemainder] = true

        for state in 0..<modulus {
            let row = state * width
            for symIdx in 0..<width {
                transitions[row + symIdx] = (symIdx == targetIdx) ? ((state + 1) % modulus) : state
            }
        }

        return ReferenceDFA(
            alphabet: sigma,
            stateCount: modulus,
            startState: 0,
            acceptingStates: accepting,
            transitions: transitions
        )
    }

    /// Accepts strings of strictly alternating `first` and `second` symbols (including `ε` and length 1).
    /// Any symbol outside `{first, second}` transitions to a trap state.
    static func strictAlternation(
        first: Character,
        second: Character,
        alphabet: [Character]
    ) throws -> ReferenceDFA {
        let sigma = try normalizeAlphabet(alphabet)
        guard let firstIdx = sigma.firstIndex(of: first) else {
            throw ReferenceDFAError.symbolNotInAlphabet(first)
        }
        guard let secondIdx = sigma.firstIndex(of: second) else {
            throw ReferenceDFAError.symbolNotInAlphabet(second)
        }

        // States: 0 = start (accept), 1 = last was `first` (accept), 2 = last was `second` (accept), 3 = trap (reject)
        let width = sigma.count
        let stateCount = 4
        let trap = 3
        var transitions = Array(repeating: trap, count: stateCount * width)
        let accepting = [true, true, true, false]

        transitions[0 * width + firstIdx] = 1
        transitions[0 * width + secondIdx] = 2

        if firstIdx != secondIdx {
            transitions[1 * width + secondIdx] = 2
            transitions[2 * width + firstIdx] = 1
        }

        return ReferenceDFA(
            alphabet: sigma,
            stateCount: stateCount,
            startState: 0,
            acceptingStates: accepting,
            transitions: transitions
        )
    }

    /// Accepts strings whose symbols appear in non-decreasing order according to the sorted `alphabet`
    /// (e.g., `a* b* c*` for `["a", "b", "c"]`).
    static func lexicalOrder(alphabet: [Character]) throws -> ReferenceDFA {
        let sigma = try normalizeAlphabet(alphabet)
        let k = sigma.count
        let width = k
        // States 0..<k represent the highest symbol index seen so far (all accepting); state k is trap.
        let trap = k
        let stateCount = k + 1

        var transitions = Array(repeating: trap, count: stateCount * width)
        var accepting = Array(repeating: true, count: stateCount)
        accepting[trap] = false

        for state in 0..<k {
            let row = state * width
            for symIdx in state..<width {
                transitions[row + symIdx] = symIdx
            }
        }

        return ReferenceDFA(
            alphabet: sigma,
            stateCount: stateCount,
            startState: 0,
            acceptingStates: accepting,
            transitions: transitions
        )
    }

    /// Accepts non-empty strings starting with any symbol in `leadingSymbols`, followed by any symbols in `alphabet`.
    static func tokenPrefix(leadingSymbols: [Character], alphabet: [Character]) throws -> ReferenceDFA {
        let sigma = try normalizeAlphabet(alphabet)
        for symbol in leadingSymbols {
            guard sigma.contains(symbol) else {
                throw ReferenceDFAError.symbolNotInAlphabet(symbol)
            }
        }

        // States: 0 = start (reject), 1 = valid prefix seen (accept, loops on all), 2 = trap (reject)
        let width = sigma.count
        let stateCount = 3
        let accept = 1
        let trap = 2

        var transitions = Array(repeating: trap, count: stateCount * width)
        let accepting = [false, true, false]

        for symIdx in 0..<width {
            transitions[0 * width + symIdx] = leadingSymbols.contains(sigma[symIdx]) ? accept : trap
            transitions[accept * width + symIdx] = accept
        }

        return ReferenceDFA(
            alphabet: sigma,
            stateCount: stateCount,
            startState: 0,
            acceptingStates: accepting,
            transitions: transitions
        )
    }
}

// MARK: - Private Helpers

private extension ReferenceDFA {
    /// Returns a sorted, deduplicated alphabet.
    static func normalizeAlphabet(_ alphabet: [Character]) throws -> [Character] {
        guard !alphabet.isEmpty else {
            throw ReferenceDFAError.emptyAlphabet
        }
        return Array(Set(alphabet)).sorted()
    }

    /// Validates that `pattern` is non-empty and every character belongs to `alphabet`.
    static func validatePattern(_ pattern: String, in alphabet: [Character]) throws -> [Character] {
        let chars = Array(pattern)
        guard !chars.isEmpty else {
            throw ReferenceDFAError.emptyPattern
        }
        for char in chars where !alphabet.contains(char) {
            throw ReferenceDFAError.symbolNotInAlphabet(char)
        }
        return chars
    }

    /// Computes the KMP longest-proper-prefix-which-is-also-suffix table in `O(m)` time and space.
    static func computeLPS(_ pattern: [Character]) -> [Int] {
        var lps = Array(repeating: 0, count: pattern.count)
        var length = 0
        var i = 1
        while i < pattern.count {
            if pattern[i] == pattern[length] {
                length += 1
                lps[i] = length
                i += 1
            } else if length > 0 {
                length = lps[length - 1]
            } else {
                lps[i] = 0
                i += 1
            }
        }
        return lps
    }

    /// Resolves the next matched prefix length after reading `char` from state `matched`.
    static func nextPrefixLength(
        after matched: Int,
        char: Character,
        pattern: [Character],
        lps: [Int]
    ) -> Int {
        var k = matched
        if k == pattern.count {
            k = lps[k - 1]
        }
        while k > 0 && pattern[k] != char {
            k = lps[k - 1]
        }
        return (pattern[k] == char) ? (k + 1) : 0
    }
}
