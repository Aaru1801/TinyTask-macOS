import Cocoa
import SwiftUI
import Combine

// MARK: - Window controller

final class EditorWindowController: NSWindowController, NSWindowDelegate {
    init<V: View>(rootView: V) {
        let host = NSHostingController(rootView: rootView)
        let win = NSWindow(contentViewController: host)
        win.title = "Macro Editor"
        win.setContentSize(NSSize(width: 820, height: 580))
        win.styleMask = [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView]
        win.minSize = NSSize(width: 680, height: 460)
        win.isReleasedWhenClosed = false
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .visible
        win.isMovableByWindowBackground = false
        win.backgroundColor = Brand.bgNSColor
        restoreFrameOrCenter(win, name: "TinyRecorder.MacroEditor")
        super.init(window: win)
        win.delegate = self
    }
    required init?(coder: NSCoder) { fatalError() }
}

// MARK: - Row model

struct EventRow: Identifiable {
    let id: Int            // original index in recorder.events
    let event: RecordedEvent
}

// MARK: - Editor view

struct EditorView: View {
    let controller: MenuBarController
    @EnvironmentObject var recorder: Recorder
    @EnvironmentObject var player: Player
    @EnvironmentObject var library: MacroLibrary
    @EnvironmentObject var state: AppState

    @State private var selection: Set<Int> = []
    @State private var hideMouseMoves = false
    @State private var stretchFactor: Double = 1.0
    @State private var shiftMs: Double = 100

    @State private var inspTime: String = ""
    @State private var inspX: String = ""
    @State private var inspY: String = ""
    @State private var inspKey: String = ""

    var rows: [EventRow] {
        recorder.events.enumerated().compactMap { idx, ev in
            if hideMouseMoves, ev.kind == .mouseMoved
                || ev.kind == .leftMouseDragged
                || ev.kind == .rightMouseDragged
                || ev.kind == .otherMouseDragged {
                return nil
            }
            return EventRow(id: idx, event: ev)
        }
    }

    var body: some View {
        ZStack {
            Brand.bg
                .ignoresSafeArea()

            VStack(spacing: 0) {
                EditorToolbar(
                    macro: library.currentMacro,
                    rowCount: recorder.events.count,
                    duration: recorder.events.last?.time ?? 0,
                    // Toggling the filter changes which rows exist; drop the selection
                    // so stale indices can't delete now-hidden events or break shift-range.
                    hideMouseMoves: Binding(
                        get: { hideMouseMoves },
                        set: { hideMouseMoves = $0; selection.removeAll() }
                    ),
                    onPlay:    { controller.play() },
                    onStop:    { controller.stopAll() },
                    onExport:  { controller.exportAsScript() },
                    playing:   player.isPlaying
                )

                HSplitView {
                    EditorSidebar(
                        selection: $selection,
                        rows: rows,
                        stretchFactor: $stretchFactor,
                        shiftMs: $shiftMs,
                        inspTime: $inspTime,
                        inspX: $inspX,
                        inspY: $inspY,
                        inspKey: $inspKey,
                        recorder: recorder,
                        onLoadInspector: loadInspector
                    )
                    .frame(minWidth: 240, idealWidth: 260, maxWidth: 300)

                    VStack(spacing: 0) {
                        EditorTimeline(
                            events: recorder.events,
                            selection: $selection,
                            playProgress: player.isPlaying ? player.progress : nil
                        )
                        .padding(14)
                        .cardSurface()
                        .padding(16)

                        EventTableView(rows: rows, selection: $selection)
                    }
                    .frame(minWidth: 420)
                }
                .disabled(recorder.isRecording)

                EditorFooter(eventCount: recorder.events.count,
                             selectedCount: selection.count,
                             duration: recorder.events.last?.time ?? 0)
            }
        }
        .frame(minWidth: 680, minHeight: 460)
        .onChange(of: selection) { loadInspector() }
        // The active macro changed under us (new recording saved, card clicked,
        // macro deleted) — stale indices would corrupt the new buffer.
        .onChange(of: library.currentMacroID) {
            selection.removeAll()
        }
        .onChange(of: recorder.bufferRevision) {
            selection.removeAll()
            loadInspector()
        }
        .onDisappear { controller.persistEdits() }
    }

