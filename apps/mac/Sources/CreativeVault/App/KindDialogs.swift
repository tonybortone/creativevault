import CreativeVaultCore
import SwiftUI

/// Copy prompt on a prompt with variables: one field per variable, prefilled with what was
/// typed last time for this save, else its default. Copy fills the text; empty fields keep
/// their braces.
struct FillVariablesDialog: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem
    @ViewState private var variables: [PromptVariable] = []
    @ViewState private var values: [String: String] = [:]
    @FocusState private var focus: String?

    var body: some View {
        DialogCard(width: 440) {
            Text("Fill in the variables")
                .textStyle(.headline).foregroundStyle(Theme.textPrimary).padding(.bottom, 16)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(variables, id: \.key) { variable in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(variable.name).textStyle(.caption).foregroundStyle(Theme.textSecondary)
                            CVTextField(placeholder: "Type a value", text: binding(variable.key), focused: focus == variable.key)
                                .focused($focus, equals: variable.key)
                                .onSubmit(copy)
                                .accessibilityLabel("Variable \(variable.name)")
                        }
                    }
                }
            }
            .frame(maxHeight: 360)
            .fixedSize(horizontal: false, vertical: true)
            Text("Empty fields keep their braces.")
                .textStyle(.caption).foregroundStyle(Theme.textTertiary)
                .padding(.top, 12)
                .padding(.bottom, 20)
            HStack(spacing: 12) {
                Spacer()
                Button("Cancel") { withCVAnimation { model.dialog = nil } }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
                    .keyboardShortcut(.cancelAction)
                Button("Copy", action: copy)
                    .buttonStyle(PillButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .onAppear {
            let text = model.store?.readSaveText(item) ?? ""
            variables = model.variables(of: item, text: text)
            values = model.startingValues(item, variables: variables)
            focus = variables.first?.key
        }
    }

    private func binding(_ key: String) -> Binding<String> {
        Binding(get: { values[key] ?? "" }, set: { values[key] = $0 })
    }

    private func copy() {
        withCVAnimation { model.dialog = nil }
        model.copyFilledPrompt(item, values: values)
    }
}

/// Tool › Other… in the inspector.
struct OtherToolDialog: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem
    @ViewState private var name = ""
    @FocusState private var focus: Bool

    var body: some View {
        DialogCard(width: 400) {
            Text("Which tool is this prompt for?")
                .textStyle(.headline).foregroundStyle(Theme.textPrimary).padding(.bottom, 16)
            CVTextField(placeholder: "Tool name", text: $name, focused: focus)
                .focused($focus)
                .onSubmit(submit)
                .padding(.bottom, 20)
            HStack(spacing: 12) {
                Spacer()
                Button("Cancel") { withCVAnimation { model.dialog = nil } }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: submit)
                    .buttonStyle(PillButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear {
            name = item.save.prompt?.tool == PromptTool.other.rawValue ? item.save.prompt?.toolName ?? "" : ""
            focus = true
        }
    }

    private func submit() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        withCVAnimation { model.dialog = nil }
        model.setPromptTool(item, tool: .other, name: trimmed)
    }
}

/// Done on a prompt that changed meanwhile, in another app or on another Mac.
struct EditConflictDialog: View {
    @Environment(AppModel.self) private var model
    let item: SavedItem
    let text: String
    let save: Save

    var body: some View {
        DialogCard(width: 440) {
            Text("This prompt changed while you were editing it")
                .textStyle(.headline).foregroundStyle(Theme.textPrimary).padding(.bottom, 12)
            Text("It was changed in another app or on another Mac. Click Keep mine to save yours, or Use the other one.")
                .textStyle(.labelRegular).foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 20)
            HStack(spacing: 12) {
                Spacer()
                // Esc only closes the dialog: the editor and its text stay as they are.
                Button("Use the other one") {
                    withCVAnimation { model.dialog = nil }
                    model.editingPromptID = nil
                    model.reload()
                }
                .buttonStyle(PillButtonStyle(kind: .secondary))
                Button("Keep mine") {
                    withCVAnimation { model.dialog = nil }
                    model.keepMine(item, text: text, save: save)
                }
                .buttonStyle(PillButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
            }
        }
    }
}
