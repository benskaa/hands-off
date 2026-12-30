// The settings window: white dots on black, and the real note. Point at a setting and the dots act it out.
import AppKit
import SwiftUI

/// What the windows ask the app to do.
struct Actions {
    var toggleFakeLogin: () -> Void
    var putUpBack: (Int) -> Void
    var showNote: () -> Void
    var tour: () -> Void
    var checkForUpdates: () -> Void
    var changelog: () -> Void
    var bug: () -> Void
    var idea: () -> Void
}

enum Coffee {
    /// Where the coffee button goes. Without an address in Info.plist there is no coffee in the app.
    static let page: URL? = (Bundle.main.object(forInfoDictionaryKey: "HOCoffeePage") as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
}

// MARK: - The look of both windows

enum Look {
    static let size = CGSize(width: 880, height: 540)
    static let column: CGFloat = 348, margin: CGFloat = 44
    /// The right part, where the note hangs and the dots play.
    static let stage: CGFloat = 470
    static let middle = CGPoint(x: 1 - stage / 2 / size.width, y: 0.52)
    static let grey = Color(white: 0.64), line = Color(white: 0.30)

    static func font(_ size: CGFloat) -> Font { .custom("OverusedGrotesk-Light", size: size) }
}

/// The note at a smaller size, live: it rolls down, and a new paper is a new sheet.
struct NotePreview: NSViewRepresentable {
    let model: NoteModel

    final class Holder: NSView {
        let note: NoteView
        init(_ note: NoteView) {
            self.note = note
            super.init(frame: .zero)
            wantsLayer = true
            layer?.masksToBounds = true
            note.autoresizingMask = [.width, .height]
            addSubview(note)
        }
        required init?(coder: NSCoder) { fatalError("not used") }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func layout() {
            super.layout()
            note.frame = bounds
            if window != nil && bounds.width > 0 { note.show() }
        }
    }

    func makeNSView(context: Context) -> Holder { Holder(NoteView(model: model, zoom: 0.52, isPreview: true)) }
    func updateNSView(_ view: Holder, context: Context) {}
    static func dismantleNSView(_ view: Holder, coordinator: ()) { view.note.remove() }
}

/// White pill, or an outline for the second choice.
struct Pill: ButtonStyle {
    var ghost = false
    @State private var over = false

    func makeBody(configuration: Configuration) -> some View {
        let solid = ghost == (over || configuration.isPressed)
        configuration.label
            .font(Look.font(16))
            .foregroundColor(solid ? .black : .white)
            .padding(.horizontal, 20)
            .frame(height: 40)
            .background(Capsule().fill(solid ? Color.white : .black))
            .overlay(Capsule().strokeBorder(Color.white, lineWidth: 1))
            .contentShape(Capsule())
            .onHover { over = $0 }
    }
}

/// Underlined when you point at it.
struct Plain: ButtonStyle {
    var color = Look.grey
    @State private var over = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Look.font(15))
            .foregroundColor(over ? .white : color)
            .underline(over)
            .contentShape(Rectangle())
            .onHover { over = $0 }
    }
}

/// The switch from the web page.
struct WhiteSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            Capsule()
                .fill(configuration.isOn ? Color.white : .black)
                .overlay(Capsule().strokeBorder(Color.white, lineWidth: 1))
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle().fill(configuration.isOn ? Color.black : .white).padding(5)
                }
                .frame(width: 44, height: 26)
                .animation(.spring(response: 0.28, dampingFraction: 0.8), value: configuration.isOn)
        }
        .buttonStyle(.plain)
    }
}

/// A setting with a switch. The dots show it while the pointer is on it.
struct SwitchRow: View {
    let title: String
    let detail: String
    @Binding var isOn: Bool
    var enabled = true
    let shape: (Bool) -> Subject
    @Binding var subject: Subject?

    var body: some View {
        Row(title: title, detail: detail, shape: shape(isOn), subject: $subject) {
            Toggle(title, isOn: $isOn)
                .toggleStyle(WhiteSwitch())
                .labelsHidden()
                .accessibilityLabel(title)
                .accessibilityHint(detail)
        }
        .contentShape(Rectangle())
        .onTapGesture { if enabled { isOn.toggle() } }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }
}

