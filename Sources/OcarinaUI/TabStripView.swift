import AppKit
import SwiftUI

/// The tabs, down the left or across the top.
///
/// Two groups with a line between them, which is Arc's arrangement: what you
/// keep is above the line as tiles, what you are passing through is below it
/// as rows. Dragging a tab across the line is how it changes groups.
struct TabStripView: View {
    static let width: CGFloat = 230
    static let barHeight: CGFloat = 40
    private static let space = "tabs"

    @Environment(\.theme) private var theme
    let model: OcarinaModel
    let axis: TabDrag.Axis

    @State private var frames: [UUID: CGRect] = [:]
    @State private var line: CGRect = .zero
    @State private var drag: TabDrag?
    @State private var renaming: UUID?

    private var pinned: [TabItem] { model.tabs.filter(\.isPinned) }
    private var loose: [TabItem] { model.tabs.filter { !$0.isPinned } }

    var body: some View {
        Group {
            if axis == .down { column } else { bar }
        }
        .coordinateSpace(name: Self.space)
        .onPreferenceChange(TabFrames.self) { value in
            MainActor.assumeIsolated { frames = value }
        }
        .onPreferenceChange(DividerFrame.self) { value in
            MainActor.assumeIsolated { line = value }
        }
        .overlay(alignment: .topLeading) { carried }
    }

    // MARK: - Staying awake

    private static let awakeHelp = "This Mac doesn’t sleep while Ocarina is running, as long as the lid is open."
    private static let lidHelp = """
        This Mac doesn’t sleep with the lid open or shut. The Mac can get warm, so don’t put it in a bag. \
        On battery it sleeps as usual at \(SleepGuard.lowBattery)%.
        """

    private var awake: SleepGuard { model.sleepGuard }

    /// Off takes the lid with it, so turning this back on never quietly
    /// brings the other one along.
    private var open: Binding<Bool> {
        Binding { awake.isEnabled } set: { isOn in
            if !isOn { awake.coversClosedLid = false }
            awake.isEnabled = isOn
        }
    }

    private var lid: Binding<Bool> {
        Binding { awake.isEnabled && awake.coversClosedLid } set: { isOn in
            if isOn { awake.isEnabled = true }
            awake.coversClosedLid = isOn
        }
    }

    // MARK: - Down the side

    private var column: some View {
        VStack(spacing: 0) {
            Wordmark(pitch: 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 10)

            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    pinnedGrid
                    divider
                    VStack(spacing: 3) {
                        ActionRow(symbol: "plus", title: "New Tab", trailing: "⌘T") { model.newTab() }
                        ForEach(Array(loose.enumerated()), id: \.element.id) { index, tab in
                            row(tab).overlay(alignment: .top) { marker(before: tab, at: index) }
                        }
                        Color.clear.frame(height: 24).overlay(alignment: .top) { endMarker }
                    }
                }
                .padding(.horizontal, 8)
            }
            .scrollIndicators(.never)

