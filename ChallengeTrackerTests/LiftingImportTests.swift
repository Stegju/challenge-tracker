import Foundation
import Testing
@testable import ChallengeTracker

@MainActor
struct LiftingImportTests {
    func shared(id: UUID = UUID(), date: Date? = nil, exercise: String = "Barbell Bench Press",
                equipment: String? = "barbell", sets: [SharedSet]? = nil) -> SharedWorkout {
        SharedWorkout(id: id, name: "Push", date: date ?? T.d(2, 10, 7), duration: 3600, exercises: [
            SharedExercise(name: exercise, equipment: equipment, sets: sets ?? [
                SharedSet(weight: 60, reps: 10, type: .warmup),
                SharedSet(weight: 90, reps: 5, type: .working),
                SharedSet(weight: 90, reps: 4, type: .working),
                SharedSet(weight: 70, reps: 8, type: .drop),
            ]),
        ])
    }

    func data(_ w: SharedWorkout) throws -> Data {
        try SharedWorkout.makeEncoder().encode(w)
    }

    @Test func flatBarbellBenchCountsForTheBenchChallenge() throws {
        let ch = try #require(T.catalogue.challenge(id: "bench-e1rm"))
        let names = ["Barbell Bench Press", "Barbell Wide-Grip Bench Press", "Wide-Grip Barbell Bench Press", "Bench Press - Powerlifting"]
        for n in names {
            let name = LiftingImport.exerciseName(SharedExercise(name: n, equipment: "barbell", sets: []))
            #expect(MotraParser.counts(name, counted: ch.countedExercises), "\(n)")
        }
        let others: [(String, String?)] = [
            ("Barbell Incline Bench Press - Medium Grip", "barbell"), ("Close-Grip Barbell Bench Press", "barbell"),
            ("Decline Barbell Bench Press", "barbell"), ("Dumbbell Bench Press", "dumbbell"),
            ("Machine Bench Press", "machine"), ("Smith Machine Bench Press", "machine"),
            ("Barbell Guillotine Bench Press", "barbell"), ("Bench Press with Chains", "barbell"),
            // The lifting tracker files an EZ bar under "barbell".
            ("EZ-Bar Bench Press", "barbell"), ("Barbell Close-Grip Bench Press", "barbell"),
        ]
        for (n, eq) in others {
            let name = LiftingImport.exerciseName(SharedExercise(name: n, equipment: eq, sets: []))
            #expect(!MotraParser.counts(name, counted: ch.countedExercises), "\(n)")
        }
    }

