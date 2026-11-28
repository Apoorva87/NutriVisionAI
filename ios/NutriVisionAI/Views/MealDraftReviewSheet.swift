import SwiftUI

struct MealDraftReviewSheet: View {
    @EnvironmentObject private var draftStore: MealDraftStore
    @Environment(\.dismiss) private var dismiss

    @State private var errorMessage: String?
    @State private var showClearConfirmation = false
    @State private var showMissingNutritionConfirmation = false

    /// Included items that would be logged as 0 kcal.
    private var itemsMissingNutrition: Int {
        draftStore.includedItems.filter { !$0.nutritionAvailable }.count
    }

    /// nil in the store means "now"; the picker only writes when the user changes it.
    private var eatenAtBinding: Binding<Date> {
        Binding(
            get: { draftStore.eatenAt ?? Date() },
            set: { draftStore.eatenAt = $0 }
        )
    }

    private var errorAlertBinding: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Meal name
                    TextField("Meal name (optional)", text: $draftStore.mealName)
                        .padding(10)
                        .background(Color.white.opacity(0.04))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.cardBorder))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.horizontal)

                    // Meal time
                    DatePicker(
                        "Eaten at",
                        selection: eatenAtBinding,
                        in: ...Date(),
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .datePickerStyle(.compact)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .tint(Theme.accent)
                    .padding(.horizontal)

                    // Nutrition summary
                    NutritionSummaryBanner(
                        calories: draftStore.totalCalories,
                        protein: draftStore.totalProtein,
                        carbs: draftStore.totalCarbs,
                        fat: draftStore.totalFat
                    )

                    // Items list
                    VStack(spacing: 0) {
                        ForEach(draftStore.items) { item in
                            DraftItemRow(
                                item: draftStore.binding(for: item.id),
                                onRemove: { draftStore.removeItem(id: item.id) }
                            )

                            if item.id != draftStore.items.last?.id {
                                Divider().padding(.horizontal)
                            }
                        }
                    }
                    .themedCard()

                    // Save button
                    GradientButton(
                        title: "Save Meal",
                        icon: "checkmark.circle.fill",
                        isLoading: draftStore.isSaving,
                        isDisabled: draftStore.includedItems.isEmpty,
                        action: saveTapped
                    )
                    .padding(.horizontal)

                    // Add more button
                    Button {
                        dismiss()
                    } label: {
                        Label("Add More Items", systemImage: "plus.circle")
                            .font(.subheadline)
                            .foregroundStyle(Theme.accent)
                    }
                    .padding(.bottom, 16)
                }
                .padding(.top, 8)
            }
            .background(Theme.background)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .keyboardDoneButton()
            .navigationTitle("Review Meal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Theme.accent)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Clear All", role: .destructive) {
                        showClearConfirmation = true
                    }
                    .foregroundStyle(Theme.destructive)
                    .disabled(draftStore.isSaving)
                    .confirmationDialog(
                        "Clear all items from this meal?",
                        isPresented: $showClearConfirmation,
                        titleVisibility: .visible
                    ) {
                        Button("Clear All", role: .destructive) {
                            draftStore.clear()
                            dismiss()
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("This can't be undone.")
                    }
                }
            }
            .alert("Missing Nutrition Data", isPresented: $showMissingNutritionConfirmation) {
                Button("Go Back", role: .cancel) {}
                Button(FoodAnalysisService.shared.isCloudMode ? "Save Anyway" : "Save Without Them") { performSave() }
            } message: {
                let n = itemsMissingNutrition
                let outcome = FoodAnalysisService.shared.isCloudMode
                    ? "will count as 0 kcal"
                    : "will be left out of the saved meal"
                Text("\(n) item\(n == 1 ? " has" : "s have") no nutrition data and \(outcome). Expand an item to enter its nutrition.")
            }
            .alert("Couldn't Save Meal", isPresented: errorAlertBinding) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func saveTapped() {
        dismissActiveKeyboard()
        if itemsMissingNutrition > 0 {
            showMissingNutritionConfirmation = true
        } else {
            performSave()
        }
    }

    private func performSave() {
        Task {
            do {
                try await draftStore.saveMeal()
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                dismiss()
            } catch {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                errorMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - Draft Item Row

struct DraftItemRow: View {
    @Binding var item: MealDraftItem
    let onRemove: () -> Void

    @State private var isExpanded = false

    private var hasMacroOverrides: Bool {
        item.overrideCalories != nil || item.overrideProtein != nil
            || item.overrideCarbs != nil || item.overrideFat != nil
    }

    /// Where this item's numbers come from, when it isn't a plain database match.
    private var nutritionBadge: (text: String, icon: String, color: Color)? {
        if hasMacroOverrides { return ("Edited", "pencil", Theme.positive) }
        if !item.nutritionAvailable { return ("Not in database", "exclamationmark.triangle.fill", .orange) }
        if !item.dbMatch { return ("AI-estimated", "sparkles", Theme.accent) }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header — the whole row toggles the editor
            HStack(spacing: 12) {
                // Include/exclude toggle
                Button {
                    withAnimation { item.isIncluded.toggle() }
                } label: {
                    Image(systemName: item.isIncluded ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(item.isIncluded ? Theme.successStart : Theme.textMuted)
                        .font(.title3)
                        // Expand the hit area to ~44pt without changing the layout.
                        .contentShape(Rectangle().inset(by: -10))
                }
                .accessibilityLabel(item.isIncluded ? "Exclude \(item.displayName)" : "Include \(item.displayName)")

                // Provenance badge
                Image(systemName: item.provenance.systemImage)
                    .font(.caption)
                    .foregroundStyle(Theme.textMuted)
                    .accessibilityLabel("Source: \(item.provenance.rawValue)")

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.displayName)
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .foregroundStyle(item.isIncluded ? Theme.textPrimary : Theme.textMuted)
                    HStack(spacing: 6) {
                        Text("\(Int(item.grams))g")
                            .font(.caption)
                            .foregroundStyle(Theme.textMuted)
                        if let badge = nutritionBadge {
                            Label(badge.text, systemImage: badge.icon)
                                .font(.caption2)
                                .fontWeight(.medium)
                                .foregroundStyle(badge.color)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(badge.color.opacity(0.12))
                                .clipShape(Capsule())
                        }
                    }
                }

                Spacer()

                Text("\(Int(item.totalCalories)) cal")
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .foregroundStyle(item.isIncluded ? Theme.calorieValue : Theme.textMuted)

                // Expand/collapse
                Button {
                    withAnimation { isExpanded.toggle() }
                } label: {
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption)
                        .foregroundStyle(Theme.textMuted)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(isExpanded ? "Collapse \(item.displayName)" : "Edit \(item.displayName)")
            }
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation { isExpanded.toggle() }
            }

            if isExpanded && item.isIncluded {
                // Portion selector
                PortionSelector(
                    baseGrams: item.baseGrams,
                    selectedMultiplier: $item.gramsMultiplier,
                    overrideGrams: $item.overrideGrams
                )
                .padding(.leading, 36)

                if !item.nutritionAvailable {
                    Text("No nutrition data found. Enter it below, or this item counts as 0 kcal.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .padding(.leading, 36)
                }

                // Editable macros (writes the override* fields)
                MacroEditorRow(
                    calories: macroBinding(\.totalCalories, \.overrideCalories),
                    protein: macroBinding(\.totalProtein, \.overrideProtein),
                    carbs: macroBinding(\.totalCarbs, \.overrideCarbs),
                    fat: macroBinding(\.totalFat, \.overrideFat)
                )
                .padding(.leading, 36)

                // Remove button
                Button(role: .destructive) {
                    withAnimation { onRemove() }
                } label: {
                    Label("Remove", systemImage: "trash")
                        .font(.caption)
                        .foregroundStyle(Theme.destructive)
                        .frame(minHeight: 44)
                }
                .padding(.leading, 36)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
        .opacity(item.isIncluded ? 1.0 : 0.6)
    }

    /// Shows the effective total (to 0.1) and stores edits as an override. A user-entered
    /// value counts as available nutrition, so it is saved instead of being dropped as 0 kcal.
    private func macroBinding(
        _ total: KeyPath<MealDraftItem, Double>,
        _ override: WritableKeyPath<MealDraftItem, Double?>
    ) -> Binding<Double> {
        Binding(
            get: { (item[keyPath: total] * 10).rounded() / 10 },
            set: { newValue in
                let shown = (item[keyPath: total] * 10).rounded() / 10
                guard abs(newValue - shown) > 0.001 else { return }
                var updated = item
                updated[keyPath: override] = max(newValue, 0)
                updated.nutritionAvailable = true
                item = updated
            }
        )
    }
}