    private func loadInspector() {
        if selection.count == 1, let id = selection.first,
           let ev = recorder.events.indices.contains(id) ? recorder.events[id] : nil {
            inspTime = String(format: "%.4f", ev.time)
            inspX = String(format: "%.0f", ev.x)
            inspY = String(format: "%.0f", ev.y)
            inspKey = String(ev.keyCode)
        } else {
            inspTime = ""; inspX = ""; inspY = ""; inspKey = ""
        }
    }
}

// MARK: - Header

private struct EditorToolbar: View {
    let macro: SavedMacro?
    let rowCount: Int
    let duration: TimeInterval
    @Binding var hideMouseMoves: Bool
    let onPlay: () -> Void
    let onStop: () -> Void
    let onExport: () -> Void
    let playing: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                BrandMark(size: 30)

                VStack(alignment: .leading, spacing: 2) {
                    Text(macro?.name ?? "Untitled macro")
                        .typo(.heading)
                        .foregroundStyle(Brand.ink)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Label("\(rowCount) events", systemImage: "wave.3.right")
                        Text("·")
                        Label(formatDuration(duration), systemImage: "clock")
                        if let m = macro {
                            Text("·")
                            Text("edited \(RelativeTime.string(from: m.modifiedAt))")
                        }
                    }
                    .typo(.caption)
                    .foregroundStyle(Brand.muted)
                    .labelStyle(.titleAndIcon)
                    .lineLimit(1)
                }

                Spacer()

                // Hide mouse moves switch
                Toggle(isOn: $hideMouseMoves) {
                    Text("Hide mouse moves")
                        .typo(.label)
                }
                .toggleStyle(SwitchToggleStyle(spread: false))

                // Export
                Button(action: onExport) {
                    Label("Export shell script…", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(PillButtonStyle())
                .help("Exports a double-clickable .command script")

                // Play / Stop — the editor's one primary action.
                Button {
                    playing ? onStop() : onPlay()
                } label: {
                    Label(playing ? "Stop" : "Play",
                          systemImage: playing ? "stop.fill" : "play.fill")
                }
                .keyboardShortcut(.space, modifiers: [])
                .buttonStyle(PillButtonStyle(kind: playing ? .playing : .primary))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Hairline()
        }
        .background(Brand.surface3)
    }
}

// MARK: - Timeline

private struct EditorTimeline: View {
    let events: [RecordedEvent]
    @Binding var selection: Set<Int>
    let playProgress: Double?

    @State private var hoverFraction: Double?
    @State private var dragRange: (start: Double, end: Double)?
    @GestureState private var isDragging = false

    private var totalDuration: TimeInterval { events.last?.time ?? 0 }
    private var sampledEventIndices: [Int] {
        let count = events.count
        guard count > 0 else { return [] }
        let sampleCount = min(count, 800)
        guard sampleCount > 1 else { return [0] }
        return (0..<sampleCount).map { sample in
            Int((Double(sample) * Double(count - 1) / Double(sampleCount - 1)).rounded())
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text("TIMELINE")
                    .typo(.monoLabel)
                    .foregroundStyle(Brand.muted)
                Spacer()
                LegendChip(label: "Key",    tint: Brand.signalKey)
                LegendChip(label: "Click",  tint: Brand.signalClick)
                LegendChip(label: "Scroll", tint: Brand.signalScroll)
                LegendChip(label: "Drag",   tint: Brand.signalDrag)
            }

            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height

                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Brand.surface2)

                    // Event bars
                    ForEach(sampledEventIndices, id: \.self) { idx in
                        let ev = events[idx]
                        let x = totalDuration > 0
                            ? CGFloat(ev.time / totalDuration) * w
                            : 0
                        let isImpact = ev.kind == .leftMouseDown || ev.kind == .rightMouseDown ||
                                       ev.kind == .keyDown
                        RoundedRectangle(cornerRadius: 1, style: .continuous)
                            .fill(eventColor(for: ev.kind).opacity(isImpact ? 1.0 : 0.7))
                            .frame(width: isImpact ? 2 : 1.2, height: isImpact ? h * 0.85 : h * 0.45)
                            .position(x: x, y: h / 2)
                    }

