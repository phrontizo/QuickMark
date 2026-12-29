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

            Divider()

            HStack(alignment: .top, spacing: 32) {
                column(.markdown, appearance: $markdownAppearance, features: [
                    "Syntax-highlighted code",
                    "LaTeX math",
                    "Mermaid diagrams",
                    "Task lists & footnotes",
                    "Embedded draw.io diagrams",
                    "Local images",
                    "Linked .md navigation",
                ])
                column(.drawio, appearance: $drawioAppearance, features: [
                    "All diagram types",
                    "Auto-fit to window",
                    "Pinch-to-zoom",
                    "Multi-page diagrams",
                    "Opens in its own window",
                ])
                column(.structured, appearance: $structuredAppearance, features: [
                    "YAML / JSON / TOML / XML",
                    "Syntax highlighting",
                    "Line numbers",
                ])
            }
            .fixedSize(horizontal: false, vertical: true)
            .onChange(of: markdownAppearance) { _, newValue in
                AppearancePreference.markdown = newValue
            }
            .onChange(of: drawioAppearance) { _, newValue in
                AppearancePreference.drawio = newValue
                for window in NSApp.windows where window.contentViewController is DiagramViewController {
                    window.contentViewController?.view.appearance = newValue.nsAppearance
                }
            }
            .onChange(of: structuredAppearance) { _, newValue in
                AppearancePreference.structured = newValue
            }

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

    /// A kind of file: its switch, what the preview can do and the appearance setting.
    private func column(
        _ previewExtension: PreviewExtension, appearance: Binding<AppearancePreference>, features: [String]
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(previewExtension.name)
                    .font(.callout)
                    .fontWeight(.medium)
                    .accessibilityAddTraits(.isHeader)
                previewSwitch(previewExtension)
            }
            ForEach(features, id: \.self) { featureRow($0) }
            Spacer(minLength: 0)
            appearancePicker(previewExtension, selection: appearance)
        }
    }

    private func previewSwitch(_ previewExtension: PreviewExtension) -> some View {
        let status = statuses[previewExtension]
        let isOn = Binding(
            // Most likely on, so that it doesn't flip when macOS answers
            get: { status == nil || status == .enabled },
            set: { newValue in
                // Shown at once; the check afterwards corrects it if macOS disagrees
                statuses[previewExtension] = newValue ? .enabled : .disabled
                updateStatuses { previewExtension.setEnabled(newValue) }
            })
        return Toggle("\(previewExtension.name) preview", isOn: isOn)
            .toggleStyle(.switch)
            .controlSize(.small)
            .labelsHidden()
            .disabled(status == nil || status == .missing)
            .help(status == .missing ? "Not installed" : "Quick Look preview")
    }

    private func appearancePicker(
        _ previewExtension: PreviewExtension, selection: Binding<AppearancePreference>
    ) -> some View {
        // Hidden labels are still read out by VoiceOver
        Picker("\(previewExtension.name) appearance", selection: selection) {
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
                .accessibilityHidden(true)
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    /// Runs `action` and checks the extensions, one call after another. Only the newest
    /// result counts: an older one may be from before the latest switch.
    ///
    /// macOS registers the extensions of a new app around its first launch, so one that is
    /// missing gets ten seconds to appear before the window says so.
    private func updateStatuses(after action: @escaping @Sendable () -> Void = {}) {
        let previousCheck = statusCheck
        previousCheck?.cancel()
        statusCheck = Task {
            await previousCheck?.value
            await Task.detached(operation: action).value
            for retriesLeft in (0...10).reversed() {
                let result = await Task.detached {
                    Dictionary(uniqueKeysWithValues: PreviewExtension.allCases.map { ($0, $0.status()) })
                }.value
                if Task.isCancelled { return }
                if retriesLeft == 0 || !result.values.contains(.missing) {
                    statuses = result
                    return
                }
                let known = statuses
                statuses = result.filter { $0.value != .missing || known[$0.key] == .missing }
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
        }
    }
}
