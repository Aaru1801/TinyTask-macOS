import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Accent color palette

/// Maps a stored accent name to the colour that tints that macro's icon.
/// `nil`/unknown leave the icon in plain ink.
func cardAccentColor(for accent: String?) -> Color {
    Brand.macroTint(accent)
}

/// Named accent options shown in the per-macro Color submenu.
let accentNames: [String] = [
    "Red", "Orange", "Yellow", "Green", "Teal", "Blue", "Indigo", "Purple", "Pink", "Gray",
]

// MARK: - Root view

struct PopoverContentView: View {
    let controller: MenuBarController
    /// `true` when hosted in the resizable Dock window, `false` for the menu-bar popover.
    var isWindow: Bool = false

    @EnvironmentObject var recorder: Recorder
    @EnvironmentObject var player: Player
    @EnvironmentObject var state: AppState
    @EnvironmentObject var library: MacroLibrary

    @State private var search: String = ""
    @State private var renamingID: UUID?
    @State private var renameText: String = ""
    @State private var selection: Set<UUID> = []
    @State private var filter: LibraryFilter = .all
    @State private var showAssignHotkey: SavedMacro?
    @State private var showAddTag: SavedMacro?
    @State private var showNotesFor: SavedMacro?
    @State private var newTagText: String = ""
    @State private var notesDraft: String = ""
    @State private var isDroppingFiles = false
    @State private var showQuickRun = false
    @FocusState private var searchFocused: Bool
    /// Deterministic anchor for shift-click range selection.
    @State private var lastAnchorID: UUID?

    private var filteredMacros: [SavedMacro] {
        library.macros(for: filter, search: search)
    }

    var body: some View {
        ZStack {
            ZStack {
                Brand.bg.ignoresSafeArea()

                if isWindow {
                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            LibrarySidebar(controller: controller, filter: $filter)
                                .frame(width: 216)
                            // The sidebar's fill runs up under the title bar, so its edge must too.
                            Hairline(vertical: true)
                                .ignoresSafeArea(edges: .top)
                            libraryColumn
                        }
                    }
                } else {
                    libraryColumn
                }

                // File-drop overlay (shown only while user is dragging macro files in)
                if isDroppingFiles {
                    ZStack {
                        Brand.bg.opacity(0.92)
                        VStack(spacing: 10) {
                            Image(systemName: "arrow.down.doc")
                                .font(.system(size: 30, weight: .regular))
                                .foregroundStyle(Brand.ink)
                            Text("Drop to import")
                                .typo(.heading)
                                .foregroundStyle(Brand.ink)
                            Text("Drop a .tinyrec, TinyTask .rec, or .txt macro.")
                                .typo(.caption)
                                .foregroundStyle(Brand.muted)
                        }
                        .padding(20)
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(
                                Brand.muted.opacity(0.7),
                                style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                            )
                            .padding(10)
                    )
                    .transition(.opacity)
                    .allowsHitTesting(false)
                }
            }
            .allowsHitTesting(!showQuickRun)
            .accessibilityHidden(showQuickRun)

