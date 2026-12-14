import SwiftUI
import AppKit

// MARK: - Design tokens
//
// Names and values follow the TinyRecorder design system: near-black surfaces,
// light ink, pill controls, and one warm accent that means "playing". Dark is
// the reference theme; every colour carries its light value too.

enum Brand {
    // Surfaces. A card is `surface` — the same value as `bg` — inside a 1px
    // `line`: shape separates, not shade.
    static let bgNSColor = adaptiveNSColor(light: 0xFFFFFF, dark: 0x171717)
    static let bg        = Color(nsColor: bgNSColor)
    static let surface   = bg
    static let surface2  = adaptive(light: 0xF4F4F5, dark: 0x262626)
    static let surface3  = adaptive(light: 0xFAFAFA, dark: 0x1F1F1F)

    // Ink
    static let ink      = adaptive(light: 0x0A0A0A, dark: 0xECECEC)
    static let ink2     = adaptive(light: 0x3F3F46, dark: 0xD4D4D8)
    static let muted    = adaptive(light: 0x52525B, dark: 0xA1A1AA)
    static let onInk    = adaptive(light: 0xFFFFFF, dark: 0x0A0A0A)

    // Lines
    static let line     = adaptive(light: 0xE4E4E7, dark: 0x333333)
    static let lineSoft = adaptive(light: 0xF1F1F3, dark: 0x262626)

    // Accent — playback and nothing else.
    static let accent     = adaptive(light: 0xC2410C, dark: 0xF0743E)
    static let accentSoft = adaptive(light: 0xFFF7F2, dark: 0x2B1A12)
    static let accentInk  = adaptive(light: 0xFFFFFF, dark: 0x1A0D06)

    // Status
    static let pass     = adaptive(light: 0x15803D, dark: 0x4ADE80)
    static let passBg   = adaptive(light: 0xF0FDF4, dark: 0x12261A)
    static let maybe    = adaptive(light: 0xA16207, dark: 0xFACC15)
    static let maybeBg  = adaptive(light: 0xFEFCE8, dark: 0x29240F)
    static let reject   = adaptive(light: 0xB91C1C, dark: 0xF87171)
    static let rejectBg = adaptive(light: 0xFEF2F2, dark: 0x2C1515)
    /// Text on a `reject` fill. White fails on the dark theme's light red.
    static let onReject = adaptive(light: 0xFFFFFF, dark: 0x0A0A0A)
    /// Recording, by name.
    static let rec      = reject
    /// The record dot where it sits on an ink fill (the New recording button):
    /// the other theme's red, so it keeps 3:1 against ink.
    static let recOnInk = adaptive(light: 0xF87171, dark: 0xB91C1C)

    // Signal colours — event marks only (waveforms, timeline, legend).
    static let signalKey    = adaptive(light: 0x1D4ED8, dark: 0x60A5FA)
    static let signalClick  = adaptive(light: 0x15803D, dark: 0x4ADE80)
    static let signalAlt    = adaptive(light: 0xA16207, dark: 0xFACC15)
    static let signalDrag   = adaptive(light: 0x6D28D9, dark: 0xA78BFA)
    static let signalScroll = adaptive(light: 0x0E7490, dark: 0x22D3EE)
    static let signalMove   = adaptive(light: 0x71717A, dark: 0x71717A)

    // Glass — the floating layer over the desktop. Dark in both themes.
    static let glass         = Color(red: 14 / 255, green: 14 / 255, blue: 16 / 255).opacity(0.8)
    static let glassLine     = Color.white.opacity(0.10)
    static let glassTile     = Color.white.opacity(0.04)
    static let glassTileLine = Color.white.opacity(0.07)
    static let onGlass       = Color.white
    static let onGlassMuted  = Color.white.opacity(0.6)

