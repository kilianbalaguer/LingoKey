import UIKit

@MainActor
protocol KeysViewDelegate: AnyObject {
    func keyPressed(_ kind: KeyKind)
    func deleteHeld(words: Bool)
    func cursorMoved(by offset: Int)
    func keyTouchedDown(_ kind: KeyKind)
}

private enum Palette {
    static let key = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.3) : .white }
    static let special = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.14) : UIColor(white: 0.68, alpha: 0.55) }
    static let popup = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.42, alpha: 1) : .white }
}

/// The key grid. Plain UIKit with its own touch tracking, so fast two-thumb typing never drops letters.
@MainActor
final class KeysView: UIView {
    weak var delegate: KeysViewDelegate?
    var layout = KeyLayout.letters(for: "en") { didSet { rebuild() } }
    var spaceTitle = "space" { didSet { rebuild() } }
    var showsGlobe = false { didSet { if showsGlobe != oldValue { rebuild() } } }
    private(set) var page = KeyPage.letters
    var shift = TypingEngine.Shift.on { didSet { updateShift() } }

    private final class Key {
        let kind: KeyKind
        let cap = UIView()
        let label = UILabel()
        let icon = UIImageView()
        var frame = CGRect.zero
        init(_ kind: KeyKind) { self.kind = kind }
    }

    private final class Press {
        var key: Key
        let startX: CGFloat
        var done = false
        var trackpad = false
        var lastX: CGFloat
        var hold: Task<Void, Never>?
        var popup: PopupView?
        init(_ key: Key, _ x: CGFloat) { self.key = key; startX = x; lastX = x }
    }

