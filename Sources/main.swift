import AppKit
import Carbon.HIToolbox
import Collaboration
import IOKit.ps
import IOKit.pwr_mgt
import LocalAuthentication
import ServiceManagement
import Sparkle
import SwiftUI

// MARK: - Model

struct PaperColor: Identifiable, Equatable {
    let id: String
    let top: Color
    let bottom: Color

    /// Copy paper has no glue strip.
    var isSticky: Bool { id != "White" }

    static let all: [PaperColor] = [
        .init(id: "White", top: Color(red: 0.965, green: 0.965, blue: 0.96), bottom: Color(red: 0.94, green: 0.94, blue: 0.935)),
        .init(id: "Yellow", top: Color(red: 1.00, green: 0.95, blue: 0.55), bottom: Color(red: 0.99, green: 0.86, blue: 0.33)),
        .init(id: "Pink", top: Color(red: 1.00, green: 0.72, blue: 0.82), bottom: Color(red: 0.98, green: 0.55, blue: 0.72)),
        .init(id: "Green", top: Color(red: 0.80, green: 0.96, blue: 0.62), bottom: Color(red: 0.64, green: 0.88, blue: 0.45)),
        .init(id: "Blue", top: Color(red: 0.68, green: 0.89, blue: 1.00), bottom: Color(red: 0.48, green: 0.78, blue: 0.97)),
        .init(id: "Orange", top: Color(red: 1.00, green: 0.80, blue: 0.50), bottom: Color(red: 0.99, green: 0.66, blue: 0.30)),
    ]

    static func named(_ name: String) -> PaperColor {
        all.first { $0.id == name } ?? all[0]
    }
}

struct InkColor: Identifiable, Equatable {
    let id: String
    let color: Color

    static let all: [InkColor] = [
        .init(id: "Blue", color: Color(red: 0.09, green: 0.17, blue: 0.55)),
        .init(id: "Black", color: Color(red: 0.10, green: 0.10, blue: 0.12)),
        .init(id: "Red", color: Color(red: 0.78, green: 0.10, blue: 0.12)),
        .init(id: "Green", color: Color(red: 0.05, green: 0.42, blue: 0.22)),
    ]

    static func named(_ name: String) -> InkColor {
        all.first { $0.id == name } ?? all[0]
    }
}

/// The handwriting styles. Each lists its fonts in order of preference: Biro Script Plus is a
/// commercial font, used only if it is installed or bundled. The other fonts come with the app.
struct FontStyle: Identifiable, Equatable {
    let id: String
    let postScriptNames: [String]

    static let all: [FontStyle] = [
        .init(id: "Regular", postScriptNames: ["BiroScriptPlus", "Caveat-Regular"]),
        .init(id: "Bold", postScriptNames: ["BiroScriptPlus-Bold", "Caveat-Bold"]),
        .init(id: "Sloppy", postScriptNames: ["BiroScriptPlus-Sloppy", "ReenieBeanie"]),
    ]

    static func named(_ name: String) -> FontStyle {
        all.first { $0.id == name } ?? all[1]
    }

    /// The first font that is available, or nil if none of them loaded.
    var availableName: String? {
        postScriptNames.first { NSFont(name: $0, size: 12) != nil }
    }

    /// Falls back to Marker Felt if no font loaded.
    var resolvedName: String { availableName ?? "MarkerFelt-Wide" }
}

final class NoteModel: ObservableObject {
    private let defaults = UserDefaults.standard

    @Published var text: String { didSet { defaults.set(text, forKey: "text") } }
    @Published var colorName: String { didSet { defaults.set(colorName, forKey: "color") } }
    @Published var inkName: String { didSet { defaults.set(inkName, forKey: "ink") } }
    @Published var styleName: String { didSet { defaults.set(styleName, forKey: "style") } }
    /// Show a fake login screen instead of the note.
    @Published var fakeLogin: Bool { didSet { defaults.set(fakeLogin, forKey: "fakeLogin") } }
    /// Drives the drop-down animation; the window itself is managed by AppDelegate.
    @Published var shown = false

    init() {
        text = defaults.string(forKey: "text") ?? "Don't touch\nmy computer!"
        colorName = defaults.string(forKey: "color") ?? "White"
        inkName = defaults.string(forKey: "ink") ?? "Blue"
        styleName = defaults.string(forKey: "style") ?? "Bold"
        fakeLogin = defaults.bool(forKey: "fakeLogin")
        ownText = defaults.string(forKey: "ownText")
    }

    /// The last text the user wrote, kept while a ready-made note is in use.
    private(set) var ownText: String? { didSet { defaults.set(ownText, forKey: "ownText") } }

    /// The last text put up by `use`, so that it is not mistaken for the user's own words.
    private var lastUsed: String?

    /// Put a ready-made note, or a text sent by a link, up without losing the user's own words.
    func use(_ ready: String) {
        if !ReadyNote.isReadyMade(text) && text != lastUsed { ownText = text }
        text = ready
        lastUsed = ready
    }
}

/// The notes people need most often.
enum ReadyNote {
    static let all = [
        "Don't touch\nmy computer!",
        "Agents at work.\nDo not disturb.",
        "Rendering.\nDo not close the lid.",
        "Updating.\nPlease leave it on.",
        "In a meeting.\nBack soon.",
    ]
    static let breaks: [(title: String, minutes: Int)] = [
        ("15 Minutes", 15), ("30 Minutes", 30), ("1 Hour", 60), ("2 Hours", 120),
    ]
    private static let backPrefix = "Back at\n"

    /// The time a "Back In" note names: rounded up to the next five minutes.
    static func backTime(in minutes: Int, from now: Date = Date()) -> Date {
        let step = 300.0
        return Date(timeIntervalSinceReferenceDate: ((now.timeIntervalSinceReferenceDate + Double(minutes) * 60) / step).rounded(.up) * step)
    }

    /// "Back at 14:30"
    static func back(at time: Date) -> String {
        backPrefix + time.formatted(date: .omitted, time: .shortened)
    }

    static func isReadyMade(_ text: String) -> Bool {
        all.contains(text) || text.hasPrefix(backPrefix)
    }

    /// On one line, for menus.
    static func title(_ text: String) -> String {
        let line = text.split(separator: "\n").joined(separator: " ")
        return line.count > 40 ? line.prefix(39) + "…" : line
    }
}

/// Reads the lengths of time that links and the menu use.
enum Timing {
    /// The choices in the "Show For" menu.
    static let choices: [(title: String, minutes: Int)] = [
        ("30 Minutes", 30), ("1 Hour", 60), ("2 Hours", 120), ("4 Hours", 240), ("8 Hours", 480),
    ]
    /// A timer longer than a week is almost certainly a typing mistake.
    private static let longest = 7 * 24 * 60