    private static func adaptiveNSColor(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        }
    }

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: adaptiveNSColor(light: light, dark: dark))
    }

    /// The colour a person picked for a macro (from `SavedMacro.accent`). It
    /// tints that macro's icon only; `nil` leaves the icon in plain ink.
    static func macroTint(_ name: String?) -> Color {
        switch name?.lowercased() {
        case "red":                return reject
        case "orange", "amber":    return adaptive(light: 0xC2410C, dark: 0xFB923C)
        case "yellow":             return maybe
        case "green":              return pass
        case "teal":               return adaptive(light: 0x0F766E, dark: 0x2DD4BF)
        case "blue":               return signalKey
        case "indigo":             return adaptive(light: 0x4338CA, dark: 0x818CF8)
        case "violet", "purple":   return signalDrag
        case "pink":               return adaptive(light: 0xBE185D, dark: 0xF472B6)
        case "gray", "grey":       return muted
        default:                   return ink2
        }
    }

    /// Event kind → signal colour (the waveform legend).
    static func eventColor(_ kind: RecordedEvent.Kind) -> Color {
        switch kind {
        case .leftMouseDown, .leftMouseUp:       return signalClick
        case .rightMouseDown, .rightMouseUp,
             .otherMouseDown, .otherMouseUp:     return signalAlt
        case .keyDown, .keyUp, .flagsChanged:    return signalKey
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
                                                 return signalDrag
        case .scrollWheel:                       return signalScroll
        case .mouseMoved:                        return signalMove
        }
    }

    /// Whether an event kind is an "impact" (taller tick) vs a move.
    static func isImpact(_ kind: RecordedEvent.Kind) -> Bool {
        switch kind {
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            return false
        default:
            return true
        }
    }

    /// The one spring used for state changes app-wide — consistent motion.
    static let spring = Animation.spring(response: 0.3, dampingFraction: 0.85)

    /// Hover and press: quick, with no bounce.
    static let quick = Animation.easeOut(duration: 0.12)
}

// MARK: - Type

/// The design system's type styles, set in the system font.
enum TypeStyle {
    case countdown, timer, stat, title, statusLine
    case heading, cardTitle, control, list, label, caption, pill
    case monoTimer, mono, monoLabel

    var font: Font {
        switch self {
        case .countdown:  return .system(size: 112, weight: .semibold).monospacedDigit()
        case .timer:      return .system(size: 44, weight: .semibold).monospacedDigit()
        case .stat:       return .system(size: 22, weight: .semibold).monospacedDigit()
        case .title:      return .system(size: 26, weight: .semibold)
        case .statusLine: return .system(size: 20, weight: .medium)
        case .heading:    return .system(size: 15, weight: .semibold)
        case .cardTitle:  return .system(size: 14, weight: .semibold)
        case .control:    return .system(size: 14, weight: .medium)
        case .list:       return .system(size: 14)
        case .label:      return .system(size: 13, weight: .medium)
        case .caption:    return .system(size: 12.5)
        case .pill:       return .system(size: 12, weight: .medium)
        case .monoTimer:  return .system(size: 13, weight: .medium, design: .monospaced)
        case .mono:       return .system(size: 12, design: .monospaced)
        case .monoLabel:  return .system(size: 11, weight: .medium, design: .monospaced)
        }
    }

    /// Letter spacing in points: the system's em value times the size.
    var tracking: CGFloat {
        switch self {
        case .countdown:  return -3.9
        case .timer:      return -1.8
        case .stat:       return -0.66
        case .title:      return -0.65
        case .statusLine: return -0.2
        case .monoLabel:  return 0.44
        default:          return 0
        }
    }
}

extension View {
    func typo(_ style: TypeStyle) -> some View {
        font(style.font).tracking(style.tracking)
    }
}

// MARK: - Lines and surfaces

/// A 1px rule: `line` around and between panels, `lineSoft` between rows.
struct Hairline: View {
    var soft = false
    var vertical = false

    var body: some View {
        Rectangle()
            .fill(soft ? Brand.lineSoft : Brand.line)
            .frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
            .accessibilityHidden(true)
    }
}

extension View {
    /// A card: `surface` inside a 1px `line`. Cards are 20, panels 16, inset
    /// panels 14.
    func cardSurface(cornerRadius: CGFloat = 16, fill: Color = Brand.surface) -> some View {
        background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(fill)
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Brand.line, lineWidth: 1)
                )
        )
    }

    /// A floating panel over the desktop: dark glass in both themes. The blur
    /// comes from the window that hosts it.
    func glassPanel(cornerRadius: CGFloat = 24) -> some View {
        background(Brand.glass, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Brand.glassLine, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    /// An inset tile inside a glass panel.
    func glassTile(cornerRadius: CGFloat = 16) -> some View {
        background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Brand.glassTile)
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Brand.glassTileLine, lineWidth: 1)
                )
        )
    }

    /// A text field: `surface-2` at rest, `surface` with an ink border in focus.
    func fieldSurface(focused: Bool = false, cornerRadius: CGFloat = 12) -> some View {
        background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(focused ? Brand.surface : Brand.surface2)
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(focused ? Brand.ink : Color.clear, lineWidth: 1)
                )
        )
    }
}

