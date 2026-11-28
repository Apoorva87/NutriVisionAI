import SwiftUI

// MARK: - Provider Sheet Wrapper

private struct ProviderSheet: Identifiable {
    let id: String  // "openai", "google", "anthropic"
}

private enum ModelTestStatus: Equatable {
    case pending
    case testing
    case passed
    case failed(String)
    case rateLimited
}

// MARK: - Cloud Provider Sheet

private struct CloudProviderSheet: View {
    let provider: String
    /// Called after the config is saved; the parent commits the provider switch here.
    var onSave: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @State private var apiKey: String = ""
    @State private var hasStoredKey = false
    @State private var showRemoveKeyConfirm = false
    @State private var selectedModel: String = ""
    @State private var baseURL: String = ""
    @State private var isTesting = false
    @State private var modelTestResults: [(model: String, status: ModelTestStatus)] = []
    @State private var isSaving = false

    private var providerTitle: String {
        switch provider {
        case "openai": return "OpenAI"
        case "google": return "Google AI"
        case "anthropic": return "Anthropic"
        case "openrouter": return "OpenRouter"
        default: return provider.capitalized
        }
    }

    private var models: [String] {
        switch provider {
        case "openai": return ["gpt-4o", "gpt-4o-mini", "gpt-4-turbo"]
        case "google": return [
            "gemini-3.1-pro-preview",
            "gemini-3.1-flash-lite-preview",
            "gemini-3-pro-preview",
            "gemini-3-flash-preview",
            "gemini-2.5-pro",
            "gemini-2.5-flash",
            "gemini-2.5-flash-lite",
            "gemini-2.0-flash",
            "gemini-2.0-flash-lite",
        ]
        case "anthropic": return ["claude-sonnet-4-20250514", "claude-3-5-haiku-20241022"]
        case "openrouter": return [
            "openrouter/free",
            "qwen/qwen3.6-plus:free",
            "nvidia/nemotron-nano-12b-v2-vl:free",
            "google/gemma-3-27b-it:free",
            "google/gemma-3-4b-it:free",
            "nvidia/nemotron-3-super-120b-a12b:free",
            "google/gemini-2.5-flash-preview",
            "openai/gpt-4o-mini",
        ]
        default: return []
        }
    }

    private var isComingSoon: Bool {
        provider == "anthropic"
    }

    private var apiKeyURL: URL? {
        switch provider {
        case "openai": return URL(string: "https://platform.openai.com/api-keys")
        case "google": return URL(string: "https://aistudio.google.com/apikey")
        case "anthropic": return URL(string: "https://console.anthropic.com/settings/keys")
        case "openrouter": return URL(string: "https://openrouter.ai/settings/keys")
        default: return nil
        }
    }

