import XCTest

final class MealGroupsTests: XCTestCase {
    private func meal(_ title: String, standard: String? = nil, minutes: Double = 0) -> Meal {
        Meal(date: Date(timeIntervalSince1970: minutes * 60), type: .lunch, title: title, transcript: "",
             items: [], healthScore: 7, standard: standard)
    }

    func testWordsDropFillersPunctuationAccentsAndPlurals() {
        XCTAssertEqual(MealGroups.words("Chicken, rice and salad"), ["chicken", "rice", "salad"])
        XCTAssertEqual(MealGroups.words("chicken with rice & salad"), ["chicken", "rice", "salad"])
        XCTAssertEqual(MealGroups.words("Eggs on toast"), ["egg", "toast"])
        XCTAssertEqual(MealGroups.words("Café con leche"), ["cafe", "leche"])
    }

    func testDiceSimilarity() {
        let a = MealGroups.words("chicken, rice, salad")
        XCTAssertEqual(MealGroups.similarity(a, a), 1)
        // One extra component still matches: 2·3 / (3+4) ≈ 0.86.
        XCTAssertGreaterThanOrEqual(MealGroups.similarity(a, MealGroups.words("chicken, rice, salad, tomato")), 0.8)
        // One different component doesn't: 2·2 / (3+3) ≈ 0.67.
        XCTAssertLessThan(MealGroups.similarity(a, MealGroups.words("chicken, pasta, salad")), 0.8)
    }

    func testGroupsSameFoodWrittenDifferently() {
        let groups = MealGroups.group([
            meal("Chicken, rice and salad", minutes: 0),
            meal("chicken with rice & salad", minutes: 1),
            meal("Pollo con arroz y ensalada", standard: "chicken, rice, salad", minutes: 2),
            meal("Chicken, rice and salad", minutes: 3),
            meal("Eggs on toast", minutes: 4),
        ])
        XCTAssertEqual(groups.map(\.meals.count), [4, 1])
        XCTAssertEqual(groups[0].name, "Chicken, rice and salad")
        XCTAssertEqual(groups[1].name, "Eggs on toast")
    }

    func testStandardNameWinsOverTitle() {
        let groups = MealGroups.group([
            meal("Lunch bowl", standard: "salmon, rice, avocado", minutes: 0),
            meal("Poke", standard: "salmon, rice, avocado", minutes: 1),
        ])
        XCTAssertEqual(groups.count, 1)
    }

    func testGroupDoesNotDriftAwayFromItsFirstMeal() {
        // The second matches the first (≈0.91); the third matches the second (≈0.83) but not the first (≈0.73).
        let groups = MealGroups.group([
            meal("x", standard: "chicken, rice, salad, tomato, onion", minutes: 0),
            meal("x", standard: "chicken, rice, salad, tomato, onion, pepper", minutes: 1),
            meal("y", standard: "rice, salad, tomato, onion, pepper, corn", minutes: 2),
        ])
        XCTAssertEqual(groups.map(\.meals.count), [2, 1])
    }
}