    /// "30m", "2h", "1h30m", or plain minutes such as "90". Nil if it makes no sense.
    static func minutes(_ text: String) -> Int? {
        let text = text.lowercased().trimmingCharacters(in: .whitespaces)
        if let plain = Int(text) { return (1...longest).contains(plain) ? plain : nil }
        var total = 0
        var number = ""
        var read = false
        for character in text {
            if character.isASCII && character.isNumber {
                number.append(character)
            } else if character == "h" || character == "m", let value = Int(number) {
                total += character == "h" ? value * 60 : value
                number = ""
                read = true
            } else {
                return nil
            }
        }
        return number.isEmpty && read && (1...longest).contains(total) ? total : nil
    }

    /// "14:30" on the 24-hour clock: the next time the clock shows it.
    static func next(_ text: String, from now: Date = Date()) -> Date? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        return Calendar.current.nextDate(after: now, matching: DateComponents(hour: hour, minute: minute, second: 0), matchingPolicy: .nextTime)
    }

    /// "16:30", with the day in front if it is not today.
    static func describe(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: Calendar.current.isDateInToday(date) ? .omitted : .abbreviated, time: .shortened))
    }
}

// MARK: - Global shortcut

/// Carbon hot key callbacks are plain C functions, so the action lives in a global.
private var hotKeyAction: (() -> Void)?

/// A system-wide shortcut that works while other apps are frontmost. Uses Carbon hot keys,
/// which need no Accessibility permission.
final class HotKey: ObservableObject {
    @Published private(set) var label: String
    @Published private(set) var recording = false
    /// True when the system refused the combination, usually because another app owns it.
    @Published private(set) var unavailable = false

    private var keyCode: Int
    private var modifiers: Int
    private var ref: EventHotKeyRef?
    private var monitor: Any?
    private let defaults = UserDefaults.standard

    private static let namedKeys: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_DownArrow: "↓", kVK_UpArrow: "↑",
    ]
    private static let functionKeys: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]

    init(action: @escaping () -> Void) {
        if defaults.object(forKey: "hotKeyCode") == nil {
            keyCode = kVK_ANSI_H
            modifiers = controlKey | optionKey | cmdKey
            label = "⌃⌥⌘H"
        } else {
            keyCode = defaults.integer(forKey: "hotKeyCode")
            modifiers = defaults.integer(forKey: "hotKeyModifiers")
            label = defaults.string(forKey: "hotKeyLabel") ?? ""
        }

        hotKeyAction = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            hotKeyAction?()
            return noErr
        }, 1, &spec, nil, nil)
        register()
    }

    private func register() {
        unregister()
        guard keyCode >= 0 else {
            unavailable = false
            return
        }
        let id = EventHotKeyID(signature: OSType(0x484F_4646), id: 1)
        let status = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &ref)
        unavailable = status != noErr
        if status != noErr { NSLog("Hands Off: could not register shortcut %@ (%d)", label, status) }
    }

    private func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
    }

    func toggleRecording() {
        recording ? stopRecording() : startRecording()
    }

    private func startRecording() {
        recording = true
        unregister() // so pressing the current shortcut records it instead of firing
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.capture(event)
            return nil
        }
    }

    func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
        register()
    }

    func clear() {
        keyCode = -1
        modifiers = 0
        label = ""
        save()
        stopRecording()
    }

    private func capture(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let code = Int(event.keyCode)

        if flags.isEmpty && code == kVK_Escape { return stopRecording() }
        if flags.isEmpty && (code == kVK_Delete || code == kVK_ForwardDelete) { return clear() }

        // A bare letter would swallow normal typing everywhere, so insist on a modifier.
        let functionKey = Self.functionKeys[code]
        guard functionKey != nil || !flags.intersection([.command, .option, .control]).isEmpty else {
            NSSound.beep()
            return
        }
        guard let key = functionKey ?? Self.namedKeys[code] ?? event.charactersIgnoringModifiers?.uppercased(),
              !key.isEmpty else { return }

        var carbon = 0
        var symbols = ""
        if flags.contains(.control) { carbon |= controlKey; symbols += "⌃" }
        if flags.contains(.option) { carbon |= optionKey; symbols += "⌥" }
        if flags.contains(.shift) { carbon |= shiftKey; symbols += "⇧" }
        if flags.contains(.command) { carbon |= cmdKey; symbols += "⌘" }

        keyCode = code
        modifiers = carbon
        label = symbols + key
        save()
        stopRecording()
    }

    private func save() {
        defaults.set(keyCode, forKey: "hotKeyCode")
        defaults.set(modifiers, forKey: "hotKeyModifiers")
        defaults.set(label, forKey: "hotKeyLabel")
    }
}

// MARK: - Note view

enum Layout {
    /// A4 landscape proportions (297 : 210).
    static let note = CGSize(width: 800, height: 566)
    static let window = CGSize(width: 900, height: 680)
    /// How far the tape reaches above the top edge of the paper.
    static let overlap: CGFloat = 10
}

extension Text {
    /// Slanted letters reach outside their line box and get cut off. An invisible full stop on
    /// both sides of every line makes room for them; plain spaces would be trimmed.
    static func handwritten(_ text: String) -> Text {
        let edge = Text(".").foregroundColor(.clear)
        return text.components(separatedBy: "\n").enumerated().reduce(Text("")) { note, line in
            note + Text(line.offset == 0 ? "" : "\n") + edge + Text(line.element) + edge
        }
    }
}

struct NoteView: View {
    @ObservedObject var model: NoteModel

    var body: some View {
        let paper = PaperColor.named(model.colorName)

        ZStack(alignment: .top) {
            ZStack(alignment: .top) {
                Rectangle()
                    .fill(LinearGradient(colors: [paper.top, paper.bottom], startPoint: .top, endPoint: .bottom))
                // The glue strip along the top of a sticky note.
                Rectangle()
                    .fill(Color.black.opacity(paper.isSticky ? 0.05 : 0))
                    .frame(height: 68)
                Text.handwritten(model.text)
                    .accessibilityLabel(model.text)
                    .font(.custom(FontStyle.named(model.styleName).resolvedName, size: 150))
                    .minimumScaleFactor(0.15)
                    .multilineTextAlignment(.center)
                    .foregroundColor(InkColor.named(model.inkName).color)
                    .padding(.horizontal, 56)
                    .padding(.top, 70)
                    .padding(.bottom, 44)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: Layout.note.width, height: Layout.note.height)
            .shadow(color: .black.opacity(0.28), radius: 14, x: 0, y: 12)

            // Tape holding the note to the menu bar.
            Rectangle()
                .fill(Color.white.opacity(0.55))
                .overlay(Rectangle().stroke(Color.black.opacity(0.08), lineWidth: 0.5))
                .frame(width: 130, height: 26)
                .rotationEffect(.degrees(1.5))
                .offset(y: -Layout.overlap)
        }
        .padding(.top, Layout.overlap)
        .rotationEffect(.degrees(model.shown ? -2 : -14), anchor: .top)
        .offset(y: model.shown ? 0 : -(Layout.note.height + 80))
        .animation(
            model.shown ? .interpolatingSpring(stiffness: 110, damping: 9) : .easeIn(duration: 0.25),
            value: model.shown
        )
        .frame(width: Layout.window.width, height: Layout.window.height, alignment: .top)
    }
}

// MARK: - Fake login screen