            VStack(spacing: 1) {
                if let usage = model.usage { UsageLine(usage: usage) }
                SwitchRow(symbol: "cup.and.saucer", title: "Awake, Lid Open", help: Self.awakeHelp, isOn: open)
                SwitchRow(symbol: "laptopcomputer", title: "Awake, Lid Shut Too", help: Self.lidHelp, isOn: lid)
                ActionRow(symbol: "gearshape", title: "Settings", trailing: "⌘,") {
                    model.showSettings()
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
        .frame(width: Self.width)
    }

    @ViewBuilder
    private var pinnedGrid: some View {
        if !pinned.isEmpty {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3),
                spacing: 6
            ) {
                ForEach(Array(pinned.enumerated()), id: \.element.id) { index, tab in
                    PinnedTile(
                        tab: tab, isSelected: tab.id == model.selectedTabID, showsLabel: true,
                        unpin: { model.setPinned(false, for: tab.id) },
                        close: { model.closeTab(tab.id) }
                    )
                    .overlay(alignment: .leading) { tileMarker(before: tab, at: index) }
                    .modifier(handling(tab))
                }
            }
            .padding(.bottom, 8)
        } else if drag != nil {
            // Only while something is in the hand. An empty box asking to be
            // filled the rest of the time is furniture.
            Text("Drop here to pin")
                .font(theme.uiFont(11))
                .foregroundStyle(theme.chrome.textSecondary.color)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(theme.chrome.rowHover.color.opacity(drag?.drop.isPinned == true ? 0.14 : 0.06))
                }
                .padding(.bottom, 8)
        }
    }

    private func row(_ tab: TabItem) -> some View {
        TabRow(
            tab: tab, isSelected: tab.id == model.selectedTabID,
            isRenaming: renaming == tab.id, isCompact: axis == .across,
            rename: { model.rename(tab.id, to: $0) },
            endRename: { renaming = nil },
            pin: { model.setPinned(true, for: tab.id) },
            close: { model.closeTab(tab.id) }
        )
        .modifier(handling(tab))
    }

    // MARK: - Across the top

    private var bar: some View {
        HStack(spacing: 6) {
            HStack(spacing: 4) {
                ForEach(Array(pinned.enumerated()), id: \.element.id) { index, tab in
                    PinnedTile(
                        tab: tab, isSelected: tab.id == model.selectedTabID, showsLabel: false,
                        unpin: { model.setPinned(false, for: tab.id) },
                        close: { model.closeTab(tab.id) }
                    )
                    .overlay(alignment: .leading) { tileMarker(before: tab, at: index) }
                    .modifier(handling(tab))
                }
                if pinned.isEmpty, drag != nil {
                    Text("Pin")
                        .font(theme.uiFont(11))
                        .foregroundStyle(theme.chrome.textSecondary.color)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background {
                            RoundedRectangle(cornerRadius: 6).fill(
                                theme.chrome.rowHover.color.opacity(drag?.drop.isPinned == true ? 0.14 : 0.06)
                            )
                        }
                }
            }
            divider
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    ForEach(Array(loose.enumerated()), id: \.element.id) { index, tab in
                        row(tab)
                            .frame(width: 188)
                            .overlay(alignment: .leading) { marker(before: tab, at: index) }
                    }
                    IconButton(symbol: "plus", help: "New Tab (⌘T)") { model.newTab() }
                        .overlay(alignment: .leading) { endMarker }
                }
            }
            .scrollIndicators(.never)
            if let usage = model.usage { UsageLine(usage: usage).fixedSize() }
            IconButton(
                symbol: "cup.and.saucer", help: "Awake, Lid Open", isOn: awake.isEnabled
            ) { open.wrappedValue.toggle() }
            IconButton(
                symbol: "laptopcomputer", help: "Awake, Lid Shut Too", isOn: lid.wrappedValue
            ) { lid.wrappedValue.toggle() }
            IconButton(symbol: "gearshape", help: "Settings (⌘,)") { model.showSettings() }
        }
        .padding(.horizontal, 10)
        .frame(height: Self.barHeight)
    }

    // MARK: - Dragging

    private var divider: some View {
        Rectangle()
            .fill(axis == .down || !pinned.isEmpty || drag != nil ? theme.separator : .clear)
            .frame(width: axis == .across ? 1 : nil, height: axis == .down ? 1 : 18)
            .background {
                GeometryReader { geometry in
                    Color.clear.preference(
                        key: DividerFrame.self, value: geometry.frame(in: .named(Self.space))
                    )
                }
            }
            .padding(.bottom, axis == .down ? 6 : 0)
    }

    private func handling(_ tab: TabItem) -> TabHandling {
        TabHandling(
            model: model, tab: tab, space: Self.space, isCarried: drag?.id == tab.id,
            renaming: $renaming,
            popsOverToRename: tab.isPinned,
            moved: { point in
                drag = TabDrag(id: tab.id, location: point, drop: TabDrag.drop(
                    of: tab.id, at: point, line: line, axis: axis,
                    tabs: model.tabs.map { ($0.id, $0.isPinned) }, frames: frames
                ))
            },
            dropped: {
                if let drop = drag?.drop {
                    withAnimation(.easeOut(duration: 0.15)) {
                        model.move(tab.id, toPinned: drop.isPinned, at: drop.index)
                    }
                }
                drag = nil
            }
        )
    }

    /// The tab under the pointer, over everything.
    @ViewBuilder
    private var carried: some View {
        if let drag, let tab = model.tabs.first(where: { $0.id == drag.id }) {
            HStack(spacing: 7) {
                Image(systemName: tab.symbol).font(.system(size: 12))
                Text(tab.title).font(theme.uiFont(12)).lineLimit(1)
            }
            .foregroundStyle(theme.chrome.textPrimary.color)
            .padding(.horizontal, 9)
            .frame(maxWidth: 180, minHeight: 28)
            .fixedSize()
            .glass(cornerRadius: 8)
            .offset(x: drag.location.x + 8, y: drag.location.y - 14)
            .allowsHitTesting(false)
        }
    }

    /// Counted without the tab in the hand, which is how `TabDrop` counts.
    private func isLanding(before index: Int, in group: [TabItem], pinned: Bool) -> Bool {
        guard let drag, drag.drop.isPinned == pinned, group[index].id != drag.id else { return false }
        return group[..<index].filter { $0.id != drag.id }.count == drag.drop.index
    }

    private var landingMark: some View {
        Capsule().fill(theme.chrome.accent.color)
    }

    @ViewBuilder
    private func marker(before tab: TabItem, at index: Int) -> some View {
        if isLanding(before: index, in: loose, pinned: false) {
            landingMark.frame(width: axis == .across ? 2 : nil, height: axis == .down ? 2 : 24)
        }
    }

    @ViewBuilder
    private var endMarker: some View {
        if let drag, !drag.drop.isPinned,
           drag.drop.index == loose.filter({ $0.id != drag.id }).count {
            landingMark.frame(width: axis == .across ? 2 : nil, height: axis == .down ? 2 : 24)
        }
    }

    @ViewBuilder
    private func tileMarker(before tab: TabItem, at index: Int) -> some View {
        if isLanding(before: index, in: pinned, pinned: true) {
            landingMark.frame(width: 2).padding(.vertical, 4).offset(x: -4)
        }
    }
}