            if showQuickRun {
                QuickRunPalette(
                    controller: controller,
                    compact: !isWindow,
                    onDismiss: { withAnimation(Brand.spring) { showQuickRun = false } }
                )
                .environmentObject(recorder)
                .environmentObject(player)
                .environmentObject(state)
                .environmentObject(library)
                .transition(.scale(scale: 0.965).combined(with: .opacity))
                .zIndex(100)
            }
        }
        .frame(
            minWidth: isWindow ? 760 : 400,
            idealWidth: isWindow ? 920 : 400,
            maxWidth: isWindow ? .infinity : 400,
            minHeight: isWindow ? 500 : 540,
            idealHeight: isWindow ? 600 : 540,
            maxHeight: isWindow ? .infinity : 540
        )
        .tint(Brand.ink)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: state.accessibilityGranted)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: state.inputMonitoringGranted)
        .animation(Brand.spring, value: state.recordingCountdownActive)
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: filteredMacros.count)
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: filter)
        .onChange(of: filter) { selection.removeAll() }
        .onReceive(NotificationCenter.default.publisher(for: MenuBarController.focusSearchNotification)) { _ in
            searchFocused = true
        }
        .onReceive(NotificationCenter.default.publisher(for: MenuBarController.quickRunNotification)) { notification in
            guard let targetIsWindow = (notification.object as? NSNumber)?.boolValue,
                  targetIsWindow == isWindow else { return }
            withAnimation(Brand.spring) { showQuickRun = true }
        }
        .sheet(item: $showAssignHotkey) { macro in
            HotkeyAssignmentSheet(
                macro: macro,
                currentHotkey: macro.hotkey,
                allHotkeys: usedHotkeys,
                onSave: { binding in
                    controller.setMacroHotkey(macro.id, to: binding)
                    showAssignHotkey = nil
                },
                onCancel: { showAssignHotkey = nil }
            )
        }
        .sheet(item: $showAddTag) { macro in
            TagAssignmentSheet(
                macro: macro,
                allTags: library.allTags,
                tagText: $newTagText,
                onAdd: { tag in
                    controller.addTag(macro.id, tag)
                    newTagText = ""
                },
                onRemove: { tag in controller.removeTag(macro.id, tag) },
                onDone: { showAddTag = nil; newTagText = "" }
            )
        }
        .sheet(item: $showNotesFor) { macro in
            NotesSheet(
                macro: macro,
                text: $notesDraft,
                onSave: {
                    controller.setMacroNotes(macro.id, to: notesDraft)
                    showNotesFor = nil
                },
                onCancel: { showNotesFor = nil }
            )
            .onAppear { notesDraft = macro.notes }
        }
        .animation(.easeInOut(duration: 0.15), value: isDroppingFiles)
        .onDrop(of: [UTType.fileURL], isTargeted: $isDroppingFiles) { providers in
            handleFileDrop(providers: providers)
        }
    }

    /// Importable macro file extensions accepted via drag-and-drop.
    private static let importableExts: Set<String> = ["tinyrec", "rec", "txt", "trm", "json"]

    /// Returns `true` if any provider was a macro file URL we accepted.
    private func handleFileDrop(providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            accepted = true
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, Self.importableExts.contains(url.pathExtension.lowercased()) else { return }
                DispatchQueue.main.async {
                    controller.importMacro(at: url)
                }
            }
        }
        return accepted
    }

    private var usedHotkeys: Set<UInt32> {
        var s: Set<UInt32> = [
            state.recordHotkey.keyCode,
            state.stopHotkey.keyCode,
            state.playHotkey.keyCode,
        ]
        for m in library.macros { if let hk = m.hotkey { s.insert(hk.keyCode) } }
        return s
    }

    @ViewBuilder
    private var libraryColumn: some View {
        VStack(spacing: 0) {
            LibraryHeader(
                controller: controller,
                search: $search,
                searchFocused: $searchFocused,
                isWindow: isWindow,
                macroCount: library.macros.count,
                title: filter == .all ? "Your macros" : filter.label,
                onQuickRun: { withAnimation(Brand.spring) { showQuickRun = true } }
            )
            .padding(.horizontal, isWindow ? 28 : 16)
            .padding(.top, isWindow ? 28 : 16)
            .padding(.bottom, isWindow ? 20 : 12)

            if hasLiveActivity {
                ActivityCenterView(controller: controller, compact: !isWindow)
                    .padding(.horizontal, isWindow ? 28 : 16)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            #if !HIDE_PERMISSION_BANNER
            if !state.accessibilityGranted || !state.inputMonitoringGranted {
                PermissionBanner(
                    controller: controller,
                    accessibilityGranted: state.accessibilityGranted,
                    inputMonitoringGranted: state.inputMonitoringGranted
                )
                .padding(.horizontal, isWindow ? 28 : 16)
                .padding(.bottom, 12)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
            #endif

            if !visibleSelection.isEmpty {
                SelectionToolbar(
                    selectionCount: visibleSelection.count,
                    onClearSelection: { selection.removeAll() },
                    onDelete: {
                        controller.deleteMacros(visibleSelection)
                        selection.removeAll()
                    },
                    onExport: {
                        for id in visibleSelection { controller.exportMacroToFile(id) }
                    },
                    onAddTag: {
                        if let m = library.macros.first(where: { $0.id == visibleSelection.first }) {
                            showAddTag = m
                        }
                    }
                )
                .padding(.horizontal, isWindow ? 28 : 16)
                .padding(.bottom, 12)
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            // Filter chips — brings the window sidebar's filters to the popover.
            if !isWindow {
                FilterChipRow(filter: $filter, tags: library.allTags)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
            }

            if filteredMacros.isEmpty && hasLiveActivity {
                Spacer(minLength: 0)
            } else if filteredMacros.isEmpty {
                EmptyState(
                    filter: filter,
                    hasSearch: !search.isEmpty,
                    countdownSeconds: state.countdownSeconds,
                    onPrimaryAction: {
                        if !search.isEmpty {
                            search = ""
                        } else if filter == .all {
                            controller.toggleRecording()
                        } else {
                            filter = .all
                        }
                    }
                )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // Computed once for the whole grid, not per card.
                let allChainCandidates = library.macros.map { ($0.id, $0.name) }
                ScrollView {
                    HStack {
                        Text(search.isEmpty ? "\(filteredMacros.count) saved macro\(filteredMacros.count == 1 ? "" : "s")" : "\(filteredMacros.count) result\(filteredMacros.count == 1 ? "" : "s")")
                            .typo(.caption)
                            .foregroundStyle(Brand.muted)
                        Spacer()
                        if isWindow {
                            Text("Select a macro to make it current")
                                .typo(.caption)
                                .foregroundStyle(Brand.muted)
                        }
                    }
                    .padding(.horizontal, isWindow ? 28 : 16)
                    .padding(.top, 4)
                    .padding(.bottom, 12)

                    LazyVGrid(
                        columns: isWindow
                            ? [GridItem(.adaptive(minimum: 280), spacing: 16)]
                            : [GridItem(.flexible())],
                        alignment: .leading,
                        spacing: 16
                    ) {
                        ForEach(filteredMacros) { macro in
                            let activePlayback = player.isPlaying && macro.id == controller.playingMacroID
                            MacroCard(
                                macro: macro,
                                isCurrent: macro.id == library.currentMacroID,
                                isPlaying: activePlayback,
                                playProgress: activePlayback
                                    ? (player.isContinuous ? player.progress : player.overallProgress)
                                    : 0,
                                currentLoop: activePlayback ? player.currentLoop : 0,
                                totalLoops: activePlayback ? player.totalLoops : 1,
                                isSelected: selection.contains(macro.id),
                                isRenaming: renamingID == macro.id,
                                renameText: $renameText,
                                onSelect: { event in
                                    handleCardSelect(macro: macro, event: event)
                                },
                                onPlay: {
                                    selection.removeAll()
                                    if activePlayback {
                                        controller.stopAll()
                                    } else {
                                        controller.playMacroByID(macro.id)
                                    }
                                },
                                onEdit: {
                                    selection.removeAll()
                                    controller.selectMacro(macro.id)
                                    controller.openEditor()
                                },
                                onDelete: {
                                    selection.remove(macro.id)
                                    controller.deleteMacro(macro.id)
                                },
                                onDuplicate: {
                                    controller.duplicateMacro(macro.id)
                                },
                                onExport: {
                                    controller.exportMacroToFile(macro.id)
                                },
                                onExportText: {
                                    controller.exportMacroAsText(macro.id)
                                },
                                onStartRename: {
                                    renamingID = macro.id
                                    renameText = macro.name
                                },
                                onCommitRename: {
                                    if let id = renamingID {
                                        controller.renameMacro(id, to: renameText)
                                    }
                                    renamingID = nil
                                },
                                onSetLoops: { newLoops in
                                    controller.setMacroLoops(macro.id, to: newLoops)
                                },
                                onAssignHotkey: { showAssignHotkey = macro },
                                onClearHotkey: { controller.setMacroHotkey(macro.id, to: nil) },
                                onToggleFavorite: { controller.toggleFavorite(macro.id) },
                                onSetIcon: { icon in controller.setMacroIcon(macro.id, to: icon) },
                                onAddTag: { showAddTag = macro },
                                onDragMove: { fromID, toID in
                                    library.move(id: fromID, before: toID)
                                },
                                onOpenNotes: { showNotesFor = macro },
                                onSetSpeed: { speed in
                                    controller.setMacroSpeed(macro.id, to: speed)
                                },
                                onSetAccent: { color in
                                    controller.setMacroAccent(macro.id, to: color)
                                },
                                onSetChain: { target in
                                    controller.setChain(macro.id, to: target)
                                },
                                chainCandidates: allChainCandidates,
                                chainTargetName: macro.chainTo
                                    .flatMap { id in library.macros.first(where: { $0.id == id })?.name }
                            )
                        }
                    }
                    .padding(.horizontal, isWindow ? 28 : 16)
                    .padding(.bottom, 24)
                }
            }

            // Transient status / feedback line (auto-clears).
            if !state.statusMessage.isEmpty && !hasLiveActivity {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(Brand.muted)
                    Text(state.statusMessage)
                        .typo(.caption)
                        .foregroundStyle(Brand.muted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                }
                .padding(.horizontal, isWindow ? 28 : 16)
                .padding(.vertical, 6)
                .transition(.opacity)
                .onAppear { scheduleStatusClear() }
                .onChange(of: state.statusMessage) { scheduleStatusClear() }
            }

            if isWindow {
                HStack(spacing: 6) {
                    KeyCapView(text: state.recordHotkey.name, size: .sm)
                    Text("Record")
                        .padding(.trailing, 8)
                    KeyCapView(text: state.playHotkey.name, size: .sm)
                    Text("Play")
                    Spacer()
                    KeyCapView(text: state.stopHotkey.name, size: .sm)
                    Text("Stop")
                }
                .typo(.caption)
                .foregroundStyle(Brand.muted)
                .padding(.horizontal, 28)
                .frame(height: 40)
                .overlay(Hairline(), alignment: .top)
            } else {
                Hairline()

                LibraryFooter(controller: controller, state: state, compact: true)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
            }
        }
    }

    /// Clears the status line a few seconds after the latest message.
    private func scheduleStatusClear() {
        let snapshot = state.statusMessage
        guard !snapshot.isEmpty, !recorder.isRecording, !player.isPlaying else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            if state.statusMessage == snapshot {
                withAnimation(.easeOut(duration: 0.25)) { state.statusMessage = "" }
            }
        }
    }

    private var hasLiveActivity: Bool {
        state.recordingCountdownActive || recorder.isRecording || player.isPlaying
    }

    /// Selection restricted to what the current filter/search actually shows —
    /// bulk actions must never touch macros the user can't see.
    private var visibleSelection: Set<UUID> {
        selection.intersection(filteredMacros.map(\.id))
    }

    private func handleCardSelect(macro: SavedMacro, event: NSEvent.ModifierFlags) {
        if event.contains(.command) {
            // Toggle in selection
            if selection.contains(macro.id) {
                selection.remove(macro.id)
            } else {
                selection.insert(macro.id)
            }
            lastAnchorID = macro.id
        } else if event.contains(.shift), let lastID = lastAnchorID ?? library.currentMacroID,
                  let lastIdx = filteredMacros.firstIndex(where: { $0.id == lastID }),
                  let thisIdx = filteredMacros.firstIndex(where: { $0.id == macro.id }) {
            let lo = min(lastIdx, thisIdx)
            let hi = max(lastIdx, thisIdx)
            selection.formUnion(filteredMacros[lo...hi].map(\.id))
        } else {
            selection.removeAll()
            lastAnchorID = macro.id
            controller.selectMacro(macro.id)
        }
    }
}

// MARK: - Filter chips (popover mode)

private struct FilterChipRow: View {
    @Binding var filter: LibraryFilter
    let tags: [String]

    private let primaryFilters: [LibraryFilter] = [.all, .favorites, .recent]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(primaryFilters, id: \.self) { item in
                    chip(item)
                }
                if !tags.isEmpty {
                    Hairline(vertical: true)
                        .frame(height: 14)
                    ForEach(tags, id: \.self) { t in
                        chip(.tag(t))
                    }
                }
            }
            .padding(.vertical, 1)
        }
    }

    // A chip is a pill; the selected one is the single ink fill in the row.
    @ViewBuilder
    private func chip(_ item: LibraryFilter) -> some View {
        let selected = filter == item
        Button {
            withAnimation(Brand.spring) { filter = item }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: item.systemImage)
                    .font(.system(size: 10, weight: .medium))
                Text(item.label)
                    .typo(.pill)
            }
            .foregroundStyle(selected ? Brand.onInk : Brand.ink2)
            .padding(.horizontal, 11)
            .frame(height: 28)
            .background(selected ? Brand.ink : Brand.surface2, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Filter: \(item.label)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Sidebar (window mode)

private struct LibrarySidebar: View {
    let controller: MenuBarController
    @Binding var filter: LibraryFilter
    @EnvironmentObject var library: MacroLibrary
    @EnvironmentObject var state: AppState

    private let filterItems: [LibraryFilter] = [.all, .favorites, .recent, .mostPlayed, .withHotkey]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                BrandMark(size: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Wordmark(size: 15)
                    Text("A little time, returned.")
                        .typo(.caption)
                        .foregroundStyle(Brand.muted)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 20)
            .padding(.bottom, 20)

            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    sectionHeader("WORKSPACE")
                    ForEach(filterItems, id: \.self) { item in
                        sidebarRow(item)
                    }

                    if !library.allTags.isEmpty {
                        sectionHeader("TAGS")
                            .padding(.top, 14)
                        ForEach(library.allTags, id: \.self) { t in
                            sidebarRow(.tag(t))
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
            }

            Hairline()
            VStack(spacing: 1) {
                FooterRow(
                    icon: "bolt",
                    label: "Quick Run",
                    rightAccessory: AnyView(KeyCapView(text: "⌘K", size: .sm)),
                    action: { controller.presentQuickRun() }
                )
                .help("Quick Run (⌘K)")
                LibraryFooter(controller: controller, state: state)
            }
            .padding(10)
        }
        .background(Brand.surface3)
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .typo(.monoLabel)
            .foregroundStyle(Brand.muted)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
    }

    private func sidebarRow(_ item: LibraryFilter) -> some View {
        SidebarRow(
            icon: item.systemImage,
            label: item.label,
            count: library.macros(for: item, search: "").count,
            selected: filter == item
        ) {
            withAnimation(Brand.spring) { filter = item }
        }
    }
}