/// Transient state of the fake login screen, shared by the panels on every display.
final class LockModel: ObservableObject {
    /// Drives the fade-in; the windows themselves are managed by AppDelegate.
    @Published var shown = false
    /// How many characters have been typed into the fake password field.
    @Published var typed = 0
    /// Counts rejected passwords and drives the shake.
    @Published var failures = 0
}

/// Borderless panels refuse key status by default. The fake login screen needs it to catch typing.
final class LockPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// The side-to-side wobble of a login field after a wrong password.
struct Shake: GeometryEffect {
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 10 * sin(animatableData * .pi * 3), y: 0))
    }
}

/// Looks like the macOS lock screen: the blurred wallpaper, a clock, the account and a password
/// field that rejects everything.
struct LockView: View {
    @ObservedObject var lock: LockModel
    let wallpaper: NSImage?
    let userName: String
    /// The account picture, if macOS has one.
    let avatar: NSImage?
    /// Macs with Touch ID say so under the password field.
    let touchID: Bool
    var submit: () -> Void
    /// Hidden way out that does not depend on the global shortcut: ⌥-click the clock.
    var exit: () -> Void

    private static let dateFormat: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return formatter
    }()

    /// The lock screen shows the time without AM/PM, so pick 12 or 24 hours from the system setting.
    private static let timeFormat: DateFormatter = {
        let formatter = DateFormatter()
        let hours = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? "H"
        formatter.dateFormat = hours.contains("a") ? "h:mm" : "HH:mm"
        return formatter
    }()

    var body: some View {
        GeometryReader { geo in
            let s = min(max(geo.size.height / 900, 0.8), 1.7)
            ZStack {
                background(geo.size)
                VStack(spacing: 0) {
                    clock(s)
                        .padding(.top, geo.size.height * 0.11)
                    Spacer(minLength: 0)
                    account(s)
                        .padding(.bottom, geo.size.height * 0.16)
                }
                .frame(maxWidth: .infinity)
                powerButtons(s)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, geo.size.height * 0.05)
            }
        }
        .ignoresSafeArea()
        .opacity(lock.shown ? 1 : 0)
        .animation(.easeOut(duration: 0.3), value: lock.shown)
    }

    @ViewBuilder private func background(_ size: CGSize) -> some View {
        ZStack {
            if let wallpaper {
                Image(nsImage: wallpaper)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .scaleEffect(1.08) // keeps the blurred edges off the screen
                    .blur(radius: 28)
                    .background(Color.black) // Keep the desktop from showing through the blurred edges.
            } else {
                LinearGradient(
                    colors: [Color(red: 0.15, green: 0.18, blue: 0.42), Color(red: 0.42, green: 0.22, blue: 0.50)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
            }
            Color.black.opacity(0.25)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    private func clock(_ s: CGFloat) -> some View {
        TimelineView(.everyMinute) { context in
            VStack(spacing: 0) {
                Text(Self.dateFormat.string(from: context.date))
                    .font(.system(size: 26 * s, weight: .medium))
                Text(Self.timeFormat.string(from: context.date))
                    .font(.system(size: 112 * s, weight: .semibold))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if NSEvent.modifierFlags.contains(.option) { exit() }
                    }
            }
            .foregroundColor(.white.opacity(0.92))
            .shadow(color: .black.opacity(0.18), radius: 12)
        }
    }

    private func account(_ s: CGFloat) -> some View {
        VStack(spacing: 12 * s) {
            ZStack {
                if let avatar {
                    Image(nsImage: avatar)
                        .resizable()
                        .scaledToFill()
                } else {
                    Circle().fill(LinearGradient(colors: [Color(white: 0.80), Color(white: 0.62)], startPoint: .top, endPoint: .bottom))
                    Image(systemName: "person.fill")
                        .font(.system(size: 50 * s))
                        .foregroundColor(.white.opacity(0.92))
                        .offset(y: 9 * s)
                }
            }
            .frame(width: 84 * s, height: 84 * s)
            .clipShape(Circle())

            Text(userName)
                .font(.system(size: 18 * s, weight: .semibold))
                .foregroundColor(.white)
                .shadow(color: .black.opacity(0.25), radius: 4)

            passwordField(s)

            if touchID {
                Text("Touch ID or Enter Password")
                    .font(.system(size: 12 * s))
                    .foregroundColor(.white.opacity(0.75))
                    .shadow(color: .black.opacity(0.25), radius: 3)
            }
        }
    }

    /// Sleep, Restart and Shut Down, as on the real screen. They do nothing here.
    private func powerButtons(_ s: CGFloat) -> some View {
        HStack(spacing: 26 * s) {
            ForEach(["Sleep", "Restart", "Shut Down"], id: \.self) { name in
                Button(action: {}) {
                    VStack(spacing: 6 * s) {
                        Image(systemName: Self.symbols[name] ?? "power")
                            .font(.system(size: 15 * s, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(width: 38 * s, height: 38 * s)
                            .background(Circle().fill(Color.white.opacity(0.22)))
                        Text(name)
                            .font(.system(size: 11 * s))
                            .foregroundColor(.white.opacity(0.85))
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(name)
            }
        }
        .shadow(color: .black.opacity(0.2), radius: 3)
    }

    private static let symbols = ["Sleep": "moon.fill", "Restart": "arrow.clockwise", "Shut Down": "power"]

    private func passwordField(_ s: CGFloat) -> some View {
        ZStack {
            if lock.typed == 0 {
                Text("Enter Password")
                    .font(.system(size: 14 * s))
                    .foregroundColor(.white.opacity(0.62))
            } else {
                Text(String(repeating: "●", count: lock.typed))
                    .font(.system(size: 9 * s))
                    .kerning(3 * s)
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .padding(.horizontal, 30 * s)
            }
        }
        .frame(width: 232 * s, height: 34 * s)
        .overlay(alignment: .trailing) {
            if lock.typed > 0 {
                Button(action: submit) {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 11 * s, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 22 * s, height: 22 * s)
                        .background(Circle().fill(Color.white.opacity(0.35)))
                }
                .buttonStyle(.plain)
                .padding(.trailing, 6 * s)
            }
        }
        .background(Capsule().fill(Color.white.opacity(0.22)))
        .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 0.5))
        .modifier(Shake(animatableData: CGFloat(lock.failures)))
        .animation(.linear(duration: 0.4), value: lock.failures)
    }
}

// MARK: - Report

/// A small note that says what happened at the fake login screen. It knows when, never what.
struct ReportView: View {
    let attempts: [Date]
    var done: () -> Void

    static let size = CGSize(width: 320, height: 250)

    private var summary: String {
        attempts.count == 1 ? "Someone tried\n1 password." : "Someone tried\n\(attempts.count) passwords."
    }

    private var when: String {
        guard let first = attempts.first, let last = attempts.last else { return "" }
        // Say the day too if it was not today.
        let style = Date.FormatStyle(date: Calendar.current.isDateInToday(first) ? .omitted : .abbreviated, time: .shortened)
        return attempts.count == 1 ? "At \(last.formatted(style))." : "First \(first.formatted(style)), last \(last.formatted(style))."
    }

    var body: some View {
        let paper = PaperColor.named("Yellow")
        VStack(spacing: 8) {
            Text("While you were away")
                .font(.system(size: 12, weight: .medium))
                .opacity(0.65)
                .padding(.top, 14)
            Spacer(minLength: 0)
            Text.handwritten(summary)
                .accessibilityLabel(summary)
                .font(.custom(FontStyle.named("Bold").resolvedName, size: 38))
                .minimumScaleFactor(0.5)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
            Text(when)
                .font(.system(size: 12))
                .opacity(0.75)
            Spacer(minLength: 0)
            Button("Got It", action: done)
                .padding(.bottom, 16)
        }
        .foregroundColor(InkColor.named("Black").color)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(LinearGradient(colors: [paper.top, paper.bottom], startPoint: .top, endPoint: .bottom))
        .environment(\.colorScheme, .light)
    }
}

// MARK: - Dim screen

/// Darkens every display when nobody has touched the Mac for a while. The note stays bright.
/// The backlight goes down too where macOS lets an app do that, which is what saves power.
final class Dimmer {
    static let delay: TimeInterval = 60
    private static let shade: CGFloat = 0.72
    private static let backlight: Float = 0.4

    /// The windows that stay on top of the dark. Empty while the fake login screen is up: that
    /// goes dark as a whole.
    var bright: () -> [NSWindow] = { [] }

    private var panels: [NSPanel] = []
    private var timer: Timer?
    private var isDark = false
    private let defaults = UserDefaults.standard

    /// Backlight control has no public API. If these are missing, only the shade is used.
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private static let services = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static let get = dlsym(services, "DisplayServicesGetBrightness").map { unsafeBitCast($0, to: Get.self) }
    private static let set = dlsym(services, "DisplayServicesSetBrightness").map { unsafeBitCast($0, to: Set.self) }

    init() {
        restoreBacklight() // in case the app stopped while the screen was dark
    }

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.update() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        lighten()
    }

    private func update() {
        // Real keyboards, mice and trackpads only, so an agent that clicks does not count.
        guard let any = CGEventType(rawValue: ~0) else { return }
        let idle = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: any)
        if idle >= Self.delay && !isDark { darken() }
        if idle < Self.delay && isDark { lighten() }
    }

    private func darken() {
        isDark = true
        let above = bright()
        panels = NSScreen.screens.map { screen in
            let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.backgroundColor = .black
            panel.alphaValue = 0
            panel.hasShadow = false
            panel.ignoresMouseEvents = true
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.level = above.isEmpty ? NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()) + 1) : .statusBar
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            panel.setFrame(screen.frame, display: true)
            panel.orderFrontRegardless()
            return panel
        }
        above.forEach { $0.orderFrontRegardless() }
        fade(panels, to: Self.shade, in: 1.5)
        lowerBacklight()
    }

    private func lighten() {
        guard isDark else { return }
        isDark = false
        let old = panels
        panels = []
        fade(old, to: 0, in: 0.2) { old.forEach { $0.orderOut(nil) } }
        restoreBacklight()
    }

    private func fade(_ panels: [NSPanel], to alpha: CGFloat, in duration: TimeInterval, then done: (() -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = duration
            panels.forEach { $0.animator().alphaValue = alpha }
        }, completionHandler: done)
    }

    private func lowerBacklight() {
        guard let get = Self.get, let set = Self.set else { return }
        var saved: [String: Float] = [:]
        for screen in NSScreen.screens {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { continue }
            var level: Float = 0
            guard get(id, &level) == 0, level > 0 else { continue }
            saved[String(id)] = level
        }
        guard !saved.isEmpty else { return }
        defaults.set(saved, forKey: "backlight") // first, so a crash cannot leave the screen dark for good
        for (id, level) in saved { _ = set(CGDirectDisplayID(id) ?? 0, level * Self.backlight) }
    }

    private func restoreBacklight() {
        guard let saved = defaults.dictionary(forKey: "backlight") as? [String: Float] else { return }
        defaults.removeObject(forKey: "backlight")
        guard let get = Self.get, let set = Self.set else { return }
        for (key, level) in saved {
            var now: Float = 0
            // Leave it alone if somebody turned it up in the meantime.
            guard let id = CGDirectDisplayID(key), get(id, &now) == 0, now < level else { continue }
            _ = set(id, level)
        }
    }
}

