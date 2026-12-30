import SwiftUI


struct StateNode: Identifiable, Equatable, Codable {
    let id: UUID
    var name: String
    var position: CGPoint
    var isStartState: Bool
    var isAcceptingState: Bool
    
    init(id: UUID = UUID(), name: String, position: CGPoint, isStartState: Bool = false, isAcceptingState: Bool = false) {
        self.id = id
        self.name = name
        self.position = position
        self.isStartState = isStartState
        self.isAcceptingState = isAcceptingState
    }
}


struct Transition: Identifiable, Equatable, Codable {
    let id: UUID
    var fromNodeID: UUID
    var toNodeID: UUID
    var symbols: [Character]
    
    init(id: UUID = UUID(), fromNodeID: UUID, toNodeID: UUID, symbols: [Character]) {
        self.id = id
        self.fromNodeID = fromNodeID
        self.toNodeID = toNodeID
        self.symbols = symbols
    }
    
    enum CodingKeys: String, CodingKey {
        case id, fromNodeID, toNodeID, symbolStrings
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        fromNodeID = try container.decode(UUID.self, forKey: .fromNodeID)
        toNodeID = try container.decode(UUID.self, forKey: .toNodeID)
        let strings = try container.decode([String].self, forKey: .symbolStrings)
        symbols = strings.compactMap { $0.first }
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(fromNodeID, forKey: .fromNodeID)
        try container.encode(toNodeID, forKey: .toNodeID)
        try container.encode(symbols.map { String($0) }, forKey: .symbolStrings)
    }
}

struct SavedDFASolution: Identifiable, Codable, Equatable {
    var id: UUID
    var level: DFALevel
    var nodes: [StateNode]
    var transitions: [Transition]
    var completedAt: Date
    
    init(id: UUID = UUID(), level: DFALevel, nodes: [StateNode], transitions: [Transition], completedAt: Date = Date()) {
        self.id = id
        self.level = level
        self.nodes = nodes
        self.transitions = transitions
        self.completedAt = completedAt
    }
    
    var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: completedAt)
    }
}


enum SimulationStatus: Equatable {
    case idle
    case running
    case success
    case failure(reason: String)
}


struct SimulationStep {
    let activeNodeID: UUID
    let activeTransitionID: UUID?
    let remainingInput: String
    let currentIndex: Int
}

struct DFALevel: Codable, Equatable, Identifiable {
    var id: Int
    var title: String
    var ruleDescription: String
    var passingStrings: [String]
    var failingStrings: [String]
    var regexPattern: String?
    var alphabet: [Character]
    var flavorText: String?
    var difficulty: DFADifficulty?
    var canonicalSignature: String?
    var referenceDFA: ReferenceDFA?
    
    init(
        id: Int,
        title: String,
        ruleDescription: String,
        passingStrings: [String],
        failingStrings: [String],
        regexPattern: String? = nil,
        alphabet: [Character] = ["0", "1"],
        flavorText: String? = nil,
        difficulty: DFADifficulty? = nil,
        canonicalSignature: String? = nil,
        referenceDFA: ReferenceDFA? = nil
    ) {
        self.id = id
        self.title = title
        self.ruleDescription = ruleDescription
        self.passingStrings = passingStrings
        self.failingStrings = failingStrings
        self.regexPattern = regexPattern
        self.alphabet = alphabet
        self.flavorText = flavorText
        self.difficulty = difficulty
        self.canonicalSignature = canonicalSignature
        self.referenceDFA = referenceDFA
    }
    
    init(id: Int, puzzle: GeneratedPuzzle) {
        self.id = id
        self.title = puzzle.title
        self.ruleDescription = puzzle.formalRule
        self.passingStrings = puzzle.passingStrings
        self.failingStrings = puzzle.failingStrings
        self.regexPattern = nil
        self.alphabet = puzzle.alphabet
        self.flavorText = puzzle.flavorText
        self.difficulty = puzzle.difficulty
        self.canonicalSignature = puzzle.canonicalSignature
        self.referenceDFA = puzzle.referenceDFA
    }
    
    enum CodingKeys: String, CodingKey {
        case id, title, ruleDescription, passingStrings, failingStrings, regexPattern, alphabetStrings
        case flavorText, difficulty, canonicalSignature, referenceDFA
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        ruleDescription = try container.decode(String.self, forKey: .ruleDescription)
        passingStrings = try container.decode([String].self, forKey: .passingStrings)
        failingStrings = try container.decode([String].self, forKey: .failingStrings)
        regexPattern = try container.decodeIfPresent(String.self, forKey: .regexPattern)
        let strings = try container.decode([String].self, forKey: .alphabetStrings)
        alphabet = strings.compactMap { $0.first }
        flavorText = try container.decodeIfPresent(String.self, forKey: .flavorText)
        difficulty = try container.decodeIfPresent(DFADifficulty.self, forKey: .difficulty)
        canonicalSignature = try container.decodeIfPresent(String.self, forKey: .canonicalSignature)
        referenceDFA = try container.decodeIfPresent(ReferenceDFA.self, forKey: .referenceDFA)
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encode(ruleDescription, forKey: .ruleDescription)
        try container.encode(passingStrings, forKey: .passingStrings)
        try container.encode(failingStrings, forKey: .failingStrings)
        try container.encodeIfPresent(regexPattern, forKey: .regexPattern)
        try container.encode(alphabet.map { String($0) }, forKey: .alphabetStrings)
        try container.encodeIfPresent(flavorText, forKey: .flavorText)
        try container.encodeIfPresent(difficulty, forKey: .difficulty)
        try container.encodeIfPresent(canonicalSignature, forKey: .canonicalSignature)
        try container.encodeIfPresent(referenceDFA, forKey: .referenceDFA)
    }
}
