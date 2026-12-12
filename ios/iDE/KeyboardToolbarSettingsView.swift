import SwiftUI

/// Lets users toggle, reorder, add, or reset Waze-style keyboard accessory
/// shortcuts for Editor and Terminal contexts.
struct KeyboardToolbarSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedContext: KeyboardAccessoryContext = .editor
    @State private var toolbarEnabled = IDESettings.keyboardToolbarEnabled
    @State private var keys: [KeyboardAccessoryKey] = IDESettings.accessoryKeys(for: .editor)

    @State private var showAddSheet = false
    @State private var customLabel = ""
    @State private var customInput = ""
    @State private var useCtrl = false
    @State private var useAlt = false
    @State private var useShift = false

    var body: some View {
        List {
            Section {
                Toggle("Show keyboard shortcut bar", isOn: $toolbarEnabled)
                    .tint(IDETheme.azure)
                    .foregroundStyle(IDETheme.primary)
                    .onChange(of: toolbarEnabled) { _, newValue in
                        IDESettings.keyboardToolbarEnabled = newValue
                    }
                    .listRowBackground(IDETheme.chassis)

                Picker("Context", selection: $selectedContext) {
                    Text("Editor").tag(KeyboardAccessoryContext.editor)
                    Text("Terminal").tag(KeyboardAccessoryContext.terminal)
                    Text("Web IDE").tag(KeyboardAccessoryContext.web)
                }
                .pickerStyle(.segmented)
                .onChange(of: selectedContext) { _, next in
                    keys = IDESettings.accessoryKeys(for: next)
                }
                .listRowBackground(IDETheme.canvas)
            }

            Section {
                ForEach(keys) { key in
                    HStack(spacing: 12) {
                        PocketIconTile(
                            systemImage: key.systemImage ?? "keyboard",
                            color: key.isModifier ? IDETheme.azure : IDETheme.secondary
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            Text(key.label)
                                .font(.system(size: IDETheme.codeSize, weight: .semibold, design: .monospaced))
                                .foregroundStyle(IDETheme.primary)
                            Text(describe(key.action))
                                .font(.caption)
                                .foregroundStyle(IDETheme.secondary)
                        }
                        Spacer()
                    }
                    .frame(minHeight: IDETheme.minimumHitTarget)
                    .listRowBackground(IDETheme.chassis)
                    .listRowSeparatorTint(IDETheme.border)
                }
                .onMove { from, to in
                    keys.move(fromOffsets: from, toOffset: to)
                    IDESettings.setAccessoryKeys(keys, for: selectedContext)
                }
                .onDelete { indexSet in
                    keys.remove(atOffsets: indexSet)
                    IDESettings.setAccessoryKeys(keys, for: selectedContext)
                }
            } header: {
                HStack {
                    Text("Shortcuts")
                    Spacer()
                    EditButton()
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(IDETheme.azure)
                }
            }

            Section {
                Button {
                    showAddSheet = true
                } label: {
                    Label("Add Custom Shortcut", systemImage: "plus.circle.fill")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(IDETheme.azure)
                        .frame(minHeight: IDETheme.minimumHitTarget)
                }
                .listRowBackground(IDETheme.chassis)

                Button(role: .destructive) {
                    IDESettings.resetAccessoryKeys(for: selectedContext)
                    keys = IDESettings.accessoryKeys(for: selectedContext)
                } label: {
                    Label("Reset to Defaults", systemImage: "arrow.counterclockwise")
                        .foregroundStyle(IDETheme.coral)
                        .frame(minHeight: IDETheme.minimumHitTarget)
                }
                .listRowBackground(IDETheme.chassis)
            }
        }
        .scrollContentBackground(.hidden)
        .background(IDETheme.canvas)
        .navigationTitle("Keyboard Toolbar")
        .navigationBarTitleDisplayMode(.inline)
        .pocketNavigationChrome()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Done") { dismiss() }
                    .frame(minHeight: IDETheme.minimumHitTarget)
            }
        }
        .sheet(isPresented: $showAddSheet) {
            NavigationStack {
                Form {
                    Section("Label & Action") {
                        TextField("Button label (e.g. ^C or ->)", text: $customLabel)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .listRowBackground(IDETheme.chassis)
                        TextField("Character or snippet", text: $customInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(size: IDETheme.codeSize, design: .monospaced))
                            .listRowBackground(IDETheme.chassis)
                    }
                    Section("Modifiers") {
                        Toggle("Ctrl", isOn: $useCtrl)
                            .tint(IDETheme.azure)
                            .listRowBackground(IDETheme.chassis)
                        Toggle("Option / Alt", isOn: $useAlt)
                            .tint(IDETheme.azure)
                            .listRowBackground(IDETheme.chassis)
                        Toggle("Shift", isOn: $useShift)
                            .tint(IDETheme.azure)
                            .listRowBackground(IDETheme.chassis)
                    }
                }
                .scrollContentBackground(.hidden)
                .background(IDETheme.canvas)
                .navigationTitle("Custom Shortcut")
                .navigationBarTitleDisplayMode(.inline)
                .pocketNavigationChrome()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showAddSheet = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add") {
                            addCustomShortcut()
                        }
                        .disabled(customInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
    }

    private func addCustomShortcut() {
        let trimmedInput = customInput
        guard !trimmedInput.isEmpty else { return }
        let label = customLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? trimmedInput : customLabel
        let action: KeyboardAccessoryAction
        if useCtrl || useAlt || useShift {
            action = .controlCombo(ctrl: useCtrl, alt: useAlt, shift: useShift, character: String(trimmedInput.prefix(1)))
        } else {
            action = .snippet(trimmedInput)
        }
        let newKey = KeyboardAccessoryKey(
            id: "custom-\(UUID().uuidString)",
            label: label,
            systemImage: nil,
            action: action
        )
        keys.append(newKey)
        IDESettings.setAccessoryKeys(keys, for: selectedContext)
        customLabel = ""
        customInput = ""
        useCtrl = false
        useAlt = false
        useShift = false
        showAddSheet = false
    }

    private func describe(_ action: KeyboardAccessoryAction) -> String {
        switch action {
        case .ctrl: return "Sticky Ctrl modifier"
        case .alt: return "Sticky Option / Alt modifier"
        case .shift: return "Sticky Shift modifier"
        case .meta: return "Sticky Command modifier (Web IDE)"
        case .copy: return "Copy (Web IDE)"
        case .paste: return "Paste (Web IDE)"
        case .cut: return "Cut (Web IDE)"
        case .commandCombo(let ctrl, let alt, let shift, let ch):
            let mods = ["⌘", ctrl ? "Ctrl" : nil, alt ? "Opt" : nil, shift ? "Shift" : nil].compactMap { $0 }.joined(separator: "+")
            return "\(mods)+\(ch) (Web IDE)"
        case .openPalette(let quickOpen): return quickOpen ? "Quick Open, native palette" : "Command Palette, native"
        case .esc: return "Escape (0x1B)"
        case .tab: return "Tab / Indent (Shift+Tab dedents)"
        case .enter: return "Return / Newline"
        case .up: return "Cursor Up"
        case .down: return "Cursor Down"
        case .left: return "Cursor Left"
        case .right: return "Cursor Right"
        case .snippet(let text): return "Insert \"\(text)\""
        case .controlCombo(let ctrl, let alt, let shift, let ch):
            let mods = [ctrl ? "Ctrl" : nil, alt ? "Opt" : nil, shift ? "Shift" : nil].compactMap { $0 }.joined(separator: "+")
            return mods.isEmpty ? ch : "\(mods)+\(ch)"
        case .undo: return "Undo"
        case .redo: return "Redo"
        case .dismissKeyboard: return "Dismiss keyboard"
        }
    }
}