                    // Selection range
                    if let r = selectionRange(in: w) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Brand.ink.opacity(0.14))
                            .overlay(
                                Rectangle()
                                    .fill(Brand.ink)
                                    .frame(width: 1.5)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .offset(x: r.start)
                            )
                            .frame(width: max(2, r.end - r.start), height: h)
                            .offset(x: r.start)
                    }

                    // Drag preview
                    if let dr = dragRange {
                        Rectangle()
                            .fill(Brand.ink.opacity(0.10))
                            .frame(width: max(2, CGFloat(abs(dr.end - dr.start)) * w), height: h)
                            .offset(x: CGFloat(min(dr.start, dr.end)) * w)
                    }

                    // Playhead
                    if let p = playProgress {
                        Rectangle()
                            .fill(Brand.accent)
                            .frame(width: 2, height: h)
                            .offset(x: CGFloat(p) * w)
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .updating($isDragging) { _, s, _ in s = true }
                        .onChanged { val in
                            let s = Double(max(0, min(1, val.startLocation.x / w)))
                            let e = Double(max(0, min(1, val.location.x / w)))
                            dragRange = (s, e)
                        }
                        .onEnded { _ in
                            if let dr = dragRange {
                                let extendSelection = NSApp.currentEvent?.modifierFlags.contains(.option) == true
                                let lo = min(dr.start, dr.end) * totalDuration
                                let hi = max(dr.start, dr.end) * totalDuration
                                let newSel = Set(events.enumerated()
                                    .filter { $0.element.time >= lo && $0.element.time <= hi }
                                    .map { $0.offset })
                                if newSel.isEmpty {
                                    // Treat as click — select nearest event.
                                    let target = (dr.start + dr.end) / 2 * totalDuration
                                    if let idx = nearestEvent(to: target) {
                                        if extendSelection { selection.insert(idx) }
                                        else { selection = [idx] }
                                    }
                                } else {
                                    if extendSelection { selection.formUnion(newSel) }
                                    else { selection = newSel }
                                }
                            }
                            dragRange = nil
                        }
                )
            }
            .frame(height: 56)

            HStack {
                Text(formatTime(0))
                Spacer()
                Text(formatTime(totalDuration / 2))
                Spacer()
                Text(formatTime(totalDuration))
            }
            .typo(.mono)
            .foregroundStyle(Brand.muted)

            HStack(spacing: 8) {
                if let id = selection.first, selection.count == 1, events.indices.contains(id) {
                    HStack(spacing: 6) {
                        Circle().fill(Brand.ink).frame(width: 6, height: 6)
                        Text(formatTime(events[id].time))
                            .typo(.mono)
                            .foregroundStyle(Brand.ink)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Brand.surface2, in: Capsule())
                }
                Text("Drag on timeline to select a range · ⌥-drag to extend")
                    .typo(.caption)
                    .foregroundStyle(Brand.muted)
                Spacer()
            }
        }
    }

    private func selectionRange(in width: CGFloat) -> (start: CGFloat, end: CGFloat)? {
        guard !selection.isEmpty, totalDuration > 0 else { return nil }
        let times = selection.compactMap { events.indices.contains($0) ? events[$0].time : nil }
        guard let lo = times.min(), let hi = times.max() else { return nil }
        let s = CGFloat(lo / totalDuration) * width
        let e = CGFloat(hi / totalDuration) * width
        return (s, e)
    }

    private func nearestEvent(to t: TimeInterval) -> Int? {
        guard !events.isEmpty else { return nil }
        var bestIdx = 0
        var bestDelta = TimeInterval.greatestFiniteMagnitude
        for (i, e) in events.enumerated() {
            let d = abs(e.time - t)
            if d < bestDelta {
                bestDelta = d
                bestIdx = i
            }
        }
        return bestIdx
    }

    private func formatTime(_ d: TimeInterval) -> String {
        let m = Int(d) / 60
        let s = Int(d) % 60
        let cs = Int((d - floor(d)) * 100)
        return String(format: "%02d:%02d.%02d", m, s, cs)
    }

    private func eventColor(for kind: RecordedEvent.Kind) -> Color {
        Brand.eventColor(kind)
    }
}

private struct LegendChip: View {
    let label: String
    let tint: Color
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(tint).frame(width: 6, height: 6)
            Text(label)
                .typo(.caption)
                .foregroundStyle(Brand.muted)
        }
    }
}

// MARK: - Sidebar (tools + inspector)