private struct SidebarRow: View {
    let icon: String
    let label: String
    let count: Int
    let selected: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(selected || hovered ? Brand.ink : Brand.muted)
                    .frame(width: 18)
                Text(label)
                    .typo(selected ? .control : .list)
                    .foregroundStyle(selected || hovered ? Brand.ink : Brand.ink2)
                    .lineLimit(1)
                Spacer()
                Text("\(count)")
                    .typo(.mono)
                    .foregroundStyle(Brand.muted)
            }
            .padding(.horizontal, 9)
            .frame(height: 34)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(selected || hovered ? Brand.surface2 : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Header

private struct LibraryHeader: View {
    let controller: MenuBarController
    @Binding var search: String
    var searchFocused: FocusState<Bool>.Binding
    let isWindow: Bool
    let macroCount: Int
    let title: String
    let onQuickRun: () -> Void
    @EnvironmentObject var recorder: Recorder
    @EnvironmentObject var player: Player
    @EnvironmentObject var state: AppState

    private var statusText: String {
        if state.recordingCountdownActive { return "Get ready to capture your next routine." }
        if recorder.isRecording { return "Recording your mouse and keyboard." }
        if player.isPlaying { return "Your macro is running." }
        return macroCount == 0 ? "Turn a routine into a single action." : "Less repetition. More time for everything else."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isWindow ? 20 : 12) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    if isWindow {
                        Text("LIBRARY")
                            .typo(.monoLabel)
                            .foregroundStyle(Brand.muted)
                        Text(title)
                            .typo(.title)
                            .foregroundStyle(Brand.ink)
                        Text(statusText)
                            .typo(.caption)
                            .foregroundStyle(Brand.muted)
                            .lineLimit(2)
                    } else {
                        HStack(spacing: 8) {
                            BrandMark(size: 24)
                            Wordmark(size: 15)
                        }
                    }
                }
                Spacer(minLength: 0)
                recordButton
            }

            HStack(spacing: 8) {
                searchField
                    .layoutPriority(1)
                Button(action: onQuickRun) {
                    HStack(spacing: 6) {
                        Image(systemName: "bolt")
                            .font(.system(size: 12, weight: .medium))
                        if isWindow { Text("Quick Run") }
                        Text("⌘K")
                            .typo(.mono)
                            .foregroundStyle(Brand.muted)
                    }
                }
                .buttonStyle(PillButtonStyle())
                .fixedSize()
                .disabled(recorder.isRecording || state.recordingCountdownActive)
                .help("Quick Run (⌘K)")
                .accessibilityLabel("Quick Run (⌘K)")

                Button { controller.open() } label: {
                    Image(systemName: "square.and.arrow.down")
                }
                .buttonStyle(IconButtonStyle(diameter: 36))
                .help("Import macro (⌘O)")
                .accessibilityLabel("Import macro (⌘O)")

                if player.isPlaying {
                    Button { controller.stopAll() } label: {
                        Image(systemName: "stop.fill")
                    }
                    .buttonStyle(IconButtonStyle(diameter: 36, tone: .playing))
                    .help("Stop playback")
                    .accessibilityLabel("Stop playback")
                }
            }
        }
    }

    /// Idle it is the view's one primary pill; while recording it turns into Stop.
    private var recordKind: PillButtonStyle.Kind {
        if state.recordingCountdownActive { return .standard }
        return recorder.isRecording ? .danger : .primary
    }

    private var recordButton: some View {
        Button { controller.toggleRecording() } label: {
            HStack(spacing: 8) {
                if state.recordingCountdownActive {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                } else if recorder.isRecording {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 10, weight: .semibold))
                } else {
                    Circle()
                        .fill(Brand.recOnInk)
                        .frame(width: 9, height: 9)
                }
                Text(state.recordingCountdownActive ? "Cancel" : (recorder.isRecording ? "Stop & save" : (isWindow ? "New recording" : "Record")))
                if isWindow {
                    KeyCapView(
                        text: state.recordHotkey.name,
                        size: .sm,
                        variant: state.recordingCountdownActive ? .standard : .onInk
                    )
                }
            }
        }
        .buttonStyle(PillButtonStyle(kind: recordKind, size: isWindow ? .large : .regular))
        .fixedSize()
        .help("\(recordControlLabel) (\(state.recordHotkey.name))")
        .accessibilityLabel(recordControlLabel)
    }

    private var recordControlLabel: String {
        if state.recordingCountdownActive { return "Cancel recording countdown" }
        return recorder.isRecording ? "Stop recording" : "Start recording"
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Brand.muted)
            TextField("Search your macros", text: $search, prompt: Text("Search your macros").foregroundStyle(Brand.muted))
                .textFieldStyle(.plain)
                .typo(.list)
                .foregroundStyle(Brand.ink)
                .focused(searchFocused)
                .accessibilityLabel("Search macros")
            if search.isEmpty {
                Text("⌘F")
                    .typo(.mono)
                    .foregroundStyle(Brand.muted)
            } else {
                Button { search = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Brand.muted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .fieldSurface(focused: searchFocused.wrappedValue)
    }
}

// MARK: - Selection toolbar

private struct SelectionToolbar: View {
    let selectionCount: Int
    let onClearSelection: () -> Void
    let onDelete: () -> Void
    let onExport: () -> Void
    let onAddTag: () -> Void

