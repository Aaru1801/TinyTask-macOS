import Cocoa
import SwiftUI
import Combine

// MARK: - Window controller

final class RecordingHUDController {
    private var window: NSPanel?
    private let recorder: Recorder
    private let onDiscard: () -> Void
    private let onStop:    () -> Void
    private weak var state: AppState?

    init(recorder: Recorder,
         state: AppState?,
         onDiscard: @escaping () -> Void,
         onStop: @escaping () -> Void) {
        self.recorder = recorder
        self.state = state
        self.onDiscard = onDiscard
        self.onStop = onStop
    }

    func show() {
        if window == nil { create() }
        position()
        window?.alphaValue = 0
        window?.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.18
            self.window?.animator().alphaValue = 1
        }
    }

    func hide() {
        guard let win = window else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.18
            win.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            self?.window?.orderOut(nil)
        })
    }

    private func create() {
        let view = RecordingHUDView(
            recorder: recorder,
            state: state,
            onDiscard: onDiscard,
            onStop: onStop
        )
        let host = NSHostingView(rootView: view)
        let fitting = host.fittingSize
        let w: CGFloat = fitting.width  > 0 ? fitting.width  : 320
        let h: CGFloat = fitting.height > 0 ? fitting.height : 240

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: w, height: h),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true

        // The HUD floats over the live desktop — the one place real Liquid Glass
        // refraction shines. Host the SwiftUI body INSIDE an NSGlassEffectView so
        // the glass samples real content behind it (macOS 26+); fall back to the
        // HUD vibrancy material on earlier systems.
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = 24
            glass.contentView = host
            panel.contentView = glass
        } else {
            let fx = NSVisualEffectView()
            fx.material = .hudWindow
            fx.blendingMode = .behindWindow
            fx.state = .active
            fx.wantsLayer = true
            fx.layer?.cornerRadius = 24
            fx.layer?.masksToBounds = true
            host.frame = fx.bounds
            host.autoresizingMask = [.width, .height]
            fx.addSubview(host)
            panel.contentView = fx
        }
        window = panel
    }

    private func position() {
        guard let win = window else { return }
        // Position on the screen the user is actually working on.
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
            ?? NSScreen.main
        guard let screen else { return }
        let visible = screen.visibleFrame
        let size = win.frame.size
        // Top-right with menu-bar gap.
        let x = visible.maxX - size.width - 24
        let y = visible.maxY - size.height - 12
        win.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: size), display: true)
    }
}

// MARK: - View

struct RecordingHUDView: View {
    @ObservedObject var recorder: Recorder
    weak var state: AppState?
    let onDiscard: () -> Void
    let onStop:  () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The actual configured "stop recording" hotkey — pressing record again toggles off.
    private var stopHotkeyName: String {
        state?.recordHotkey.name ?? "F6"
    }
    /// The "stop everything" hotkey, shown as the discard shortcut affordance.
    private var emergencyHotkeyName: String {
        state?.stopHotkey.name ?? "F7"
    }

    private var minutes: String { String(format: "%02d", Int(recorder.liveDuration) / 60) }
    private var seconds: String { String(format: "%02d", Int(recorder.liveDuration) % 60) }
    private var hundredths: String {
        String(format: "%02d", Int((recorder.liveDuration - floor(recorder.liveDuration)) * 100))
    }

    /// How busy the last half-second was, 0…1. It drives the orb's wave.
    private var inputLevel: Double {
        let cutoff = recorder.liveDuration - 0.5
        var recent = 0
        for event in recorder.events.reversed() {
            if event.time < cutoff { break }
            recent += 1
        }
        return min(1, Double(recent) / 30)
    }