    private var keys: [Key] = []
    private var presses: [ObjectIdentifier: Press] = [:]
    private var laidOut = CGSize.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        // Nearly clear, so touches in the gaps between keys still count.
        backgroundColor = UIColor(white: 0.5, alpha: 0.002)
        rebuild()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ newPage: KeyPage) {
        guard newPage != page else { return }
        page = newPage
        rebuild()
    }

    // MARK: Layout

    private func rebuild() {
        keys.forEach { $0.cap.removeFromSuperview() }
        keys = []
        laidOut = .zero
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, laidOut != bounds.size else { return }
        laidOut = bounds.size
        keys.forEach { $0.cap.removeFromSuperview() }
        keys = []

        let current = page == .letters ? layout : page == .numbers ? KeyLayout.numbers : KeyLayout.symbols
        let side: CGFloat = 3
        let width = bounds.width - side * 2
        let unit = width / 10
        let height = bounds.height / 4

        for (index, row) in current.rows.enumerated() {
            let third = index == 2
            let keyWidth = third && page != .letters ? unit * 1.4 : unit
            var x = side + (width - keyWidth * CGFloat(row.count)) / 2
            let y = CGFloat(index) * height
            if third {
                let left: KeyKind = page == .letters ? .shift : .page(page == .numbers ? .symbols : .numbers)
                add(left, CGRect(x: side, y: y, width: unit * 1.35, height: height))
                add(.delete, CGRect(x: side + width - unit * 1.35, y: y, width: unit * 1.35, height: height))
            }
            for c in row {
                add(.char(c), CGRect(x: x, y: y, width: keyWidth, height: height))
                x += keyWidth
            }
        }
        let y = height * 3
        var x = side
        let pageWidth = showsGlobe ? unit * 1.25 : unit * 2.5
        add(.page(page == .letters ? .numbers : .letters), CGRect(x: x, y: y, width: pageWidth, height: height))
        x += pageWidth
        if showsGlobe {
            add(.globe, CGRect(x: x, y: y, width: unit * 1.25, height: height))
            x += unit * 1.25
        }
        add(.space, CGRect(x: x, y: y, width: unit * 5, height: height))
        add(.enter, CGRect(x: x + unit * 5, y: y, width: unit * 2.5, height: height))
        updateShift()
    }

    private func add(_ kind: KeyKind, _ frame: CGRect) {
        let key = Key(kind)
        key.frame = frame
        key.cap.frame = frame.insetBy(dx: 3, dy: 5.5)
        key.cap.isUserInteractionEnabled = false
        key.cap.backgroundColor = color(kind)
        key.cap.layer.cornerRadius = 8
        key.cap.layer.cornerCurve = .continuous
        key.label.frame = key.cap.bounds
        key.label.textAlignment = .center
        key.label.adjustsFontSizeToFitWidth = true
        key.label.font = .systemFont(ofSize: 16)
        key.icon.frame = key.cap.bounds
        key.icon.contentMode = .center
        key.icon.tintColor = .label
        key.cap.isAccessibilityElement = true
        key.cap.accessibilityTraits = .keyboardKey
        switch kind {
        case .char(let c):
            key.label.text = c
            key.label.font = .systemFont(ofSize: 24)
            key.cap.accessibilityLabel = c
        case .space: key.label.text = spaceTitle; key.cap.accessibilityLabel = "space"
        case .page(let p):
            key.label.text = p == .letters ? "ABC" : p == .numbers ? "123" : "#+="
            key.cap.accessibilityLabel = key.label.text
        case .shift: setIcon(key, "shift"); key.cap.accessibilityLabel = "shift"
        case .delete: setIcon(key, "delete.left"); key.cap.accessibilityLabel = "delete"
        case .enter: setIcon(key, "return"); key.cap.accessibilityLabel = "return"
        case .globe: setIcon(key, "globe"); key.cap.accessibilityLabel = "next keyboard"
        }
        key.cap.addSubview(key.label)
        key.cap.addSubview(key.icon)
        addSubview(key.cap)
        keys.append(key)
    }

    private func setIcon(_ key: Key, _ name: String) {
        key.icon.image = UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18))
    }

    private func color(_ kind: KeyKind) -> UIColor {
        switch kind {
        case .char, .space: return Palette.key
        default: return Palette.special
        }
    }

    private func updateShift() {
        for key in keys {
            if case .char(let c) = key.kind, page == .letters {
                key.label.text = shift == .off ? c : c.uppercased()
            } else if key.kind == .shift {
                setIcon(key, shift == .locked ? "capslock.fill" : shift == .on ? "shift.fill" : "shift")
                key.cap.backgroundColor = shift == .off ? Palette.special : Palette.key
            }
        }
    }

    // MARK: Touches

    /// The key whose shape is closest to the finger, so gaps and edges are never dead.
    private func key(at point: CGPoint) -> Key? {
        func gap(_ r: CGRect) -> CGFloat {
            let dx = max(r.minX - point.x, 0, point.x - r.maxX), dy = max(r.minY - point.y, 0, point.y - r.maxY)
            return dx * dx + dy * dy
        }
        return keys.min { gap($0.frame) < gap($1.frame) }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
            let point = touch.location(in: self)
            // A second finger landing finishes the first letter, which keeps the order right.
            for other in presses.values { commit(other) }
            guard let key = key(at: point) else { continue }
            let press = Press(key, point.x)
            presses[ObjectIdentifier(touch)] = press
            delegate?.keyTouchedDown(key.kind)
            begin(press)
        }
    }

    private func begin(_ press: Press) {
        let key = press.key
        switch key.kind {
        case .char(let c):
            showPopup(press, c)
        case .delete:
            press.done = true
            highlight(key, true)
            delegate?.keyPressed(.delete)
            press.hold = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(420))
                var count = 0
                while !Task.isCancelled {
                    self?.delegate?.deleteHeld(words: count > 18)
                    count += 1
                    try? await Task.sleep(for: .milliseconds(count > 18 ? 260 : 85))
                }
            }
        case .space:
            highlight(key, true)
            press.hold = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled, !press.done else { return }
                press.trackpad = true
                self?.setTrackpad(true)
            }
        case .shift:
            press.done = true
            delegate?.keyPressed(.shift)
        case .page(let p):
            press.done = true
            show(p)
        case .enter, .globe:
            highlight(key, true)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let press = presses[ObjectIdentifier(touch)] else { continue }
            let point = touch.location(in: self)
            if press.trackpad {
                let steps = Int((point.x - press.lastX) / 9)
                if steps != 0 {
                    press.lastX += CGFloat(steps) * 9
                    delegate?.cursorMoved(by: steps)
                }
            } else if let popup = press.popup, popup.isExpanded {
                popup.select(atX: point.x)
            } else if !press.done, case .char = press.key.kind,
                      let next = key(at: point), next !== press.key, case .char(let c) = next.kind,
                      next.frame.contains(point) {
                endPopup(press)
                press.key = next
                showPopup(press, c)
            } else if press.key.kind == .space {
                press.lastX = point.x
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let press = presses.removeValue(forKey: ObjectIdentifier(touch)) else { continue }
            commit(press)
            finish(press)
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            if let press = presses.removeValue(forKey: ObjectIdentifier(touch)) { finish(press) }
        }
    }

    func cancelAll() {
        presses.values.forEach { finish($0) }
        presses = [:]
    }

    private func commit(_ press: Press) {
        guard !press.done, !press.trackpad else { return }
        press.done = true
        press.hold?.cancel()
        let popup = press.popup
        if case .char = press.key.kind, let picked = popup?.selected {
            delegate?.keyPressed(.char(picked))
        } else {
            delegate?.keyPressed(press.key.kind)
        }
        endPopup(press)
        if press.key.kind == .space, page != .letters { show(.letters) }
    }

    private func finish(_ press: Press) {
        press.hold?.cancel()
        endPopup(press)
        highlight(press.key, false)
        if press.trackpad { setTrackpad(false) }
    }

    private func highlight(_ key: Key, _ on: Bool) {
        if key.kind == .shift { return }
        key.cap.backgroundColor = on ? (color(key.kind) == Palette.key ? Palette.special : Palette.key) : color(key.kind)
    }

    private func setTrackpad(_ on: Bool) {
        UIView.animate(withDuration: 0.15) {
            for key in self.keys { key.label.alpha = on ? 0 : 1; key.icon.alpha = on ? 0 : 1 }
        }
    }

    // MARK: Popups

    private func showPopup(_ press: Press, _ c: String) {
        let upper = page == .letters && shift != .off
        let popup = PopupView(text: upper ? c.uppercased() : c, value: c, over: press.key.cap.frame, in: bounds)
        addSubview(popup)
        press.popup = popup
        press.hold?.cancel()
        guard let extra = KeyLayout.alternates[c] else { return }
        let options = [c] + extra.map { String($0) }
        press.hold = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, !press.done else { return }
            popup.expand(options, uppercase: upper)
        }
    }

    private func endPopup(_ press: Press) {
        press.popup?.removeFromSuperview()
        press.popup = nil
    }

    /// Used by tests to render a pressed key.
    func previewPress(_ c: String, expanded: Bool) {
        layoutIfNeeded()
        guard let key = keys.first(where: { $0.kind == .char(c) }) else { return }
        let press = Press(key, key.frame.midX)
        showPopup(press, c)
        press.hold?.cancel()
        if expanded, let extra = KeyLayout.alternates[c] {
            press.popup?.expand([c] + extra.map { String($0) }, uppercase: shift != .off)
        }
    }
}

