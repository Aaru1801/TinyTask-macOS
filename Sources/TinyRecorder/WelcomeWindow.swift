import Cocoa
import SwiftUI
import ApplicationServices
import IOKit.hid

final class WelcomeWindowController: NSWindowController, NSWindowDelegate {
    private var onClose: (() -> Void)?
    private var closed = false

    /// `onDone`: the user pressed "Get Started" (should close the window).
    /// `onClose`: the window closed by ANY means — Done button or the red
    /// close button. Fired exactly once.
    init(controller: MenuBarController, onDone: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.onClose = onClose
        let host = NSHostingController(
            rootView: WelcomeView(controller: controller, onDone: onDone)
                .frame(width: 600, height: 600)
        )
        let win = NSWindow(contentViewController: host)
        win.title = "Welcome to TinyRecorder"
        win.setContentSize(NSSize(width: 600, height: 600))
        win.styleMask = [.titled, .closable, .fullSizeContentView]
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        win.isReleasedWhenClosed = false
        win.backgroundColor = Brand.bgNSColor
        win.center()
        super.init(window: win)
        win.delegate = self
    }

    required init?(coder: NSCoder) { fatalError() }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard !closed else { return }
        closed = true
        onClose?()
        onClose = nil
    }
}

/// True when macOS Input Monitoring is granted (separate from Accessibility).
func inputMonitoringGranted() -> Bool {
    IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
}

private enum Step: Int, CaseIterable {
    case welcome
    case permissions
    case hotkeys
    case ready

    var title: String {
        switch self {
        case .welcome:     return "Welcome"
        case .permissions: return "Permissions"
        case .hotkeys:     return "Hotkeys"
        case .ready:       return "Ready"
        }
    }
}

private struct WelcomeView: View {
    let controller: MenuBarController
    let onDone: () -> Void

    @State private var step: Step = .welcome
    @State private var accessibility: Bool = AXIsProcessTrusted()
    @State private var inputMonitoring: Bool = inputMonitoringGranted()
    @State private var refreshTimer: Timer?

    var body: some View {
        ZStack {
            Brand.bg
                .ignoresSafeArea()

            VStack(spacing: 0) {
                StepIndicator(current: step)
                    .padding(.top, 36)

                Spacer(minLength: 0)

                Group {
                    switch step {
                    case .welcome:     WelcomeStep()
                    case .permissions: PermissionsStep(accessibility: $accessibility,
                                                       inputMonitoring: $inputMonitoring,
                                                       controller: controller)
                    case .hotkeys:     HotkeysStep(controller: controller)
                    case .ready:       ReadyStep(controller: controller, onDone: onDone)
                    }
                }
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .move(edge: .trailing)),
                    removal: .opacity.combined(with: .move(edge: .leading))
                ))
                .padding(.horizontal, 40)

                Spacer(minLength: 0)

                // Bottom controls: one primary pill, on the right.
                HStack(spacing: 8) {
                    if step != .welcome {
                        Button("Back") { withAnimation(.spring(response: 0.4)) { step = Step(rawValue: step.rawValue - 1) ?? .welcome } }
                            .buttonStyle(PillButtonStyle(size: .large))
                    }
                    Spacer()
                    if step == .ready {
                        Button {
                            onDone()
                        } label: {
                            Text("Get started").frame(minWidth: 110)
                        }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(PillButtonStyle(kind: .primary, size: .large))
                    } else {
                        // Never trap the user: permissions can be skipped and
                        // granted later from Settings.
                        if step == .permissions && !(accessibility && inputMonitoring) {
                            Button("Skip for now") {
                                withAnimation(.spring(response: 0.4)) { step = .hotkeys }
                            }
                            .buttonStyle(PillButtonStyle(kind: .ghost, size: .large))
                        }
                        Button {
                            withAnimation(.spring(response: 0.4)) {
                                step = Step(rawValue: step.rawValue + 1) ?? .ready
                            }
                        } label: {
                            Text(nextLabel).frame(minWidth: 90)
                        }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(PillButtonStyle(kind: .primary, size: .large))
                        .disabled(step == .permissions && !(accessibility && inputMonitoring))
                    }
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 24)
            }
        }
        .onAppear { startRefresh() }
        .onDisappear { refreshTimer?.invalidate() }
    }

    private var nextLabel: String {
        switch step {
        case .welcome:     return "Next"
        case .permissions: return (accessibility && inputMonitoring) ? "Continue" : "Waiting…"
        case .hotkeys:     return "Next"
        case .ready:       return "Get started"
        }
    }

    private func startRefresh() {
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { _ in
            let ax = AXIsProcessTrusted()
            let im = inputMonitoringGranted()
            DispatchQueue.main.async {
                accessibility = ax
                inputMonitoring = im
            }
        }
    }
}

