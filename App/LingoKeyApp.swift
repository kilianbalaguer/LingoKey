import SwiftUI
import Translation

@main
struct LingoKeyApp: App {
    var body: some Scene { WindowGroup { SetupView() } }
}

struct SetupView: View {
    @State private var languages: [Lang] = [Lang(id: "en"), Lang(id: "ar")]
    @State private var source = "en"
    @State private var target = "ar"
    @State private var status = "Checking…"
    @State private var config: TranslationSession.Configuration?
    @State private var input = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("1. Download languages") {
                    Picker("From", selection: $source) {
                        ForEach(languages) { Text($0.name).tag($0.id) }
                    }
                    Picker("To", selection: $target) {
                        ForEach(languages) { Text($0.name).tag($0.id) }
                    }
                    LabeledContent("Status", value: status)
                    Button("Download for offline use") { download() }
                        .disabled(source == target)
                }
                Section("2. Turn on the keyboard") {
                    Text("Settings › General › Keyboard › Keyboards › Add New Keyboard › LingoKey")
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                }
                Section("3. Try it here") {
                    TextField("Switch to LingoKey and type", text: $input, axis: .vertical)
                        .lineLimit(4...8)
                }
            }
            .navigationTitle("LingoKey")
        }
        .task { languages = await Lang.supported() }
        .task(id: source + ">" + target) { await refresh() }
        .translationTask(config) { session in
            do {
                try await session.prepareTranslation()
                await refresh()
            } catch {
                status = error.localizedDescription
            }
        }
    }

    private func download() {
        let s = Locale.Language(identifier: source), t = Locale.Language(identifier: target)
        if config?.source == s && config?.target == t {
            config?.invalidate()
        } else {
            config = .init(source: s, target: t)
        }
    }

    private func refresh() async {
        guard source != target else { status = "Pick two languages"; return }
        let result = await LanguageAvailability().status(
            from: Locale.Language(identifier: source), to: Locale.Language(identifier: target))
        switch result {
        case .installed: status = "Ready offline"
        case .supported: status = "Not downloaded"
        case .unsupported: status = "Pair not supported"
        @unknown default: status = "Unknown"
        }
    }
}