// MARK: - Wordmark

/// The "tiny Recorder" wordmark — an italic serif "tiny" in muted, then
/// "Recorder" in ink.
struct Wordmark: View {
    var size: CGFloat = 13
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: size * 0.04) {
            Text("tiny")
                .font(.system(size: size * 1.25, weight: .regular, design: .serif))
                .italic()
                .foregroundStyle(Brand.muted)
            Text("Recorder")
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(Brand.ink)
                .tracking(-size * 0.01)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("TinyRecorder")
    }
}

// MARK: - Buttons

/// Everything pressable is a pill. One `primary` (ink) per view; the rest are
/// `standard`. `playing` is the Play button while its macro runs.
struct PillButtonStyle: ButtonStyle {
    enum Kind { case primary, standard, ghost, destructive, danger, playing }
    enum Size {
        case small, regular, large

        var height: CGFloat {
            switch self {
            case .small:   return 28
            case .regular: return 36
            case .large:   return 44
            }
        }

        var padding: CGFloat {
            switch self {
            case .small:   return 12
            case .regular: return 16
            case .large:   return 20
            }
        }

        var font: Font {
            switch self {
            case .small:   return .system(size: 12.5, weight: .medium)
            case .regular: return .system(size: 13.5, weight: .medium)
            case .large:   return .system(size: 15, weight: .medium)
            }
        }
    }

    var kind: Kind = .standard
    var size: Size = .regular
    var fullWidth = false

    func makeBody(configuration: Configuration) -> some View {
        PillButtonBody(configuration: configuration, kind: kind, size: size, fullWidth: fullWidth)
    }
}

private struct PillButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: PillButtonStyle.Kind
    let size: PillButtonStyle.Size
    let fullWidth: Bool

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    private var foreground: Color {
        switch kind {
        case .primary:     return Brand.onInk
        case .standard:    return Brand.ink
        case .ghost:       return Brand.ink
        case .destructive: return Brand.reject
        case .danger:      return Brand.onReject
        case .playing:     return Brand.accentInk
        }
    }

    private var fill: Color {
        let lifted = hovered && isEnabled
        switch kind {
        case .primary:               return Brand.ink.opacity(lifted ? 0.82 : 1)
        case .standard, .destructive: return lifted ? Brand.line : Brand.surface2
        case .ghost:                 return lifted ? Brand.surface2 : .clear
        case .danger:                return Brand.reject.opacity(lifted ? 0.85 : 1)
        case .playing:               return Brand.accent.opacity(lifted ? 0.85 : 1)
        }
    }

    var body: some View {
        configuration.label
            .font(size.font)
            .foregroundStyle(foreground)
            .lineLimit(1)
            .padding(.horizontal, size.padding)
            .frame(minHeight: size.height)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .background(fill, in: Capsule())
            .overlay {
                if kind == .ghost {
                    Capsule()
                        .strokeBorder(Brand.muted.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
            }
            .contentShape(Capsule())
            .offset(y: configuration.isPressed && !reduceMotion ? 1 : 0)
            .opacity(isEnabled ? 1 : 0.45)
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : Brand.quick, value: hovered)
            .animation(reduceMotion ? nil : Brand.quick, value: configuration.isPressed)
    }
}

/// A round, icon-only button: `surface-2` (or clear until hovered), lifting one
/// step on hover.
struct IconButtonStyle: ButtonStyle {
    enum Tone { case standard, danger, playing }

    var diameter: CGFloat = 32
    var filled = true
    var tone: Tone = .standard

    func makeBody(configuration: Configuration) -> some View {
        IconButtonBody(configuration: configuration, diameter: diameter, filled: filled, tone: tone)
    }
}

private struct IconButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let diameter: CGFloat
    let filled: Bool
    let tone: IconButtonStyle.Tone

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    private var foreground: Color {
        switch tone {
        case .standard: return hovered ? Brand.ink : Brand.muted
        case .danger:   return Brand.onReject
        case .playing:  return Brand.accentInk
        }
    }

    private var fill: Color {
        let lifted = hovered && isEnabled
        switch tone {
        case .standard:
            if filled { return lifted ? Brand.line : Brand.surface2 }
            return lifted ? Brand.surface2 : .clear
        case .danger:   return Brand.reject.opacity(lifted ? 0.85 : 1)
        case .playing:  return Brand.accent.opacity(lifted ? 0.85 : 1)
        }
    }

    var body: some View {
        configuration.label
            .font(.system(size: diameter * 0.4, weight: .medium))
            .foregroundStyle(foreground)
            .frame(width: diameter, height: diameter)
            .background(fill, in: Circle())
            .contentShape(Circle())
            .offset(y: configuration.isPressed && !reduceMotion ? 1 : 0)
            .opacity(isEnabled ? 1 : 0.45)
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : Brand.quick, value: hovered)
    }
}