// MARK: - Steps

private struct WelcomeStep: View {
    var body: some View {
        VStack(spacing: 18) {
            BrandMark(size: 72)

            StepHeading(
                title: "Welcome to TinyRecorder",
                text: "The little macro recorder for macOS that's quietly doing your repetitive work."
            )

            VStack(alignment: .leading, spacing: 0) {
                FeatureRow(icon: "wave.3.right",
                           title: "Capture anything",
                           subtitle: "Mouse clicks, drags, scrolls, and the keyboard.")
                Hairline(soft: true)
                FeatureRow(icon: "infinity",
                           title: "Replay on demand",
                           subtitle: "Once, N times, or forever — at any speed.")
                Hairline(soft: true)
                FeatureRow(icon: "keyboard",
                           title: "Trigger from anywhere",
                           subtitle: "Assign a global hotkey to any macro.")
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: 440)
            .cardSurface()
        }
    }
}

private struct PermissionsStep: View {
    @Binding var accessibility: Bool
    @Binding var inputMonitoring: Bool
    let controller: MenuBarController

    var body: some View {
        VStack(spacing: 18) {
            StepSymbol(systemName: "lock.shield")

            StepHeading(
                title: "Two quick permissions",
                text: "macOS requires explicit consent to capture and post input events. We never see what you type or click outside of recordings you initiate."
            )

            VStack(spacing: 10) {
                PermissionCard(
                    title: "Accessibility",
                    subtitle: "Required to play back your recordings.",
                    granted: accessibility,
                    action: { controller.openAccessibilityPrefs() }
                )
                PermissionCard(
                    title: "Input Monitoring",
                    subtitle: "Required to record your inputs.",
                    granted: inputMonitoring,
                    action: { controller.openInputMonitoringPrefs() }
                )
            }
            .frame(maxWidth: 440)
        }
    }
}

private struct HotkeysStep: View {
    let controller: MenuBarController

    var body: some View {
        VStack(spacing: 18) {
            StepSymbol(systemName: "keyboard")

            StepHeading(
                title: "Global hotkeys",
                text: "Trigger recording, stop, and play from any app — without bringing TinyRecorder to the front. You can change these in Preferences."
            )

            VStack(alignment: .leading, spacing: 0) {
                HotkeyExplain(label: "Record / Stop", binding: controller.state.recordHotkey, systemImage: "record.circle")
                Hairline(soft: true)
                HotkeyExplain(label: "Stop everything", binding: controller.state.stopHotkey, systemImage: "stop.circle")
                Hairline(soft: true)
                HotkeyExplain(label: "Play current", binding: controller.state.playHotkey, systemImage: "play.circle")
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: 440)
            .cardSurface()

            Text("Each saved macro can also have its own hotkey from the card menu — set one and that macro plays from anywhere.")
                .typo(.caption)
                .foregroundStyle(Brand.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
        }
    }
}

private struct ReadyStep: View {
    let controller: MenuBarController
    let onDone: () -> Void