private struct EditorSidebar: View {
    @Binding var selection: Set<Int>
    let rows: [EventRow]
    @Binding var stretchFactor: Double
    @Binding var shiftMs: Double
    @Binding var inspTime: String
    @Binding var inspX: String
    @Binding var inspY: String
    @Binding var inspKey: String
    let recorder: Recorder
    let onLoadInspector: () -> Void

    @State private var insertWaitMs: Double = 1000
    @State private var confirmClearAll = false
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                section("Selection") {
                    Button(action: deleteSelected) {
                        Label("Delete selected", systemImage: "trash")
                    }
                    .buttonStyle(PillButtonStyle(size: .small, fullWidth: true))
                    .disabled(selection.isEmpty)

                    HStack(spacing: 6) {
                        Button("Trim before", action: trimBefore)
                            .buttonStyle(PillButtonStyle(size: .small, fullWidth: true))
                            .help("Delete every event before the selected one")

                        Button("Trim after", action: trimAfter)
                            .buttonStyle(PillButtonStyle(size: .small, fullWidth: true))
                            .help("Delete every event after the selected one")
                    }
                    .disabled(selection.count != 1)

                    Button(role: .destructive) {
                        confirmClearAll = true
                    } label: {
                        Label("Clear all", systemImage: "trash.slash")
                    }
                    .buttonStyle(PillButtonStyle(kind: .destructive, size: .small, fullWidth: true))
                    .disabled(rows.isEmpty)
                    .confirmationDialog(
                        "Remove all events from this macro?",
                        isPresented: $confirmClearAll,
                        titleVisibility: .visible
                    ) {
                        Button("Clear All Events", role: .destructive) { clearAll() }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("You can undo this with ⌘Z while the editor is open.")
                    }
                }

                section("Time stretch") {
                    Slider(value: $stretchFactor, in: 0.25...4.0, step: 0.05) {
                        Text("Stretch")
                    } minimumValueLabel: {
                        Text("0.25×").typo(.mono).foregroundStyle(Brand.muted)
                    } maximumValueLabel: {
                        Text("4×").typo(.mono).foregroundStyle(Brand.muted)
                    }
                    .controlSize(.small)
                    .labelsHidden()
                    .tint(Brand.ink)

                    HStack {
                        Text(String(format: "%.2f×", stretchFactor))
                            .typo(.monoTimer)
                            .foregroundStyle(Brand.ink)
                        Spacer()
                        Button("Reset") { stretchFactor = 1.0 }
                            .buttonStyle(QuietButtonStyle())
                    }
                    hint("> 1× slower · < 1× faster.")
                    Button(action: applyStretch) {
                        Label("Apply to all events", systemImage: "checkmark")
                    }
                    .buttonStyle(PillButtonStyle(size: .small, fullWidth: true))
                    .disabled(rows.isEmpty || abs(stretchFactor - 1.0) < 0.001)
                }

                section("Insert wait") {
                    Stepper(value: $insertWaitMs, in: 50...60000, step: 100) {
                        Text("\(Int(insertWaitMs)) ms")
                            .typo(.monoTimer)
                            .foregroundStyle(Brand.ink)
                    }
                    .controlSize(.small)
                    hint("Adds a pause at the selected position (or end if none selected).")
                    Button(action: insertWait) {
                        Label("Insert wait", systemImage: "hourglass.bottomhalf.filled")
                    }
                    .buttonStyle(PillButtonStyle(size: .small, fullWidth: true))
                    .disabled(rows.isEmpty)
                }

                section("Shift selected") {
                    Stepper(value: $shiftMs, in: 1...10000, step: 50) {
                        Text("\(Int(shiftMs)) ms")
                            .typo(.monoTimer)
                            .foregroundStyle(Brand.ink)
                    }
                    .controlSize(.small)

                    HStack(spacing: 6) {
                        Button { shiftSelection(by: -shiftMs / 1000.0) } label: {
                            Label("Earlier", systemImage: "minus")
                        }
                        .buttonStyle(PillButtonStyle(size: .small, fullWidth: true))

                        Button { shiftSelection(by:  shiftMs / 1000.0) } label: {
                            Label("Later", systemImage: "plus")
                        }
                        .buttonStyle(PillButtonStyle(size: .small, fullWidth: true))
                    }
                    .disabled(selection.isEmpty)
                }

