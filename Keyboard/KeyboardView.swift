import SwiftUI

struct KeyboardView: View {
    @ObservedObject var model: KeyboardModel

    private var rows: [[String]] {
        model.symbols
            ? [chars("1234567890"), chars("-/:;()€&@\""), chars(".,?!'#+")]
            : [chars("qwertyuiop"), chars("asdfghjkl"), chars("zxcvbnm")]
    }
    private func chars(_ s: String) -> [String] { s.map { String($0) } }

    var body: some View {
        VStack(spacing: 8) {
            topBar
            if model.picking != nil { languageGrid } else { keys }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
    }

    private var topBar: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                languageButton(model.source, .source)
                Button { model.swap() } label: { Image(systemName: "arrow.left.arrow.right") }
                    .accessibilityLabel("Swap languages")
                languageButton(model.target, .target)
                Spacer(minLength: 4)
                if model.undoState != nil {
                    Button { model.undo() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                        .buttonStyle(.bordered)
                } else {
                    Button("Translate") { model.translateAndReplace() }
                        .buttonStyle(.borderedProminent)
                }
            }
            .font(.subheadline.weight(.semibold))
            .controlSize(.small)
            HStack {
                Text(model.preview.isEmpty ? model.info : model.preview)
                    .foregroundStyle(model.isError ? Color.red : Color.primary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.layoutDirection,
                                 model.target.isRTL && !model.preview.isEmpty ? .rightToLeft : .leftToRight)
                if !model.preview.isEmpty {
                    Text(model.info).font(.caption2).foregroundStyle(.secondary)
                }
            }
            .font(.footnote)
            .frame(height: 32)
        }
        .padding(.horizontal, 6)
    }

    private func languageButton(_ lang: Lang, _ side: KeyboardModel.Picking) -> some View {
        Button(lang.name) { model.picking = model.picking == side ? nil : side }
            .lineLimit(1)
    }

    private var languageGrid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110))], spacing: 8) {
                ForEach(model.languages) { lang in
                    Button { model.pick(lang) } label: {
                        Text(lang.name).lineLimit(1).minimumScaleFactor(0.6)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(Color(.systemBackground), in: .rect(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var keys: some View {
        VStack(spacing: 8) {
            row(rows[0])
            row(rows[1]).padding(.horizontal, model.symbols ? 0 : 18)
            HStack(spacing: 5) {
                key(icon: model.shift ? "shift.fill" : "shift", label: "Shift", width: 44) { model.shift.toggle() }
                row(rows[2])
                key(icon: "delete.left", label: "Delete", width: 44) { model.delete() }
                    .buttonRepeatBehavior(.enabled)
            }
            HStack(spacing: 5) {
                key(text: model.symbols ? "ABC" : "123", width: 52) { model.symbols.toggle() }
                if model.showsGlobe {
                    key(icon: "globe", label: "Next keyboard", width: 44) { model.nextKeyboard() }
                }
                key(text: "space") { model.space() }
                key(icon: "return", label: "Return", width: 72) { model.newline() }
            }
        }
    }

    private func row(_ letters: [String]) -> some View {
        HStack(spacing: 5) {
            ForEach(letters, id: \.self) { c in
                key(text: model.shift && !model.symbols ? c.uppercased() : c) { model.type(c) }
            }
        }
    }

    private func key(text: String? = nil, icon: String? = nil, label: String? = nil,
                     width: CGFloat? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if let icon { Image(systemName: icon) } else { Text(text ?? "") }
            }
            .font((text?.count ?? 0) > 1 ? .callout : .title3)
        }
        .buttonStyle(KeyStyle(width: width))
        .accessibilityLabel(label ?? text ?? "")
    }
}

private struct KeyStyle: ButtonStyle {
    let width: CGFloat?

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: width ?? .infinity, minHeight: 42, maxHeight: 42)
            .background(configuration.isPressed ? Color(.systemGray3) : Color(.systemBackground),
                        in: .rect(cornerRadius: 7))
            .contentShape(Rectangle())
    }
}