    @State private var confirmDelete = false

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onClearSelection) {
                Image(systemName: "xmark")
            }
            .buttonStyle(IconButtonStyle(diameter: 26, filled: false))
            .accessibilityLabel("Clear selection")
            Text("\(selectionCount) selected")
                .typo(.label)
                .foregroundStyle(Brand.ink)

            Spacer()

            Button("Add tag…", systemImage: "tag", action: onAddTag)
                .buttonStyle(PillButtonStyle(size: .small))
                .disabled(selectionCount != 1)

            Button("Export", systemImage: "square.and.arrow.up", action: onExport)
                .buttonStyle(PillButtonStyle(size: .small))

            Button("Delete", systemImage: "trash", role: .destructive) {
                confirmDelete = true
            }
            .buttonStyle(PillButtonStyle(kind: .destructive, size: .small))
            .confirmationDialog(
                "Delete \(selectionCount) macro\(selectionCount == 1 ? "" : "s")?",
                isPresented: $confirmDelete,
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) { onDelete() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This can't be undone.")
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .cardSurface(cornerRadius: 16, fill: Brand.surface3)
    }
}

// MARK: - Macro card

private struct MacroCard: View {
    let macro: SavedMacro
    let isCurrent: Bool
    let isPlaying: Bool
    let playProgress: Double
    let currentLoop: Int
    let totalLoops: Int
    let isSelected: Bool
    let isRenaming: Bool
    @Binding var renameText: String

    let onSelect: (NSEvent.ModifierFlags) -> Void
    let onPlay: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onDuplicate: () -> Void
    let onExport: () -> Void
    let onExportText: () -> Void
    let onStartRename: () -> Void
    let onCommitRename: () -> Void
    let onSetLoops: (Int) -> Void
    let onAssignHotkey: () -> Void
    let onClearHotkey: () -> Void
    let onToggleFavorite: () -> Void
    let onSetIcon: (String?) -> Void
    let onAddTag: () -> Void
    let onDragMove: (UUID, UUID) -> Void
    let onOpenNotes: () -> Void
    let onSetSpeed: (Double) -> Void
    let onSetAccent: (String?) -> Void
    let onSetChain: (UUID?) -> Void
    let chainCandidates: [(UUID, String)]
    let chainTargetName: String?

    @State private var hovered = false
    @State private var dragOver = false
    @State private var showCustomSpeed = false
    @State private var customSpeedText = ""
    @State private var confirmDelete = false
    @FocusState private var cardFocused: Bool
    @FocusState private var renameFocused: Bool

    private var durationText: String {
        let d = macro.duration
        let m = Int(d) / 60
        let s = Int(d) % 60
        let cs = Int((d - floor(d)) * 100)
        return String(format: "%02d:%02d.%02d", m, s, cs)
    }

    private var strokeColor: Color {
        if isPlaying { return Brand.accent }
        if isSelected || isCurrent { return Brand.ink }
        if dragOver { return Brand.muted }
        return Brand.line
    }

