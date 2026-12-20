import UIKit
import XCTest

final class MockProxy: NSObject, UITextDocumentProxy {
    var text = ""
    var documentContextBeforeInput: String? { text }
    var documentContextAfterInput: String? { nil }
    var selectedText: String? { nil }
    var documentInputMode: UITextInputMode? { nil }
    let documentIdentifier = UUID()
    var hasText: Bool { !text.isEmpty }
    func adjustTextPosition(byCharacterOffset offset: Int) {}
    func setMarkedText(_ markedText: String, selectedRange: NSRange) {}
    func unmarkText() {}
    func insertText(_ new: String) { text += new }
    func deleteBackward() { if !text.isEmpty { text.removeLast() } }
}

@MainActor
final class KeyboardTests: XCTestCase {
    private func typed(_ input: String, language: String = "en") -> (TypingEngine, MockProxy) {
        UserDefaults.standard.removeObject(forKey: "ignoredWords")
        let proxy = MockProxy()
        let engine = TypingEngine { proxy }
        engine.speller.setLanguage(language)
        for c in input {
            if c == " " { engine.space() } else { engine.type(String(c)) }
        }
        return (engine, proxy)
    }

    func testEnglish() {
        for (input, expected) in [
            ("teh ", "The "), ("hello. how ", "Hello. How "), ("i dont know ", "I don't know "),
            ("i am goimg home ", "I am going home "), ("thwn we eat, ok ", "Then we eat, ok "),
            ("tomorow ", "Tomorrow "), ("i miss you ", "I miss you "), ("are you coming tonight? ", "Are you coming tonight? "),
        ] { XCTAssertEqual(typed(input).1.text, expected) }
    }

    func testFrench() {
        for (input, expected) in [("tres bien ", "Très bien "), ("je suis la ", "Je suis la ")] {
            XCTAssertEqual(typed(input, language: "fr").1.text, expected)
        }
    }

    func testDoubleSpaceAndRevert() {
        XCTAssertEqual(typed("hello  ").1.text, "Hello. ")
        let (engine, proxy) = typed("teh ")
        engine.delete()
        XCTAssertEqual(proxy.text, "Teh")
        engine.space()
        XCTAssertEqual(proxy.text, "Teh ", "a rejected correction must not come back")
    }

    func testSuggestionSpacing() {
        let (engine, proxy) = typed("hel")
        engine.choose("Hello")
        engine.type(",")
        XCTAssertEqual(proxy.text, "Hello,")
    }

    func testSplitKeepsText() {
        let text = " Hi there. How are you?\nFine 3.5 ok "
        XCTAssertEqual(Translator.split(text).map { $0.sentence + $0.separator }.joined(), text)
        XCTAssertEqual(Translator.split(text).map(\.sentence).filter { !$0.isEmpty }.count, 3)
    }

    func testTypingSpeed() {
        let start = Date()
        let input = String(repeating: "this is a fairly long message ", count: 10)
        _ = typed(input)
        let ms = Date().timeIntervalSince(start) * 1000 / Double(input.count)
        print("PERF \(ms) ms per key")
        XCTAssertLessThan(ms, 8)
    }

    func testRender() throws {
        for dark in [false, true] {
            let width: CGFloat = 393
            let root = UIView(frame: CGRect(x: 0, y: 0, width: width, height: 294))
            root.backgroundColor = dark ? UIColor(white: 0.17, alpha: 1) : UIColor(red: 0.84, green: 0.85, blue: 0.87, alpha: 1)
            let bar = TopBar(frame: CGRect(x: 0, y: 0, width: width, height: 78))
            bar.setLanguages(Lang(id: dark ? "fr" : "en"), Lang(id: "ar"))
            bar.setPreview("أفتقدك، هل ستأتي الليلة؟", rtl: true)
            bar.setSuggestions(.init(word: "tonigt", correction: "tonight", suggestions: ["tonigt", "tonight", "tonights"]))
            let keys = KeysView(frame: CGRect(x: 0, y: 78, width: width, height: 216))
            keys.layout = KeyLayout.letters(for: dark ? "fr" : "en")
            keys.spaceTitle = dark ? "French" : "English"
            keys.shift = dark ? .on : .off
            root.addSubview(bar)
            root.addSubview(keys)
            let window = UIWindow(frame: root.frame)
            root.overrideUserInterfaceStyle = dark ? .dark : .light
            window.addSubview(root)
            window.isHidden = false
            root.updateTraitsIfNeeded()
            root.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            XCTAssertEqual(keys.traitCollection.userInterfaceStyle, dark ? .dark : .light)
            keys.previewPress(dark ? "e" : "t", expanded: dark)
            let image = UIGraphicsImageRenderer(bounds: root.bounds).image { _ in
                root.drawHierarchy(in: root.bounds, afterScreenUpdates: true)
            }
            try XCTUnwrap(image.pngData()).write(to: URL(fileURLWithPath: "/tmp/keyboard-\(dark ? "dark" : "light").png"))
        }
    }
}