/// The enlarged letter above a pressed key, which can widen into accented options.
@MainActor
private final class PopupView: UIView {
    private(set) var selected: String
    private(set) var isExpanded = false
    private let key: CGRect
    private let area: CGRect
    private var values: [String] = []
    private var labels: [UILabel] = []

    init(text: String, value: String, over key: CGRect, in area: CGRect) {
        self.key = key
        self.area = area
        selected = value
        let width = key.width + 22
        let x = min(max(key.midX - width / 2, 1), area.width - width - 1)
        super.init(frame: CGRect(x: x, y: key.minY - 54, width: width, height: 52))
        isUserInteractionEnabled = false
        backgroundColor = Palette.popup
        layer.cornerRadius = 11
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.28
        layer.shadowRadius = 5
        layer.shadowOffset = CGSize(width: 0, height: 1)
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: 11).cgPath
        addLabel(text, bounds, 32)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private func addLabel(_ text: String, _ frame: CGRect, _ size: CGFloat) {
        let label = UILabel(frame: frame)
        label.text = text
        label.textAlignment = .center
        label.font = .systemFont(ofSize: size)
        label.layer.cornerRadius = 8
        label.layer.masksToBounds = true
        addSubview(label)
        labels.append(label)
    }

    func expand(_ options: [String], uppercase: Bool) {
        isExpanded = true
        labels.forEach { $0.removeFromSuperview() }
        labels = []
        let cell = min(38, (area.width - 14) / CGFloat(options.count))
        let width = cell * CGFloat(options.count) + 10
        // Open towards the middle of the screen, keeping the pressed letter under the finger.
        let leftward = key.midX > area.midX
        values = leftward ? Array(options.reversed()) : options
        let start = leftward ? key.midX + cell / 2 + 5 - width : key.midX - cell / 2 - 5
        frame = CGRect(x: min(max(start, 2), area.width - width - 2), y: key.minY - 54, width: width, height: 52)
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: 11).cgPath
        for (i, value) in values.enumerated() {
            addLabel(uppercase ? value.uppercased() : value,
                     CGRect(x: 5 + CGFloat(i) * cell, y: 5, width: cell, height: 42), 24)
        }
        select(atX: key.midX)
    }

    func select(atX x: CGFloat) {
        guard !values.isEmpty else { return }
        let cell = (bounds.width - 10) / CGFloat(values.count)
        let index = min(max(Int((x - frame.minX - 5) / cell), 0), values.count - 1)
        selected = values[index]
        for (i, label) in labels.enumerated() {
            label.backgroundColor = i == index ? .systemBlue : .clear
            label.textColor = i == index ? .white : .label
        }
    }
}