struct Row<Control: View>: View {
    let title: String
    let detail: String
    let shape: Subject
    @Binding var subject: Subject?
    @ViewBuilder let control: Control
    @State private var over = false

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Look.font(17)).foregroundColor(.white)
                Text(detail).font(Look.font(13)).foregroundColor(Look.grey).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            control
        }
        .frame(minHeight: 60)
        .onHover { inside in
            over = inside
            if inside { subject = shape } else if subject == shape { subject = nil }
        }
        .onChange(of: shape) { if over { subject = $0 } }
    }
}

/// The shortcut as keys. `held` lights up the ones that are down.
struct KeyCaps: View {
    let label: String
    var held: NSEvent.ModifierFlags = []
    var size: CGFloat = 30

    static func split(_ label: String) -> (signs: [Character], key: String) {
        let signs = label.prefix { "⌃⌥⇧⌘".contains($0) }
        return (Array(signs), String(label.dropFirst(signs.count)))
    }

    private static let flags: [Character: NSEvent.ModifierFlags] = ["⌃": .control, "⌥": .option, "⇧": .shift, "⌘": .command]

    var body: some View {
        let parts = Self.split(label)
        HStack(spacing: size * 0.16) {
            ForEach(parts.signs, id: \.self) { cap(String($0), down: Self.flags[$0].map { held.contains($0) } ?? false) }
            if !parts.key.isEmpty { cap(parts.key, down: false) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Shortcut " + label)
    }

    private func cap(_ text: String, down: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
        return Text(text)
            .font(.system(size: size * 0.44))
            .foregroundColor(down ? .black : .white)
            .padding(.horizontal, size * 0.2)
            .frame(minWidth: size, minHeight: size)
            .background(shape.fill(down ? Color.white : .black))
            .overlay(shape.strokeBorder(Color.white, lineWidth: 1))
            .animation(.easeOut(duration: 0.08), value: down)
    }
}

/// Shows the shortcut; click to record another one.
struct ShortcutControl: View {
    @ObservedObject var hotKey: HotKey

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            Button { hotKey.toggleRecording() } label: {
                if hotKey.recording {
                    Text("Press keys…").font(Look.font(15)).foregroundColor(.black).padding(.horizontal, 12).frame(height: 30).background(Capsule().fill(Color.white))
                } else if hotKey.label.isEmpty {
                    Text("Record").font(Look.font(15)).foregroundColor(.white).padding(.horizontal, 12).frame(height: 30).overlay(Capsule().strokeBorder(Color.white, lineWidth: 1))
                } else {
                    KeyCaps(label: hotKey.label)
                }
            }
            .buttonStyle(.plain)
            .help("Click, then press the new combination. Esc cancels, Delete removes it.")
            if hotKey.unavailable && !hotKey.recording {
                Text("Already in use").font(Look.font(13)).foregroundColor(Color(red: 1, green: 0.45, blue: 0.4))
            }
        }
    }
}

// MARK: - Choosing the note

