import LifeWheelCore

extension AreaKind {
    /// "Score", "Fades over time", "Practice".
    var title: String {
        switch self {
        case .score: "Score"
        case .fading: "Fades over time"
        case .practice: "Practice"
        }
    }

    var symbol: String {
        switch self {
        case .score: "slider.horizontal.3"
        case .fading: "hourglass"
        case .practice: "figure.strengthtraining.traditional"
        }
    }
}