    private var usageURL: URL? {
        switch provider {
        case "openai": return URL(string: "https://platform.openai.com/usage")
        case "google": return URL(string: "https://aistudio.google.com/usage")
        case "anthropic": return URL(string: "https://console.anthropic.com/settings/usage")
        case "openrouter": return URL(string: "https://openrouter.ai/settings/credits")
        default: return nil
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if isComingSoon {
                    Section {
                        HStack(spacing: 10) {
                            Image(systemName: "info.circle.fill")
                                .foregroundStyle(Theme.accent)
                            Text("Coming soon \u{2014} requires backend support")
                                .font(.subheadline)
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .listRowBackground(Theme.accent.opacity(0.08))
                    }
                }

                Section {
                    SecureField("API Key", text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .foregroundStyle(Theme.textPrimary)

                    if hasStoredKey {
                        Button(role: .destructive) {
                            showRemoveKeyConfirm = true
                        } label: {
                            Label("Remove saved key", systemImage: "trash")
                                .foregroundStyle(Theme.destructive)
                        }
                    }

                    if let url = apiKeyURL {
                        Link(destination: url) {
                            HStack(spacing: 8) {
                                Image(systemName: "key.fill")
                                    .foregroundStyle(Theme.accent)
                                Text("Get your \(providerTitle) API key")
                                    .foregroundStyle(Theme.accent)
                                Spacer()
                                Image(systemName: "arrow.up.right.square")
                                    .font(.caption)
                                    .foregroundStyle(Theme.textMuted)
                            }
                        }
                    }

                    if let url = usageURL {
                        Link(destination: url) {
                            HStack(spacing: 8) {
                                Image(systemName: "chart.bar.fill")
                                    .foregroundStyle(Theme.textSecondary)
                                Text("View API usage & quotas")
                                    .foregroundStyle(Theme.textSecondary)
                                Spacer()
                                Image(systemName: "arrow.up.right.square")
                                    .font(.caption)
                                    .foregroundStyle(Theme.textMuted)
                            }
                        }
                    }
                } header: {
                    Text("Authentication")
                        .foregroundStyle(Theme.textMuted)
                } footer: {
                    Text("Opens \(providerTitle) in Safari. Sign in, copy your API key, then paste it above.")
                        .foregroundStyle(Theme.textMuted)
                }
                .listRowBackground(Theme.cardSurface)

                Section {
                    Picker("Model", selection: $selectedModel) {
                        ForEach(models, id: \.self) { model in
                            Text(model).tag(model)
                        }
                    }
                    .foregroundStyle(Theme.textPrimary)
                    .tint(Theme.textSecondary)

                    if provider == "google" {
                        let info = Self.geminiModelInfo(selectedModel)
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Image(systemName: "bolt.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.green)
                                Text("Free tier")
                                    .font(.caption)
                                    .fontWeight(.medium)
                                    .foregroundStyle(.green)
                                Spacer()
                                Text(info.tier)
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(info.tierColor.opacity(0.15))
                                    .foregroundStyle(info.tierColor)
                                    .clipShape(Capsule())
                            }
                            Text(info.limits)
                                .font(.caption2)
                                .foregroundStyle(Theme.textMuted)
                        }
                        .listRowBackground(Theme.cardSurface)
                    }
                } header: {
                    Text("Model")
                        .foregroundStyle(Theme.textMuted)
                }
                .listRowBackground(Theme.cardSurface)

                if provider == "openai" {
                    Section {
                        TextField("https://api.openai.com/v1", text: $baseURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .foregroundStyle(Theme.textPrimary)
                    } header: {
                        Text("Base URL (optional)")
                            .foregroundStyle(Theme.textMuted)
                    } footer: {
                        Text("Override for OpenAI-compatible APIs. Leave empty to use api.openai.com.")
                            .foregroundStyle(Theme.textMuted)
                    }
                    .listRowBackground(Theme.cardSurface)
                }

                Section {
                    GradientButton(title: "Save", isLoading: isSaving, isDisabled: apiKey.isEmpty || isComingSoon) {
                        saveProviderConfig()
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)

                    Button {
                        testAllModels()
                    } label: {
                        HStack {
                            Text("Test All Models")
                                .foregroundStyle(Theme.textPrimary)
                            Spacer()
                            if isTesting {
                                ProgressView().tint(Theme.accent)
                            }
                        }
                    }
                    .disabled(apiKey.isEmpty || isTesting || isComingSoon)
                    .listRowBackground(Theme.cardSurface)

                    ForEach(modelTestResults, id: \.model) { result in
                        HStack(spacing: 8) {
                            switch result.status {
                            case .pending:
                                Image(systemName: "circle")
                                    .foregroundStyle(Theme.textMuted)
                            case .testing:
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(Theme.accent)
                            case .passed:
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(Theme.successStart)
                            case .failed:
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(Theme.destructive)
                            case .rateLimited:
                                Image(systemName: "clock.badge.exclamationmark")
                                    .foregroundStyle(.orange)
                            }
                            Text(result.model)
                                .font(.caption)
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                            Spacer()
                            switch result.status {
                            case .failed(let reason):
                                Text(reason)
                                    .font(.caption2)
                                    .foregroundStyle(Theme.textMuted)
                                    .lineLimit(1)
                            case .rateLimited:
                                Text("rate limited")
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                            default:
                                EmptyView()
                            }
                        }
                        .listRowBackground(Theme.cardSurface)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(providerTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Theme.accent)
                }
            }
            .confirmationDialog("Remove the saved \(providerTitle) API key?", isPresented: $showRemoveKeyConfirm, titleVisibility: .visible) {
                Button("Remove Key", role: .destructive) {
                    try? KeychainHelper.delete(key: "\(provider)_api_key")
                    apiKey = ""
                    hasStoredKey = false
                }
                Button("Cancel", role: .cancel) {}
            }
            .onAppear {
                apiKey = KeychainHelper.read(key: "\(provider)_api_key") ?? ""
                hasStoredKey = !apiKey.isEmpty
                baseURL = UserDefaults.standard.string(forKey: "\(provider)_base_url") ?? ""
                selectedModel = UserDefaults.standard.string(forKey: "\(provider)_model") ?? models.first ?? ""
            }
        }
    }

    private func saveProviderConfig() {
        isSaving = true
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedKey.isEmpty {
            try? KeychainHelper.save(key: "\(provider)_api_key", value: trimmedKey)
        }
        UserDefaults.standard.set(selectedModel, forKey: "\(provider)_model")
        let trimmedBaseURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedBaseURL.isEmpty {
            // Clearing the field restores the provider's default endpoint.
            UserDefaults.standard.removeObject(forKey: "\(provider)_base_url")
        } else {
            UserDefaults.standard.set(trimmedBaseURL, forKey: "\(provider)_base_url")
        }
        isSaving = false
        onSave()
        dismiss()
    }

    private func testAllModels() {
        isTesting = true
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            modelTestResults = [("No API key", .failed("enter a key first"))]
            isTesting = false
            return
        }

        // Initialize all models as pending
        modelTestResults = models.map { ($0, ModelTestStatus.pending) }

        Task {
            for (index, model) in models.enumerated() {
                // Mark as testing
                await MainActor.run {
                    modelTestResults[index].status = .testing
                }

                // Rate-limit: 500ms between requests to avoid 429s
                if index > 0 {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                }

                let status = await testSingleModel(provider: provider, apiKey: trimmedKey, model: model)
                await MainActor.run {
                    modelTestResults[index].status = status
                }
            }
            await MainActor.run {
                isTesting = false
            }
        }
    }

    private func testSingleModel(provider: String, apiKey: String, model: String) async -> ModelTestStatus {
        do {
            var request: URLRequest
            switch provider {
            case "google":
                let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model)?key=\(apiKey)")!
                request = URLRequest(url: url)
            case "openai":
                // Test against the base URL being edited, so OpenAI-compatible endpoints work.
                var base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
                if base.isEmpty { base = FoodAnalysisService.defaultOpenAIBaseURL }
                while base.hasSuffix("/") { base.removeLast() }
                guard let url = URL(string: "\(base)/models/\(model)") else { return .failed("bad base URL") }
                request = URLRequest(url: url)
                request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            case "openrouter":
                // For openrouter, test with a minimal chat completion
                let base = UserDefaults.standard.string(forKey: "openrouter_base_url") ?? "https://openrouter.ai/api/v1"
                let url = URL(string: "\(base)/chat/completions")!
                request = URLRequest(url: url)
                request.httpMethod = "POST"
                request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.setValue("NutriVisionAI", forHTTPHeaderField: "X-Title")
                request.httpBody = try? JSONSerialization.data(withJSONObject: [
                    "model": model,
                    "messages": [["role": "user", "content": "OK"]],
                    "max_tokens": 1
                ])
                request.timeoutInterval = 15
            default:
                let url = URL(string: "\(APIClient.shared.baseURL)/api/v1/settings")!
                request = URLRequest(url: url)
            }
            request.timeoutInterval = 10

            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .failed("no response")
            }
            if (200...299).contains(http.statusCode) {
                return .passed
            } else if http.statusCode == 429 {
                return .rateLimited
            } else {
                let body = String(data: data, encoding: .utf8) ?? ""
                // Extract short reason
                if body.contains("not found") || body.contains("NOT_FOUND") { return .failed("not found") }
                if body.contains("PERMISSION_DENIED") || body.contains("API_KEY_INVALID") { return .failed("bad key") }
                return .failed("HTTP \(http.statusCode)")
            }
        } catch {
            return .failed("timeout")
        }
    }

    private static func geminiModelInfo(_ model: String) -> (tier: String, tierColor: Color, limits: String) {
        switch model {
        case "gemini-3.1-pro-preview":
            return ("Pro", .purple, "5 RPM · 25 RPD · 1M TPM — newest, most capable")
        case "gemini-3.1-flash-lite-preview":
            return ("Lite", .green, "30 RPM · 1,500 RPD · 1M TPM — fast & lightweight")
        case "gemini-3-pro-preview":
            return ("Pro", .purple, "5 RPM · 25 RPD · 1M TPM — strong vision & reasoning")
        case "gemini-3-flash-preview":
            return ("Flash", .cyan, "15 RPM · 500 RPD · 1M TPM — fast next-gen")
        case "gemini-2.5-pro":
            return ("Pro", .purple, "5 RPM · 25 RPD · 1M TPM — best 2.5 quality")
        case "gemini-2.5-flash":
            return ("Flash", .cyan, "15 RPM · 500 RPD · 1M TPM — great balance (default)")
        case "gemini-2.5-flash-lite":
            return ("Lite", .green, "30 RPM · 1,500 RPD · 1M TPM — cheapest 2.5")
        case "gemini-2.0-flash":
            return ("Flash", .cyan, "15 RPM · 1,500 RPD · 1M TPM — reliable previous gen")
        case "gemini-2.0-flash-lite":
            return ("Lite", .green, "30 RPM · 1,500 RPD · 1M TPM — lightest & fastest")
        default:
            return ("Free", .green, "Rate-limited free tier")
        }
    }
}

