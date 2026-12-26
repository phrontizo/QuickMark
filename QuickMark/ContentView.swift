import SwiftUI

struct ContentView: View {
    /// Empty until macOS has been asked.
    @State private var statuses: [PreviewExtension: PreviewExtension.Status] = [:]
    @State private var statusCheck: Task<Void, Never>?
    @State private var markdownAppearance = AppearancePreference.markdown
    @State private var drawioAppearance = AppearancePreference.drawio
    @State private var structuredAppearance = AppearancePreference.structured

    var body: some View {
        VStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 128, height: 128)

            Text("QuickMark")
                .font(.largeTitle)
                .fontWeight(.semibold)

            Text("QuickLook preview extensions for Markdown, draw.io, and structured data files, and a viewer for draw.io diagrams.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if statuses.isEmpty {
                ProgressView()
                    .controlSize(.small)
                    .padding(.top, 4)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(PreviewExtension.allCases) { extensionRow($0) }
                }
                .padding(.top, 4)

                if statuses.values.contains(.missing) {
                    Text("Move QuickMark to the Applications folder and open it again, or check the extension settings.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                } else {
                    Text("Select a file in Finder and press Space to preview it. Switch a preview off to use another app\u{2019}s.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Text("You can quit this app \u{2014} the extensions will continue to work.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if statuses.values.contains(where: { $0 != .enabled }) {
                    Button("Open Extension Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.ExtensionsPreferences") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            }

            Divider()

            HStack(alignment: .top, spacing: 32) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Markdown")
                        .font(.callout)
                        .fontWeight(.medium)
                    featureRow("Syntax-highlighted code")
                    featureRow("LaTeX math")
                    featureRow("Mermaid diagrams")
                    featureRow("Task lists & footnotes")
                    featureRow("Embedded draw.io diagrams")
                    featureRow("Local images")
                    featureRow("Linked .md navigation")
                    appearancePicker(selection: $markdownAppearance)
                        .onChange(of: markdownAppearance) { _, newValue in
                            AppearancePreference.markdown = newValue
                        }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Draw.io")
                        .font(.callout)
                        .fontWeight(.medium)
                    featureRow("All diagram types")
                    featureRow("Auto-fit to window")
                    featureRow("Pinch-to-zoom")
                    featureRow("Multi-page diagrams")
                    featureRow("Opens in its own window")
                    Spacer()
                    appearancePicker(selection: $drawioAppearance)
                        .onChange(of: drawioAppearance) { _, newValue in
                            AppearancePreference.drawio = newValue
                            for window in NSApp.windows where window.contentViewController is DiagramViewController {
                                window.contentViewController?.view.appearance = newValue.nsAppearance
                            }
                        }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Structured Data")
                        .font(.callout)
                        .fontWeight(.medium)
                    featureRow("YAML / JSON / TOML / XML")
                    featureRow("Syntax highlighting")
                    featureRow("Line numbers")
                    Spacer()
                    appearancePicker(selection: $structuredAppearance)
                        .onChange(of: structuredAppearance) { _, newValue in
                            AppearancePreference.structured = newValue
                        }
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            Text("MIT Licence \u{00B7} \u{00A9} 2026 Phrontizo Limited")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(32)
        .frame(width: 600)
        .onAppear { updateStatuses() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            updateStatuses()
        }
    }

    private func extensionRow(_ previewExtension: PreviewExtension) -> some View {
        let status = statuses[previewExtension] ?? .missing
        let isOn = Binding(
            get: { status == .enabled },
            set: { newValue in
                // Shown at once; the check afterwards corrects it if macOS disagrees
                statuses[previewExtension] = newValue ? .enabled : .disabled
                updateStatuses { previewExtension.setEnabled(newValue) }
            })
        return Toggle(isOn: isOn) {
            Text(status == .missing ? "\(previewExtension.name) (not installed)" : previewExtension.name)
                .font(.callout)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .disabled(status == .missing)
    }

    private func appearancePicker(selection: Binding<AppearancePreference>) -> some View {
        Picker("Appearance", selection: selection) {
            ForEach(AppearancePreference.allCases, id: \.self) { pref in
                Text(pref.displayName).tag(pref)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .padding(.top, 4)
    }

    private func featureRow(_ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    /// Runs `action` and checks the extensions, one call after another. Only the newest
    /// result counts: an older one may be from before the latest switch.
    private func updateStatuses(after action: @escaping @Sendable () -> Void = {}) {
        let previousCheck = statusCheck
        previousCheck?.cancel()
        statusCheck = Task {
            await previousCheck?.value
            let result = await Task.detached {
                action()
                return Dictionary(uniqueKeysWithValues: PreviewExtension.allCases.map { ($0, $0.status()) })
            }.value
            if !Task.isCancelled { statuses = result }
        }
    }
}