/// The words, the handwriting, the ink and the paper.
struct NoteControls: View {
    @ObservedObject var model: NoteModel
    var back: ((Int) -> Void)?
    var height: CGFloat = 112

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 8) {
                TextEditor(text: $model.text)
                    .font(Look.font(18))
                    .foregroundColor(.white)
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 11)
                    .frame(height: height)
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Look.line, lineWidth: 1))
                    .accessibilityLabel("Note text")
                Menu {
                    ForEach(ReadyNote.all, id: \.self) { ready in Button(ReadyNote.title(ready)) { model.use(ready) } }
                    if let back {
                        Menu("Back In") { ForEach(ReadyNote.breaks, id: \.minutes) { item in Button(item.title) { back(item.minutes) } } }
                    }
                    if let own = model.ownText {
                        Divider()
                        Button("Yours: " + ReadyNote.title(own)) { model.use(own) }
                    }
                } label: { Text("Or pick a ready-made one").font(Look.font(14)) }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .foregroundColor(Look.grey)
            }
            group("Handwriting") {
                let size = nameSize
                HStack(spacing: 6) {
                    ForEach(FontStyle.all) { style in
                        let on = model.styleName == style.id
                        Button { model.styleName = style.id } label: {
                            Text.handwritten(style.id)
                                .font(.custom(style.resolvedName, size: style.id == "Sloppy" ? size * 1.16 : size))
                                .lineLimit(1)
                                .fixedSize()
                                .foregroundColor(on ? .white : Look.grey)
                                .frame(height: 32)
                                .overlay(alignment: .bottom) { Rectangle().fill(on ? Color.white : .clear).frame(height: 1) }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(style.id)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            group("Ink") {
                HStack(spacing: 8) {
                    ForEach(InkColor.all) { ink in
                        let i = ink.ink
                        swatch(Color(red: Double(i.x) * 1.15, green: Double(i.y) * 1.15, blue: Double(i.z) * 1.15), ink.id, on: model.inkName == ink.id, round: true) { model.inkName = ink.id }
                    }
                }
            }
            group("Paper") {
                HStack(spacing: 8) {
                    ForEach(PaperColor.all) { paper in
                        let s = paper.sheet
                        swatch(Color(red: Double(s.x), green: Double(s.y), blue: Double(s.z)), paper.id, on: model.colorName == paper.id, round: false) { model.colorName = paper.id }
                    }
                }
            }
        }
    }

    /// The names are written in their own handwriting, and some fonts are a lot wider than others.
    private var nameSize: CGFloat {
        let wide = FontStyle.all.reduce(CGFloat(0)) { sum, style in
            let font = NSFont(name: style.resolvedName, size: style.id == "Sloppy" ? 29 : 25) ?? .systemFont(ofSize: 25)
            return sum + (".\(style.id)." as NSString).size(withAttributes: [.font: font]).width
        }
        return 25 * min(1, 228 / wide) // the column without the label and the gaps
    }

    private func group<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 0) {
            Text(title).font(Look.font(15)).foregroundColor(Look.grey).frame(width: 104, alignment: .leading)
            content()
        }
    }

    /// Papers are small notes, a bit crooked like the real one.
    private func swatch(_ color: Color, _ name: String, on: Bool, round: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                if round {
                    Circle().fill(color).overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 1)).frame(width: 22, height: 22)
                    Circle().strokeBorder(Color.white, lineWidth: on ? 1.5 : 0).frame(width: 30, height: 30)
                } else {
                    Rectangle().fill(color).frame(width: 25, height: 20).rotationEffect(.degrees(-5))
                    Rectangle().strokeBorder(Color.white, lineWidth: on ? 1.5 : 0).frame(width: 33, height: 28).rotationEffect(.degrees(-5))
                }
            }
            .frame(width: 32, height: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - The settings window

final class SettingsPage: ObservableObject {
    enum Tab: String, CaseIterable { case note = "Note", behaviour = "Behaviour", app = "App", wallpaper = "Wallpaper", support = "Support" }
    @Published var tab = Tab.note
}

struct SettingsView: View {
    @ObservedObject var page: SettingsPage
    @ObservedObject var model: NoteModel
    @ObservedObject var hotKey: HotKey
    @ObservedObject var options: Options
    let actions: Actions
    @StateObject private var shelf = WallpaperShelf()
    /// The setting under the pointer.
    @State private var subject: Subject?

    private var resting: Subject {
        switch page.tab {
        case .note: return .wall
        case .behaviour, .app, .wallpaper: return .hand
        case .support: return .cup
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Dots(subject: subject ?? resting, middle: Look.middle)
            if page.tab == .wallpaper { WallpaperBackdrop(shelf: shelf).transition(.opacity) }
            VStack(alignment: .leading, spacing: 0) {
                tabs.padding(.bottom, 26)
                switch page.tab {
                case .note: NoteControls(model: model, back: actions.putUpBack)
                case .behaviour: behaviour
                case .wallpaper: WallpaperPage(shelf: shelf)
                case .app: about
                case .support: CoffeePage(model: model)
                }
                Spacer(minLength: 0)
            }
            .frame(width: Look.column, alignment: .leading)
            .padding(.leading, Look.margin)
            .padding(.top, 62)
            .padding(.bottom, 24)
            // In front of everything and wider than its place, because the old sheet turns as it falls.
            if page.tab == .note {
                NotePreview(model: model)
                    .frame(width: Look.stage + 300)
                    .offset(x: 142)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: Look.size.width, height: Look.size.height)
        .background(Color.black)
        .ignoresSafeArea()
        .onChange(of: page.tab) { _ in subject = nil }
    }

    private var tabs: some View {
        HStack(spacing: 13) {
            ForEach(SettingsPage.Tab.allCases.filter { $0 != .support || Coffee.page != nil }, id: \.self) { tab in
                let on = page.tab == tab
                Button { page.tab = tab } label: {
                    Text(tab.rawValue)
                        .font(Look.font(20))
                        .fixedSize()
                        .foregroundColor(on ? .white : Look.grey)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private var behaviour: some View {
        VStack(alignment: .leading, spacing: 10) {
            Row(title: "Shortcut", detail: "Works in any app.", shape: .key(KeyCaps.split(hotKey.label).key), subject: $subject) {
                ShortcutControl(hotKey: hotKey)
            }
            SwitchRow(title: "Keep the Mac awake", detail: "While the note is up. The screen stays on.", isOn: $options.keepAwake, shape: { .eye($0) }, subject: $subject)
            if options.hasBattery {
                SwitchRow(title: "Save the last \(Battery.low)%", detail: "Below that, the Mac may sleep on battery.", isOn: $options.batteryGuard, enabled: options.keepAwake, shape: { .battery($0) }, subject: $subject)
            }
            SwitchRow(title: "Dim the screen", detail: "After a minute without a touch.", isOn: $options.dimWhenIdle, shape: { .moon($0) }, subject: $subject)
            SwitchRow(title: "Fake login screen", detail: "Shows that instead of the note. Every password is wrong. It is not a real lock.",
                      isOn: Binding(get: { model.fakeLogin }, set: { _ in actions.toggleFakeLogin() }), shape: { .padlock($0) }, subject: $subject)
        }
    }

    private var about: some View {
        VStack(alignment: .leading, spacing: 6) {
            SwitchRow(title: "Open at login", detail: "Hands Off starts with your Mac.", isOn: $options.opensAtLogin, shape: { .door($0) }, subject: $subject)
            if options.canUpdate {
                SwitchRow(title: "Update by itself", detail: "Never while something is showing.", isOn: $options.updatesItself, shape: { .arrows($0) }, subject: $subject)
            }
            VStack(alignment: .leading, spacing: 11) {
                Text("Version \(AppDelegate.version)").font(Look.font(15)).foregroundColor(.white)
                if options.canUpdate { Button("Check for updates", action: actions.checkForUpdates) }
                Button("What's new", action: actions.changelog)
                Button("Report a bug", action: actions.bug)
                Button("Suggest an idea", action: actions.idea)
                Button("Take the tour again", action: actions.tour)
            }
            .buttonStyle(Plain())
            .padding(.top, 24)
        }
    }
}

// MARK: - Coffee

struct CoffeePage: View {
    @ObservedObject var model: NoteModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("Your Mac stays awake for free.")
                .font(Look.font(40))
                .lineSpacing(-2)
                .foregroundColor(.white)
                .fixedSize(horizontal: false, vertical: true)
            Text("I need coffee. Hands Off costs nothing, and nothing in it is locked. If it saved your evening, you can buy me a cup.")
                .font(Look.font(16))
                .lineSpacing(3)
                .foregroundColor(Look.grey)
                .fixedSize(horizontal: false, vertical: true)
            Button("Buy me a coffee") {
                if let page = Coffee.page { NSWorkspace.shared.open(page) }
            }
            .buttonStyle(Pill())
            SwitchRow(title: "Coffee ring on the note", detail: "For people who bought one. I can't check, so I trust you.", isOn: $model.coffeeRing, shape: { _ in .cup }, subject: .constant(nil))
                .padding(.top, 8)
        }
    }
}
