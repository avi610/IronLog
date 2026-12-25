import Domain

extension Muscle {
    package var displayName: String {
        switch self {
        case .upperBack: "Upper back"
        case .lowerBack: "Lower back"
        case .fullBody: "Full body"
        default: rawValue.capitalized
        }
    }
}

extension Equipment {
    package var displayName: String {
        switch self {
        case .smithMachine: "Smith machine"
        case .trapBar: "Trap bar"
        case .ezBar: "EZ bar"
        default: rawValue.capitalized
        }
    }
}

extension LoadKind {
    package var displayName: String {
        switch self {
        case .external: "Weight lifted"
        case .bodyweight: "Bodyweight, plus any added"
        case .assisted: "Assistance"
        }
    }

    package var explanation: String {
        switch self {
        case .external: "Enter the weight you lift, such as the loaded bar, the dumbbell or the machine's stack."
        case .bodyweight: "Enter only what you add, such as a plate on a belt. Leave it empty for bodyweight alone."
        case .assisted: "Enter how much a machine or band helps you. Less help is harder."
        }
    }
}

extension SetMetric {
    package var displayName: String {
        switch self {
        case .reps: "Reps"
        case .duration: "Time"
        }
    }
}