    private var countdownSentence: String {
        let secs = controller.state.countdownSeconds
        if secs > 0 {
            return "Click the menu-bar icon or this Dock icon to open the library. Press Record to capture your first macro — TinyRecorder will count down \(secs) second\(secs == 1 ? "" : "s") before it starts so you have time to switch to the right window."
        }
        return "Click the menu-bar icon or this Dock icon to open the library. Press Record to capture your first macro — recording starts immediately."
    }

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "checkmark")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Brand.pass)
                .frame(width: 72, height: 72)
                .background(Brand.passBg, in: Circle())

            StepHeading(title: "You're all set", text: countdownSentence)

            HStack(spacing: 8) {
                KeyCapView(text: controller.state.recordHotkey.name)
                Text("to record · ")
                KeyCapView(text: controller.state.playHotkey.name)
                Text("to play · ")
                KeyCapView(text: controller.state.stopHotkey.name)
                Text("to stop")
            }
            .typo(.caption)
            .foregroundStyle(Brand.muted)
            .padding(.top, 4)
        }
    }
}

// MARK: - Pieces

/// Where you are in the flow: done steps in ink, the current one an ink pill.
private struct StepIndicator: View {
    let current: Step

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Step.allCases, id: \.rawValue) { step in
                let now = step == current
                let done = step.rawValue < current.rawValue
                HStack(spacing: 6) {
                    Circle()
                        .fill(now ? Brand.onInk : (done ? Brand.ink : Brand.line))
                        .frame(width: 6, height: 6)
                    Text(step.title)
                        .typo(.pill)
                        .foregroundStyle(now ? Brand.onInk : (done ? Brand.ink : Brand.muted))
                }
                .padding(.horizontal, 11)
                .frame(height: 26)
                .background(now ? Brand.ink : Brand.surface2, in: Capsule())
            }
        }
        .animation(Brand.spring, value: current)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(current.rawValue + 1) of \(Step.allCases.count): \(current.title)")
    }
}

/// The symbol above a step's heading, on a quiet tile.
private struct StepSymbol: View {
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 28, weight: .regular))
            .foregroundStyle(Brand.ink)
            .frame(width: 72, height: 72)
            .background(Brand.surface2, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .accessibilityHidden(true)
    }
}

private struct StepHeading: View {
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: 10) {
            Text(title)
                .typo(.title)
                .foregroundStyle(Brand.ink)
            Text(text)
                .typo(.list)
                .foregroundStyle(Brand.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 440)
        }
    }
}

private struct FeatureRow: View {
    let icon: String
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Brand.ink)
                .frame(width: 32, height: 32)
                .background(Brand.surface2, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .typo(.control)
                    .foregroundStyle(Brand.ink)
                Text(subtitle)
                    .typo(.caption)
                    .foregroundStyle(Brand.muted)
            }
            Spacer()
        }
        .padding(.vertical, 12)
    }
}

private struct PermissionCard: View {
    let title: String
    let subtitle: String
    let granted: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: granted ? "checkmark" : "exclamationmark")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(granted ? Brand.pass : Brand.maybe)
                .frame(width: 28, height: 28)
                .background(granted ? Brand.passBg : Brand.maybeBg, in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .typo(.control)
                    .foregroundStyle(Brand.ink)
                Text(subtitle)
                    .typo(.caption)
                    .foregroundStyle(Brand.muted)
            }
            Spacer()
            if granted {
                StatusPill(text: "Granted", tone: .pass)
            } else {
                Button("Open Settings", action: action)
                    .buttonStyle(PillButtonStyle(size: .small))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .cardSurface()
    }
}

private struct HotkeyExplain: View {
    let label: String
    let binding: HotkeyBinding
    let systemImage: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Brand.ink)
                .frame(width: 32, height: 32)
                .background(Brand.surface2, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            Text(label)
                .typo(.control)
                .foregroundStyle(Brand.ink)
            Spacer()
            KeyCapView(text: binding.name)
        }
        .padding(.vertical, 12)
    }
}