    var body: some View {
        styledCard
            .onHover { hovered = $0 }
            .onTapGesture {
                let mods = NSApp.currentEvent?.modifierFlags ?? []
                onSelect(mods)
            }
            // Keyboard + assistive access: the card is one focusable element with
            // every action exposed; Delete key removes, Escape commits a rename.
            .focusable()
            .focused($cardFocused)
            .focusEffectDisabled()
            .onDeleteCommand { confirmDelete = true }
            .onExitCommand {
                if isRenaming { onCommitRename() }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilitySummary)
            .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { onSelect([]) }
            .accessibilityAction(named: "Play") { onPlay() }
            .accessibilityAction(named: "Edit") { onEdit() }
            .accessibilityAction(named: macro.favorite ? "Remove favorite" : "Add favorite") { onToggleFavorite() }
            .accessibilityAction(named: "Rename") { onStartRename() }
            .accessibilityAction(named: "Delete") { confirmDelete = true }
            .contextMenu { cardMenuItems }
            .alert("Custom playback speed", isPresented: $showCustomSpeed) {
                TextField("e.g. 1.75", text: $customSpeedText)
                Button("Cancel", role: .cancel) {}
                Button("Set") {
                    let trimmed = customSpeedText.trimmingCharacters(in: .whitespaces)
                    if let v = Double(trimmed) {
                        onSetSpeed(max(0.1, min(10.0, v)))
                    }
                }
            } message: {
                Text("Multiplier between 0.1× and 10×.")
            }
            .confirmationDialog(
                "Delete \(macro.name)?",
                isPresented: $confirmDelete,
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive, action: onDelete)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This macro will be permanently removed.")
            }
            .onDrag {
                NSItemProvider(object: macro.id.uuidString as NSString)
            }
            .onDrop(of: [UTType.text], isTargeted: $dragOver) { providers in
                providers.first?.loadObject(ofClass: NSString.self) { (item, _) in
                    if let s = item as? String, let id = UUID(uuidString: s), id != macro.id {
                        DispatchQueue.main.async { onDragMove(id, macro.id) }
                    }
                }
                return true
            }
    }

    /// The card: `surface` inside a 1px line, never a coloured wash. Current
    /// and selected cards take an ink ring; a playing card takes an accent one.
    private var styledCard: some View {
        cardContent
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(hovered || isSelected ? Brand.surface3 : Brand.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(strokeColor, lineWidth: (isCurrent || isSelected) && !isPlaying ? 1.5 : 1)
            )
            // Keyboard focus: a solid ink ring just outside the card.
            .overlay(
                RoundedRectangle(cornerRadius: 23, style: .continuous)
                    .strokeBorder(Brand.ink.opacity(cardFocused ? 1 : 0), lineWidth: 2)
                    .padding(-4)
            )
            .animation(Brand.quick, value: hovered)
            .animation(Brand.spring, value: isCurrent)
            .animation(Brand.spring, value: isSelected)
            .animation(Brand.spring, value: cardFocused)
            .animation(Brand.spring, value: dragOver)
    }

    @ViewBuilder
    private var cardMenuItems: some View {
        Button("Play") { onPlay() }
        Button("Edit…") { onEdit() }
        Divider()
        Button("Rename…") { onStartRename() }
        Button(macro.favorite ? "Unfavorite" : "Favorite") { onToggleFavorite() }
        Divider()
        Button("Notes…") { onOpenNotes() }
        Button("Add Tag…") { onAddTag() }
        Button("Assign Hotkey…") { onAssignHotkey() }
        if macro.hotkey != nil {
            Button("Clear Hotkey") { onClearHotkey() }
        }
        Divider()
        speedSubmenu()
        colorSubmenu()
        chainSubmenu()
        Divider()
        Button("Duplicate") { onDuplicate() }
        Menu("Export") {
            Button("As TinyRecorder File…") { onExport() }
            Button("As Text…") { onExportText() }
        }
        Divider()
        Button("Delete", role: .destructive) { confirmDelete = true }
    }

    private var cardContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                MacroIconView(macro: macro, isSelected: isSelected, onSetIcon: onSetIcon)
                VStack(alignment: .leading, spacing: 2) {
                    if isRenaming {
                        TextField("Name", text: $renameText, onCommit: onCommitRename)
                            .textFieldStyle(.plain)
                            .typo(.cardTitle)
                            .foregroundStyle(Brand.ink)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .fieldSurface(focused: true, cornerRadius: 9)
                            .focused($renameFocused)
                            .onAppear { renameFocused = true }
                    } else {
                        Text(macro.name)
                            .typo(.cardTitle)
                            .foregroundStyle(Brand.ink)
                            .lineLimit(1)
                    }
                    Text(isPlaying ? "Playing now" : (isCurrent ? "Current macro" : "Edited \(RelativeTime.string(from: macro.modifiedAt))"))
                        .typo(.caption)
                        .foregroundStyle(isPlaying ? Brand.accent : Brand.muted)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button(action: onToggleFavorite) {
                    Image(systemName: macro.favorite ? "star.fill" : "star")
                        .foregroundStyle(macro.favorite ? AnyShapeStyle(Brand.ink) : AnyShapeStyle(.foreground))
                }
                .buttonStyle(IconButtonStyle(diameter: 28, filled: false))
                .help(macro.favorite ? "Remove favorite" : "Add favorite")
                .accessibilityLabel(macro.favorite ? "Remove favorite" : "Add favorite")
            }

            MiniWaveform(events: macro.events, progress: isPlaying ? playProgress : nil)
                .frame(height: 26)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Brand.surface2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)

            HStack(spacing: 8) {
                metaRow
                Spacer(minLength: 4)
                Text("\(macro.eventCount) events")
                    .typo(.caption)
                    .foregroundStyle(Brand.muted)
                    .lineLimit(1)
                if let hk = macro.hotkey {
                    Button(action: onAssignHotkey) { KeyCapView(text: hk.name, size: .sm) }
                        .buttonStyle(.plain)
                        .help("Change hotkey")
                }
            }

            if !macro.tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(macro.tags, id: \.self) { tag in
                            StatusPill(text: tag)
                        }
                    }
                }
                .frame(height: 24)
            }

            playbackRule

            HStack(spacing: 8) {
                Button(action: onPlay) {
                    Label(isPlaying ? "Stop" : "Play", systemImage: isPlaying ? "stop.fill" : "play.fill")
                }
                .buttonStyle(PillButtonStyle(kind: isPlaying ? .playing : .standard, size: .small))
                .help(isPlaying ? "Stop playback" : "Play this macro")

                LoopChip(loops: macro.loops, onChange: onSetLoops)
                Spacer(minLength: 0)
                Button(action: onEdit) {
                    Image(systemName: "slider.horizontal.3")
                }
                .buttonStyle(IconButtonStyle(diameter: 28, filled: false))
                .help("Edit macro")
                .accessibilityLabel("Edit \(macro.name)")
                Menu { cardMenuItems } label: {
                    Image(systemName: "ellipsis")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .tint(Brand.muted)
                .fixedSize()
                .frame(width: 28, height: 28)
                .accessibilityLabel("More actions")
            }
        }
    }

    /// The rule above the actions. While the macro plays it fills with accent
    /// to show how far along it is.
    private var playbackRule: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(isPlaying ? Brand.surface2 : Brand.lineSoft)
                if isPlaying {
                    Capsule()
                        .fill(Brand.accent)
                        .frame(width: max(3, proxy.size.width * max(0, min(1, playProgress))))
                        .animation(.linear(duration: 0.10), value: playProgress)
                }
            }
        }
        .frame(height: isPlaying ? 3 : 1)
    }

    /// What VoiceOver reads for the whole card.
    private var accessibilitySummary: String {
        var parts = [macro.name, durationText]
        if macro.playCount > 0 { parts.append("played \(macro.playCount) times") }
        if macro.hotkey != nil { parts.append("hotkey \(macro.hotkey!.name)") }
        if macro.favorite { parts.append("favorite") }
        return parts.joined(separator: ", ")
    }

    // MARK: - Meta row

    @ViewBuilder
    private var metaRow: some View {
        HStack(spacing: 6) {
            if isPlaying {
                Image(systemName: "waveform.path")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Brand.accent)
                    .symbolEffect(.variableColor.iterative, options: .repeating)
                Text(totalLoops > 0 ? "\(max(1, currentLoop))/\(totalLoops)" : "loop \(max(1, currentLoop))")
                    .typo(.mono)
                    .foregroundStyle(Brand.accent)
                    .contentTransition(.numericText())
            } else {
                Text(durationText)
                    .typo(.mono)
                    .foregroundStyle(Brand.muted)
            }
            if abs(macro.speed - 1.0) > 0.01 {
                Text(formatSpeed(macro.speed))
                    .typo(.mono)
                    .foregroundStyle(Brand.ink2)
            }
            if macro.chainTo != nil {
                Image(systemName: "arrow.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Brand.muted)
                    .help(chainTargetName.map { "Chains to \($0)" } ?? "Chained")
            }
        }
        .lineLimit(1)
        .fixedSize()
    }

    // MARK: - Submenus

    @ViewBuilder
    private func speedSubmenu() -> some View {
        Menu("Speed") {
            ForEach([0.25, 0.5, 1.0, 2.0, 4.0, 8.0], id: \.self) { v in
                Button {
                    onSetSpeed(v)
                } label: {
                    if abs(macro.speed - v) < 0.01 {
                        Label(formatSpeed(v), systemImage: "checkmark")
                    } else {
                        Text(formatSpeed(v))
                    }
                }
            }
            Divider()
            Button("Custom…") {
                customSpeedText = String(format: "%g", macro.speed)
                showCustomSpeed = true
            }
        }
    }

    @ViewBuilder
    private func colorSubmenu() -> some View {
        Menu("Color") {
            Button {
                onSetAccent(nil)
            } label: {
                if macro.accent == nil {
                    Label("Default", systemImage: "checkmark")
                } else {
                    Text("Default")
                }
            }
            Divider()
            ForEach(accentNames, id: \.self) { name in
                Button {
                    onSetAccent(name)
                } label: {
                    if (macro.accent ?? "").caseInsensitiveCompare(name) == .orderedSame {
                        Label(name, systemImage: "checkmark")
                    } else {
                        Text(name)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func chainSubmenu() -> some View {
        let candidates = chainCandidates.filter { $0.0 != macro.id }
        Menu("Chain to") {
            Button {
                onSetChain(nil)
            } label: {
                if macro.chainTo == nil {
                    Label("None", systemImage: "checkmark")
                } else {
                    Text("None")
                }
            }
            if !candidates.isEmpty { Divider() }
            ForEach(candidates, id: \.0) { (id, name) in
                Button {
                    onSetChain(id)
                } label: {
                    if macro.chainTo == id {
                        Label(name, systemImage: "checkmark")
                    } else {
                        Text(name)
                    }
                }
            }
        }
    }

    private func formatSpeed(_ v: Double) -> String {
        // 0.5 → "0.5×", 1.0 → "1×", 1.75 → "1.75×"
        let rounded = (v * 100).rounded() / 100
        if rounded == rounded.rounded() {
            return "\(Int(rounded))×"
        }
        return String(format: "%g×", rounded)
    }
}

// MARK: - Card pieces

private struct MacroIconView: View {
    let macro: SavedMacro
    /// A card picked for a bulk action shows a tick where its icon was.
    var isSelected = false
    let onSetIcon: (String?) -> Void

    private static let symbolPalette: [String] = [
        "wave.3.right", "bolt.fill", "sparkles", "cursorarrow.click",
        "keyboard", "envelope.fill", "doc.fill", "calendar", "message.fill",
        "globe", "terminal.fill", "hammer.fill", "pencil.tip", "paperplane.fill",
        "music.note", "photo.fill", "gamecontroller.fill", "cart.fill",
        "lock.fill", "star.fill",
    ]

    var body: some View {
        Menu {
            Section("SF Symbol") {
                ForEach(Self.symbolPalette, id: \.self) { s in
                    Button {
                        onSetIcon(s)
                    } label: {
                        Label(s, systemImage: s)
                    }
                }
            }
            Divider()
            Button("Reset", role: .destructive) { onSetIcon(nil) }
        } label: {
            Image(systemName: isSelected ? "checkmark" : (macro.icon ?? "wave.3.right"))
                .font(.system(size: 16, weight: .medium))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        // macOS draws a menu's label itself, in the tint. Left to stretch, it
        // pins the glyph to the leading edge, so hug it and let the tile centre it.
        .tint(isSelected ? Brand.onInk : cardAccentColor(for: macro.accent))
        .fixedSize()
        .frame(width: 40, height: 40)
        .background(
            isSelected ? Brand.ink : Brand.surface2,
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .help("Change icon")
        .accessibilityLabel("Change icon")
    }
}

// MARK: - Mini waveform

struct MiniWaveform: View {
    let events: [RecordedEvent]
    var progress: Double? = nil

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let total = events.last?.time ?? 0
            let dur = total > 0 ? total : 1
            let bars = sampleEvents(maxBars: 60, width: w, dur: dur)

            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Brand.line)
                    .frame(height: 1)
                    .frame(maxHeight: .infinity, alignment: .center)

                ForEach(bars.indices, id: \.self) { i in
                    let b = bars[i]
                    RoundedRectangle(cornerRadius: 1, style: .continuous)
                        .fill(color(for: b.kind))
                        .frame(
                            width: b.isImpact ? 2 : 1.2,
                            height: b.isImpact ? h * 0.95 : h * 0.45
                        )
                        .offset(x: b.x)
                }

                // Playback is the accent's one job: the played part and the playhead.
                if let progress {
                    let clamped = max(0, min(1, progress))
                    Rectangle()
                        .fill(Brand.accent.opacity(0.12))
                        .frame(width: w * clamped, height: h)
                    RoundedRectangle(cornerRadius: 1, style: .continuous)
                        .fill(Brand.accent)
                        .frame(width: 1.5, height: h)
                        .offset(x: max(0, w * clamped - 1))
                        .animation(.linear(duration: 0.10), value: clamped)
                }
            }
        }
    }

    private struct Bar { let x: CGFloat; let kind: RecordedEvent.Kind; let isImpact: Bool }

    private func sampleEvents(maxBars: Int, width: CGFloat, dur: TimeInterval) -> [Bar] {
        guard !events.isEmpty else { return [] }
        let n = min(events.count, maxBars)
        var result: [Bar] = []
        result.reserveCapacity(n)
        for sample in 0..<n {
            // Evenly sample the complete recording, including its final event.
            // Integer division previously exceeded maxBars for many event counts
            // and biased every waveform toward the beginning of the macro.
            let i = n == 1
                ? 0
                : Int((Double(sample) * Double(events.count - 1) / Double(n - 1)).rounded())
            let ev = events[i]
            let x = CGFloat(ev.time / dur) * width
            result.append(Bar(x: x, kind: ev.kind, isImpact: Brand.isImpact(ev.kind)))
        }
        return result
    }

    private func color(for kind: RecordedEvent.Kind) -> Color {
        Brand.eventColor(kind)
    }
}

// MARK: - Empty state

private struct EmptyState: View {
    let filter: LibraryFilter
    let hasSearch: Bool
    let countdownSeconds: Int
    let onPrimaryAction: () -> Void

    /// Nothing recorded yet and nothing narrowing the list.
    private var isFirstRun: Bool { filter == .all && !hasSearch }

    var body: some View {
        VStack(spacing: 14) {
            if isFirstRun {
                DotOrb(size: 104)
                (Text("Your next routine, ").foregroundStyle(Brand.ink)
                    + Text("on repeat.").foregroundStyle(Brand.muted))
                    .typo(.title)
                    .multilineTextAlignment(.center)
            } else {
                Image(systemName: hasSearch ? "magnifyingglass" : (filter == .favorites ? "star" : "tray"))
                    .font(.system(size: 24, weight: .regular))
                    .foregroundStyle(Brand.ink)
                    .frame(width: 64, height: 64)
                    .background(Brand.surface2, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                Text(title)
                    .typo(.statusLine)
                    .foregroundStyle(Brand.ink)
                    .multilineTextAlignment(.center)
            }
            Text(subtitle)
                .typo(.list)
                .foregroundStyle(Brand.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)

            Button(action: onPrimaryAction) {
                HStack(spacing: 8) {
                    if isFirstRun {
                        Circle()
                            .fill(Brand.recOnInk)
                            .frame(width: 9, height: 9)
                    }
                    Text(primaryActionTitle)
                }
            }
            .buttonStyle(PillButtonStyle(kind: isFirstRun ? .primary : .standard, size: isFirstRun ? .large : .regular))
            .padding(.top, 6)
        }
        .padding(24)
    }

    private var title: String {
        if hasSearch { return "No matches" }
        switch filter {
        case .favorites:  return "No favorites yet"
        case .recent:     return "Nothing recent"
        case .mostPlayed: return "No playback history"
        case .withHotkey: return "No macros with hotkeys"
        case .tag(let t): return "No macros tagged \(t)"
        case .all:        return "Your next routine, on repeat."
        }
    }

    private var subtitle: String {
        if hasSearch { return "Try a different search term." }
        switch filter {
        case .favorites: return "Tap the ★ on any card to favorite it."
        case .all:
            if countdownSeconds > 0 {
                return "Capture your first macro. Recording begins after a \(countdownSeconds)-second countdown."
            }
            return "Capture your first macro. Recording starts immediately."
        default:         return "Try the All filter."
        }
    }

    private var primaryActionTitle: String {
        if hasSearch { return "Clear search" }
        return filter == .all ? "Record your first macro" : "Show all macros"
    }
}

// MARK: - Footer

private struct LibraryFooter: View {
    let controller: MenuBarController
    @ObservedObject var state: AppState
    var compact = false

    var body: some View {
        if compact {
            HStack(spacing: 4) {
                Button("Library", systemImage: "sidebar.left") { controller.showMainWindow() }
                Button("Editor", systemImage: "slider.horizontal.3") { controller.openEditor() }
                Spacer()
                Button("Settings", systemImage: "gearshape") { controller.showSettingsWindow() }
            }
            .buttonStyle(QuietButtonStyle())
        } else {
            VStack(spacing: 1) {
                FooterRow(
                    icon: "plus",
                    label: "New macro",
                    rightAccessory: AnyView(KeyCapView(text: "⌘R", size: .sm)),
                    action: { controller.toggleRecording() }
                )
                FooterRow(
                    icon: "slider.horizontal.below.rectangle",
                    label: "Open editor",
                    rightAccessory: nil,
                    action: { controller.openEditor() }
                )
                FooterRow(
                    icon: "gearshape",
                    label: "Settings",
                    rightAccessory: AnyView(KeyCapView(text: "⌘,", size: .sm)),
                    action: { controller.showSettingsWindow() }
                )
            }
        }
    }
}

private struct FooterRow: View {
    let icon: String
    let label: String
    let rightAccessory: AnyView?
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(hovered ? Brand.ink : Brand.muted)
                    .frame(width: 18)
                Text(label)
                    .typo(.list)
                    .foregroundStyle(hovered ? Brand.ink : Brand.ink2)
                    .lineLimit(1)
                Spacer()
                if let r = rightAccessory { r }
            }
            .padding(.horizontal, 9)
            .frame(height: 34)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(hovered ? Brand.surface2 : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

// MARK: - Permission banner

// Compiled out of "ship" builds via -DHIDE_PERMISSION_BANNER (see build.sh
// TINYRECORDER_SWIFT_FLAGS); normal builds always include it.
#if !HIDE_PERMISSION_BANNER
private struct PermissionBanner: View {
    let controller: MenuBarController
    let accessibilityGranted: Bool
    let inputMonitoringGranted: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.shield.fill")
                .font(.system(size: 15))
                .foregroundStyle(Brand.maybe)

            VStack(alignment: .leading, spacing: 2) {
                Text("Permissions required")
                    .typo(.label)
                    .foregroundStyle(Brand.ink)
                Text("Grant Accessibility & Input Monitoring to record and replay.")
                    .typo(.caption)
                    .foregroundStyle(Brand.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()

            Button("Open") {
                if !accessibilityGranted {
                    controller.openAccessibilityPrefs()
                } else if !inputMonitoringGranted {
                    controller.openInputMonitoringPrefs()
                }
            }
            .buttonStyle(PillButtonStyle(kind: .primary, size: .small))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Brand.maybeBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
#endif

// MARK: - Loop chip

struct LoopChip: View {
    let loops: Int
    let onChange: (Int) -> Void
    @State private var showCustom = false
    @State private var customText = ""
    @State private var hovered = false

    var body: some View {
        Menu {
            Section("Repeat") {
                Button("1× (no loop)") { onChange(1) }
                Button("2×")           { onChange(2) }
                Button("5×")           { onChange(5) }
                Button("10×")          { onChange(10) }
                Button("25×")          { onChange(25) }
                Button("100×")         { onChange(100) }
            }
            Divider()
            Button { onChange(0) } label: { Label("Continuous", systemImage: "infinity") }
            Divider()
            Button("Custom…") {
                customText = loops > 0 ? "\(loops)" : ""
                showCustom = true
            }
        } label: {
            Label(loops <= 0 ? "∞" : "\(loops)×", systemImage: loops <= 0 ? "infinity" : "repeat")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        // macOS draws a menu's label itself, in the tint; the pill goes around it.
        .tint(Brand.ink2)
        .fixedSize()
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(hovered ? Brand.line : Brand.surface2, in: Capsule())
        .help(loops <= 0 ? "Repeats continuously" : (loops == 1 ? "Plays once" : "Repeats \(loops) times"))
        .accessibilityLabel(loops <= 0 ? "Repeat: continuous" : "Repeat: \(loops) times")
        .onHover { hovered = $0 }
        .alert("Custom repeat count", isPresented: $showCustom) {
            TextField("e.g. 42", text: $customText)
            Button("Cancel", role: .cancel) {}
            Button("Set") {
                let trimmed = customText.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty || trimmed == "∞" { onChange(0) }
                else if let n = Int(trimmed) { onChange(normalizedLoopCount(n)) }
            }
        } message: {
            Text("Enter a number, or 0 (or leave blank) for continuous.")
        }
    }
}

// MARK: - Hotkey assignment sheet

private struct HotkeyAssignmentSheet: View {
    let macro: SavedMacro
    let currentHotkey: HotkeyBinding?
    let allHotkeys: Set<UInt32>
    let onSave: (HotkeyBinding?) -> Void
    let onCancel: () -> Void

    @State private var selected: UInt32?

    private let fkeys: [(UInt32, String)] = [
        (KeyCode.f1, "F1"), (KeyCode.f2, "F2"), (KeyCode.f3, "F3"), (KeyCode.f4, "F4"),
        (KeyCode.f5, "F5"), (KeyCode.f6, "F6"), (KeyCode.f7, "F7"), (KeyCode.f8, "F8"),
        (KeyCode.f9, "F9"), (KeyCode.f10, "F10"), (KeyCode.f11, "F11"), (KeyCode.f12, "F12"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Assign hotkey")
                    .typo(.heading)
                    .foregroundStyle(Brand.ink)
                Text("Choose an F-key to play **\(macro.name)** from any app.")
                    .typo(.caption)
                    .foregroundStyle(Brand.muted)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 56))], spacing: 6) {
                ForEach(fkeys, id: \.0) { (code, name) in
                    let inUse = allHotkeys.contains(code) && code != currentHotkey?.keyCode
                    let on = selected == code
                    Button {
                        selected = code
                    } label: {
                        Text(name)
                            .typo(.mono)
                            .foregroundStyle(on ? Brand.onInk : Brand.ink)
                            .frame(maxWidth: .infinity)
                            .frame(height: 34)
                            .background(on ? Brand.ink : Brand.surface2, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(inUse)
                    .opacity(inUse ? 0.45 : 1)
                    .help(inUse ? "Already in use" : "")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }

            HStack(spacing: 8) {
                if currentHotkey != nil {
                    Button("Clear") { onSave(nil) }
                        .buttonStyle(PillButtonStyle(kind: .destructive))
                }
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(PillButtonStyle())
                Button("Assign") {
                    if let s = selected, let pair = fkeys.first(where: { $0.0 == s }) {
                        onSave(HotkeyBinding(keyCode: pair.0, name: pair.1))
                    }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(PillButtonStyle(kind: .primary))
                .disabled(selected == nil)
            }
        }
        .padding(24)
        .frame(width: 400)
        .background(Brand.bg)
        .onAppear { selected = currentHotkey?.keyCode }
    }
}

// MARK: - Notes sheet

private struct NotesSheet: View {
    let macro: SavedMacro
    @Binding var text: String
    let onSave: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Notes")
                    .typo(.heading)
                    .foregroundStyle(Brand.ink)
                Text("A free-form scratchpad attached to **\(macro.name)**.")
                    .typo(.caption)
                    .foregroundStyle(Brand.muted)
            }

            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text("What does this macro do? When did you build it? Any caveats…")
                        .typo(.list)
                        .foregroundStyle(Brand.muted)
                        .padding(.horizontal, 14)
                        .padding(.top, 12)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $text)
                    .scrollContentBackground(.hidden)
                    .typo(.list)
                    .foregroundStyle(Brand.ink)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 12)
            }
            .frame(minHeight: 200, idealHeight: 220)
            .fieldSurface(cornerRadius: 14)

            HStack(spacing: 8) {
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(PillButtonStyle())
                Button("Save", action: onSave)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(PillButtonStyle(kind: .primary))
            }
        }
        .padding(24)
        .frame(width: 480)
        .background(Brand.bg)
    }
}

// MARK: - Tag assignment sheet

private struct TagAssignmentSheet: View {
    let macro: SavedMacro
    let allTags: [String]
    @Binding var tagText: String
    let onAdd: (String) -> Void
    let onRemove: (String) -> Void
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Tags")
                    .typo(.heading)
                    .foregroundStyle(Brand.ink)
                Text("Tag **\(macro.name)** to organize your library.")
                    .typo(.caption)
                    .foregroundStyle(Brand.muted)
            }

            HStack(spacing: 8) {
                TextField("New tag", text: $tagText, prompt: Text("New tag").foregroundStyle(Brand.muted))
                .onSubmit { onAdd(tagText) }
                .textFieldStyle(.plain)
                .typo(.list)
                .foregroundStyle(Brand.ink)
                .padding(.horizontal, 12)
                .frame(height: 36)
                .fieldSurface()
                Button("Add") { onAdd(tagText) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(PillButtonStyle())
                    .disabled(tagText.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            if !macro.tags.isEmpty {
                Text("Current")
                    .typo(.label)
                    .foregroundStyle(Brand.muted)
                FlowChips(items: macro.tags, onRemove: onRemove)
            }
            if !allTags.isEmpty {
                Text("Suggestions")
                    .typo(.label)
                    .foregroundStyle(Brand.muted)
                FlowChips(items: allTags.filter { !macro.tags.contains($0) }, onRemove: nil, onAdd: onAdd)
            }

            HStack {
                Spacer()
                Button("Done", action: onDone)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(PillButtonStyle(kind: .primary))
            }
        }
        .padding(24)
        .frame(width: 400)
        .background(Brand.bg)
    }
}

private struct FlowChips: View {
    let items: [String]
    let onRemove: ((String) -> Void)?
    var onAdd: ((String) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 6)], alignment: .leading, spacing: 6) {
                ForEach(items, id: \.self) { t in
                    HStack(spacing: 5) {
                        Text(t)
                            .typo(.pill)
                            .lineLimit(1)
                        if let onRemove {
                            Button { onRemove(t) } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8, weight: .bold))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove \(t)")
                        }
                    }
                    .foregroundStyle(Brand.ink2)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Brand.surface2, in: Capsule())
                    .onTapGesture { onAdd?(t) }
                }
            }
        }
    }
}