// MARK: - What a tab answers to

/// Select, rename, drag and the menu, the same for a tile and a row.
private struct TabHandling: ViewModifier {
    let model: OcarinaModel
    let tab: TabItem
    let space: String
    let isCarried: Bool
    @Binding var renaming: UUID?
    let popsOverToRename: Bool
    let moved: (CGPoint) -> Void
    let dropped: () -> Void

    func body(content: Content) -> some View {
        content
            .opacity(isCarried ? 0.35 : 1)
            .contentShape(.rect)
            .background {
                GeometryReader { geometry in
                    Color.clear.preference(
                        key: TabFrames.self, value: [tab.id: geometry.frame(in: .named(space))]
                    )
                }
            }
            .help([tab.title, tab.subtitle].compactMap { $0 }.joined(separator: "\n"))
            .simultaneousGesture(TapGesture(count: 2).onEnded { renaming = tab.id })
            .simultaneousGesture(TapGesture().onEnded { model.selectTab(tab.id) })
            .gesture(
                DragGesture(minimumDistance: 5, coordinateSpace: .named(space))
                    .onChanged { moved($0.location) }
                    .onEnded { _ in dropped() },
                including: renaming == tab.id ? .subviews : .all
            )
            .popover(isPresented: Binding(
                get: { popsOverToRename && renaming == tab.id },
                set: { if !$0 { renaming = nil } }
            )) {
                RenameField(
                    title: tab.title, commit: { model.rename(tab.id, to: $0) },
                    end: { renaming = nil }
                )
                .frame(width: 200)
                .padding(10)
            }
            .contextMenu { menu }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.selectTab(tab.id) }
    }

    @ViewBuilder
    private var menu: some View {
        Button(tab.isPinned ? "Unpin Tab" : "Pin Tab") { model.setPinned(!tab.isPinned, for: tab.id) }
        Button("Move Back") { model.shift(tab.id, by: -1) }.disabled(!model.canShift(tab.id, by: -1))
        Button("Move Forward") { model.shift(tab.id, by: 1) }.disabled(!model.canShift(tab.id, by: 1))
        Divider()
        Button("Rename…") { renaming = tab.id }
        if tab.isManuallyNamed {
            Button("Name Automatically") { model.resumeAutomaticNaming(for: tab.id) }
        }
        Menu("Icon") {
            Button("Automatic") { model.setIcon(nil, for: tab.id) }
            Divider()
            ForEach(TabStylist.icons, id: \.symbol) { icon in
                Button { model.setIcon(icon.symbol, for: tab.id) } label: {
                    Label(icon.name, systemImage: icon.symbol)
                }
            }
        }
        Divider()
        Button("Close Tab") { model.closeTab(tab.id) }
    }
}

