import PajaCore
import SwiftUI

/// Uusi projekti: nimi, alue, tila, appetite ja valinnainen target. Brief alkaa pohjasta.
struct NewProjectSheet: View {
    var areaId: String?

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var selectedArea = ""
    @State private var status: ProjectStatus = .shaping
    @State private var appetite = ""
    @State private var hasTarget = false
    @State private var target = Date()
    @State private var isSaving = false
    @FocusState private var nameFocused: Bool

    private var canCreate: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !selectedArea.isEmpty && !isSaving
    }

    var body: some View {
        SheetScaffold(title: "New Project", actionTitle: "Create Project", canSubmit: canCreate, submit: create) {
            if model.areas.isEmpty {
                Text("First create an area with the plus button in the sidebar.")
                    .font(Theme.rowFont)
                    .foregroundStyle(.secondary)
            } else {
                TextField("Project name", text: $name)
                    .textFieldStyle(.plain)
                    .font(Mak8rBrand.sans(17, weight: .semibold))
                    .focused($nameFocused)
                    .onSubmit { if canCreate { create() } }
                Form {
                    Picker("Area", selection: $selectedArea) {
                        ForEach(model.areas) { area in
                            Label(area.name, systemImage: Theme.areaSymbol(area.icon)).tag(area.id)
                        }
                    }
                    Picker("Status", selection: $status) {
                        ForEach(ProjectStatus.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    TextField("Appetite", text: $appetite, prompt: Text("e.g. 2 weeks"))
                    Toggle("Target", isOn: $hasTarget)
                    if hasTarget {
                        DatePicker("Date", selection: $target, displayedComponents: .date)
                    }
                }
                .formStyle(.columns)
            }
        }
        .defaultFocus($nameFocused, true)
        // Sheetin ikkuna ei ole vielä avain-ikkuna onAppearissa: fokus asetetaan sen jälkeen.
        .task {
            try? await Task.sleep(for: .milliseconds(80))
            nameFocused = true
        }
        .onAppear {
            selectedArea = areaId ?? model.selection.areaId ?? model.areas.first?.id ?? ""
        }
    }

    private func create() {
        guard canCreate else { return }
        isSaving = true
        let trimmed = appetite.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetDay: String? = hasTarget ? {
            let c = Calendar.current.dateComponents([.year, .month, .day], from: target)
            return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        }() : nil
        Task {
            let created = await model.createProject(areaId: selectedArea, name: name, status: status,
                                                    appetite: trimmed.isEmpty ? nil : trimmed, targetDate: targetDay)
            isSaving = false
            if let created {
                dismiss()
                model.open(.project(created.id), backTitle: model.selectionTitle)
            }
        }
    }
}