// MARK: - Battery

/// Knows when the battery is too low to keep the Mac awake.
final class Battery {
    static let low = 20
    /// The level it must climb back to, so that the guard does not flicker on and off at the limit.
    private static let recovered = 25

    private(set) var isLow = false
    var changed: () -> Void = {}

    /// Charge in percent, and whether the Mac runs on the battery. Nil on Macs without one.
    private static func read() -> (charge: Int, onBattery: Bool)? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let values = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  values[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let now = values[kIOPSCurrentCapacityKey] as? Int,
                  let full = values[kIOPSMaxCapacityKey] as? Int, full > 0 else { continue }
            return (now * 100 / full, values[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue)
        }
        return nil
    }

    let exists = Battery.read() != nil

    func start() {
        guard exists else { return }
        update()
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            Unmanaged<Battery>.fromOpaque(context).takeUnretainedValue().update()
        }, me)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    private func update() {
        guard let (charge, onBattery) = Self.read() else { return }
        let next = Self.next(isLow: isLow, charge: charge, onBattery: onBattery)
        guard next != isLow else { return }
        isLow = next
        changed()
    }

    static func next(isLow: Bool, charge: Int, onBattery: Bool) -> Bool {
        onBattery && charge < (isLow ? recovered : low)
    }
}

// MARK: - Editor view

