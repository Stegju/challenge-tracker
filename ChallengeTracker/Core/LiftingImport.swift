import Foundation

/// Workouts from the lifting tracker app. It writes one `SharedWorkout` JSON file per finished
/// workout to Workouts/ in the shared App Group container; on launch and on foreground the app
/// imports the files it hasn't seen yet, like a Motra share (one workout, plus an entry when an
/// exercise counts this month).
enum LiftingImport {
    /// `Workout.externalId` of an imported lifting workout.
    static func externalId(_ id: UUID) -> String { "lift:\(id.uuidString)" }

    enum FileOutcome: Equatable {
        case new(SharedWorkout)
        /// Imported before (also if the workout was deleted here since).
        case known
        /// A schema version this build doesn't know (written by a newer lifting tracker).
        case unsupportedVersion(Int)
        case unreadable
    }

    static func classify(_ data: Data, imported: Set<String>) -> FileOutcome {
        switch SharedWorkout.read(data) {
        case .workout(let w):
            return imported.contains(w.id.uuidString) ? .known : .new(w)
        case .unsupportedVersion(let v):
            return .unsupportedVersion(v)
        case .unreadable:
            return .unreadable
        }
    }

    /// The workout in the shape the Motra import uses.
    static func parsed(_ w: SharedWorkout) -> ParsedWorkout {
        let exercises = w.exercises.map { ex in
            ParsedExercise(name: exerciseName(ex), sets: ex.sets.enumerated().map { i, s in
                ParsedSet(index: i + 1, setType: setType(s.type), reps: s.reps, weightKg: s.weight > 0 ? s.weight : nil)
            })
        }
        return ParsedWorkout(name: w.name, date: w.date, durationMinutes: w.duration / 60, volumeKg: nil, kcal: nil,
                             exercises: exercises)
    }

    static func setType(_ t: SharedSetType) -> SetType {
        switch t {
        case .warmup: return .warmup
        case .working: return .normal
        case .drop: return .drop
        }
    }

    /// Words that make a barbell bench press a different lift for the bench challenge.
    static let benchVariantWords: Set<String> = [
        "incline", "decline", "close", "closegrip", "floor", "board", "pin", "smith", "guillotine",
        "reverse", "band", "bands", "chain", "chains", "spoto", "paused", "pause", "dumbbell", "machine", "ez",
    ]

    /// Names as the challenges count them. The bench challenge counts the flat barbell bench
    /// press only (spec: barbell only), whatever the lifting tracker calls it, e.g.
    /// "Barbell Bench Press" or "Wide-Grip Barbell Bench Press" → "Bench Press". Other names
    /// stay as they are ("Pull-up" and "Push-up" already match "pull up" and "push up").
    static func exerciseName(_ ex: SharedExercise) -> String {
        let n = MotraParser.normalize(ex.name)
        let words = Set(n.split(separator: " ").map(String.init))
        if ex.equipment?.lowercased() == "barbell", n.contains("bench press"), words.isDisjoint(with: benchVariantWords) {
            return "Bench Press"
        }
        return ex.name
    }
}
