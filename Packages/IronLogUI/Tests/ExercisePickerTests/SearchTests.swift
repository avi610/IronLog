import Domain
import Foundation
import Testing
@testable import ExercisePicker

@MainActor
struct SearchTests {
    @Test func catalogIsTheRealOne() { #expect(Catalog.exercises.count == 160) }

    @Test(arguments: [
        ("bench", "Bench Press"), ("bench press", "Bench Press"), ("BENCHPRESS", "Bench Press"),
        ("press bench", "Bench Press"), ("flat bench", "Bench Press"), ("benhc", nil),
        ("squat", "Back Squat"), ("squats", "Back Squat"), ("dead", "Deadlift"), ("dead lift", "Deadlift"),
        ("deadlifts", "Deadlift"), ("ohp", "Overhead Press"), ("military press", "Overhead Press"),
        ("row", "Barbell Row"), ("bb row", "Barbell Row"), ("rdl", "Romanian Deadlift"),
        ("db rdl", "Dumbbell Romanian Deadlift"), ("pullup", "Pull-Up"), ("pull up", "Pull-Up"),
        ("pull-ups", "Pull-Up"), ("Pull‑Up", "Pull-Up"), ("púllup", "Pull-Up"), ("chins", "Chin-Up"), ("pushups", "Push-Up"),
        ("situps", "Sit-Up"), ("lat pull down", "Lat Pulldown"), ("lat pulldowns", "Lat Pulldown"),
        ("lat raise", "Dumbbell Lateral Raise"), ("side raises", "Dumbbell Lateral Raise"),
        ("push down", "Triceps Pushdown"), ("tricep pushdown", "Triceps Pushdown"),
        ("skullcrushers", "EZ-Bar Skull Crusher"), ("ez curl", "EZ-Bar Curl"), ("ezbar curl", "EZ-Bar Curl"),
        ("hammer", "Hammer Curl"), ("incline db press", "Incline Dumbbell Press"),
        ("incline dumbell press", "Incline Dumbbell Press"), ("db flyes", "Dumbbell Fly"), ("flies db", "Dumbbell Fly"),
        ("pec deck", "Machine Chest Fly"), ("cable crossover", "Cable Chest Fly"),
        ("tbar row", "T-Bar Row"), ("t bar row", "T-Bar Row"), ("single arm db row", "One-Arm Dumbbell Row"),
        ("face pulls", "Face Pull"), ("hip thrusts", "Barbell Hip Thrust"),
        ("hex bar deadlift", "Trap Bar Deadlift"), ("bulgarian", "Dumbbell Bulgarian Split Squat"),
        ("step ups", "Dumbbell Step-Up"), ("lunges", "Barbell Lunge"), ("kb swing", "Kettlebell Swing"),
        ("farmers walk", "Farmer's Carry"), ("farmer’s carry", "Farmer's Carry"), ("clean & jerk", "Clean and Jerk"),
        ("clean and jerk", "Clean and Jerk"), ("ab roller", "Ab Wheel Rollout"), ("calf raises", "Standing Calf Raise"),
        ("cgbp", "Close-Grip Bench Press"), ("close grip bench", "Close-Grip Bench Press"),
        ("crunches", "Crunch"), ("smith squat", "Smith Machine Squat"), ("hack", "Hack Squat"),
        ("leg curl", "Lying Leg Curl"), ("rear delt", "Cable Rear Delt Fly"),
    ] as [(String, String?)])
    func bestMatchComesFirst(query: String, expected: String?) {
        #expect(makeBrowser().names(for: query).first == expected)
    }

    @Test func dbPressFindsEveryDumbbellPressAndNothingElse() {
        let browser = makeBrowser()
        browser.query = "db press"
        #expect(Set(browser.visible.map(\.name)) == [
            "Incline Dumbbell Press", "Dumbbell Shoulder Press", "Dumbbell Bench Press", "Arnold Press",
        ])
    }

    @Test func chestCableCombinesMuscleAndEquipment() {
        #expect(Set(makeBrowser().names(for: "chest cable")) == ["Cable Chest Fly", "Low-to-High Cable Fly"])
        #expect(makeBrowser().names(for: "cable chest") == makeBrowser().names(for: "chest cable"))
    }

    @Test func matchesRankNameThenMainMuscleThenOtherMuscles() {
        let browser = makeBrowser()
        browser.query = "triceps"
        let kinds = browser.visible.map { exercise in
            exercise.name.contains("Triceps") ? 0 : exercise.primaryMuscle == .triceps ? 1 : 2
        }
        #expect(kinds == kinds.sorted())
        #expect(Set(kinds) == [0, 1, 2])
    }

    @Test func muscleGroupsMatchTheirMuscles() {
        let names = makeBrowser().names(for: "legs")
        #expect(names.contains("Back Squat") && names.contains("Nordic Curl") && !names.contains("Bench Press"))
        #expect(makeBrowser().names(for: "back").contains("Lat Pulldown"))
    }

    @Test(arguments: ["", "   ", "-", "'"]) func blankQueryShowsEverything(query: String) {
        let browser = makeBrowser()
        #expect(browser.names(for: query).count == 160)
        #expect(!browser.isSearching)
    }

    @Test func everyExerciseIsFoundFirstByItsOwnName() {
        let browser = makeBrowser()
        for exercise in Catalog.exercises {
            #expect(browser.names(for: exercise.name).first == exercise.name)
            #expect(browser.names(for: exercise.name.lowercased().filter(\.isLetter)).first == exercise.name)
        }
    }

    @Test func partlyTypedWordsMatch() {
        for length in 1..."overhead press".count {
            #expect(makeBrowser().names(for: String("overhead press".prefix(length))).contains("Overhead Press"))
        }
    }

    @Test func searchesHundredsOfExercisesWithinAFrame() {
        let many = (0..<5).flatMap { copy in
            Catalog.exercises.map { exercise in
                Exercise(
                    name: "\(exercise.name) \(copy)", primaryMuscle: exercise.primaryMuscle,
                    secondaryMuscles: exercise.secondaryMuscles, equipment: exercise.equipment)
            }
        }
        let browser = makeBrowser(many)
        let fastest = (0..<10).map { _ in
            browser.query = ""
            return ContinuousClock().measure { browser.query = "incline db press" }
        }.min()
        #expect(fastest! < .milliseconds(100), "Generous, because this is an unoptimised build on a shared Mac")
    }
}