/// A text button for the edge of a view: muted, turning ink on hover.
struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        QuietButtonBody(configuration: configuration)
    }
}

private struct QuietButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @State private var hovered = false

    var body: some View {
        configuration.label
            .typo(.label)
            .foregroundStyle(hovered ? Brand.ink : Brand.muted)
            .padding(.horizontal, 8)
            .frame(minHeight: 28)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.7 : 1)
            .onHover { hovered = $0 }
    }
}

extension View {
    /// Dresses a `Menu` as a `surface-2` pill. macOS draws the menu's own
    /// label, so the pill is applied around it and the text takes the tint.
    func pillMenu() -> some View {
        menuStyle(.borderlessButton)
            .fixedSize()
            .tint(Brand.ink)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(Brand.surface2, in: Capsule())
    }
}

// MARK: - Pills

/// A status pill: a colour, always with a word.
struct StatusPill: View {
    enum Tone { case muted, pass, maybe, reject, playing }

    let text: String
    var tone: Tone = .muted
    var systemImage: String?

    private var foreground: Color {
        switch tone {
        case .muted:   return Brand.muted
        case .pass:    return Brand.pass
        case .maybe:   return Brand.maybe
        case .reject:  return Brand.reject
        case .playing: return Brand.accent
        }
    }

    private var background: Color {
        switch tone {
        case .muted:   return Brand.surface2
        case .pass:    return Brand.passBg
        case .maybe:   return Brand.maybeBg
        case .reject:  return Brand.rejectBg
        case .playing: return Brand.accentSoft
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 10, weight: .semibold))
            }
            Text(text)
        }
        .typo(.pill)
        .foregroundStyle(foreground)
        .lineLimit(1)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(background, in: Capsule())
    }
}

// MARK: - Segmented control

struct Segment<Value: Hashable>: Identifiable {
    let value: Value
    let label: String
    var id: Value { value }
}

/// A short set of exclusive options: a `surface-2` track with the chosen
/// segment lifted onto `surface`.
struct SegmentedPicker<Value: Hashable>: View {
    let segments: [Segment<Value>]
    @Binding var selection: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(segments) { segment in
                let on = segment.value == selection
                Button { selection = segment.value } label: {
                    Text(segment.label)
                        .typo(.label)
                        .foregroundStyle(on ? Brand.ink : Brand.muted)
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 28)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(Brand.surface)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .strokeBorder(Brand.line, lineWidth: 1)
                                    )
                                    .shadow(color: .black.opacity(0.12), radius: 1, y: 1)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Brand.surface2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .fixedSize()
        .animation(reduceMotion ? nil : Brand.quick, value: selection)
    }
}

// MARK: - Switch

/// A switch in ink: `line` when off, `ink` with an `on-ink` knob when on.
/// `spread` puts the label on the left edge and the switch on the right.
struct SwitchToggleStyle: ToggleStyle {
    var spread = true

    func makeBody(configuration: Configuration) -> some View {
        SwitchBody(configuration: configuration, spread: spread)
    }
}

private struct SwitchBody: View {
    let configuration: ToggleStyleConfiguration
    let spread: Bool

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 10) {
                configuration.label
                    .foregroundStyle(Brand.ink)
                if spread { Spacer(minLength: 8) }
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule()
                        .fill(configuration.isOn ? Brand.ink : Brand.line)
                    Circle()
                        .fill(configuration.isOn ? Brand.onInk : Brand.muted)
                        .frame(width: 14, height: 14)
                        .padding(3)
                }
                .frame(width: 34, height: 20)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: configuration.isOn)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(configuration.isOn ? "On" : "Off")
    }
}

// MARK: - Key-cap chip

/// A shortcut, as a flat chip in the mono face.
struct KeyCapView: View {
    enum Size { case sm, md, lg }
    enum Variant { case standard, glass, onInk }

    let text: String
    var size: Size = .md
    var variant: Variant = .standard

    private var height: CGFloat { size == .sm ? 18 : (size == .lg ? 26 : 22) }
    private var font: CGFloat   { size == .sm ? 10.5 : (size == .lg ? 13 : 11.5) }