// MARK: - A pinned tab

private struct PinnedTile: View {
    @Environment(\.theme) private var theme
    let tab: TabItem
    let isSelected: Bool
    /// Down the side there is room for a word. Across the top there is not.
    let showsLabel: Bool
    let unpin: () -> Void
    let close: () -> Void
    @State private var isHovered = WindowShot.isHovering

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: tab.symbol)
                .font(.system(size: showsLabel ? 15 : 13))
                .frame(height: 18)
                .foregroundStyle(isSelected ? theme.chrome.textPrimary.color
                                            : theme.chrome.textSecondary.color)
            if showsLabel {
                Text(tab.shortTitle)
                    .font(theme.uiFont(9.5))
                    .foregroundStyle(isSelected ? theme.chrome.textPrimary.color
                                                : theme.chrome.textSecondary.color)
                    .lineLimit(1)
                    .padding(.horizontal, 4)
            }
        }
        .frame(maxWidth: showsLabel ? .infinity : 34)
        .frame(width: showsLabel ? nil : 34, height: showsLabel ? 60 : 32)
        .contentShape(.rect)
        .glass(
            cornerRadius: showsLabel ? 11 : 8,
            tint: theme.chrome.rowSelected.color.opacity(isSelected ? 0.30 : isHovered ? 0.16 : 0.09)
        )
        .overlay(alignment: .topTrailing) {
            if isHovered, showsLabel {
                TabButton(symbol: "xmark", help: "Close Tab", size: 18, action: close).padding(3)
            } else if tab.displayActivity != .idle {
                StatusDot(activity: tab.displayActivity).padding(showsLabel ? 4 : 1)
            }
        }
        .overlay(alignment: .topLeading) {
            if isHovered, showsLabel {
                TabButton(symbol: "pin.slash.fill", help: "Unpin Tab", size: 18, action: unpin).padding(3)
            }
        }
        .onHover { isHovered = $0 }
    }
}

// MARK: - A tab in the list

private struct TabRow: View {
    @Environment(\.theme) private var theme
    let tab: TabItem
    let isSelected: Bool
    let isRenaming: Bool
    let isCompact: Bool
    let rename: (String) -> Void
    let endRename: () -> Void
    let pin: () -> Void
    let close: () -> Void
    @State private var isHovered = WindowShot.isHovering

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: tab.symbol)
                .font(.system(size: 12))
                .foregroundStyle(theme.chrome.textSecondary.color)
                .frame(width: 16)

            if isRenaming {
                RenameField(title: tab.title, commit: rename, end: endRename)
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text(tab.title)
                        .font(theme.uiFont(12))
                        .foregroundStyle(theme.chrome.textPrimary.color)
                    if !isCompact, let detail = tab.detail {
                        Text(detail)
                            .font(theme.uiFont(10))
                            .foregroundStyle(theme.chrome.textTertiary.color)
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

                if isHovered || tab.displayActivity != .idle {
                    if isHovered {
                        HStack(spacing: 4) {
                            TabButton(symbol: "pin.fill", help: "Pin Tab (⌘D)", action: pin)
                            TabButton(symbol: "xmark", help: "Close Tab (⌘W)", action: close)
                        }
                        .accessibilityLabel("Close Tab")
                    } else {
                        StatusDot(activity: tab.displayActivity).frame(width: 16, height: 16)
                    }
                }
            }
        }
        .padding(.horizontal, isCompact ? 10 : 12)
        .frame(maxWidth: .infinity, minHeight: isCompact ? 32 : (tab.detail == nil ? 38 : 50))
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(theme.chrome.rowSelected.color.opacity(isSelected ? 0.12 : isHovered ? 0.06 : 0))
        }
        .onHover { isHovered = $0 }
    }
}

private struct RenameField: View {
    let title: String
    let commit: (String) -> Void
    let end: () -> Void
    @State private var draft = ""
    @FocusState private var isFocused: Bool
    @State private var isDone = false