                section("Inspector") {
                    if selection.count == 1, let id = selection.first,
                       recorder.events.indices.contains(id) {
                        let ev = recorder.events[id]
                        HStack(spacing: 10) {
                            Image(systemName: kindIcon(ev.kind))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(kindColor(ev.kind))
                                .frame(width: 28, height: 28)
                                .background(Brand.surface2, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Event #\(id + 1)")
                                    .typo(.label)
                                    .foregroundStyle(Brand.ink)
                                Text(humanKindName(ev.kind))
                                    .typo(.caption)
                                    .foregroundStyle(Brand.muted)
                            }
                        }

                        labeledField("Time (s)", text: $inspTime)
                        if ev.kind.isMouse {
                            HStack(spacing: 6) {
                                labeledField("X", text: $inspX)
                                labeledField("Y", text: $inspY)
                            }
                        }
                        if ev.kind.isKey {
                            labeledField("Key code", text: $inspKey)
                            if let name = keyName(UInt16(inspKey) ?? ev.keyCode) {
                                hint("Key: \(name)")
                            }
                        }

                        Button(action: applyInspector) {
                            Label("Apply changes", systemImage: "checkmark")
                        }
                        .buttonStyle(PillButtonStyle(size: .small, fullWidth: true))
                    } else if selection.count > 1 {
                        emptyInspector(
                            icon: "square.stack",
                            title: "\(selection.count) events selected",
                            subtitle: "Select one event to edit fields"
                        )
                    } else {
                        emptyInspector(
                            icon: "hand.tap",
                            title: "No selection",
                            subtitle: "Click a row to inspect or edit"
                        )
                    }
                }
            }
            .padding(16)
        }
        .background(Brand.surface3)
    }

    /// A titled group of tools: a caps label over one card.
    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .typo(.monoLabel)
                .foregroundStyle(Brand.muted)
                .padding(.horizontal, 4)

            VStack(alignment: .leading, spacing: 10) { content() }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardSurface(cornerRadius: 14)
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .typo(.caption)
            .foregroundStyle(Brand.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func emptyInspector(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Brand.muted)
                .frame(width: 28, height: 28)
                .background(Brand.surface2, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .typo(.label)
                    .foregroundStyle(Brand.ink)
                Text(subtitle)
                    .typo(.caption)
                    .foregroundStyle(Brand.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func labeledField(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .typo(.label)
                .foregroundStyle(Brand.muted)
            TextField(title, text: text)
                .textFieldStyle(.plain)
                .typo(.mono)
                .foregroundStyle(Brand.ink)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .fieldSurface(cornerRadius: 9)
        }
    }

    // MARK: - Actions

    /// Let the recorder scope undo history to its current macro buffer.
    private func withUndo(_ name: String, _ mutate: () -> Void) {
        recorder.performEdit(named: name, undoManager: undoManager, mutate)
    }

    private func deleteSelected() {
        let idx = IndexSet(selection)
        selection.removeAll()
        withUndo("Delete Events") {
            recorder.deleteEvents(at: idx)
        }
    }

    private func trimBefore() {
        guard selection.count == 1, let id = selection.first else { return }
        withUndo("Trim Before") {
            recorder.trimBefore(index: id)
        }
        selection = recorder.events.isEmpty ? [] : [0]
    }

    private func trimAfter() {
        guard selection.count == 1, let id = selection.first else { return }
        withUndo("Trim After") {
            recorder.trimAfter(index: id)
        }
        selection = recorder.events.indices.contains(id) ? [id] : []
    }

    private func clearAll() {
        selection.removeAll()
        withUndo("Clear All Events") {
            recorder.clearAll()
        }
    }

    private func insertWait() {
        let idx: Int
        if let s = selection.sorted().first {
            idx = s
        } else {
            idx = recorder.events.count
        }
        withUndo("Insert Wait") {
            recorder.insertWait(at: idx, milliseconds: insertWaitMs)
        }
    }

    private func applyStretch() {
        withUndo("Time Stretch") {
            recorder.scaleTime(by: stretchFactor)
        }
        stretchFactor = 1.0
    }

    private func shiftSelection(by delta: TimeInterval) {
        withUndo("Shift Events") {
            recorder.shiftTime(of: IndexSet(selection), by: delta)
        }
    }

    private func applyInspector() {
        guard selection.count == 1, let id = selection.first,
              recorder.events.indices.contains(id) else { return }
        var ev = recorder.events[id]
        if let t = TimeInterval(inspTime) { ev.time = max(0, t) }
        if let x = Double(inspX) { ev.x = CGFloat(x) }
        if let y = Double(inspY) { ev.y = CGFloat(y) }
        if let k = UInt16(inspKey) { ev.keyCode = k }
        var newIndex: Int?
        withUndo("Edit Event") {
            newIndex = recorder.updateEvent(at: id, with: ev)
        }
        // A time edit re-sorts the buffer — follow the event to its new slot
        // so the next inspector edit doesn't write to a stranger.
        if let newIndex { selection = [newIndex] }
        onLoadInspector()
    }
}

// MARK: - Table

/// Fixed column widths shared by the events header + rows.
private enum EventCol {
    static let num: CGFloat = 38
    static let time: CGFloat = 84
    static let pos: CGFloat = 132
    static let key: CGFloat = 80
}

private struct EventTableView: View {
    let rows: [EventRow]
    @Binding var selection: Set<Int>
    @State private var lastAnchor: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("EVENTS")
                    .typo(.monoLabel)
                    .foregroundStyle(Brand.muted)
                Text("\(rows.count)")
                    .typo(.mono)
                    .foregroundStyle(Brand.muted)
                Spacer()
                if !selection.isEmpty {
                    Text("\(selection.count) selected")
                        .typo(.caption)
                        .foregroundStyle(Brand.ink)
                }
            }
            .padding(.horizontal, 4)

            VStack(spacing: 0) {
                headerRow
                Hairline()
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(rows) { row in
                            EventRowView(
                                row: row,
                                selected: selection.contains(row.id),
                                onTap: { mods in handleTap(row.id, mods: mods) }
                            )
                        }
                    }
                }
            }
            .background(Brand.surface)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Brand.line, lineWidth: 1)
            )
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
        .padding(.top, 4)
    }

    private var headerRow: some View {
        HStack(spacing: 0) {
            Text("#").frame(width: EventCol.num, alignment: .leading)
            Text("TIME").frame(width: EventCol.time, alignment: .leading)
            Text("TYPE").frame(maxWidth: .infinity, alignment: .leading)
            Text("POSITION").frame(width: EventCol.pos, alignment: .leading)
            Text("KEY").frame(width: EventCol.key, alignment: .leading)
        }
        .typo(.monoLabel)
        .foregroundStyle(Brand.muted)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Brand.surface3)
    }

    private func handleTap(_ id: Int, mods: NSEvent.ModifierFlags) {
        if mods.contains(.command) {
            if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
            lastAnchor = id
        } else if mods.contains(.shift), let anchor = lastAnchor ?? selection.first,
                  let lo = rows.firstIndex(where: { $0.id == min(anchor, id) }),
                  let hi = rows.firstIndex(where: { $0.id == max(anchor, id) }) {
            selection.formUnion(rows[lo...hi].map(\.id))
        } else {
            selection = [id]
            lastAnchor = id
        }
    }
}

