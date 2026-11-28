// APIClient — single HTTP client for all backend calls.
// Uses Bearer token auth. The session token is stored in the Keychain.

import Foundation

final class APIClient {
    static let shared = APIClient()

    private let session = URLSession.shared
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        return d
    }()
    private let encoder = JSONEncoder()

    /// Base URL of the backend API (e.g. "http://192.168.1.42:8000")
    /// Set this from Settings or on first launch.
    var baseURL: String {
        get { UserDefaults.standard.string(forKey: "api_base_url") ?? "http://localhost:8000" }
        set {
            // A session token is only meaningful to the server that issued it;
            // never send it to a different host.
            if newValue != baseURL { token = nil }
            UserDefaults.standard.set(newValue, forKey: "api_base_url")
        }
    }

    private static let tokenKey = "session_token"

    /// Session token for Bearer auth, stored in the Keychain.
    var token: String? {
        get { KeychainHelper.read(key: Self.tokenKey) }
        set {
            if let newValue, !newValue.isEmpty {
                try? KeychainHelper.save(key: Self.tokenKey, value: newValue)
            } else {
                try? KeychainHelper.delete(key: Self.tokenKey)
            }
        }
    }

    private init() {
        // One-time migration: earlier builds kept the token in UserDefaults.
        let defaults = UserDefaults.standard
        if let legacy = defaults.string(forKey: Self.tokenKey) {
            if KeychainHelper.read(key: Self.tokenKey) == nil { token = legacy }
            defaults.removeObject(forKey: Self.tokenKey)
        }
    }

    private var apiBase: String { "\(baseURL)/api/v1" }

    // MARK: - Auth

    func login(name: String, email: String) async throws -> LoginResponse {
        let body = LoginRequest(name: name, email: email)
        let response: LoginResponse = try await post("/auth/login", body: body)
        token = response.token
        return response
    }

    func logout() async throws {
        // Forget the token locally even if the server call fails; otherwise a
        // timeout would leave the user signed in on this device.
        defer { token = nil }
        let _: [String: Bool] = try await post("/auth/logout", body: EmptyBody())
    }

    func me() async throws -> UserInfo {
        try await get("/auth/me")
    }

    // MARK: - Dashboard

    func dashboard() async throws -> DashboardResponse {
        try await get("/dashboard")
    }

    // MARK: - Meals

    func createMeal(_ request: CreateMealRequest) async throws -> CreateMealResponse {
        try await post("/meals", body: request)
    }

    func getMeal(id: Int) async throws -> [String: AnyCodableValue] {
        try await get("/meals/\(id)")
    }

    /// Typed item list for a saved meal.
    func mealItems(id: Int) async throws -> [MealItemRecord] {
        let detail: MealDetailResponse = try await get("/meals/\(id)")
        return detail.items
    }

    func deleteMeal(id: Int) async throws {
        let _: [String: Bool] = try await delete("/meals/\(id)")
    }

    /// Log an earlier meal again, as a new meal stamped now.
    func repeatMeal(id: Int) async throws -> CreateMealResponse {
        try await post("/meals/\(id)/repeat", body: EmptyBody())
    }

    func recentMeals(limit: Int = 10) async throws -> [String: [MealRecord]] {
        try await get("/meals?limit=\(limit)")
    }

    // MARK: - Food Search

    func searchFoods(query: String, limit: Int = 15) async throws -> FoodSearchResponse {
        // .urlQueryAllowed leaves "&", "+" and "=" unescaped, so "mac & cheese"
        // would be sent as q="mac ". Escape them explicitly.
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#")
        let encoded = query.addingPercentEncoding(withAllowedCharacters: allowed) ?? query
        return try await get("/foods?q=\(encoded)&limit=\(limit)")
    }

    // MARK: - Analysis

    func analyzeImage(data: Data, filename: String) async throws -> AnalysisResponse {
        try await uploadMultipart("/analysis", imageData: data, filename: filename)
    }

    // MARK: - History

    func history(days: Int = 14) async throws -> HistoryResponse {
        try await get("/history?days=\(days)")
    }

    // MARK: - Custom Foods

    func customFoods(limit: Int = 50) async throws -> [String: [CustomFood]] {
        try await get("/custom-foods?limit=\(limit)")
    }

    func createCustomFood(_ food: CustomFoodInput) async throws {
        let _: [String: Bool] = try await post("/custom-foods", body: food)
    }

    func deleteCustomFood(id: Int) async throws {
        let _: [String: Bool] = try await delete("/custom-foods/\(id)")
    }

    // MARK: - Settings

    func getSettings() async throws -> SettingsResponse {
        try await get("/settings")
    }

    func updateSettings(_ settings: SettingsPayload) async throws -> SettingsUpdateResponse {
        try await put("/settings", body: settings)
    }

    // MARK: - AI Lookup

    func aiLookup(query: String, webSearch: Bool = false) async throws -> AIFoodResult {
        struct LookupRequest: Codable {
            let query: String
            let webSearch: Bool
            
            enum CodingKeys: String, CodingKey {
                case query
                case webSearch = "web_search"
            }
        }
        
        struct LookupResponse: Codable {
            let query: String
            let aiEstimate: AIFoodResult?
            
            enum CodingKeys: String, CodingKey {
                case query
                case aiEstimate = "ai_estimate"
            }
        }
        
        let request = LookupRequest(query: query, webSearch: webSearch)
        let response: LookupResponse = try await post("/llm/food-lookup", body: request)
        
        guard let result = response.aiEstimate else {
            throw NutriError.api(statusCode: 404, message: "AI could not estimate nutrition for this food")
        }
        
        return result
    }

    // MARK: - LLM Chat

    func llmChat(model: String, messages: [LLMMessage], temperature: Double? = 0.7) async throws -> String {
        let request = LLMChatRequest(model: model, messages: messages, temperature: temperature)
        let response: LLMChatResponse = try await post("/llm/chat", body: request)
        guard let content = response.choices.first?.message.content else {
            throw NutriError.api(statusCode: 500, message: "Empty LLM response")
        }
        return content
    }

    // MARK: - HTTP Helpers

    private func get<T: Decodable>(_ path: String) async throws -> T {
        let url = URL(string: "\(apiBase)\(path)")!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        applyAuth(&request)
        let (data, response) = try await timedData(for: request, action: path)
        try checkStatus(response, data: data)
        return try decoder.decode(T.self, from: data)
    }

    private func post<T: Decodable, B: Encodable>(_ path: String, body: B) async throws -> T {
        let url = URL(string: "\(apiBase)\(path)")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try encoder.encode(body)
        applyAuth(&request)
        let (data, response) = try await timedData(for: request, action: path)
        try checkStatus(response, data: data)
        return try decoder.decode(T.self, from: data)
    }

    private func delete<T: Decodable>(_ path: String) async throws -> T {
        let url = URL(string: "\(apiBase)\(path)")!
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        request.timeoutInterval = 15
        applyAuth(&request)
        let (data, response) = try await timedData(for: request, action: path)
        try checkStatus(response, data: data)
        return try decoder.decode(T.self, from: data)
    }

    private func put<T: Decodable, B: Encodable>(_ path: String, body: B) async throws -> T {
        let url = URL(string: "\(apiBase)\(path)")!
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try encoder.encode(body)
        applyAuth(&request)
        let (data, response) = try await timedData(for: request, action: path)
        try checkStatus(response, data: data)
        return try decoder.decode(T.self, from: data)
    }

    private func uploadMultipart<T: Decodable>(_ path: String, imageData: Data, filename: String) async throws -> T {
        let url = URL(string: "\(apiBase)\(path)")!
        let boundary = UUID().uuidString
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        applyAuth(&request)

        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"image\"; filename=\"\(filename)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: image/jpeg\r\n\r\n".data(using: .utf8)!)
        body.append(imageData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        request.httpBody = body

        let (data, response) = try await timedData(for: request, action: path)
        try checkStatus(response, data: data)
        return try decoder.decode(T.self, from: data)
    }

    private func timedData(for request: URLRequest, action: String) async throws -> (Data, URLResponse) {
        let start = CFAbsoluteTimeGetCurrent()
        do {
            let (data, response) = try await session.data(for: request)
            let ms = Int((CFAbsoluteTimeGetCurrent() - start) * 1000)
            NetworkLogger.shared.log(provider: "backend", action: action,
                                      durationMs: ms, status: "ok",
                                      responseSizeBytes: data.count)
            return (data, response)
        } catch {
            let ms = Int((CFAbsoluteTimeGetCurrent() - start) * 1000)
            NetworkLogger.shared.log(provider: "backend", action: action,
                                      durationMs: ms, status: "error",
                                      errorMessage: error.localizedDescription)
            throw error
        }
    }

    private func applyAuth(_ request: inout URLRequest) {
        if let token = token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
    }

    private func checkStatus(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200...299).contains(http.statusCode) else {
            let apiError = try? decoder.decode(APIError.self, from: data)
            if http.statusCode == 401, token != nil {
                // The server no longer recognises our session. Drop it so the
                // next request runs signed-out instead of failing forever.
                token = nil
                throw NutriError.api(
                    statusCode: 401,
                    message: "Your session expired. Sign in again from Settings."
                )
            }
            throw NutriError.api(
                statusCode: http.statusCode,
                message: apiError?.error ?? "HTTP \(http.statusCode)"
            )
        }
    }
}

// MARK: - Error

enum NutriError: LocalizedError {
    case api(statusCode: Int, message: String)

    var errorDescription: String? {
        switch self {
        case .api(_, let message): return message
        }
    }
}

// MARK: - Helper

private struct EmptyBody: Encodable {}
