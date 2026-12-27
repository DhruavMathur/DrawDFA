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
    
    init(id: Int, title: String, ruleDescription: String, passingStrings: [String], failingStrings: [String], regexPattern: String? = nil, alphabet: [Character] = ["0", "1"]) {
        self.id = id
        self.title = title
        self.ruleDescription = ruleDescription
        self.passingStrings = passingStrings
        self.failingStrings = failingStrings
        self.regexPattern = regexPattern
        self.alphabet = alphabet
    }
    
    enum CodingKeys: String, CodingKey {
        case id, title, ruleDescription, passingStrings, failingStrings, regexPattern, alphabetStrings
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        ruleDescription = try container.decode(String.self, forKey: .ruleDescription)
        passingStrings = try container.decode([String].self, forKey: .passingStrings)
        failingStrings = try container.decode([String].self, forKey: .failingStrings)
        regexPattern = try container.decodeIfPresent(String.self, forKey: .regexPattern)
        if let strings = try container.decodeIfPresent([String].self, forKey: .alphabetStrings) {
            alphabet = strings.compactMap { $0.first }
        } else {
            alphabet = ["0", "1"]
        }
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
    }
}

#if canImport(FoundationModels)
import FoundationModels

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
        return DFALevel(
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