private struct EventRowView: View {
    let row: EventRow
    let selected: Bool
    let onTap: (NSEvent.ModifierFlags) -> Void
    @State private var hovered = false

    private var e: RecordedEvent { row.event }

    var body: some View {
        HStack(spacing: 0) {
            Text(String(format: "%02d", row.id + 1))
                .typo(.mono)
                .foregroundStyle(Brand.muted)
                .frame(width: EventCol.num, alignment: .leading)

            Text(String(format: "%.3fs", e.time))
                .typo(.mono)
                .foregroundStyle(Brand.ink2)
                .frame(width: EventCol.time, alignment: .leading)

            // The kind is named in words; its signal colour only echoes the timeline.
            HStack(spacing: 8) {
                Image(systemName: kindIcon(e.kind))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(kindColor(e.kind))
                    .frame(width: 22, height: 22)
                    .background(
                        selected ? Brand.surface : Brand.surface2,
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
                Text(humanKindName(e.kind))
                    .typo(selected ? .control : .list)
                    .foregroundStyle(Brand.ink)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Group {
                if e.kind.isMouse {
                    Text("(\(Int(e.x)), \(Int(e.y)))")
                } else {
                    Text("—").foregroundStyle(Brand.line)
                }
            }
            .typo(.mono)
            .foregroundStyle(Brand.muted)
            .frame(width: EventCol.pos, alignment: .leading)

            Group {
                if e.kind.isKey {
                    Text(keyName(e.keyCode) ?? "·\(e.keyCode)")
                } else {
                    Text("—").foregroundStyle(Brand.line)
                }
            }
            .typo(.mono)
            .foregroundStyle(Brand.muted)
            .frame(width: EventCol.key, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(
            ZStack(alignment: .leading) {
                Rectangle().fill(
                    selected ? Brand.surface2
                             : (hovered ? Brand.surface3 : Color.clear))
                if selected {
                    Rectangle().fill(Brand.ink).frame(width: 2)
                }
            }
        )
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .onTapGesture { onTap(NSApp.currentEvent?.modifierFlags ?? []) }
    }
}

// MARK: - Footer

private struct EditorFooter: View {
    let eventCount: Int
    let selectedCount: Int
    let duration: TimeInterval

    var body: some View {
        VStack(spacing: 0) {
            Hairline()
            HStack(spacing: 14) {
                Label("\(eventCount) events", systemImage: "wave.3.right")
                Text("·")
                Label(formatDuration(duration), systemImage: "clock")
                if selectedCount > 0 {
                    Text("·")
                    Label("\(selectedCount) selected", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Brand.ink)
                }
                Spacer()
                Text("Edits apply live · use Save to persist")
            }
            .labelStyle(.titleAndIcon)
            .typo(.caption)
            .foregroundStyle(Brand.muted)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
        }
        .background(Brand.surface3)
    }
}

// MARK: - Helpers

func formatDuration(_ d: TimeInterval) -> String {
    let m = Int(d) / 60
    let s = Int(d) % 60
    let cs = Int((d - floor(d)) * 100)
    return String(format: "%02d:%02d.%02d", m, s, cs)
}

func humanKindName(_ k: RecordedEvent.Kind) -> String {
    switch k {
    case .leftMouseDown:     return "Left Click ↓"
    case .leftMouseUp:       return "Left Click ↑"
    case .rightMouseDown:    return "Right Click ↓"
    case .rightMouseUp:      return "Right Click ↑"
    case .mouseMoved:        return "Mouse Move"
    case .leftMouseDragged:  return "Left Drag"
    case .rightMouseDragged: return "Right Drag"
    case .otherMouseDown:    return "Other Click ↓"
    case .otherMouseUp:      return "Other Click ↑"
    case .otherMouseDragged: return "Other Drag"
    case .keyDown:           return "Key Down"
    case .keyUp:             return "Key Up"
    case .flagsChanged:      return "Modifier"
    case .scrollWheel:       return "Scroll"
    }
}

func kindIcon(_ k: RecordedEvent.Kind) -> String {
    if k.isKey { return "keyboard" }
    switch k {
    case .leftMouseDown, .leftMouseUp:           return "cursorarrow.click"
    case .rightMouseDown, .rightMouseUp:         return "cursorarrow.click.2"
    case .mouseMoved:                            return "arrow.up.left.and.arrow.down.right"
    case .leftMouseDragged, .rightMouseDragged,
         .otherMouseDragged:                     return "hand.draw"
    case .scrollWheel:                           return "arrow.up.and.down"
    case .otherMouseDown, .otherMouseUp:         return "circle.grid.cross"
    default:                                     return "circle"
    }
}

func kindColor(_ k: RecordedEvent.Kind) -> Color {
    Brand.eventColor(k)
}

/// Human-readable name for a small set of common Mac keycodes.
func keyName(_ code: UInt16) -> String? {
    let map: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X",
        8: "C", 9: "V", 11: "B", 12: "Q", 13: "W", 14: "E", 15: "R",
        16: "Y", 17: "T", 31: "O", 32: "U", 34: "I", 35: "P", 37: "L",
        38: "J", 40: "K",
        18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6",
        26: "7", 28: "8", 25: "9", 29: "0",
        49: "Space", 36: "Return", 48: "Tab", 51: "Delete", 53: "Escape",
        123: "←", 124: "→", 125: "↓", 126: "↑",
        96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9",
        103: "F11", 109: "F10", 111: "F12", 122: "F1", 120: "F2",
        99: "F3", 118: "F4",
        55: "⌘", 56: "⇧", 58: "⌥", 59: "⌃",
    ]
    return map[code]
}