// MARK: - Settings View

struct SettingsView: View {
    @ObservedObject private var analysisService = FoodAnalysisService.shared
    @State private var settings: SettingsResponse?
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var showSuccessToast = false

    // Editable fields
    @State private var calorieGoal: String = ""
    @State private var proteinGoal: String = ""
    @State private var carbsGoal: String = ""
    @State private var fatGoal: String = ""
    // Seeded from the live provider so Save never silently switches providers.
    @State private var modelProvider: String = SettingsView.providerKey(for: FoodAnalysisService.shared.currentProvider)
    @State private var lmstudioBaseUrl: String = ""
    @State private var lmstudioVisionModel: String = ""
    @State private var lmstudioPortionModel: String = ""
    @State private var portionStyle: String = "quick"

    // Auth state
    @State private var currentUser: UserInfo?

    @State private var showLoginSheet = false

    // Server URL
    @State private var serverURL: String = ""
    @State private var showServerURLSheet = false

    // Timezone
    @State private var useAutoTimezone = !AppTimeZone.isManual
    @State private var selectedTimezone: String = AppTimeZone.current.identifier

    // Multi-provider
    @State private var selectedLLMProvider: String = SettingsView.providerKey(for: FoodAnalysisService.shared.currentProvider)
    @State private var showProviderSheet: ProviderSheet? = nil
    @State private var logCount: Int = 0
    @State private var showLogoutConfirm = false