// MARK: - Settings panel

struct SettingsPanel: View {
    let controller: MenuBarController
    /// True when hosted in the dedicated Settings window.
    var inWindow: Bool = false
    @EnvironmentObject var state: AppState
    @EnvironmentObject var library: MacroLibrary

    @State private var showCustomLoop = false
    @State private var customLoopText = ""

    private let fkeys: [(UInt32, String)] = [
        (KeyCode.f1, "F1"), (KeyCode.f2, "F2"), (KeyCode.f3, "F3"), (KeyCode.f4, "F4"),
        (KeyCode.f5, "F5"), (KeyCode.f6, "F6"), (KeyCode.f7, "F7"), (KeyCode.f8, "F8"),
        (KeyCode.f9, "F9"), (KeyCode.f10, "F10"), (KeyCode.f11, "F11"), (KeyCode.f12, "F12"),
    ]

    private var appVersion: String {
        let short = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "dev"
        return "v" + short
    }

    /// F-keys that another binding already owns (other globals + macro hotkeys).
    private func takenKeyCodes(excluding current: UInt32) -> Set<UInt32> {
        var taken: Set<UInt32> = [
            state.recordHotkey.keyCode,
            state.stopHotkey.keyCode,
            state.playHotkey.keyCode,
        ]
        for m in library.macros {
            if let hk = m.hotkey { taken.insert(hk.keyCode) }
        }
        taken.remove(current)
        return taken
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            settingsHeader

            if inWindow {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 20) {
                        generalGroup
                        recordingGroup
                        permissionsGroup
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)

                    VStack(alignment: .leading, spacing: 20) {
                        hotkeysGroup
                        playbackGroup
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            } else {
                hotkeysGroup
                generalGroup
                recordingGroup
                playbackGroup
                permissionsGroup
            }

            settingsFooter
        }
        .padding(inWindow ? 28 : 16)
        .frame(width: inWindow ? 740 : 360)
        .background(Brand.bg)
        .tint(Brand.ink)
        .alert("Custom loop count", isPresented: $showCustomLoop) {
            TextField("e.g. 42", text: $customLoopText)
            Button("Cancel", role: .cancel) {}
            Button("Set") {
                let trimmed = customLoopText.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty || trimmed == "∞" { state.loops = 0 }
                else if let n = Int(trimmed) { state.loops = normalizedLoopCount(n) }
            }
        } message: {
            Text("Enter a number, or 0 (or leave blank) for continuous.")
        }
    }

    private var settingsHeader: some View {
        HStack(spacing: 12) {
            BrandMark(size: inWindow ? 36 : 28)
            VStack(alignment: .leading, spacing: 2) {
                Text("TinyRecorder")
                    .typo(.heading)
                    .foregroundStyle(Brand.ink)
                Text("Recording and playback preferences")
                    .typo(.caption)
                    .foregroundStyle(Brand.muted)
            }
            Spacer()
            Text(appVersion)
                .typo(.mono)
                .foregroundStyle(Brand.muted)
        }
    }

    private var hotkeysGroup: some View {
        settingsGroup("Hotkeys") {
            hotkeyRow(title: "Record / Stop", binding: Binding(
                get: { state.recordHotkey },
                set: { state.recordHotkey = $0; controller.reapplyHotkeys() }
            ))
            Hairline(soft: true)
            hotkeyRow(title: "Stop everything", binding: Binding(
                get: { state.stopHotkey },
                set: { state.stopHotkey = $0; controller.reapplyHotkeys() }
            ))
            Hairline(soft: true)
            hotkeyRow(title: "Play", binding: Binding(
                get: { state.playHotkey },
                set: { state.playHotkey = $0; controller.reapplyHotkeys() }
            ))
            Hairline(soft: true)
            settingsNote("Control shortcut keystrokes are excluded from recordings. Other input is still recorded while a hotkey is held.")
        }
    }

    private var generalGroup: some View {
        settingsGroup("General") {
            settingsRow(
                "Show as",
                help: "Menu bar only hides the Dock icon. Open TinyRecorder from its menu-bar icon."
            ) {
                SegmentedPicker(
                    segments: [
                        Segment(value: false, label: "Dock app"),
                        Segment(value: true, label: "Menu bar only"),
                    ],
                    selection: Binding(
                        get: { state.menuBarOnly },
                        set: { controller.setMenuBarOnly($0) }
                    )
                )
            }
        }
    }

    private var recordingGroup: some View {
        settingsGroup("Recording") {
            settingsRow("Countdown") {
                SegmentedPicker(
                    segments: [
                        Segment(value: 0, label: "Off"),
                        Segment(value: 1, label: "1s"),
                        Segment(value: 3, label: "3s"),
                        Segment(value: 5, label: "5s"),
                    ],
                    selection: $state.countdownSeconds
                )
            }
            Hairline(soft: true)
            Toggle(isOn: $state.showRecordingHUD) {
                Text("Show floating HUD").typo(.control)
            }
            .toggleStyle(SwitchToggleStyle())
            .padding(.vertical, 10)
            Hairline(soft: true)
            Toggle(isOn: $state.soundEnabled) {
                Text("Sound effects").typo(.control)
            }
            .toggleStyle(SwitchToggleStyle())
            .padding(.vertical, 10)
        }
    }

    private var playbackGroup: some View {
        settingsGroup("Default playback") {
            settingsRow("Repeat") {
                Menu {
                    Button("1× (no loop)") { state.loops = 1 }
                    Button("2×") { state.loops = 2 }
                    Button("5×") { state.loops = 5 }
                    Button("10×") { state.loops = 10 }
                    Button("25×") { state.loops = 25 }
                    Button("100×") { state.loops = 100 }
                    Divider()
                    Button { state.loops = 0 } label: { Label("Continuous", systemImage: "infinity") }
                    Divider()
                    Button("Custom…") {
                        customLoopText = state.loops > 0 ? "\(state.loops)" : ""
                        showCustomLoop = true
                    }
                } label: {
                    Text(state.loops <= 0 ? "∞ Continuous" : "\(state.loops)×")
                }
                .pillMenu()
            }
            Hairline(soft: true)
            settingsRow("Speed") {
                SegmentedPicker(
                    segments: [
                        Segment(value: 0.5, label: "0.5×"),
                        Segment(value: 1.0, label: "1×"),
                        Segment(value: 2.0, label: "2×"),
                        Segment(value: 4.0, label: "4×"),
                    ],
                    selection: $state.speed
                )
            }
            Hairline(soft: true)
            Toggle(isOn: $state.hideDuringPlayback) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Hide TinyRecorder while playing")
                        .typo(.control)
                    Text("Prevents recorded coordinates from clicking TinyRecorder's own windows.")
                        .typo(.caption)
                        .foregroundStyle(Brand.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(SwitchToggleStyle())
            .padding(.vertical, 10)
            Hairline(soft: true)
            Label("Move the mouse, click, scroll, or press a key to stop playback.", systemImage: "hand.raised")
                .typo(.caption)
                .foregroundStyle(Brand.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 10)
        }
    }

    private var permissionsGroup: some View {
        settingsGroup("Permissions") {
            permissionRow(title: "Accessibility",
                          granted: state.accessibilityGranted,
                          action: controller.openAccessibilityPrefs)
            Hairline(soft: true)
            permissionRow(title: "Input Monitoring",
                          granted: state.inputMonitoringGranted,
                          action: controller.openInputMonitoringPrefs)
        }
    }

    private var settingsFooter: some View {
        HStack {
            Button("Replay welcome") { controller.showWelcome() }
            Spacer()
            Button("Quit TinyRecorder") { controller.quit() }
        }
        .buttonStyle(QuietButtonStyle())
    }

    /// A titled group of rows: a caps label over one card.
    private func settingsGroup<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .typo(.monoLabel)
                .foregroundStyle(Brand.muted)
                .padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 0) { content() }
                .padding(.horizontal, 14)
                .padding(.vertical, 2)
                .cardSurface()
        }
    }

    /// One setting: what it is on the left, its control on the right, and any
    /// help underneath at full width.
    private func settingsRow<Control: View>(
        _ title: String,
        help: String? = nil,
        @ViewBuilder control: () -> Control
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Text(title)
                    .typo(.control)
                    .foregroundStyle(Brand.ink)
                Spacer(minLength: 8)
                control()
            }
            if let help {
                Text(help)
                    .typo(.caption)
                    .foregroundStyle(Brand.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 10)
    }

    private func settingsNote(_ text: String) -> some View {
        Text(text)
            .typo(.caption)
            .foregroundStyle(Brand.muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 10)
    }

    /// One permission row: a Granted pill when the permission is held, or a
    /// "Grant…" button (opens System Settings) when it isn't — so an
    /// already-granted permission never lingers looking like an open prompt.
    private func permissionRow(title: String, granted: Bool, action: @escaping () -> Void) -> some View {
        settingsRow(title) {
            if granted {
                StatusPill(text: "Granted", tone: .pass, systemImage: "checkmark")
            } else {
                Button("Grant…") { action() }
                    .buttonStyle(PillButtonStyle(kind: .primary, size: .small))
            }
        }
    }

    private func hotkeyRow(title: String, binding: Binding<HotkeyBinding>) -> some View {
        let taken = takenKeyCodes(excluding: binding.wrappedValue.keyCode)
        return settingsRow(title) {
            Menu {
                ForEach(fkeys, id: \.0) { pair in
                    Button {
                        // Refuse keys owned by another global or a macro hotkey —
                        // double-registering the same Carbon key breaks both.
                        guard !taken.contains(pair.0) else {
                            state.statusMessage = "That key is already assigned."
                            return
                        }
                        binding.wrappedValue = HotkeyBinding(keyCode: pair.0, name: pair.1)
                    } label: {
                        if pair.0 == binding.wrappedValue.keyCode {
                            Label(pair.1, systemImage: "checkmark")
                        } else {
                            Text(taken.contains(pair.0) ? "\(pair.1) (in use)" : pair.1)
                        }
                    }
                    .disabled(taken.contains(pair.0))
                }
            } label: {
                Text(binding.wrappedValue.name)
            }
            .pillMenu()
            .accessibilityLabel("\(title) hotkey")
        }
    }
}