    private var foreground: Color {
        switch variant {
        case .standard: return Brand.ink2
        case .glass:    return Brand.onGlass
        case .onInk:    return Brand.onInk
        }
    }

    private var fill: Color {
        switch variant {
        case .standard: return Brand.surface2
        case .glass:    return Color.white.opacity(0.10)
        case .onInk:    return Brand.onInk.opacity(0.12)
        }
    }

    var body: some View {
        Text(text)
            .font(.system(size: font, weight: .medium, design: .monospaced))
            .foregroundStyle(foreground)
            .frame(minWidth: height - 12, minHeight: height)
            .padding(.horizontal, 6)
            .background(fill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .accessibilityLabel("Shortcut \(text)")
    }
}

// MARK: - Recording dot

/// The recording dot: `rec`, fading to a third once a second.
struct RecDot: View {
    var size: CGFloat = 8
    var color: Color = Brand.rec
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .opacity(dim ? 0.3 : 1)
            .onAppear { dim = !reduceMotion }
            .onChange(of: reduceMotion) { _, reduced in dim = !reduced }
            .animation(
                reduceMotion ? nil : .easeInOut(duration: 0.5).repeatForever(autoreverses: true),
                value: dim
            )
            .accessibilityHidden(true)
    }
}

// MARK: - Dot orb

/// The app's live presence: a sphere of dots that slowly turns, with three
/// strands plaited round it. It appears only where something is live or about
/// to be. `level` (0…1) rolls a wave through its rings; `active` lights the
/// strands in `tint`.
struct DotOrb: View {
    var size: CGFloat = 96
    var level: Double = 0
    var active = false
    var tint: Color = Brand.accent
    var ink: Color = Brand.ink

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var smoothing = Smoothing()

    /// Mutated while drawing, so a changing `level` eases instead of jumping.
    private final class Smoothing { var level = 0.0 }

    private struct Point { let x, y, z, lon: Double }

    /// Evenly spread points on a unit sphere (a Fibonacci lattice).
    private static func lattice(_ count: Int) -> [Point] {
        (0..<count).map { i in
            let y = 1 - (2 * (Double(i) + 0.5)) / Double(count)
            let r = (1 - y * y).squareRoot()
            let a = Double(i) * .pi * (3 - 5.0.squareRoot())
            return Point(x: cos(a) * r, y: y, z: sin(a) * r, lon: atan2(sin(a), cos(a)))
        }
    }

    private static let dense = lattice(640)
    private static let medium = lattice(360)
    private static let sparse = lattice(170)