    private var initials: String {
        guard let name = currentUser?.name else { return "?" }
        let parts = name.split(separator: " ")
        if parts.count >= 2 {
            return "\(parts[0].prefix(1))\(parts[1].prefix(1))".uppercased()
        } else if let first = parts.first {
            return String(first.prefix(1)).uppercased()
        }
        return "?"
    }

    var body: some View {
        NavigationStack {
            Form {
                // Account Section (server mode only — cloud mode has no backend account)
                if !analysisService.isCloudMode {
                Section {
                    if let user = currentUser, !(user.isSystem ?? true) {
                        HStack(spacing: 12) {
                            Circle()
                                .fill(Theme.accentGradient)
                                .frame(width: 36, height: 36)
                                .overlay(
                                    Text(initials)
                                        .font(.caption)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(.white)
                                )
                            VStack(alignment: .leading, spacing: 4) {
                                Text(user.name)
                                    .font(.body)
                                    .foregroundStyle(Theme.textPrimary)
                                Text(user.email)
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            Spacer()
                            // Borderless so only the button (not the whole row) is tappable.
                            Button("Log out") {
                                showLogoutConfirm = true
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(Theme.destructive)
                        }
                    } else {
                        Button {
                            showLoginSheet = true
                        } label: {
                            HStack {
                                Image(systemName: "person.circle")
                                    .foregroundStyle(Theme.accent)
                                Text("Sign In")
                                    .foregroundStyle(Theme.textPrimary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(Theme.textMuted)
                            }
                        }
                    }
                } header: {
                    Text("Account")
                        .foregroundStyle(Theme.textMuted)
                } footer: {
                    Text("Sign in to sync your data across devices")
                        .foregroundStyle(Theme.textMuted)
                }
                .listRowBackground(Theme.cardSurface)
                }

                // Nutrition Goals Section
                Section {
                    HStack {
                        Text("Daily Calories")
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        TextField("2000", text: $calorieGoal)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 80)
                            .foregroundStyle(Theme.textPrimary)
                        Text("kcal")
                            .foregroundStyle(Theme.textSecondary)
                    }

                    HStack {
                        Text("Protein")
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        TextField("150", text: $proteinGoal)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 60)
                            .foregroundStyle(Theme.textPrimary)
                        Text("g")
                            .foregroundStyle(Theme.textSecondary)
                    }

                    HStack {
                        Text("Carbs")
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        TextField("200", text: $carbsGoal)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 60)
                            .foregroundStyle(Theme.textPrimary)
                        Text("g")
                            .foregroundStyle(Theme.textSecondary)
                    }

                    HStack {
                        Text("Fat")
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        TextField("65", text: $fatGoal)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 60)
                            .foregroundStyle(Theme.textPrimary)
                        Text("g")
                            .foregroundStyle(Theme.textSecondary)
                    }
                } header: {
                    Text("Nutrition Goals")
                        .foregroundStyle(Theme.textMuted)
                }
                .listRowBackground(Theme.cardSurface)

                // AI Provider (used for both image analysis and meal planning)
                Section {
                    providerCard(
                        icon: "desktopcomputer",
                        iconGradient: [Color(red: 34/255, green: 197/255, blue: 94/255), Color(red: 22/255, green: 163/255, blue: 74/255)],
                        title: "Local Server",
                        subtitle: "LM Studio / Ollama",
                        isActive: selectedLLMProvider == "lmstudio"
                    ) {
                        commitProvider("lmstudio")
                    }

                    if selectedLLMProvider == "lmstudio" && !analysisService.isCloudMode {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Base URL")
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                            TextField("http://localhost:1234", text: $lmstudioBaseUrl)
                                .textFieldStyle(.roundedBorder)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .foregroundStyle(Theme.textPrimary)
                        }
                        .listRowBackground(Theme.cardSurface)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Vision Model")
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                            TextField("qwen/qwen3-vl-8b", text: $lmstudioVisionModel)
                                .textFieldStyle(.roundedBorder)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .foregroundStyle(Theme.textPrimary)
                        }
                        .listRowBackground(Theme.cardSurface)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Portion Model")
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                            TextField("qwen/qwen3-vl-8b", text: $lmstudioPortionModel)
                                .textFieldStyle(.roundedBorder)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .foregroundStyle(Theme.textPrimary)
                        }
                        .listRowBackground(Theme.cardSurface)
                    }

                    providerCard(
                        icon: "brain",
                        iconGradient: [Color(red: 16/255, green: 163/255, blue: 127/255), Color(red: 52/255, green: 211/255, blue: 153/255)],
                        title: "OpenAI",
                        subtitle: "GPT-4o, GPT-4o mini",
                        isActive: selectedLLMProvider == "openai"
                    ) {
                        selectCloudProvider("openai")
                    }

