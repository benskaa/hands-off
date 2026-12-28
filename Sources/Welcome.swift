// The welcome tour. Five steps, and the third one makes you press the real shortcut.
import AppKit
import SwiftUI

struct WelcomeView: View {
    @ObservedObject var model: NoteModel
    @ObservedObject var hotKey: HotKey
    @ObservedObject var options: Options
    let actions: Actions
    var done: () -> Void

    private enum Step: Int, CaseIterable { case hello, note, shortcut, switches, menuBar }
    /// How far the user has come with the shortcut.
    private enum Practice { case waiting, up, learned }

    @State private var step = Step.hello
    @State private var practice = Practice.waiting
    @State private var subject: Subject?
    @State private var held: NSEvent.ModifierFlags = []
    @State private var monitor: Any?

    private var shape: Subject {
        switch step {
        case .hello: return .hand
        case .note: return .wall
        case .shortcut:
            switch practice {
            case .waiting: return .key(KeyCaps.split(hotKey.label).key)
            case .up: return .burst
            case .learned: return .check
            }
        case .switches: return subject ?? .eye(options.keepAwake)
        case .menuBar: return .up
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Dots(subject: shape, middle: Look.middle)
            VStack(alignment: .leading, spacing: 0) {
                content
                Spacer(minLength: 0)
                buttons
            }
            .frame(width: Look.column, alignment: .leading)
            .padding(.leading, Look.margin)
            .padding(.top, 74)
            .padding(.bottom, 40)
            // In front of everything and wider than its place, because the old sheet turns as it falls.
            if step == .note {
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
        .onAppear {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
                held = event.modifierFlags
                return event
            }
        }
        .onDisappear { if let monitor { NSEvent.removeMonitor(monitor) } }
        .onChange(of: options.isShowing) { showing in
            guard step == .shortcut else { return }
            held = []
            if showing { practice = .up } else if practice == .up { practice = .learned }
        }
        .onChange(of: step) { step in
            subject = nil
            model.tourText = step == .shortcut ? "Good.\nNow press it again." : nil
        }
    }

    // MARK: Steps

    @ViewBuilder private var content: some View {
        switch step {
        case .hello:
            title("Hands Off")
            words("It keeps your Mac awake while it works, and keeps everyone else away from it.")
        case .note:
            title("Leave a note.")
            NoteControls(model: model, height: 82).padding(.top, 20)
        case .shortcut:
            switch practice {
            case .waiting:
                title(hotKey.label.isEmpty ? "Pick a shortcut." : "Now press this.")
                words("It works in every app. Press it before you walk away.")
                HStack(spacing: 18) {
                    if hotKey.recording || hotKey.label.isEmpty { ShortcutControl(hotKey: hotKey) } else { KeyCaps(label: hotKey.label, held: held, size: 52) }
                }
                .padding(.top, 28)
                if hotKey.unavailable && !hotKey.recording { words("Another app uses these keys. Pick other ones.") }
                if !hotKey.recording && !hotKey.label.isEmpty { Button("Use other keys") { hotKey.toggleRecording() }.buttonStyle(Plain()).padding(.top, 18) }
            case .up:
                title("There it is.")
                words("Press the same keys again to take it down.")
                KeyCaps(label: hotKey.label, held: held, size: 52).padding(.top, 28)
            case .learned:
                title("That's all of it.")
                words("Once to put it up, once to take it down.")
            }
        case .switches:
            title("While you're away.")
            VStack(alignment: .leading, spacing: 6) {
                SwitchRow(title: "Keep the Mac awake", detail: "While the note is up. The screen stays on.", isOn: $options.keepAwake, shape: { .eye($0) }, subject: $subject)
                SwitchRow(title: "Dim the screen", detail: "After a minute without a touch.", isOn: $options.dimWhenIdle, shape: { .moon($0) }, subject: $subject)
                SwitchRow(title: "Open at login", detail: "Hands Off starts with your Mac.", isOn: $options.opensAtLogin, shape: { .door($0) }, subject: $subject)
            }
            .padding(.top, 22)
        case .menuBar:
            title("It lives up there.")
            words("Look for the small taped-up note in the menu bar. Timers, ready-made notes and settings are in its menu.")
            VStack(alignment: .leading, spacing: 14) {
                fact("Leave the lid open.", "A MacBook sleeps when you close it.")
                fact("It is not a lock.", "When it matters, press ⌃⌘Q.")
            }
            .padding(.top, 28)
        }
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(Look.font(step == .hello ? 68 : 44))
            .kerning(step == .hello ? -2 : -1)
            .foregroundColor(.white)
            .fixedSize()
            .accessibilityAddTraits(.isHeader)
    }

    private func words(_ text: String) -> some View {
        Text(text)
            .font(Look.font(18))
            .lineSpacing(3)
            .foregroundColor(Look.grey)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 14)
    }

    private func fact(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(Look.font(17)).foregroundColor(.white)
            Text(detail).font(Look.font(15)).foregroundColor(Look.grey)
        }
    }

    // MARK: Buttons

    private var buttons: some View {
        HStack(spacing: 20) {
            switch step {
            case .hello: Button("Show me") { go(1) }.buttonStyle(Pill()).keyboardShortcut(.defaultAction)
            case .shortcut where practice != .learned: Button("Skip this") { go(1) }.buttonStyle(Pill(ghost: true))
            case .menuBar:
                Button("Done", action: done).buttonStyle(Pill()).keyboardShortcut(.defaultAction)
            default: Button("Continue") { go(1) }.buttonStyle(Pill()).keyboardShortcut(.defaultAction)
            }
            if step != .hello { Button("Back") { go(-1) }.buttonStyle(Plain()) }
            Spacer(minLength: 0)
            HStack(spacing: 7) {
                ForEach(Step.allCases, id: \.self) { Circle().fill($0 == step ? Color.white : Look.line).frame(width: 6, height: 6) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(step.rawValue + 1) of \(Step.allCases.count)")
        }
    }

    private func go(_ by: Int) {
        if hotKey.recording { hotKey.stopRecording() }
        practice = .waiting
        if let next = Step(rawValue: step.rawValue + by) { step = next }
    }
}