    var body: some View {
        TextField("Name", text: $draft)
            .textFieldStyle(.roundedBorder)
            .controlSize(.small)
            .focused($isFocused)
            .onSubmit { finish(saving: true) }
            .onExitCommand { finish(saving: false) }
            .commitOnClickOutside { finish(saving: true) }
            .onAppear {
                draft = title
                // The terminal holds the window's first responder and
                // SwiftUI's focus does not take it away: without this the name
                // you type is typed into the shell.
                NSApp.keyWindow?.makeFirstResponder(nil)
                DispatchQueue.main.async { isFocused = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    (NSApp.keyWindow?.firstResponder as? NSTextView)?.selectAll(nil)
                }
            }
    }

    private func finish(saving: Bool) {
        guard !isDone else { return }
        isDone = true
        // Unchanged is not a rename: it would freeze the automatic name.
        if saving, draft != title { commit(draft) }
        end()
    }
}

// MARK: - The rest of the strip

private struct ActionRow: View {
    @Environment(\.theme) private var theme
    let symbol: String
    let title: String
    let trailing: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 12)).frame(width: 16)
                Text(title).font(theme.uiFont(12))
                Spacer(minLength: 4)
                Text(trailing)
                    .font(theme.uiFont(11))
                    .foregroundStyle(theme.chrome.textTertiary.color)
            }
            .foregroundStyle(theme.chrome.textSecondary.color)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(theme.chrome.rowHover.color.opacity(isHovered ? 0.06 : 0))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

/// An action's row, with a switch at the end of it.
private struct SwitchRow: View {
    @Environment(\.theme) private var theme
    let symbol: String
    let title: String
    let help: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 12)).frame(width: 16)
            Text(title).font(theme.uiFont(12)).lineLimit(1).fixedSize()
            Spacer(minLength: 4)
            Toggle(title, isOn: $isOn)
                .toggleStyle(.switch).controlSize(.mini).labelsHidden()
                .tint(theme.chrome.accent.color)
        }
        .foregroundStyle(theme.chrome.textSecondary.color)
        .padding(.horizontal, 12)
        .frame(height: 34)
        .contentShape(.rect)
        .onTapGesture { isOn.toggle() }
        .help(help)
    }
}

/// Pin and close, on a tab. They carry their own backing, so they read as
/// buttons before the pointer reaches them.
private struct TabButton: View {
    @Environment(\.theme) private var theme
    let symbol: String
    let help: String
    var size: CGFloat = 22
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size / 2, weight: .bold))
                .foregroundStyle(theme.chrome.textPrimary.color)
                .frame(width: size, height: size)
                .background {
                    RoundedRectangle(cornerRadius: size * 0.3)
                        .fill(theme.chrome.rowHover.color.opacity(isHovered ? 0.34 : 0.16))
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Shows and hides the tabs, from the titlebar.
public struct TabsToggle: View {
    private let model: OcarinaModel
    public init(model: OcarinaModel) { self.model = model }

    public var body: some View {
        if !model.tabs.isEmpty {
            IconButton(
                symbol: model.preferences.tabPlacement == .left ? "sidebar.left" : "rectangle.topthird.inset.filled",
                help: model.preferences.showsTabs ? "Hide Tabs" : "Show Tabs"
            ) { model.preferences.showsTabs.toggle() }
            .padding(.leading, 4)
        }
    }
}

/// Shows and hides the tasks. Only there when the tab in front has a chat.
public struct TasksToggle: View {
    private let model: OcarinaModel
    public init(model: OcarinaModel) { self.model = model }

    public var body: some View {
        if model.isAgentSelected {
            IconButton(
                symbol: "sidebar.right",
                help: model.preferences.showsTasks ? "Hide Tasks" : "Show Tasks"
            ) { model.preferences.showsTasks.toggle() }
            .padding(.trailing, 8)
        }
    }
}

struct IconButton: View {
    @Environment(\.theme) private var theme
    let symbol: String
    let help: String
    /// For the ones that stay on.
    var isOn = false
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.chrome.textPrimary.color.opacity(isHovered || isOn ? 1 : 0.8))
                .frame(width: 28, height: 26)
                .background {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(theme.chrome.rowHover.color.opacity(isHovered ? 0.18 : isOn ? 0.14 : 0))
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