    private var points: [Point] {
        if size < 60 { return Self.sparse }
        return size < 110 ? Self.medium : Self.dense
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { context in
            Canvas { canvas, _ in
                draw(in: &canvas, time: reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func draw(in canvas: inout GraphicsContext, time t: Double) {
        let target = max(0, min(1, level))
        smoothing.level += (target - smoothing.level) * 0.15
        let level = smoothing.level

        let center = Double(size) / 2
        let radiusPx = Double(size) * 0.4
        let dot = max(0.9, Double(size) / 150)
        let tilt = 0.38
        let spin = t * 0.35
        let breathe = 0.025 * sin(t * 1.4)

        var drawn: [(x: Double, y: Double, z: Double, scale: Double, strand: Double)] = []
        drawn.reserveCapacity(points.count)
        for p in points {
            // A wave rolls down through the latitude rings, bigger with `level`.
            let wave = sin(p.y * 7 - t * 4.5)
            let radius = 1 + breathe + wave * (0.02 + level * 0.14)

            // Three helical strands plait round the sphere.
            var strand = 0.0
            for k in 0..<3 {
                let dir: Double = k % 2 == 0 ? 1 : -1
                let along = (2 * .pi * Double(k)) / 3 + dir * (p.y * 2.6 + t * 0.9)
                let delta = p.lon - along
                let d = abs(atan2(sin(delta), cos(delta)))
                strand = max(strand, 1 - d / 0.3)
            }

            // Spin round Y, then tilt toward the viewer.
            let x1 = p.x * cos(spin) + p.z * sin(spin)
            let z1 = -p.x * sin(spin) + p.z * cos(spin)
            let y2 = p.y * cos(tilt) - z1 * sin(tilt)
            let z2 = p.y * sin(tilt) + z1 * cos(tilt)
            let perspective = 3 / (3 - z2)
            drawn.append((
                x: center + x1 * radius * radiusPx * perspective,
                y: center - y2 * radius * radiusPx * perspective,
                z: z2,
                scale: perspective,
                strand: max(0, strand)
            ))
        }

        drawn.sort { $0.z < $1.z }
        for o in drawn {
            let depth = (o.z + 1) / 2
            let r = dot * o.scale * (0.4 + depth * 0.45 + o.strand * (0.9 + level * 0.8))
            let lit = o.strand > 0.35
            let alpha = lit ? 0.35 + depth * 0.65 : 0.08 + depth * 0.4
            let rect = CGRect(x: o.x - r, y: o.y - r, width: r * 2, height: r * 2)
            canvas.fill(
                Path(ellipseIn: rect),
                with: .color((lit && active ? tint : ink).opacity(alpha))
            )
        }
    }
}

// MARK: - Brand mark (reel-and-smile tape face — the app icon, drawn natively)

struct BrandMark: View {
    var size: CGFloat = 30
    @Environment(\.colorScheme) private var scheme

    // The mark's own colours: artwork, not interface tokens.
    private static let reelRed     = Color(red: 0.906, green: 0.169, blue: 0.169)
    private static let reelRedTop  = Color(red: 0.961, green: 0.329, blue: 0.329)
    private static let reelRedBase = Color(red: 0.800, green: 0.122, blue: 0.122)

    var body: some View {
        let dark = scheme == .dark
        let s = size
        let corner = s * 0.23
        ZStack {
            // Body
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(LinearGradient(
                    colors: dark
                        ? [Color(red: 0.137, green: 0.145, blue: 0.18), Color(red: 0.051, green: 0.055, blue: 0.071)]
                        : [.white, Color(red: 0.894, green: 0.902, blue: 0.925)],
                    startPoint: .top, endPoint: .bottom))
                .overlay(  // top-left sheen
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .fill(RadialGradient(
                            colors: [Color.white.opacity(dark ? 0.10 : 0.55), .clear],
                            center: .init(x: 0.3, y: 0.2), startRadius: 0, endRadius: s * 0.7)))
                .overlay(
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .strokeBorder(dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06), lineWidth: 0.8))

            // Smile
            SmileShape()
                .stroke(dark ? Color(red: 0.953, green: 0.957, blue: 0.969) : Color(red: 0.078, green: 0.086, blue: 0.110),
                        style: StrokeStyle(lineWidth: s * 0.025, lineCap: .round))
                .frame(width: s, height: s)

            // Reels
            reel(cx: 0.31, cy: 0.44, dark: dark)
            reel(cx: 0.69, cy: 0.44, dark: dark)

            // Rec dot (top-right)
            Circle()
                .fill(Self.reelRed)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.40), lineWidth: 0.8))
                .frame(width: s * 0.06, height: s * 0.06)
                .position(x: s * 0.83, y: s * 0.21)
        }
        .frame(width: s, height: s)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func reel(cx: CGFloat, cy: CGFloat, dark: Bool) -> some View {
        let s = size
        let r = s * 0.165
        ZStack {
            Circle()
                .fill(LinearGradient(
                    colors: [Color(red: 0.165, green: 0.176, blue: 0.212), Color(red: 0.039, green: 0.043, blue: 0.055)],
                    startPoint: .top, endPoint: .bottom))
                .overlay(Circle().strokeBorder(dark ? Color.white.opacity(0.10) : Color.black.opacity(0.30), lineWidth: 0.6))
                .frame(width: r * 2, height: r * 2)
            Circle()
                .fill(RadialGradient(
                    colors: [Self.reelRedTop, Self.reelRedBase],
                    center: .init(x: 0.4, y: 0.35), startRadius: 0, endRadius: s * 0.05))
                .frame(width: s * 0.09, height: s * 0.09)
            Circle()
                .fill(Color.white.opacity(0.55))
                .frame(width: s * 0.025, height: s * 0.025)
                .offset(x: -s * 0.0075, y: -s * 0.0075)
        }
        .position(x: s * cx, y: s * cy)
    }
}

/// The downward-curve "smile" from the brand mark (200×200 coordinate space).
private struct SmileShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        var p = Path()
        p.move(to: CGPoint(x: 0.26 * w, y: 0.56 * h))
        p.addQuadCurve(to: CGPoint(x: 0.74 * w, y: 0.56 * h),
                       control: CGPoint(x: 0.5 * w, y: 0.78 * h))
        return p
    }
}
