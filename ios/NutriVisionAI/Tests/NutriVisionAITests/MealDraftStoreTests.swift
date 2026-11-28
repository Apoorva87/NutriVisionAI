import XCTest
@testable import NutriVisionAI

final class MealDraftStoreTests: XCTestCase {
    @MainActor
    func testDraftCombinesItemsFromAllLogProvenances() {
        let store = MealDraftStore.shared
        store.clear()
        defer { store.clear() }

        let scanItem = MealDraftItem(
            name: "Scan Apple", baseGrams: 100, caloriesPer100g: 200,
            proteinPer100g: 4, carbsPer100g: 30, fatPer100g: 6, provenance: .scan
        )
        let searchItem = MealDraftItem(
            name: "Search Oats", baseGrams: 100, caloriesPer100g: 200,
            proteinPer100g: 8, carbsPer100g: 40, fatPer100g: 4, provenance: .search
        )
        let aiItem = MealDraftItem(
            name: "AI Curry", baseGrams: 100, caloriesPer100g: 200,
            proteinPer100g: 10, carbsPer100g: 20, fatPer100g: 10, provenance: .ai
        )

        store.addItems([scanItem, searchItem, aiItem])

        XCTAssertEqual(store.itemCount, 3)
        XCTAssertEqual(store.includedItems.map(\.provenance), [.scan, .search, .ai])
        XCTAssertEqual(store.totalCalories, 600)
    }

    @MainActor
    func testBackendMealRequestRetainsAnalysisImagePath() {
        let store = MealDraftStore.shared
        store.clear()
        defer { store.clear() }
        store.mealName = "Lunch"
        store.setBackendImagePath("/uploads/lunch.jpg")
        store.addItem(MealDraftItem(
            name: "Pasta", baseGrams: 100, caloriesPer100g: 150,
            proteinPer100g: 5, carbsPer100g: 30, fatPer100g: 2, provenance: .scan
        ))

        let request = store.makeBackendCreateMealRequest(named: "Lunch")

        XCTAssertEqual(request.mealName, "Lunch")
        XCTAssertEqual(request.imagePath, "/uploads/lunch.jpg")
        XCTAssertEqual(request.items.count, 1)
    }

    @MainActor
    func testBackendMealRequestSendsConfirmedNutritionAndSkipsUnknownItems() {
        let store = MealDraftStore.shared
        store.clear()
        defer { store.clear() }
        store.addItem(MealDraftItem(
            name: "Grandma's Dal", baseGrams: 200, caloriesPer100g: 150,
            proteinPer100g: 9, carbsPer100g: 20, fatPer100g: 4, provenance: .ai
        ))
        var unknown = MealDraftItem(
            name: "Mystery Garnish", baseGrams: 10, caloriesPer100g: 0,
            proteinPer100g: 0, carbsPer100g: 0, fatPer100g: 0, provenance: .scan
        )
        unknown.nutritionAvailable = false
        store.addItem(unknown)

        let request = store.makeBackendCreateMealRequest(named: "Dinner")

        XCTAssertEqual(request.items.map(\.canonicalName), ["grandma's dal"])
        XCTAssertEqual(request.items.first?.calories ?? 0, 300, accuracy: 0.01)
        XCTAssertEqual(request.items.first?.proteinG ?? 0, 18, accuracy: 0.01)
    }

    @MainActor
    func testBackendMealRequestCarriesPickedTimeOnlyWhenSet() throws {
        let store = MealDraftStore.shared
        store.clear()
        defer { store.clear() }
        store.addItem(MealDraftItem(
            name: "Toast", baseGrams: 50, caloriesPer100g: 260,
            proteinPer100g: 9, carbsPer100g: 49, fatPer100g: 3, provenance: .search
        ))

        XCTAssertNil(store.makeBackendCreateMealRequest(named: "Breakfast").createdAt)

        let yesterday = Date().addingTimeInterval(-86_400)
        store.eatenAt = yesterday
        let stamp = try XCTUnwrap(store.makeBackendCreateMealRequest(named: "Breakfast").createdAt)
        let parsed = try XCTUnwrap(ISO8601DateFormatter().date(from: stamp))
        XCTAssertEqual(parsed.timeIntervalSince1970, yesterday.timeIntervalSince1970, accuracy: 1)

        // A future pick is clamped to now (the backend rejects future times).
        store.eatenAt = Date().addingTimeInterval(3_600)
        let clamped = try XCTUnwrap(ISO8601DateFormatter().date(from:
            try XCTUnwrap(store.makeBackendCreateMealRequest(named: "Breakfast").createdAt)))
        XCTAssertLessThanOrEqual(clamped.timeIntervalSinceNow, 1)
    }
}