    var body: some View {
        let s = recorder.liveStats
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    RecDot(size: 8)
                    Text("Recording")
                        .typo(.label)
                        .foregroundStyle(Brand.onGlass)
                }
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(Color.white.opacity(0.08), in: Capsule())
                Spacer()
                Text("TinyRecorder")
                    .typo(.caption)
                    .foregroundStyle(Brand.onGlassMuted)
            }

            // The orb is the recording's presence; its wave follows your input.
            HStack(alignment: .center, spacing: 14) {
                DotOrb(size: 76, level: inputLevel, active: true, tint: Brand.rec, ink: Brand.onGlass)
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text("\(minutes):\(seconds)")
                        .typo(.timer)
                        .foregroundStyle(Brand.onGlass)
                    Text(".\(hundredths)")
                        .typo(.statusLine)
                        .monospacedDigit()
                        .foregroundStyle(Brand.onGlassMuted)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .contentTransition(reduceMotion ? .identity : .numericText())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Recording duration")
                .accessibilityValue("\(Int(recorder.liveDuration)) seconds")
                Spacer(minLength: 0)
            }

            VStack(spacing: 8) {
                LiveWaveform(events: recorder.events)
                    .frame(height: 28)
                    .accessibilityHidden(true)
                HStack {
                    Text("Input activity")
                    Spacer()
                    Text("\(recorder.eventCount) events")
                        .monospacedDigit()
                }
                .typo(.caption)
                .foregroundStyle(Brand.onGlassMuted)
            }
            .padding(12)
            .glassTile()

            HStack(spacing: 8) {
                HUDStat(value: s.clicks, label: "Clicks", signal: Brand.signalClick)
                HUDStat(value: s.keys, label: "Keys", signal: Brand.signalKey)
                HUDStat(value: s.scrolls, label: "Scrolls", signal: Brand.signalScroll)
                HUDStat(value: s.drags, label: "Drags", signal: Brand.signalDrag)
            }

            HStack(spacing: 8) {
                HUDButton(title: "Discard", icon: "trash", shortcut: emergencyHotkeyName, isStop: false, action: onDiscard)
                HUDButton(title: "Stop", icon: "stop.fill", shortcut: stopHotkeyName, isStop: true, action: onStop)
                    .help("Stop and save recording")
            }
        }
        .padding(16)
        .frame(width: 344)
        .fixedSize(horizontal: false, vertical: true)
        .glassPanel()
        // Glass floats over the desktop, so it is dark in both themes.
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - HUD pieces

private struct LiveWaveform: View {
    let events: [RecordedEvent]

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            // Show the last ~100 events as vertical bars sliding across: few
            // enough that each tick stays a separate mark.
            let recent = Array(events.suffix(100))
            let count = max(1, recent.count)

            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Brand.glassLine)
                    .frame(height: 1)

                ForEach(0..<recent.count, id: \.self) { i in
                    let ev = recent[i]
                    let x = (CGFloat(i) / CGFloat(count)) * w
                    let isImpact = Brand.isImpact(ev.kind)
                    RoundedRectangle(cornerRadius: 1, style: .continuous)
                        .fill(Brand.eventColor(ev.kind))
                        .frame(
                            width: isImpact ? 2 : 1.2,
                            height: isImpact ? h : h * 0.45
                        )
                        .offset(x: x)
                }
            }
            .frame(height: h)
            .clipped()
        }
    }
}

private struct HUDStat: View {
    let value: Int
    let label: String
    /// The signal colour this count shares with its ticks in the waveform.
    let signal: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(value)")
                .typo(.stat)
                .foregroundStyle(Brand.onGlass)
                .contentTransition(reduceMotion ? .identity : .numericText())
                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: value)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            HStack(spacing: 5) {
                Circle()
                    .fill(signal)
                    .frame(width: 6, height: 6)
                Text(label)
                    .typo(.caption)
                    .foregroundStyle(Brand.onGlassMuted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 9)
        .padding(.vertical, 10)
        .glassTile(cornerRadius: 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(value) \(label)")
    }
}

private struct HUDButton: View {
    let title: String
    let icon: String
    let shortcut: String
    /// Stop is the one filled control on the panel; Discard stays quiet.
    let isStop: Bool
    let action: () -> Void

    @State private var hovered = false

    private var fill: Color {
        if isStop { return Brand.reject.opacity(hovered ? 0.85 : 1) }
        return Color.white.opacity(hovered ? 0.13 : 0.08)
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 13.5, weight: .medium))
                Spacer(minLength: 0)
                KeyCapView(text: shortcut, size: .sm, variant: isStop ? .onInk : .glass)
            }
            .foregroundStyle(isStop ? Brand.onReject : Brand.onGlass)
            .padding(.leading, 16)
            .padding(.trailing, 10)
            .frame(height: 40)
            .frame(maxWidth: .infinity)
            .background(fill, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityLabel(isStop ? "Stop and save recording" : "Discard recording")
        .accessibilityHint("Shortcut \(shortcut)")
    }
}