    @Test func pullUpsAndPushUpsMatchByName() throws {
        let pull = try #require(T.catalogue.challenge(id: "pullups-max"))
        let push = try #require(T.catalogue.challenge(id: "pushups-max"))
        #expect(MotraParser.counts(LiftingImport.exerciseName(SharedExercise(name: "Pull-up", equipment: "body only", sets: [])),
                                   counted: pull.countedExercises))
        #expect(MotraParser.counts(LiftingImport.exerciseName(SharedExercise(name: "Push-up", equipment: "body only", sets: [])),
                                   counted: push.countedExercises))
    }

    @Test func setsMapToParserTypes() {
        let p = LiftingImport.parsed(shared())
        #expect(p.exercises.count == 1)
        #expect(p.exercises[0].name == "Bench Press")
        #expect(p.exercises[0].sets.map(\.setType) == [.warmup, .normal, .normal, .drop])
        #expect(p.exercises[0].sets.map(\.index) == [1, 2, 3, 4])
        #expect(p.durationMinutes == 60)
        let bodyweight = LiftingImport.parsed(shared(exercise: "Pull-up", equipment: "body only",
                                                     sets: [SharedSet(weight: 0, reps: 10, type: .working)]))
        #expect(bodyweight.exercises[0].sets[0].weightKg == nil)
    }

    @Test func importAddsWorkoutAndBenchEntry() throws {
        var s = T.fresh()
        T.put(&s, 2, "bench-e1rm", b: 90, t: 100)
        let w = shared()
        let e = T.engine(s, T.d(2, 10, 9))
        let entry = try YearActions.importLifting(&s, workout: w, engine: e)
        #expect(entry != nil)
        #expect(s.workouts.count == 1)
        #expect(s.workouts[0].source == .lifting)
        #expect(s.workouts[0].kind == .challenge)
        #expect(s.workouts[0].externalId == LiftingImport.externalId(w.id))
        #expect(s.entries.count == 1)
        #expect(s.entries[0].value == 105)     // 5 × 90 kg; warm-up and drop set ignored
        #expect(s.entries[0].source == .lifting)
        #expect(s.importedLiftingIds == [w.id.uuidString])
    }

    @Test func sameFileTwiceIsImportedOnce() throws {
        var s = T.fresh()
        T.put(&s, 2, "bench-e1rm", b: 90, t: 100)
        let w = shared()
        let bytes = try data(w)
        let first = LiftingImport.classify(bytes, imported: Set(s.importedLiftingIds))
        #expect(first == .new(w))
        try YearActions.importLifting(&s, workout: w, engine: T.engine(s, T.d(2, 10, 9)))
        #expect(LiftingImport.classify(bytes, imported: Set(s.importedLiftingIds)) == .known)
        // Even if the same workout is imported again it replaces the earlier copy.
        try YearActions.importLifting(&s, workout: w, engine: T.engine(s, T.d(2, 10, 9)))
        #expect(s.workouts.count == 1)
        #expect(s.entries.count == 1)
        #expect(s.importedLiftingIds.count == 1)
    }

    @Test func deletedWorkoutStaysKnown() throws {
        var s = T.fresh()
        let w = shared(date: T.d(3, 4, 7))
        try YearActions.importLifting(&s, workout: w, engine: T.engine(s, T.d(3, 5)))
        s.workouts.removeAll()
        #expect(LiftingImport.classify(try data(w), imported: Set(s.importedLiftingIds)) == .known)
    }

    @Test func unknownSchemaVersionIsSkipped() throws {
        var w = shared()
        w.schemaVersion = 2
        #expect(LiftingImport.classify(try data(w), imported: []) == .unsupportedVersion(2))
        #expect(LiftingImport.classify(Data("not json".utf8), imported: []) == .unreadable)
        #expect(LiftingImport.classify(Data(#"{"schemaVersion": 1, "id": "x"}"#.utf8), imported: []) == .unreadable)
    }

    @Test func watchCopyOfTheSameSessionIsDropped() throws {
        var s = T.fresh()
        var watch = HealthWorkout(id: "w", start: T.d(3, 5, 7), durationSeconds: 3000,
                                  activity: "strength training", distanceKm: nil)
        watch.start = T.d(3, 5, 7).addingTimeInterval(2 * 60)
        HealthImport.merge(&s, workouts: [watch], catalogue: T.catalogue, rules: LockRules(), now: T.d(3, 6))
        try YearActions.importLifting(&s, workout: shared(date: T.d(3, 5, 7)), engine: T.engine(s, T.d(3, 6)))
        #expect(s.workouts.map(\.source) == [.lifting])
        #expect(s.ignoredHealthKitIds == ["w"])
    }

    @Test func yearStateKeepsImportedIdsThroughBackup() throws {
        var s = T.fresh()
        s.importedLiftingIds = ["A", "B"]
        let encoded = try Persistence.encoder.encode(s)
        let decoded = try Persistence.decoder.decode(YearState.self, from: encoded)
        #expect(decoded.importedLiftingIds == ["A", "B"])
        // Older files without the field still load.
        var old = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        old.removeValue(forKey: "importedLiftingIds")
        let oldData = try JSONSerialization.data(withJSONObject: old)
        #expect(try Persistence.decoder.decode(YearState.self, from: oldData).importedLiftingIds.isEmpty)
    }
}
