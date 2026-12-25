import Domain
import Foundation

/// Text reduced to what matters when comparing names: no case, accents or punctuation.
struct SearchText {
    let words: [String]

    init(_ text: String) {
        words = text
            // "Farmer's" is one word, unlike "Pull-Up".
            .filter { $0 != "'" && $0 != "’" }
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }

    /// All words run together, so "Pull-Up", "pull up" and "pullup" are equal.
    var joined: String { words.joined() }

    /// The joined text from the start of each word: "pullup" and "up" for "Pull-Up".
    /// A term that begins one of these matches, whether or not it was typed with spaces.
    var wordStarts: [String] { words.indices.map { words[$0...].joined() } }
}

/// An exercise with its searchable text prepared once, so that each keystroke only compares strings.
struct SearchEntry: Sendable {
    let exercise: Exercise
    let joinedName: String
    private let nameStarts: [String]
    private let mainStarts: [String]
    private let secondaryStarts: [String]
    private let stapleRank: Int

    init(_ exercise: Exercise) {
        self.exercise = exercise
        let name = SearchText(exercise.name)
        joinedName = name.joined
        nameStarts = name.wordStarts
        mainStarts = ([exercise.primaryMuscle.displayName, exercise.equipment.displayName] + exercise.primaryMuscle.groupNames)
            .flatMap { SearchText($0).wordStarts }
        secondaryStarts = exercise.secondaryMuscles.flatMap { SearchText($0.displayName).wordStarts }
        stapleRank = Self.staples[exercise.id] ?? Self.staples.count
    }

    struct Rank: Comparable {
        /// 0 is an exact name, 1 a name that starts with the query, 2 anything else.
        var nameTier: Int
        /// How many terms had to look beyond the name, and how far.
        var distance: Int
        var stapleRank: Int
        var nameLength: Int

        static func < (a: Rank, b: Rank) -> Bool {
            (a.nameTier, a.distance, a.stapleRank, a.nameLength) < (b.nameTier, b.distance, b.stapleRank, b.nameLength)
        }
    }

    /// `nil` unless every term matches something.
    func rank(for query: SearchQuery) -> Rank? {
        var distance = 0
        for term in query.terms {
            if Self.matches(term, nameStarts) { continue }
            if Self.matches(term, mainStarts) {
                distance += 1
            } else if Self.matches(term, secondaryStarts) {
                distance += 3
            } else {
                return nil
            }
        }
        let tier = query.wholes.contains(joinedName) ? 0 : query.wholes.contains(where: joinedName.hasPrefix) ? 1 : 2
        return Rank(nameTier: tier, distance: distance, stapleRank: stapleRank, nameLength: joinedName.count)
    }

    private static func matches(_ term: [String], _ starts: [String]) -> Bool {
        starts.contains { start in term.contains(where: start.hasPrefix) }
    }

    /// The most common lifts, so "squat" offers Back Squat before Box Squat.
    private static let staples: [UUID: Int] = {
        typealias ID = BuiltInExerciseID
        let ids = [
            ID.benchPress, ID.backSquat, ID.deadlift, ID.overheadPress, ID.barbellRow, ID.pullUp, ID.latPulldown,
            ID.romanianDeadlift, ID.inclineDumbbellPress, ID.dumbbellShoulderPress, ID.seatedCableRow, ID.lateralRaise,
            ID.dumbbellCurl, ID.tricepsPushdown, ID.legPress, ID.legExtension, ID.legCurl, ID.standingCalfRaise, ID.plank,
        ]
        return Dictionary(uniqueKeysWithValues: zip(ids, 0...))
    }()
}

/// What was typed, expanded into the spellings each word may match.
struct SearchQuery {
    /// For each word, the texts of which one must be found.
    let terms: [[String]]
    /// Spellings of the whole query, for matching complete names.
    let wholes: [String]

    init(_ text: String) {
        let words = SearchText(text).words.filter { $0 != "and" }
        terms = words.indices.map { index in
            // Also joins neighbours, so that "push down" finds "Pushdown".
            let pairs = [index - 1, index]
                .filter { $0 >= 0 && $0 + 1 < words.count }
                .map { words[$0] + words[$0 + 1] }
            return ([words[index]] + pairs).flatMap(Self.spellings)
        }
        // "and" is left out of the terms but is part of a name such as "Clean and Jerk".
        wholes = Self.spellings(of: SearchText(text).joined)
    }

    var isEmpty: Bool { terms.isEmpty }

    /// The word, its singular, and what lifters mean by it.
    private static func spellings(of word: String) -> [String] {
        var forms = [word]
        if word.count > 3, word.hasSuffix("s") { forms.append(String(word.dropLast())) }
        if word.count > 4, word.hasSuffix("es") { forms.append(String(word.dropLast(2))) }
        if word.count > 4, word.hasSuffix("ies") { forms.append(word.dropLast(3) + "y") }
        return forms + forms.flatMap { synonyms[$0] ?? [] }
    }

    private static let synonyms: [String: [String]] = [
        "db": ["dumbbell"], "dumbell": ["dumbbell"], "dumbel": ["dumbbell"],
        "bb": ["barbell"], "kb": ["kettlebell"], "bw": ["bodyweight"], "hex": ["trapbar"],
        "ohp": ["overheadpress"], "military": ["overhead"], "flat": ["bench"],
        "rdl": ["romaniandeadlift"], "sldl": ["stifflegdeadlift"], "cgbp": ["closegripbenchpress"],
        "bss": ["bulgariansplitsquat"],
        "pec": ["chest"], "delt": ["shoulders"], "pecdeck": ["machinechestfly"], "crossover": ["chestfly"],
        "side": ["lateral"], "single": ["one"], "one": ["single"], "1": ["one", "single"],
        "walk": ["carry"], "roller": ["rollout"], "hyperextension": ["backextension"],
    ]
}

extension Muscle {
    /// Everyday names for a group of muscles.
    fileprivate var groupNames: [String] {
        switch self {
        case .lats, .traps: ["back"]
        case .quads, .hamstrings, .glutes, .calves, .adductors, .abductors: ["legs"]
        case .biceps, .triceps, .forearms: ["arms"]
        case .abs, .obliques: ["core"]
        default: []
        }
    }
}
