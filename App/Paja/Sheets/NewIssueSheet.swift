import PajaCore
import SwiftUI

/// Uusi issue: otsikko, kuvaus, alue, tila, prioriteetti ja projekti. Oletukset avausnäkymästä.
struct NewIssueSheet: View {
    var context: NewIssueContext

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var description = ""
    @State private var areaId = ""
    @State private var status: IssueStatus = .todo
    @State private var priority: Priority = .none
    @State private var projectId: String?
    @State private var projects: [Project] = []
    @State private var isSaving = false
    @FocusState private var titleFocused: Bool

    private var canCreate: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !areaId.isEmpty && !isSaving
    }

    var body: some View {
        SheetScaffold(title: context.parentId == nil ? "New Issue" : "New Sub-issue",
                      actionTitle: "Create Issue", canSubmit: canCreate, submit: create) {
            if model.areas.isEmpty {
                Text("First create an area with the plus button in the sidebar.")
                    .font(Theme.rowFont)
                    .foregroundStyle(.secondary)
            } else {
                TextField("Title", text: $title)
                    .textFieldStyle(.plain)
                    .font(Mak8rBrand.sans(17, weight: .semibold))
                    .focused($titleFocused)
                    .onSubmit { if canCreate { create() } }
                TextField("Description (Markdown)", text: $description, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(Theme.rowFont)
                    .lineLimit(4...12)
                HStack(spacing: 8) {
                    Picker("Area", selection: $areaId) {
                        ForEach(model.areas) { area in
                            Label(area.name, systemImage: Theme.areaSymbol(area.icon)).tag(area.id)
                        }
                    }
                    .disabled(context.parentId != nil)
                    Picker("Status", selection: $status) {
                        ForEach(IssueStatus.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Picker("Priority", selection: $priority) {
                        ForEach(Priority.displayOrder, id: \.self) { Text($0.title).tag($0) }
                    }
                    Picker("Project", selection: $projectId) {
                        Text("No project").tag(String?.none)
                        ForEach(projects) { Text($0.name).tag(Optional($0.id)) }
                    }
                }
                .labelsHidden()
                .fixedSize()
                .controlSize(.small)
            }
        }
        .defaultFocus($titleFocused, true)
        // Sheetin ikkuna ei ole vielä avain-ikkuna onAppearissa: fokus asetetaan sen jälkeen.
        .task {
            try? await Task.sleep(for: .milliseconds(80))
            titleFocused = true
        }
        .onAppear {
            areaId = context.areaId ?? model.areas.first?.id ?? ""
            status = context.status
            projectId = context.projectId
        }
        .task(id: areaId) {
            guard !areaId.isEmpty else { return }
            let id = areaId
            if case .success(let value) = await model.store.loadInBackground({ try $0.projects(areaId: id) }) {
                projects = value
                if let projectId, !value.contains(where: { $0.id == projectId }) { self.projectId = nil }
            }
        }
    }

    private func create() {
        guard canCreate else { return }
        isSaving = true
        Task {
            let created = await model.createIssue(areaId: areaId, title: title, description: description,
                                                  status: status, priority: priority, projectId: projectId,
                                                  parentId: context.parentId)
            isSaving = false
            if let created {
                model.listSelection = created.id
                dismiss()
            }
        }
    }
}

/// Sheetien yhteinen runko: otsikko, sisältö, virhe ja painikkeet (Esc peruu, ⌘↩ / Enter luo).
struct SheetScaffold<Content: View>: View {
    var title: String
    var actionTitle: String
    var canSubmit: Bool
    var submit: () -> Void
    @ViewBuilder var content: Content

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(Theme.smallFont.weight(.medium))
                .foregroundStyle(.secondary)
            content
            if let error = model.actionError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
                    .font(Theme.smallFont)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(actionTitle, action: submit)
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.primary)
                    .disabled(!canSubmit)
            }
            .controlSize(.regular)
        }
        .padding(20)
        .frame(width: 560)
        .onAppear { model.actionError = nil }
    }
}