                    providerCard(
                        icon: "sparkles",
                        iconGradient: [Color(red: 59/255, green: 130/255, blue: 246/255), Color(red: 37/255, green: 99/255, blue: 235/255)],
                        title: "Google AI",
                        subtitle: "Gemini 2.5 / 3.x (free)",
                        isActive: selectedLLMProvider == "google"
                    ) {
                        selectCloudProvider("google")
                    }

                    providerCard(
                        icon: "arrow.triangle.branch",
                        iconGradient: [Color(red: 139/255, green: 92/255, blue: 246/255), Color(red: 168/255, green: 85/255, blue: 247/255)],
                        title: "OpenRouter",
                        subtitle: "Free models \u{00b7} Gemma, Nemotron, Qwen",
                        isActive: selectedLLMProvider == "openrouter"
                    ) {
                        selectCloudProvider("openrouter")
                    }

                    providerCard(
                        icon: "bubble.left.and.text.bubble.right",
                        iconGradient: [Color(red: 217/255, green: 119/255, blue: 6/255), Color(red: 245/255, green: 158/255, blue: 11/255)],
                        title: "Anthropic",
                        subtitle: "Claude Sonnet / Haiku",
                        isActive: false,
                        comingSoon: true
                    ) {}

                    Picker("Portion Style", selection: $portionStyle) {
                        Text("Quick").tag("quick")
                        Text("Detailed").tag("detailed")
                    }
                    .foregroundStyle(Theme.textPrimary)
                    .tint(Theme.textSecondary)
                    .listRowBackground(Theme.cardSurface)
                } header: {
                    Text("AI Provider")
                        .foregroundStyle(Theme.textMuted)
                } footer: {
                    Text("Used for food photo analysis, meal planning, and AI food lookup")
                        .foregroundStyle(Theme.textMuted)
                }

                // Server Configuration Section (server mode only)
                if !analysisService.isCloudMode {
                Section {
                    Button {
                        serverURL = APIClient.shared.baseURL
                        showServerURLSheet = true
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Server URL")
                                    .foregroundStyle(Theme.textPrimary)
                                Text(APIClient.shared.baseURL)
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(Theme.textMuted)
                        }
                    }
                } header: {
                    Text("Connection")
                        .foregroundStyle(Theme.textMuted)
                }
                .listRowBackground(Theme.cardSurface)
                }

                // Region / Timezone
                Section {
                    Toggle("Use Device Timezone", isOn: $useAutoTimezone)
                        .foregroundStyle(Theme.textPrimary)
                        .tint(Theme.accent)
                        .onChange(of: useAutoTimezone) { _, isAuto in
                            if isAuto {
                                AppTimeZone.set(nil)
                                selectedTimezone = TimeZone.current.identifier
                            } else {
                                AppTimeZone.set(selectedTimezone)
                            }
                        }

                    if !useAutoTimezone {
                        Picker("Timezone", selection: $selectedTimezone) {
                            ForEach(Self.commonTimezones, id: \.self) { tzId in
                                Text(Self.timezoneLabel(tzId))
                                    .tag(tzId)
                            }
                        }
                        .foregroundStyle(Theme.textPrimary)
                        .tint(Theme.textSecondary)
                        .onChange(of: selectedTimezone) { _, newTz in
                            AppTimeZone.set(newTz)
                        }
                    }

                    HStack {
                        Text("Current")
                            .foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Text(Self.timezoneLabel(AppTimeZone.current.identifier))
                            .foregroundStyle(Theme.textMuted)
                            .font(.caption)
                    }
                } header: {
                    Text("Region")
                        .foregroundStyle(Theme.textMuted)
                } footer: {
                    Text("Controls which day meals are grouped under. Change this if you travel or the device timezone is wrong.")
                        .foregroundStyle(Theme.textMuted)
                }
                .listRowBackground(Theme.cardSurface)

                // Save Button
                Section {
                    GradientButton(title: "Save Settings", isLoading: isSaving) {
                        saveSettings()
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }

                // Store Prices (iBuyGrocery) integration
                Section {
                    NavigationLink {
                        IBuyGrocerySettingsView()
                    } label: {
                        HStack {
                            Image(systemName: "cart.fill")
                                .foregroundStyle(Theme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Store Prices")
                                    .foregroundStyle(Theme.textPrimary)
                                HStack(spacing: 6) {
                                    Text(IBuyGroceryClient.shared.baseURL)
                                        .font(.caption2)
                                        .foregroundStyle(Theme.textMuted)
                                        .lineLimit(1)
                                    if IBuyGroceryClient.shared.isRemote {
                                        Text(IBuyGroceryClient.shared.apiToken == nil ? "no key" : "authenticated")
                                            .font(.caption2)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background((IBuyGroceryClient.shared.apiToken == nil ? Color.orange : Color.green).opacity(0.15))
                                            .foregroundStyle(IBuyGroceryClient.shared.apiToken == nil ? Color.orange : Color.green)
                                            .clipShape(Capsule())
                                    }
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(Theme.textMuted)
                        }
                    }
                } header: {
                    Text("Grocery Integrations")
                        .foregroundStyle(Theme.textMuted)
                } footer: {
                    Text("Connect to an iBuyGrocery backend — locally for dev, or your hosted VPS — to fetch live prices from Target, Walmart, Safeway, Sprouts, Amazon Whole Foods, and more.")
                        .foregroundStyle(Theme.textMuted)
                }
                .listRowBackground(Theme.cardSurface)

                // Diagnostics
                Section {
                    NavigationLink {
                        NetworkLogsView()
                    } label: {
                        HStack {
                            Image(systemName: "doc.text.magnifyingglass")
                                .foregroundStyle(Theme.accent)
                            Text("Network Logs")
                                .foregroundStyle(Theme.textPrimary)
                            Spacer()
                            Text("\(logCount) entries")
                                .font(.caption)
                                .foregroundStyle(Theme.textMuted)
                        }
                    }
                } header: {
                    Text("Diagnostics")
                        .foregroundStyle(Theme.textMuted)
                }
                .listRowBackground(Theme.cardSurface)

                // App Info
                Section {
                    HStack {
                        Text("Version")
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        Text("1.0.0")
                            .foregroundStyle(Theme.textSecondary)
                    }
                } header: {
                    Text("About")
                        .foregroundStyle(Theme.textMuted)
                }
                .listRowBackground(Theme.cardSurface)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .toolbarBackground(Theme.background, for: .navigationBar)
            .navigationTitle("Settings")
            .refreshable {
                await loadSettings()
            }
            .task {
                await loadSettings()
                await loadCurrentUser()
                logCount = NetworkLogger.shared.entryCount()
            }
            .onChange(of: analysisService.isCloudMode) { _, isCloud in
                // Switching to Local Server reveals the account row; fetch who's signed in.
                if !isCloud { Task { await loadCurrentUser() } }
            }
            .confirmationDialog("Log out of \(currentUser?.name ?? "your account")?", isPresented: $showLogoutConfirm, titleVisibility: .visible) {
                Button("Log out", role: .destructive) { logout() }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Error", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
            .overlay {
                if showSuccessToast {
                    VStack {
                        Spacer()
                        Text("Settings saved")
                            .font(.subheadline)
                            .foregroundStyle(Theme.textPrimary)
                            .padding()
                            .background(Theme.cardSurface)
                            .clipShape(Capsule())
                            .overlay(
                                Capsule()
                                    .stroke(Theme.accent.opacity(0.3), lineWidth: 1)
                            )
                            .padding(.bottom, 32)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .sheet(isPresented: $showLoginSheet) {
                LoginSheet(onLogin: {
                    Task { await loadCurrentUser() }
                })
            }
            .sheet(isPresented: $showServerURLSheet) {
                ServerURLSheet(serverURL: $serverURL, onSave: {
                    APIClient.shared.baseURL = serverURL
                    Task {
                        await loadSettings()
                        await loadCurrentUser()
                    }
                })
            }
            .sheet(item: $showProviderSheet) { sheet in
                CloudProviderSheet(provider: sheet.id, onSave: { commitProvider(sheet.id) })
            }
        }
    }

    // MARK: - Provider Card

    @ViewBuilder
    private func providerCard(icon: String, iconGradient: [Color], title: String, subtitle: String, isActive: Bool, comingSoon: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .frame(width: 32, height: 32)
                    .background(LinearGradient(colors: iconGradient, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .foregroundStyle(.white)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Theme.textPrimary)
                    Text(subtitle).font(.caption).foregroundStyle(Theme.textMuted)
                }
                Spacer()
                if comingSoon {
                    Text("Coming soon").font(.caption2).foregroundStyle(Theme.textMuted)
                } else if isActive {
                    Image(systemName: "checkmark").foregroundStyle(Theme.accent)
                } else {
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.textMuted)
                }
            }
            .opacity(comingSoon ? 0.5 : 1)
        }
        .disabled(comingSoon)
        .listRowBackground(isActive ? Theme.accent.opacity(0.06) : Theme.cardSurface)
        .accessibilityLabel("\(title), \(subtitle), \(comingSoon ? "coming soon" : (isActive ? "active" : "inactive"))")
        .accessibilityHint(comingSoon ? "" : "Double tap to select this provider")
    }

    // MARK: - Provider selection

    /// Settings string for a provider type (inverse of `FoodAnalysisService.syncFromSettings`).
    private static func providerKey(for type: AnalysisProviderType) -> String {
        switch type {
        case .openai: return "openai"
        case .gemini: return "google"
        case .openrouter: return "openrouter"
        case .backend: return "lmstudio"
        case .appleFoundation: return "apple"  // no settings string; syncFromSettings ignores it
        }
    }

    /// Opens the provider's config sheet. Switches immediately only if a key is already
    /// saved; otherwise the switch happens when the sheet is saved (Cancel keeps the old provider).
    private func selectCloudProvider(_ id: String) {
        if !(KeychainHelper.read(key: "\(id)_api_key") ?? "").isEmpty {
            commitProvider(id)
        }
        showProviderSheet = ProviderSheet(id: id)
    }

    private func commitProvider(_ id: String) {
        selectedLLMProvider = id
        modelProvider = id
        analysisService.syncFromSettings(id)
    }

    /// Mirrors the backend's LM Studio models locally so server-mode text chat
    /// (`FoodAnalysisService.lmStudioChatModel`) sends a real model name.
    private func persistLMStudioModels(removeEmpty: Bool) {
        let ud = UserDefaults.standard
        for (value, key) in [(lmstudioVisionModel, "lmstudio_vision_model"), (lmstudioPortionModel, "lmstudio_portion_model")] {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                ud.set(trimmed, forKey: key)
            } else if removeEmpty {
                ud.removeObject(forKey: key)
            }
        }
    }

    // MARK: - Data Loading

    private func loadSettings() async {
        isLoading = true

        // In cloud mode, load from local storage — no backend needed
        if FoodAnalysisService.shared.isCloudMode {
            loadLocalSettings()
            isLoading = false
            return
        }

        do {
            let response = try await APIClient.shared.getSettings()
            settings = response

            // Populate editable fields
            calorieGoal = String(response.calorieGoal)
            proteinGoal = String(response.proteinG)
            carbsGoal = String(response.carbsG)
            fatGoal = String(response.fatG)
            modelProvider = response.modelProvider ?? Self.providerKey(for: analysisService.currentProvider)
            selectedLLMProvider = modelProvider
            analysisService.syncFromSettings(modelProvider)
            lmstudioBaseUrl = response.lmstudioBaseUrl ?? "http://localhost:1234"
            lmstudioVisionModel = response.lmstudioVisionModel ?? ""
            lmstudioPortionModel = response.lmstudioPortionModel ?? ""
            portionStyle = response.portionEstimationStyle ?? "quick"
            persistLMStudioModels(removeEmpty: true)
        } catch let error where error.isCancellationError {
            // Normal SwiftUI task lifecycle (CancellationError or URLError.cancelled) — ignore silently
        } catch {
            // Backend unreachable — fall back to local settings
            loadLocalSettings()
        }
        isLoading = false
    }

    private func loadLocalSettings() {
        let ud = UserDefaults.standard
        let cal = ud.integer(forKey: "local_calorie_goal")
        let pro = ud.integer(forKey: "local_protein_goal")
        let carb = ud.integer(forKey: "local_carbs_goal")
        let fat = ud.integer(forKey: "local_fat_goal")
        calorieGoal = String(cal > 0 ? cal : 2200)
        proteinGoal = String(pro > 0 ? pro : 150)
        carbsGoal = String(carb > 0 ? carb : 200)
        fatGoal = String(fat > 0 ? fat : 65)
        // Reflect the live provider; otherwise Save would sync the "google" default.
        let current = Self.providerKey(for: analysisService.currentProvider)
        modelProvider = current
        selectedLLMProvider = current
    }

    private func loadCurrentUser() async {
        guard !FoodAnalysisService.shared.isCloudMode else {
            currentUser = nil
            return
        }
        do {
            let user = try await APIClient.shared.me()
            currentUser = user
        } catch {
            currentUser = nil
        }
    }

    private func saveSettings() {
        isSaving = true

        let payload = SettingsPayload(
            currentUserName: settings?.currentUserName,
            calorieGoal: Int(calorieGoal) ?? 2000,
            proteinG: Int(proteinGoal) ?? 150,
            carbsG: Int(carbsGoal) ?? 200,
            fatG: Int(fatGoal) ?? 65,
            modelProvider: modelProvider,
            portionEstimationStyle: portionStyle,
            lmstudioBaseUrl: lmstudioBaseUrl.isEmpty ? nil : lmstudioBaseUrl,
            lmstudioVisionModel: lmstudioVisionModel.isEmpty ? nil : lmstudioVisionModel,
            lmstudioPortionModel: lmstudioPortionModel.isEmpty ? nil : lmstudioPortionModel
        )

        // Always persist goals locally for cloud mode
        UserDefaults.standard.set(Int(calorieGoal) ?? 2200, forKey: "local_calorie_goal")
        UserDefaults.standard.set(Int(proteinGoal) ?? 150, forKey: "local_protein_goal")
        UserDefaults.standard.set(Int(carbsGoal) ?? 200, forKey: "local_carbs_goal")
        UserDefaults.standard.set(Int(fatGoal) ?? 65, forKey: "local_fat_goal")

        FoodAnalysisService.shared.syncFromSettings(modelProvider)

        // In cloud mode, just save locally and show success
        if FoodAnalysisService.shared.isCloudMode {
            isSaving = false
            withAnimation { showSuccessToast = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                withAnimation { showSuccessToast = false }
            }
            return
        }

        persistLMStudioModels(removeEmpty: false)

        Task {
            do {
                _ = try await APIClient.shared.updateSettings(payload)
                await MainActor.run {
                    isSaving = false
                    withAnimation {
                        showSuccessToast = true
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        withAnimation {
                            showSuccessToast = false
                        }
                    }
                }
            } catch {
                await MainActor.run {
                    isSaving = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func logout() {
        Task {
            do {
                try await APIClient.shared.logout()
                await loadCurrentUser()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Timezone helpers

    private static let commonTimezones: [String] = {
        // Group by region, sorted. Include all IANA zones iOS knows about.
        TimeZone.knownTimeZoneIdentifiers.sorted()
    }()

    private static func timezoneLabel(_ identifier: String) -> String {
        guard let tz = TimeZone(identifier: identifier) else { return identifier }
        let seconds = tz.secondsFromGMT()
        let h = abs(seconds) / 3600
        let m = (abs(seconds) % 3600) / 60
        let sign = seconds >= 0 ? "+" : "-"
        let offset = String(format: "UTC%@%d:%02d", sign, h, m)
        // Use the last path component for display (e.g., "America/New_York" → "New York")
        let city = identifier.components(separatedBy: "/").last?.replacingOccurrences(of: "_", with: " ") ?? identifier
        return "\(city) (\(offset))"
    }
}

// MARK: - Login Sheet

struct LoginSheet: View {
    let onLogin: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var email = ""
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                        .textContentType(.name)
                        .autocorrectionDisabled()
                        .foregroundStyle(Theme.textPrimary)

                    TextField("Email", text: $email)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .foregroundStyle(Theme.textPrimary)
                } footer: {
                    Text("Enter your name and email to sign in or create an account")
                        .foregroundStyle(Theme.textMuted)
                }
                .listRowBackground(Theme.cardSurface)

                if let error = errorMessage {
                    Section {
                        Text(error)
                            .foregroundStyle(Theme.destructive)
                    }
                    .listRowBackground(Theme.cardSurface)
                }

                Section {
                    GradientButton(title: "Sign In", isLoading: isLoading, isDisabled: name.isEmpty || email.isEmpty) {
                        login()
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Sign In")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Theme.accent)
                }
            }
        }
    }

    private func login() {
        isLoading = true
        errorMessage = nil

        Task {
            do {
                _ = try await APIClient.shared.login(name: name, email: email)
                await MainActor.run {
                    isLoading = false
                    onLogin()
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    isLoading = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}

// MARK: - Server URL Sheet

struct ServerURLSheet: View {
    @Binding var serverURL: String
    let onSave: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var testResult: String?
    @State private var isTesting = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("http://localhost:8000", text: $serverURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .foregroundStyle(Theme.textPrimary)
                } header: {
                    Text("Server URL")
                        .foregroundStyle(Theme.textMuted)
                } footer: {
                    Text("Enter the URL of your NutriVision backend server")
                        .foregroundStyle(Theme.textMuted)
                }
                .listRowBackground(Theme.cardSurface)

                Section {
                    Button {
                        testConnection()
                    } label: {
                        HStack {
                            Text("Test Connection")
                                .foregroundStyle(Theme.textPrimary)
                            Spacer()
                            if isTesting {
                                ProgressView().tint(Theme.accent)
                            }
                        }
                    }
                    .disabled(serverURL.isEmpty || isTesting)
                    .listRowBackground(Theme.cardSurface)

                    if let result = testResult {
                        HStack {
                            Image(systemName: result.contains("Success") ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(result.contains("Success") ? Theme.successStart : Theme.destructive)
                            Text(result)
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .listRowBackground(Theme.cardSurface)
                    }
                }

                Section {
                    Text("For simulator: http://localhost:8000")
                        .foregroundStyle(Theme.textSecondary)
                    Text("For device: http://YOUR_MAC_IP:8000")
                        .foregroundStyle(Theme.textSecondary)
                }
                .font(.caption)
                .listRowBackground(Theme.cardSurface)

                Section {
                    GradientButton(title: "Save", isDisabled: serverURL.isEmpty) {
                        onSave()
                        dismiss()
                    }
                }
                .listRowBackground(Color.clear)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Server URL")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Theme.accent)
                }
            }
        }
    }

    private func testConnection() {
        isTesting = true
        testResult = nil

        guard let url = URL(string: "\(serverURL)/api/v1/dashboard") else {
            testResult = "Invalid URL"
            isTesting = false
            return
        }

        Task {
            do {
                var request = URLRequest(url: url)
                request.timeoutInterval = 5
                let (_, response) = try await URLSession.shared.data(for: request)

                if let httpResponse = response as? HTTPURLResponse,
                   (200...299).contains(httpResponse.statusCode) {
                    await MainActor.run {
                        testResult = "Success \u{2014} Connected!"
                        isTesting = false
                    }
                } else {
                    await MainActor.run {
                        testResult = "Server responded with error"
                        isTesting = false
                    }
                }
            } catch {
                await MainActor.run {
                    testResult = "Failed: \(error.localizedDescription)"
                    isTesting = false
                }
            }
        }
    }
}

#Preview {
    SettingsView()
}
