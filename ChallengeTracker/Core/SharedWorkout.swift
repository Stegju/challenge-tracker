// SharedWorkout.swift
//
// KEEP IN SYNC: this file is identical in two repositories:
//   lifting-tracker:   lifting-tracker/Packages/LiftCore/Sources/LiftCore/SharedWorkout.swift
//   challenge-tracker: ChallengeTracker/Core/SharedWorkout.swift
// Change both copies together. The lifting tracker writes one JSON file per finished workout
// to Workouts/<id>.json in the App Group container group.jpsdigitalventures.challengetracker;
// the challenge tracker reads them. Bump `currentSchemaVersion` for any breaking change: readers
// skip files with a schemaVersion they don't know instead of crashing.

import Foundation

public struct SharedWorkout: Codable, Equatable, Sendable, Identifiable {
    public static let currentSchemaVersion = 1
    public static let folderName = "Workouts"

    public var schemaVersion: Int
    public var id: UUID
    /// Template or workout name, e.g. "Push".
    public var name: String
    /// Start of the workout.
    public var date: Date
    /// Seconds from start to finish.
    public var duration: Double
    public var exercises: [SharedExercise]

    public init(schemaVersion: Int = SharedWorkout.currentSchemaVersion, id: UUID, name: String, date: Date,
                duration: Double, exercises: [SharedExercise]) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.name = name
        self.date = date
        self.duration = duration
        self.exercises = exercises
    }

    /// File name inside the Workouts folder.
    public var fileName: String { "\(id.uuidString).json" }

    public static func makeEncoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }

    public static func makeDecoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    public enum ReadResult: Equatable, Sendable {
        case workout(SharedWorkout)
        /// A schemaVersion this build doesn't know: skip the file.
        case unsupportedVersion(Int)
        /// Not JSON, or not a workout.
        case unreadable
    }

    /// Reads a file's contents, checking the schema version before decoding the rest.
    public static func read(_ data: Data) -> ReadResult {
        let decoder = makeDecoder()
        guard let probe = try? decoder.decode(VersionProbe.self, from: data) else { return .unreadable }
        guard probe.schemaVersion == currentSchemaVersion else { return .unsupportedVersion(probe.schemaVersion) }
        guard let w = try? decoder.decode(SharedWorkout.self, from: data) else { return .unreadable }
        return .workout(w)
    }

    private struct VersionProbe: Decodable {
        var schemaVersion: Int
    }
}

public struct SharedExercise: Codable, Equatable, Sendable {
    public var name: String
    /// free-exercise-db equipment, lower case: "barbell", "dumbbell", "cable", "machine",
    /// "body only", "kettlebells", "bands", "other", ... nil when unknown.
    public var equipment: String?
    public var sets: [SharedSet]

    public init(name: String, equipment: String?, sets: [SharedSet]) {
        self.name = name
        self.equipment = equipment
        self.sets = sets
    }
}

public struct SharedSet: Codable, Equatable, Sendable {
    /// kg. 0 for bodyweight.
    public var weight: Double
    public var reps: Int
    public var type: SharedSetType

    public init(weight: Double, reps: Int, type: SharedSetType) {
        self.weight = weight
        self.reps = reps
        self.type = type
    }
}

public enum SharedSetType: String, Codable, Equatable, Sendable {
    case warmup
    case working
    case drop
}