struct EditorView: View {
    @ObservedObject var model: NoteModel
    @ObservedObject var hotKey: HotKey
    /// A "Back In" note was picked: the app puts it up and starts the timer.
    var back: (Int) -> Void
    var done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Note text")
                    .font(.headline)
                Spacer()
                Menu("Ready-Made") {
                    ForEach(ReadyNote.all, id: \.self) { ready in
                        Button(ReadyNote.title(ready)) { model.use(ready) }
                    }
                    Menu("Back In") {
                        ForEach(ReadyNote.breaks, id: \.minutes) { item in
                            Button(item.title) { back(item.minutes) }
                        }
                    }
                    if let own = model.ownText {
                        Divider()
                        Button("Yours: " + ReadyNote.title(own)) { model.use(own) }
                    }
                }
                .fixedSize()
            }
            TextEditor(text: $model.text)
                .font(.system(size: 14))
                .frame(height: 90)
                .padding(4)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.35)))

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    Text("Style")
                    Picker("Style", selection: $model.styleName) {
                        ForEach(FontStyle.all) { style in
                            Text(style.id).tag(style.id)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                GridRow {
                    Text("Ink")
                    HStack(spacing: 10) {
                        ForEach(InkColor.all) { ink in
                            swatch(ink.color, name: ink.id, selected: model.inkName == ink.id, round: true) {
                                model.inkName = ink.id
                            }
                        }
                    }
                }
                GridRow {
                    Text("Paper")
                    HStack(spacing: 10) {
                        ForEach(PaperColor.all) { paper in
                            swatch(paper.bottom, name: paper.id, selected: model.colorName == paper.id, round: false) {
                                model.colorName = paper.id
                            }
                        }
                    }
                }
                GridRow {
                    Text("Shortcut")
                    HStack(spacing: 8) {
                        Button(hotKey.recording ? "Press keys…" : (hotKey.label.isEmpty ? "Record Shortcut" : hotKey.label)) {
                            hotKey.toggleRecording()
                        }
                        .help("Shows or hides the note from any app. Click, then press the new combination. Esc cancels.")
                        if !hotKey.label.isEmpty && !hotKey.recording {
                            Button("Clear") { hotKey.clear() }
                        }
                        if hotKey.unavailable && !hotKey.recording {
                            Text("Already in use")
                                .font(.caption)
                                .foregroundColor(.red)
                        }
                    }
                }
            }

            HStack {
                Spacer()
                Button("Done", action: done)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 360)
    }

    private func swatch(_ color: Color, name: String, selected: Bool, round: Bool, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: round ? 13 : 4)
        return Button(action: action) {
            shape
                .fill(color)
                .overlay(shape.stroke(Color.primary.opacity(0.2), lineWidth: 1))
                .frame(width: 26, height: 26)
                .padding(3)
                .overlay(shape.stroke(Color.accentColor, lineWidth: selected ? 2 : 0))
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Updates

/// Wraps Sparkle so that updates never get in the way: they download in the background and install
/// only while nothing is showing, so the note never drops and no update window gives away the
/// fake login screen.
final class Updates: NSObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    /// True while the note, the login screen or the editor is up.
    var isBusy: () -> Bool = { false }

    private var controller: SPUStandardUpdaterController?
    /// Installs a downloaded update and relaunches the app.
    private var install: (() -> Void)?
    /// An update that needs the user, found while the app was busy.
    private var isWaiting = false

    /// Builds without a feed in Info.plist never look for updates.
    var isAvailable: Bool { controller != nil }

    var isAutomatic: Bool {
        get { controller?.updater.automaticallyChecksForUpdates ?? false }
        set {
            controller?.updater.automaticallyChecksForUpdates = newValue
            controller?.updater.automaticallyDownloadsUpdates = newValue
        }
    }

    var menuTitle: String {
        if install != nil { return "Install Update and Relaunch" }
        return isWaiting ? "Update Available…" : "Check for Updates…"
    }

    func start() {
        guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
    }

    @objc func check() {
        if let install { return install() }
        NSApp.activate(ignoringOtherApps: true)
        controller?.checkForUpdates(nil)
    }

    /// Call when the note, the login screen or the editor goes away.
    func installIfIdle() {
        guard let install, isAutomatic, !isBusy() else { return }
        install()
    }

    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem, immediateInstallationBlock: @escaping () -> Void) -> Bool {
        install = immediateInstallationBlock
        DispatchQueue.main.async { self.installIfIdle() }
        return true
    }

    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        !isBusy()
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        isWaiting = !handleShowingUpdate
    }

    func standardUserDriverWillFinishUpdateSession() {
        isWaiting = false
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = NoteModel()
    private var statusItem: NSStatusItem!
    /// One note per display, since every display has its own menu bar.
    private var notePanels: [NSPanel] = []
    private var editorWindow: NSWindow?
    private var isVisible = false
    private var keepAwake = UserDefaults.standard.object(forKey: "keepAwake") as? Bool ?? true
    private var sleepAssertion = IOPMAssertionID(0)
    private lazy var hotKey = HotKey { [weak self] in self?.toggleNote() }
    private var hoverTimer: Timer?
    private var fadedPanels = Set<ObjectIdentifier>()
    private let updates = Updates()
    private let dimmer = Dimmer()
    private let battery = Battery()
    private var batteryGuard = UserDefaults.standard.bool(forKey: "batteryGuard")
    private var dimWhenIdle = UserDefaults.standard.bool(forKey: "dimWhenIdle")
    /// When the note comes down by itself, if a timer is running.
    private var hideAt = UserDefaults.standard.object(forKey: "hideAt") as? Date
    private var hideTimer: Timer?
    /// Set when a handsoff:// link has spoken, so that restoring the last state does not override it.
    private var receivedLink = false

    // Fake login screen
    private let lock = LockModel()
    private var lockPanels: [LockPanel] = []
    private var lockMonitor: Any?
    private var resignObserver: NSObjectProtocol?
    /// The app that had focus before the login screen took it, so focus can go back.
    private var previousApp: NSRunningApplication?
    /// When somebody tried a password. Kept until the user has seen the report.
    private var attempts: [Date] = []
    private var reportWindow: NSPanel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        for type in ["otf", "ttf"] {
            for url in Bundle.main.urls(forResourcesWithExtension: type, subdirectory: nil) ?? [] {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
        for style in FontStyle.all where style.availableName == nil {
            NSLog("Hands Off: no font loaded for style %@, using Marker Felt", style.id)
        }

        _ = hotKey // registers the global shortcut
        installEditMenu()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        NotificationCenter.default.addObserver(
            self, selector: #selector(reposition),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )

        dimmer.bright = { [weak self] in
            guard let self, !self.model.fakeLogin else { return [] }
            return self.notePanels + [self.editorWindow].compactMap { $0 }.filter(\.isVisible)
        }
        battery.changed = { [weak self] in self?.updateSleepAssertion() }
        battery.start()
        updates.isBusy = { [weak self] in
            guard let self else { return false }
            return self.isVisible || self.editorWindow?.isVisible == true || self.reportWindow != nil
        }

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(checkTimer), name: NSWorkspace.didWakeNotification, object: nil
        )

        updateIcon()
        // Show on first launch, afterwards remember the last state. A timer that ran out while
        // the app was closed has done its job: the note stays down.
        var restore = UserDefaults.standard.object(forKey: "visible") as? Bool ?? true
        if let hideAt, hideAt <= Date() {
            setTimer(nil)
            restore = false
            UserDefaults.standard.set(false, forKey: "visible")
        } else {
            setTimer(hideAt)
        }
        if restore {
            // Give the status item a moment to get its place in the menu bar.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                if !self.receivedLink { self.setVisible(true) }
            }
        }
        // After the note, so that the updater knows whether it is showing.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.updates.start() }
    }

    /// The app has no visible menu bar of its own, but text fields still route ⌘A, ⌘C, ⌘V,
    /// ⌘X and ⌘Z through the main menu, so the edit window needs an Edit menu to exist.
    private func installEditMenu() {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let main = NSMenu()
        let item = NSMenuItem()
        item.submenu = edit
        main.addItem(item)
        NSApp.mainMenu = main
    }

    func applicationWillTerminate(_ notification: Notification) {
        dimmer.stop()
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let what = model.fakeLogin ? "Login Screen" : "Note"
        let toggle = NSMenuItem(title: (isVisible ? "Hide " : "Show ") + what, action: #selector(toggleNote), keyEquivalent: "")
        toggle.target = self
        menu.addItem(toggle)

        if let hideAt {
            let until = NSMenuItem(title: "Hides at " + Timing.describe(hideAt), action: nil, keyEquivalent: "")
            until.indentationLevel = 1
            menu.addItem(until)
        }
        let timer = NSMenuItem(title: "Show For", action: nil, keyEquivalent: "")
        timer.submenu = timerMenu()
        menu.addItem(timer)

        let ready = NSMenuItem(title: "Ready-Made Notes", action: nil, keyEquivalent: "")
        // Without a submenu the item is greyed out: the login screen has no text to choose.
        if !model.fakeLogin { ready.submenu = readyMenu() }
        menu.addItem(ready)

        let edit = NSMenuItem(title: "Edit Note…", action: #selector(editNote), keyEquivalent: "")
        edit.target = self
        menu.addItem(edit)

        menu.addItem(.separator())

        let fake = NSMenuItem(title: "Fake Login Screen Instead of Note", action: #selector(toggleFakeLogin), keyEquivalent: "")
        fake.target = self
        fake.state = model.fakeLogin ? .on : .off
        menu.addItem(fake)

        let dim = NSMenuItem(title: "Dim Screen After a Minute", action: #selector(toggleDim), keyEquivalent: "")
        dim.target = self
        dim.state = dimWhenIdle ? .on : .off
        menu.addItem(dim)

        let awake = NSMenuItem(title: "Keep Awake While Showing", action: #selector(toggleKeepAwake), keyEquivalent: "")
        awake.target = self
        awake.state = keepAwake ? .on : .off
        menu.addItem(awake)

        if battery.exists {
            let guardItem = NSMenuItem(title: "But Not Below \(Battery.low)% Battery", action: keepAwake ? #selector(toggleBatteryGuard) : nil, keyEquivalent: "")
            guardItem.target = self
            guardItem.state = batteryGuard ? .on : .off
            guardItem.indentationLevel = 1
            menu.addItem(guardItem)
        }

        menu.addItem(.separator())

        let login = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)

        if updates.isAvailable {
            let automatic = NSMenuItem(title: "Update Automatically", action: #selector(toggleUpdates), keyEquivalent: "")
            automatic.target = self
            automatic.state = updates.isAutomatic ? .on : .off
            menu.addItem(automatic)

            let check = NSMenuItem(title: updates.menuTitle, action: #selector(Updates.check), keyEquivalent: "")
            check.target = updates
            menu.addItem(check)
        }

        let help = NSMenuItem(title: "Help", action: nil, keyEquivalent: "")
        let helpMenu = NSMenu()
        helpMenu.addItem(NSMenuItem(title: "Hands Off \(Self.version)", action: nil, keyEquivalent: ""))
        helpMenu.addItem(.separator())
        for (title, action) in [
            ("What's New…", #selector(showChangelog)),
            ("Report a Bug…", #selector(reportBug)),
            ("Suggest an Idea…", #selector(suggestIdea)),
        ] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            helpMenu.addItem(item)
        }
        help.submenu = helpMenu
        menu.addItem(help)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Hands Off", action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""))
    }

    private func timerMenu() -> NSMenu {
        let menu = NSMenu()
        for (title, minutes) in Timing.choices {
            let item = NSMenuItem(title: title, action: #selector(startTimer), keyEquivalent: "")
            item.target = self
            item.representedObject = minutes
            menu.addItem(item)
        }
        if hideAt != nil {
            menu.addItem(.separator())
            let cancel = NSMenuItem(title: "Keep Showing Until Hidden", action: #selector(cancelTimer), keyEquivalent: "")
            cancel.target = self
            menu.addItem(cancel)
        }
        return menu
    }

    private func readyMenu() -> NSMenu {
        func item(_ title: String, _ action: Selector, _ value: Any, checked: Bool = false) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = value
            item.state = checked ? .on : .off
            return item
        }
        let menu = NSMenu()
        for text in ReadyNote.all {
            menu.addItem(item(ReadyNote.title(text), #selector(useNote), text, checked: text == model.text))
        }
        let back = NSMenuItem(title: "Back In", action: nil, keyEquivalent: "")
        let times = NSMenu()
        for (title, minutes) in ReadyNote.breaks { times.addItem(item(title, #selector(useBreak), minutes)) }
        back.submenu = times
        menu.addItem(back)

        if let own = ReadyNote.isReadyMade(model.text) ? model.ownText : model.text {
            menu.addItem(.separator())
            menu.addItem(item("Yours: " + ReadyNote.title(own), #selector(useNote), own, checked: own == model.text))
        }
        return menu
    }

    @objc private func useNote(_ sender: NSMenuItem) {
        guard let text = sender.representedObject as? String else { return }
        model.use(text)
        if !isVisible { setVisible(true) }
    }

    @objc private func useBreak(_ sender: NSMenuItem) {
        guard let minutes = sender.representedObject as? Int else { return }
        putUpBack(in: minutes, show: true)
    }

    @objc private func startTimer(_ sender: NSMenuItem) {
        guard let minutes = sender.representedObject as? Int else { return }
        setTimer(Date().addingTimeInterval(Double(minutes) * 60))
        if !isVisible { setVisible(true) }
    }

    @objc private func cancelTimer() {
        setTimer(nil)
    }

    /// "Back at 14:30" goes up, and comes down again at 14:30. The editor only changes what is
    /// showing already; the menu also shows the note.
    fileprivate func putUpBack(in minutes: Int, show: Bool) {
        let time = ReadyNote.backTime(in: minutes)
        model.use(ReadyNote.back(at: time))
        if isVisible || show { setTimer(time) }
        if show && !isVisible { setVisible(true) }
    }

    private func updateIcon() {
        statusItem.button?.image = Self.stopSign(filled: isVisible)
        statusItem.button?.setAccessibilityLabel(model.fakeLogin ? "Hands Off login screen" : "Hands Off note")
    }

    /// A small stop sign for the menu bar: solid while the note is showing, outlined when hidden.
    private static func stopSign(filled: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let center = CGPoint(x: rect.midX, y: rect.midY)
            // Spelled out step by step: newer Swift toolchains time out on the one-line version.
            let inset: Double = filled ? 7.5 : 6.9
            let radius = CGFloat(inset / cos(Double.pi / 8))
            let sign = NSBezierPath()
            for i in 0..<8 {
                let angle = Double.pi / 8 + Double(i) * Double.pi / 4
                let point = CGPoint(x: center.x + radius * CGFloat(cos(angle)), y: center.y + radius * CGFloat(sin(angle)))
                if i == 0 { sign.move(to: point) } else { sign.line(to: point) }
            }
            sign.close()
            let bar = NSBezierPath(roundedRect: NSRect(x: 5, y: 7.75, width: 8, height: 2.5), xRadius: 0.6, yRadius: 0.6)

            NSColor.black.set()
            if filled {
                sign.fill()
                NSGraphicsContext.current?.compositingOperation = .destinationOut
                bar.fill()
            } else {
                sign.lineWidth = 1.3
                sign.stroke()
                bar.fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    // MARK: Note

    @objc private func toggleNote() {
        setVisible(!isVisible)
    }

    private func setVisible(_ visible: Bool) {
        isVisible = visible
        UserDefaults.standard.set(visible, forKey: "visible")
        updateIcon()
        updateSleepAssertion()
        updateDimmer()

        if visible {
            if model.fakeLogin {
                presentLock()
            } else {
                reposition()
                DispatchQueue.main.async { self.model.shown = true }
                startHoverTracking()
            }
        } else {
            setTimer(nil)
            model.shown = false
            hoverTimer?.invalidate()
            hoverTimer = nil
            endLock()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                guard !self.isVisible else { return }
                self.notePanels.forEach { $0.orderOut(nil) }
                self.lockPanels.forEach { $0.orderOut(nil) }
                self.lockPanels = []
                self.showReport()
                self.updates.installIfIdle()
            }
        }
    }

    /// Switch between the note and the fake login screen. If one is showing, the other takes its place.
    @objc private func toggleFakeLogin() {
        if isVisible {
            model.shown = false
            hoverTimer?.invalidate()
            hoverTimer = nil
            endLock()
            notePanels.forEach { $0.orderOut(nil) }
            lockPanels.forEach { $0.orderOut(nil) }
            lockPanels = []
        }
        model.fakeLogin.toggle()
        updateIcon()
        dimmer.stop() // the note and the login screen go dark in different ways
        if isVisible { setVisible(true) }
    }

    /// The notes ignore the mouse so clicks reach whatever is underneath, which also means
    /// they get no hover events. Poll the pointer instead and fade a note while it is under it.
    private func startHoverTracking() {
        hoverTimer?.invalidate()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.updateHover() }
        RunLoop.main.add(timer, forMode: .common)
        hoverTimer = timer
    }

    private func updateHover() {
        let mouse = NSEvent.mouseLocation
        for panel in notePanels {
            let frame = panel.frame
            let paper = NSRect(
                x: frame.midX - Layout.note.width / 2,
                y: frame.maxY - Layout.overlap - Layout.note.height,
                width: Layout.note.width,
                height: Layout.note.height + Layout.overlap
            )
            let id = ObjectIdentifier(panel)
            let hovering = paper.contains(mouse)
            guard hovering != fadedPanels.contains(id) else { continue }
            if hovering { fadedPanels.insert(id) } else { fadedPanels.remove(id) }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                panel.animator().alphaValue = hovering ? 0.15 : 1
            }
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: Layout.window),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: NoteView(model: model))
        return panel
    }

    // MARK: Fake login screen

    /// Cover every display with the fake login screen and take the keyboard, so typing ends up
    /// in the fake password field and not in the apps underneath.
    private func presentLock() {
        guard lockMonitor == nil else { return } // already showing
        if let front = NSWorkspace.shared.frontmostApplication, front != NSRunningApplication.current {
            previousApp = front
        }
        lock.typed = 0
        lock.shown = false
        // Hide the Dock and menu bar and block ⌘Tab while this app is in front. ⌘⌥Esc still works.
        NSApp.presentationOptions = [.hideDock, .hideMenuBar, .disableProcessSwitching]
        reposition()

        lockMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.lockKey(event) // nil swallows the key
        }
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.focusLock() }

        DispatchQueue.main.async { self.lock.shown = true }
    }

    /// Release the keyboard and the Dock and menu bar. The panels fade out and are removed by the caller.
    private func endLock() {
        guard lockMonitor != nil else { return }
        lock.shown = false
        if let lockMonitor { NSEvent.removeMonitor(lockMonitor) }
        lockMonitor = nil
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
        NSApp.presentationOptions = []
        lockPanels.forEach { $0.ignoresMouseEvents = true } // clicks reach the apps again right away
        previousApp?.activate(options: [])
        previousApp = nil
    }

    /// Bring the app to the front with the display under the pointer as key window.
    private func focusLock() {
        NSApp.activate(ignoringOtherApps: true)
        let mouse = NSEvent.mouseLocation
        let panel = lockPanels.first { $0.frame.contains(mouse) } ?? lockPanels.first
        panel?.makeKeyAndOrderFront(nil)
    }

    private func makeLockPanel(for screen: NSScreen) -> LockPanel {
        let panel = LockPanel(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        let wallpaper = NSWorkspace.shared.desktopImageURL(for: screen).flatMap { NSImage(contentsOf: $0) }
        panel.contentView = NSHostingView(rootView: LockView(
            lock: lock,
            wallpaper: wallpaper,
            userName: NSFullUserName(),
            avatar: CBIdentity(name: NSUserName(), authority: CBIdentityAuthority.default())?.image,
            touchID: Self.hasTouchID,
            submit: { [weak self] in self?.submitPassword() },
            exit: { [weak self] in self?.setVisible(false) }
        ))
        panel.setFrame(screen.frame, display: true)
        return panel
    }

    /// True on a Mac that has Touch ID with at least one finger set up.
    private static var hasTouchID: Bool {
        let context = LAContext()
        var error: NSError?
        return context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) && context.biometryType == .touchID
    }

    private func repositionLock() {
        guard isVisible else { return }
        lockPanels.forEach { $0.orderOut(nil) }
        lockPanels = NSScreen.screens.map(makeLockPanel)
        lockPanels.forEach { $0.orderFrontRegardless() }
        focusLock()
    }

    /// Typing goes into the fake password field. Nothing is stored and nothing is ever accepted.
    private func lockKey(_ event: NSEvent) -> NSEvent? {
        guard event.window is LockPanel else { return event }
        switch Int(event.keyCode) {
        case kVK_Return, kVK_ANSI_KeypadEnter:
            submitPassword()
        case kVK_Delete, kVK_ForwardDelete:
            lock.typed = event.modifierFlags.contains(.option) ? 0 : max(0, lock.typed - 1)
        default:
            guard event.modifierFlags.intersection([.command, .control]).isEmpty else { break }
            let printable = (event.characters ?? "").unicodeScalars.filter {
                $0.value >= 0x20 && $0.value != 0x7F && !(0xF700...0xF8FF).contains($0.value)
            }
            lock.typed = min(40, lock.typed + printable.count)
        }
        return nil
    }

    /// Every password is wrong: clear the field and shake it, like the real thing.
    private func submitPassword() {
        guard lock.typed > 0 else { return }
        lock.typed = 0
        lock.failures += 1
        attempts.append(Date())
    }

    /// Tell the user about the passwords people tried, if anybody did.
    private func showReport() {
        guard !attempts.isEmpty else { return }
        reportWindow?.close()
        let size = ReportView.size
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: ReportView(attempts: attempts) { [weak self] in self?.closeReport() })
        let mouse = NSEvent.mouseLocation
        if let area = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame {
            panel.setFrame(NSRect(x: area.maxX - size.width - 20, y: area.maxY - size.height - 20, width: size.width, height: size.height), display: true)
        }
        panel.orderFrontRegardless()
        reportWindow = panel
    }

    private func closeReport() {
        attempts = []
        reportWindow?.close()
        reportWindow = nil
        updates.installIfIdle()
    }

    // MARK: Note panels

    @objc private func reposition() {
        if model.fakeLogin {
            repositionLock()
        } else {
            repositionNotes()
        }
    }

    /// Hang a note from the menu bar of every display, centred horizontally.
    private func repositionNotes() {
        let screens = NSScreen.screens
        while notePanels.count > screens.count { notePanels.removeLast().orderOut(nil) }
        while notePanels.count < screens.count { notePanels.append(makePanel()) }

        let size = Layout.window
        for (panel, screen) in zip(notePanels, screens) {
            let bounds = screen.frame
            let x = bounds.midX - size.width / 2
            // Flush with the top of the screen, so the tape sticks over the menu bar.
            let top = bounds.maxY
            panel.setFrame(NSRect(x: x, y: top - size.height, width: size.width, height: size.height), display: true)
            if isVisible { panel.orderFrontRegardless() }
        }
    }

    // MARK: Editor

    @objc private func editNote() {
        if editorWindow == nil {
            let window = NSWindow(
                contentRect: .zero,
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.title = "Edit Note"
            window.isReleasedWhenClosed = false
            // The note sits at status-bar level; keep the editor one above so it is never covered.
            window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
            window.contentView = NSHostingView(
                rootView: EditorView(model: model, hotKey: hotKey, back: { [weak self] in self?.putUpBack(in: $0, show: false) }) { [weak window] in window?.close() }
            )
            window.setContentSize(window.contentView!.fittingSize)
            window.center()
            NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: window, queue: .main
            ) { [weak self] _ in
                if self?.hotKey.recording == true { self?.hotKey.stopRecording() }
                // The window counts as visible until it has closed.
                DispatchQueue.main.async { self?.updates.installIfIdle() }
            }
            editorWindow = window
        }
        // The login screen would cover the editor, so only the note shows up as a live preview.
        if !isVisible && !model.fakeLogin { setVisible(true) }
        NSApp.activate(ignoringOtherApps: true)
        editorWindow?.makeKeyAndOrderFront(nil)
    }

    // MARK: Timer

    /// Take the note down at `date`, or stop the timer with nil. Hiding the note by hand stops it too.
    private func setTimer(_ date: Date?) {
        hideTimer?.invalidate()
        hideTimer = nil
        hideAt = date
        if let date {
            UserDefaults.standard.set(date, forKey: "hideAt")
            let timer = Timer(fire: date, interval: 0, repeats: false) { [weak self] _ in self?.checkTimer() }
            RunLoop.main.add(timer, forMode: .common)
            hideTimer = timer
        } else {
            UserDefaults.standard.removeObject(forKey: "hideAt")
        }
    }

    /// Also runs after the Mac wakes up, in case the time passed while it slept.
    @objc private func checkTimer() {
        guard let hideAt, hideAt <= Date() else { return }
        setTimer(nil)
        if isVisible { setVisible(false) }
    }

    // MARK: Links

    /// `handsoff://show`, `handsoff://hide` and `handsoff://toggle`. `show` also takes `text`,
    /// `style`, `ink`, `paper`, `mode` (note or login), and `for` (30m, 2h) or `until` (14:30).
    func application(_ application: NSApplication, open urls: [URL]) {
        urls.forEach(handle)
    }

    private func handle(_ url: URL) {
        guard url.scheme?.lowercased() == "handsoff", let command = url.host?.lowercased() else { return }
        receivedLink = true
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }

        switch command {
        case "hide":
            if isVisible { setVisible(false) }
        case "toggle":
            toggleNote()
        case "show":
            var until: Date?
            if let length = value("for") {
                guard let minutes = Timing.minutes(length) else { return NSLog("Hands Off: cannot read for=%@", length) }
                until = Date().addingTimeInterval(Double(minutes) * 60)
            } else if let time = value("until") {
                guard let date = Timing.next(time) else { return NSLog("Hands Off: cannot read until=%@", time) }
                until = date
            }
            switch value("mode")?.lowercased() {
            case "login" where !model.fakeLogin, "note" where model.fakeLogin: toggleFakeLogin()
            default: break
            }
            if let text = value("text"), !text.isEmpty { model.use(text.replacingOccurrences(of: "\\n", with: "\n")) }
            if let style = FontStyle.all.first(where: { $0.id.lowercased() == value("style")?.lowercased() }) { model.styleName = style.id }
            if let ink = InkColor.all.first(where: { $0.id.lowercased() == value("ink")?.lowercased() }) { model.inkName = ink.id }
            if let paper = PaperColor.all.first(where: { $0.id.lowercased() == value("paper")?.lowercased() }) { model.colorName = paper.id }
            if let until { setTimer(until) }
            if !isVisible { setVisible(true) }
        default:
            NSLog("Hands Off: unknown link command %@", command)
        }
    }

    // MARK: Keep awake

    @objc private func toggleKeepAwake() {
        keepAwake.toggle()
        UserDefaults.standard.set(keepAwake, forKey: "keepAwake")
        updateSleepAssertion()
    }

    @objc private func toggleBatteryGuard() {
        batteryGuard.toggle()
        UserDefaults.standard.set(batteryGuard, forKey: "batteryGuard")
        updateSleepAssertion()
    }

    @objc private func toggleDim() {
        dimWhenIdle.toggle()
        UserDefaults.standard.set(dimWhenIdle, forKey: "dimWhenIdle")
        updateDimmer()
    }

    private func updateDimmer() {
        if isVisible && dimWhenIdle { dimmer.start() } else { dimmer.stop() }
    }

    /// Hold off display sleep (and with it the screen saver and idle lock) while the note is
    /// showing. The system drops the assertion by itself if the app quits or crashes.
    private func updateSleepAssertion() {
        let wanted = isVisible && keepAwake && !(batteryGuard && battery.isLow)
        if wanted && sleepAssertion == 0 {
            let result = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "Hands Off note is showing" as CFString,
                &sleepAssertion
            )
            if result != kIOReturnSuccess {
                sleepAssertion = 0
                NSLog("Hands Off: could not keep the display awake (%d)", result)
            }
        } else if !wanted && sleepAssertion != 0 {
            IOPMAssertionRelease(sleepAssertion)
            sleepAssertion = 0
        }
    }

    // MARK: Updates and feedback

    private static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    private static let repository = "https://github.com/benskaa/hands-off"

    @objc private func toggleUpdates() {
        updates.isAutomatic.toggle()
        updates.installIfIdle()
    }

    @objc private func showChangelog() {
        open("/blob/main/CHANGELOG.md")
    }

    /// Opens a GitHub form with the app and macOS versions filled in. Nothing is sent until the
    /// user submits it.
    @objc private func reportBug() {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        open("/issues/new", [
            "template": "bug.yml",
            "version": Self.version,
            "macos": "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
        ])
    }

    @objc private func suggestIdea() {
        open("/issues/new", ["template": "idea.yml"])
    }

    private func open(_ path: String, _ query: [String: String] = [:]) {
        guard var url = URLComponents(string: Self.repository + path) else { return }
        if !query.isEmpty { url.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        if let url = url.url { NSWorkspace.shared.open(url) }
    }

    // MARK: Login item

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't change the login setting"
            alert.informativeText = error.localizedDescription
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
