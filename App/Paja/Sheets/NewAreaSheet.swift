import PajaCore
import SwiftUI

/// Uusi alue: nimi, tunnus (2–5 merkkiä, ehdotetaan nimestä), ikoni ja väri.
struct NewAreaSheet: View {
    static let symbols = ["square.grid.2x2", "pawprint", "hammer", "film", "music.note", "book", "house",
                          "briefcase", "leaf", "paintbrush", "camera", "gamecontroller"]
    static let colors = ["#5e6ad2", "#8b5cf6", "#ec4899", "#ef4444", "#f59e0b", "#4cb782", "#3b82f6", "#6b7280"]

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var key = ""
    @State private var keyEdited = false
    @State private var icon = "square.grid.2x2"
    @State private var color = "#5e6ad2"
    @State private var isSaving = false
    @FocusState private var nameFocused: Bool

    private var canCreate: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (2...5).contains(key.count) && !isSaving
    }

    var body: some View {
        SheetScaffold(title: "Uusi alue", actionTitle: "Luo alue", canSubmit: canCreate, submit: create) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.color(hex: color) ?? .secondary)
                    .frame(width: 22)
                TextField("Alueen nimi", text: $name)
                    .textFieldStyle(.plain)
                    .font(Mak8rBrand.sans(17, weight: .semibold))
                    .focused($nameFocused)
                    .onSubmit { if canCreate { create() } }
            }
            Form {
                TextField("Tunnus", text: Binding(get: { key }, set: {
                    key = NewAreaSheet.sanitize($0); keyEdited = true
                }), prompt: Text("esim. SISU"))
                LabeledContent("Ikoni") {
                    HStack(spacing: 4) {
                        ForEach(NewAreaSheet.symbols, id: \.self) { symbol in
                            SwatchButton(isOn: icon == symbol) { icon = symbol } label: {
                                Image(systemName: symbol).font(.system(size: 12))
                            }
                            .help(symbol)
                        }
                    }
                }
                LabeledContent("Väri") {
                    HStack(spacing: 4) {
                        ForEach(NewAreaSheet.colors, id: \.self) { hex in
                            SwatchButton(isOn: color == hex) { color = hex } label: {
                                Circle().fill(Theme.color(hex: hex) ?? .gray).frame(width: 12, height: 12)
                            }
                        }
                    }
                }
            }
            .formStyle(.columns)
        }
        .defaultFocus($nameFocused, true)
        // Sheetin ikkuna ei ole vielä avain-ikkuna onAppearissa: fokus asetetaan sen jälkeen.
        .task {
            try? await Task.sleep(for: .milliseconds(80))
            nameFocused = true
        }
        .onChange(of: name) { _, value in
            if !keyEdited { key = NewAreaSheet.suggestedKey(value) }
        }
    }

    /// Nimestä tunnus: kirjaimet ja numerot isoina, enintään neljä merkkiä, alkaa kirjaimella.
    static func suggestedKey(_ name: String) -> String {
        String(sanitize(name).drop { !$0.isLetter }.prefix(4))
    }

    static func sanitize(_ text: String) -> String {
        String(text.uppercased().filter { ($0.isLetter && $0.isASCII) || $0.isNumber }.prefix(5))
    }

    private func create() {
        guard canCreate else { return }
        isSaving = true
        Task {
            let created = await model.createArea(name: name, key: key, color: color, icon: icon)
            isSaving = false
            if let created {
                dismiss()
                model.expandedAreas.insert(created.id)
                model.selection = .areaProjects(created.id)
            }
        }
    }
}

/// Pieni valintapainike (ikoni tai väri), valittu reunustettuna.
private struct SwatchButton<Label: View>: View {
    var isOn: Bool
    var action: () -> Void
    @ViewBuilder var label: Label

    var body: some View {
        Button(action: action) {
            label
                .frame(width: 24, height: 24)
                .background(isOn ? Theme.selectedPillBackground : .clear,
                            in: RoundedRectangle(cornerRadius: Mak8rBrand.Radius.sm, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Mak8rBrand.Radius.sm, style: .continuous)
                    .strokeBorder(isOn ? Theme.accent : .clear, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
