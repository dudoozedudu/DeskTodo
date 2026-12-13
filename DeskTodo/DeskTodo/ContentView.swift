import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var store = TodoStore.shared
    @State private var newTaskTitle: String = ""
    @State private var selectedInputTagID: UUID?
    @State private var showingTagDropdown: Bool = false
    @State private var draggingTaskID: UUID?
    @State private var editingTaskID: UUID?
    @State private var keyMonitor: Any?
    @State private var rowHeights: [UUID: CGFloat] = [:]
    @State private var measuredTasksHeight: CGFloat = 0
    @State private var isCelebrating: Bool = false
    @State private var celebrationToken: UUID = UUID()

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: BrutalistLayout.sectionSpacing) {
                dateTabBar
                taskInputBar
                taskProgressBar
                taskListSection
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            if showingTagDropdown {
                // Transparent hit-testable backdrop for outside-click dismissal
                Color.black.opacity(0.001)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        showingTagDropdown = false
                    }
                    .zIndex(50)

                TagDropdownPanel(
                    store: store,
                    selectedTagID: $selectedInputTagID,
                    isPresented: $showingTagDropdown
                )
                .offset(
                    x: 0,
                    y: BrutalistLayout.headerHeight + BrutalistLayout.sectionSpacing + BrutalistLayout.inputBarHeight - 1
                )
                .zIndex(100)
            }
        }
        .padding(BrutalistLayout.outerPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(BrutalistTheme.background)
        .clipShape(Rectangle())
        .onAppear {
            installEscapeMonitor()
        }
        .onDisappear {
            removeEscapeMonitor()
        }
    }

    // MARK: - Top Date Strip (Exact Integer-Fraction Width Fit + Fixed Close Button)

    private var dateTabBar: some View {
        HStack(spacing: 0) {
            GeometryReader { geo in
                let stripWidth = max(120, geo.size.width)
                let visibleCount = max(2, Int(floor(stripWidth / 90.0)))
                let slotWidth = (stripWidth + BrutalistTheme.borderWidth) / CGFloat(visibleCount)
                let tabButtonWidth = max(50, slotWidth - BrutalistTheme.borderWidth)

                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 0) {
                            ForEach(store.dateKeys, id: \.self) { key in
                                let isSelected = (key == store.selectedDateKey)
                                Button {
                                    store.selectDateKey(key)
                                } label: {
                                    Text(store.formattedTabTitle(for: key))
                                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                                        .foregroundStyle(isSelected ? BrutalistTheme.background : BrutalistTheme.foreground)
                                        .fixedSize()
                                        .frame(width: tabButtonWidth, height: BrutalistLayout.headerHeight)
                                        .background(isSelected ? BrutalistTheme.foreground : BrutalistTheme.background)
                                }
                                .buttonStyle(.plain)
                                .id(key)

                                gridDividerVertical(height: BrutalistLayout.headerHeight)
                            }
                        }
                    }
                    .background(HorizontalWheelScrollBridge())
                    .onChange(of: store.selectedDateKey) { _, newKey in
                        withAnimation(.easeInOut(duration: 0.15)) {
                            proxy.scrollTo(newKey, anchor: .center)
                        }
                    }
                }
                .frame(width: stripWidth, height: BrutalistLayout.headerHeight, alignment: .leading)
                .clipped()
            }
            .frame(maxWidth: .infinity, maxHeight: BrutalistLayout.headerHeight)

            gridDividerVertical(height: BrutalistLayout.headerHeight)

            Button {
                DesktopWidgetController.shared.hide()
            } label: {
                Text("×")
                    .font(.system(size: 16, weight: .bold, design: .monospaced))
                    .foregroundStyle(BrutalistTheme.foreground)
                    .frame(width: BrutalistLayout.headerHeight, height: BrutalistLayout.headerHeight)
                    .background(BrutalistTheme.background)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Hide Desktop Widget (reopen from Menu Bar)")
        }
        .padding(.horizontal, BrutalistTheme.borderWidth)
        .frame(height: BrutalistLayout.headerHeight)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrutalistTheme.background)
        .overlay(
            Rectangle()
                .strokeBorder(BrutalistTheme.foreground, lineWidth: BrutalistTheme.borderWidth)
        )
    }

    // MARK: - Task Input Bar

    private var taskInputBar: some View {
        let activeTag = store.tag(for: selectedInputTagID)

        return HStack(spacing: 0) {
            if let activeTag {
                let tagFill = Color(hex: activeTag.hexColor)
                let tagText = BrutalistTheme.contrastForeground(forHex: activeTag.hexColor)

                HStack(spacing: 4) {
                    Button {
                        showingTagDropdown.toggle()
                    } label: {
                        Text(activeTag.name)
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(tagText)
                            .lineLimit(1)
                            .padding(.leading, 8)
                            .frame(height: BrutalistLayout.inputBarHeight)
                    }
                    .buttonStyle(.plain)

                    Button {
                        selectedInputTagID = nil
                    } label: {
                        Text("×")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(tagText)
                            .padding(.trailing, 8)
                            .padding(.leading, 2)
                            .frame(height: BrutalistLayout.inputBarHeight)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Clear selected tag")
                }
                .background(tagFill)
            } else {
                Button {
                    showingTagDropdown.toggle()
                } label: {
                    Text("+ TAG")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(BrutalistTheme.foreground)
                        .padding(.horizontal, 10)
                        .frame(height: BrutalistLayout.inputBarHeight)
                        .background(BrutalistTheme.background)
                }
                .buttonStyle(.plain)
                .help("Select or create tag")
            }

            gridDividerVertical(height: BrutalistLayout.inputBarHeight)

            TextField(
                "",
                text: $newTaskTitle,
                prompt: Text("Add task...")
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(BrutalistTheme.muted)
            )
            .textFieldStyle(.plain)
            .font(.system(size: 12, weight: .medium, design: .monospaced))
            .foregroundStyle(BrutalistTheme.foreground)
            .padding(.horizontal, 10)
            .frame(height: BrutalistLayout.inputBarHeight)
            .onSubmit {
                submitTask()
            }
        }
        .frame(height: BrutalistLayout.inputBarHeight)
        .background(BrutalistTheme.background)
        .overlay(
            Rectangle()
                .strokeBorder(BrutalistTheme.foreground, lineWidth: BrutalistTheme.borderWidth)
        )
    }

    // MARK: - 8px Progress Bar + 32x32 frogg Marker (32px Bounding Container)

    private var taskProgressBar: some View {
        let tasks = store.currentTasks
        let total = tasks.count
        let completed = tasks.filter(\.isCompleted).count
        let progress = total == 0 ? 0.0 : Double(completed) / Double(total)

        return GeometryReader { geo in
            let trackWidth = max(0, geo.size.width)
            let fillWidth = trackWidth * progress
            let spriteSize = BrutalistLayout.frogSpriteSize
            let frogX = max(0, min(trackWidth - spriteSize, fillWidth - (spriteSize / 2)))

            ZStack(alignment: .leading) {
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(BrutalistTheme.background)

                    Rectangle()
                        .fill(BrutalistTheme.foreground)
                        .frame(width: fillWidth)
                }
                .frame(width: trackWidth, height: BrutalistLayout.progressTrackHeight)
                .overlay(
                    Rectangle()
                        .strokeBorder(BrutalistTheme.foreground, lineWidth: BrutalistTheme.borderWidth)
                )

                Group {
                    if isCelebrating {
                        AnimatedCelebrationGIFView()
                            .frame(width: 32, height: 32)
                    } else {
                        Image("frogg_2")
                            .resizable()
                            .interpolation(.none)
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 28, height: 28)
                    }
                }
                .frame(width: 24, height: 24)
                .offset(x: frogX)
            }
            .frame(width: trackWidth, height: BrutalistLayout.progressContainerHeight, alignment: .leading)
            .animation(.easeInOut(duration: 0.2), value: progress)
        }
        .frame(height: BrutalistLayout.progressContainerHeight)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Ruled Brutalist Notebook Task List (Variable-Height Rows + Full Filler Slots)

    private var taskListSection: some View {
        let tasks = store.currentTasks

        return GeometryReader { geo in
            let innerHeight = max(0, geo.size.height - (BrutalistTheme.borderWidth * 2))
            let remainingHeight = max(0, innerHeight - measuredTasksHeight)
            let emptySlotCount: Int = {
                if tasks.isEmpty {
                    return max(0, Int(floor((innerHeight + BrutalistTheme.borderWidth + 0.5) / BrutalistLayout.rowStep)))
                } else {
                    return max(0, Int(floor((remainingHeight + 0.5) / BrutalistLayout.rowStep)))
                }
            }()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    ForEach(Array(tasks.enumerated()), id: \.element.id) { index, item in
                        if index > 0 {
                            gridDividerHorizontal
                        }

                        TaskRowView(
                            item: item,
                            tag: store.tag(for: item.tagID),
                            checkboxColumnWidth: BrutalistLayout.checkboxColumnWidth,
                            isDragging: draggingTaskID == item.id,
                            editingTaskID: $editingTaskID,
                            onToggle: {
                                let completedNow = store.toggleTask(item.id)
                                if completedNow {
                                    triggerCelebration()
                                }
                            },
                            onCommitEdit: { updatedTitle in
                                store.updateTaskTitle(item.id, title: updatedTitle)
                                editingTaskID = nil
                            },
                            onDelete: {
                                if editingTaskID == item.id {
                                    editingTaskID = nil
                                }
                                store.deleteTask(item.id)
                            }
                        )
                        .background(
                            GeometryReader { rowGeo in
                                Color.clear.preference(
                                    key: TaskRowHeightsPreferenceKey.self,
                                    value: [item.id: rowGeo.size.height]
                                )
                            }
                        )
                        .onDrag {
                            draggingTaskID = item.id
                            return NSItemProvider(object: item.id.uuidString as NSString)
                        }
                        .onDrop(
                            of: [UTType.text],
                            delegate: TaskReorderDropDelegate(
                                targetItem: item,
                                draggingTaskID: $draggingTaskID,
                                store: store
                            )
                        )
                    }

                    ForEach(0..<emptySlotCount, id: \.self) { slotIndex in
                        if !tasks.isEmpty || slotIndex > 0 {
                            gridDividerHorizontal
                        }

                        EmptyTaskSlotRow(
                            checkboxColumnWidth: BrutalistLayout.checkboxColumnWidth,
                            rowHeight: BrutalistLayout.taskRowHeight
                        )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .top)
            }
            .padding(.vertical, BrutalistTheme.borderWidth)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            .background(BrutalistTheme.background)
            .clipped()
            .overlay(
                Rectangle()
                    .strokeBorder(BrutalistTheme.foreground, lineWidth: BrutalistTheme.borderWidth)
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onPreferenceChange(TaskRowHeightsPreferenceKey.self) { heights in
            rowHeights = heights
            recalculateRowOffsets()
        }
        .onChange(of: store.currentTasks) { _, _ in
            recalculateRowOffsets()
        }
        .onChange(of: store.selectedDateKey) { _, _ in
            editingTaskID = nil
            recalculateRowOffsets()
        }
    }

    // MARK: - Helpers

    private var gridDividerHorizontal: some View {
        Rectangle()
            .fill(BrutalistTheme.foreground)
            .frame(height: BrutalistTheme.borderWidth)
            .frame(maxWidth: .infinity)
    }

    private func gridDividerVertical(height: CGFloat) -> some View {
        Rectangle()
            .fill(BrutalistTheme.foreground)
            .frame(width: BrutalistTheme.borderWidth, height: height)
    }

    private func submitTask() {
        let trimmed = newTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.addTask(title: trimmed, tagID: selectedInputTagID)
        newTaskTitle = ""
    }

    private func recalculateRowOffsets() {
        let tasks = store.currentTasks
        var offsets: [CGFloat] = []
        offsets.reserveCapacity(tasks.count)
        var running: CGFloat = 0

        for (idx, item) in tasks.enumerated() {
            if idx > 0 {
                running += BrutalistTheme.borderWidth
            }
            let h = rowHeights[item.id] ?? BrutalistLayout.taskRowHeight
            running += h
            offsets.append(running)
        }

        measuredTasksHeight = running
        store.taskRowBottomOffsets = offsets

        Task { @MainActor in
            DesktopWidgetController.shared.resnapHeightForContentChange()
        }
    }

    private func triggerCelebration() {
        let token = UUID()
        celebrationToken = token
        isCelebrating = true

        let duration = Self.gifCycleDuration()
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(duration))
            if celebrationToken == token {
                isCelebrating = false
            }
        }
    }

    private static func gifCycleDuration() -> Double {
        guard let url = Bundle.main.url(forResource: "frogg_celebrate", withExtension: "gif"),
              let data = try? Data(contentsOf: url),
              let rep = NSBitmapImageRep(data: data),
              let frameCount = (rep.value(forProperty: .frameCount) as? NSNumber)?.intValue,
              frameCount > 0 else {
            return 2.4
        }

        var total: Double = 0
        for idx in 0..<frameCount {
            rep.setProperty(.currentFrame, withValue: idx)
            let frameDuration = (rep.value(forProperty: .currentFrameDuration) as? NSNumber)?.doubleValue ?? 0.1
            total += max(0.05, frameDuration)
        }
        // Ensure at least ~2.0–3.0s celebration cycle if the single loop is shorter
        if total < 2.0 {
            let loops = Int(ceil(2.2 / max(0.2, total)))
            return min(3.0, Double(loops) * total)
        }
        return min(3.0, total)
    }

    private func installEscapeMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Escape
                if showingTagDropdown {
                    showingTagDropdown = false
                    return nil
                }
                if editingTaskID != nil {
                    editingTaskID = nil
                    return nil
                }
            }
            return event
        }
    }

    private func removeEscapeMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }
}

// MARK: - Preference Key for Cumulative Variable Row Heights

private struct TaskRowHeightsPreferenceKey: PreferenceKey {
    static let defaultValue: [UUID: CGFloat] = [:]

    static func reduce(value: inout [UUID: CGFloat], nextValue: () -> [UUID: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

// MARK: - Nearest-Neighbor Animated Celebration GIF View (32x32)

private struct AnimatedCelebrationGIFView: NSViewRepresentable {
    final class CrispGIFImageView: NSImageView {
        override var intrinsicContentSize: NSSize {
            NSSize(width: 32, height: 32)
        }
    }

    func makeNSView(context: Context) -> CrispGIFImageView {
        let view = CrispGIFImageView()
        view.imageScaling = .scaleProportionallyUpOrDown
        view.imageAlignment = .alignCenter
        view.animates = true
        view.wantsLayer = true
        view.layer?.magnificationFilter = .nearest
        view.layer?.minificationFilter = .nearest
        view.layer?.masksToBounds = false
        if let url = Bundle.main.url(forResource: "frogg_celebrate", withExtension: "gif"),
           let image = NSImage(contentsOf: url) {
            view.image = image
        }
        return view
    }

    func updateNSView(_ nsView: CrispGIFImageView, context: Context) {
        nsView.animates = true
        nsView.layer?.magnificationFilter = .nearest
        nsView.layer?.minificationFilter = .nearest
    }
}

// MARK: - Mouse Wheel Horizontal Scroll Bridge

private struct HorizontalWheelScrollBridge: NSViewRepresentable {
    func makeNSView(context: Context) -> WheelInterceptorNSView {
        WheelInterceptorNSView()
    }

    func updateNSView(_ nsView: WheelInterceptorNSView, context: Context) {}

    final class WheelInterceptorNSView: NSView {
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil, monitor == nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                    self?.handleScrollWheel(event) ?? event
                }
            } else if window == nil, let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        deinit {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
        }

        private func handleScrollWheel(_ event: NSEvent) -> NSEvent? {
            guard let window, event.window === window else { return event }
            let localPoint = convert(event.locationInWindow, from: nil)
            guard bounds.contains(localPoint) else { return event }

            // Let trackpad horizontal swipes pass straight through natively.
            guard abs(event.scrollingDeltaX) < 0.01, abs(event.scrollingDeltaY) > 0.01 else {
                return event
            }

            guard let scrollView = findHorizontalScrollView(at: event.locationInWindow, in: window.contentView) else {
                return event
            }

            let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 14.0
            let clipView = scrollView.contentView
            let docWidth = scrollView.documentView?.frame.width ?? 0
            let maxX = max(0, docWidth - clipView.bounds.width)
            var origin = clipView.bounds.origin
            origin.x = max(0, min(maxX, origin.x - delta))
            clipView.scroll(to: origin)
            scrollView.reflectScrolledClipView(clipView)
            return nil
        }

        private func findHorizontalScrollView(at windowPoint: NSPoint, in root: NSView?) -> NSScrollView? {
            guard let root else { return nil }
            let pointInRoot = root.convert(windowPoint, from: nil)
            guard root.bounds.contains(pointInRoot) else { return nil }

            if let scrollView = root as? NSScrollView,
               let doc = scrollView.documentView,
               doc.frame.width > scrollView.contentView.bounds.width + 1 {
                return scrollView
            }

            for subview in root.subviews.reversed() {
                if let found = findHorizontalScrollView(at: windowPoint, in: subview) {
                    return found
                }
            }
            return nil
        }
    }
}

// MARK: - Task Drag & Drop Reorder Delegate

private struct TaskReorderDropDelegate: DropDelegate {
    let targetItem: TodoItem
    @Binding var draggingTaskID: UUID?
    let store: TodoStore

    func dropEntered(info: DropInfo) {
        guard let draggingID = draggingTaskID,
              draggingID != targetItem.id else { return }
        let items = store.currentTasks
        guard let fromIndex = items.firstIndex(where: { $0.id == draggingID }),
              let toIndex = items.firstIndex(where: { $0.id == targetItem.id }) else { return }

        withAnimation(.easeInOut(duration: 0.12)) {
            store.moveTasks(
                from: IndexSet(integer: fromIndex),
                to: toIndex > fromIndex ? toIndex + 1 : toIndex
            )
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingTaskID = nil
        return true
    }
}

// MARK: - Task Row & Empty Ruled Slot

private struct TaskRowView: View {
    let item: TodoItem
    let tag: TodoTag?
    let checkboxColumnWidth: CGFloat
    let isDragging: Bool
    @Binding var editingTaskID: UUID?
    let onToggle: () -> Void
    let onCommitEdit: (String) -> Void
    let onDelete: () -> Void

    @State private var draftTitle: String = ""
    @State private var isRowHovered: Bool = false
    @State private var isEditHovered: Bool = false
    @State private var isDeleteHovered: Bool = false
    @FocusState private var isEditFieldFocused: Bool

    private var isEditing: Bool {
        editingTaskID == item.id
    }

    private let actionHitTargetSize: CGFloat = 18

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            // Left dedicated column housing the completion checkbox
            Button(action: onToggle) {
                ZStack {
                    Rectangle()
                        .fill(item.isCompleted ? BrutalistTheme.foreground : BrutalistTheme.background)
                        .frame(width: 16, height: 16)
                        .overlay(
                            Rectangle()
                                .strokeBorder(BrutalistTheme.foreground, lineWidth: BrutalistTheme.borderWidth)
                        )

                    if item.isCompleted {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .black))
                            .foregroundStyle(BrutalistTheme.background)
                    }
                }
                .frame(width: checkboxColumnWidth)
                .padding(.top, 10)
                .padding(.bottom, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Right content column: tag badge + 10px spacing + wrapping/editable text + [✎][×] actions
            HStack(alignment: .top, spacing: 8) {
                HStack(alignment: .top, spacing: 10) {
                    if let tag {
                        TagChipView(tag: tag)
                            .fixedSize()
                    }

                    if isEditing {
                        TextField("", text: $draftTitle, axis: .vertical)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(BrutalistTheme.foreground)
                            .focused($isEditFieldFocused)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 3)
                            .background(BrutalistTheme.background)
                            .overlay(
                                Rectangle()
                                    .strokeBorder(BrutalistTheme.foreground, lineWidth: BrutalistTheme.borderWidth)
                            )
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .onSubmit {
                                commitInlineEdit()
                            }
                    } else {
                        Text(linkedAttributedTitle)
                            .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(item.isCompleted ? BrutalistTheme.muted : BrutalistTheme.foreground)
                            .strikethrough(item.isCompleted, color: BrutalistTheme.muted)
                            .lineSpacing(3)
                            .lineLimit(nil)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .environment(\.openURL, OpenURLAction { url in
                                NSWorkspace.shared.open(url)
                                return .handled
                            })
                    }
                }

                // Crisp 20x20 borderless hover-only edit (✎) and delete (×) buttons with 2px spacing
                if isRowHovered || isEditing {
                    HStack(spacing: 1) {
                        Button {
                            if isEditing {
                                commitInlineEdit()
                            } else {
                                draftTitle = item.title
                                editingTaskID = item.id
                                isEditFieldFocused = true
                            }
                        } label: {
                            Text("✎")
                                .font(.system(size: 16, weight: .light, design: .monospaced))
                                .foregroundStyle(
                                    isEditing
                                        ? BrutalistTheme.background
                                        : BrutalistTheme.foreground.opacity(isEditHovered ? 1.0 : 0.72)
                                )
                                .frame(width: actionHitTargetSize, height: actionHitTargetSize)
                                .background(isEditing ? BrutalistTheme.foreground : Color.clear)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in
                            isEditHovered = hovering
                        }
                        .help(isEditing ? "Save edit" : "Edit task")

                        Button(action: onDelete) {
                            Text("×")
                                .font(.system(size: 16, weight: .light, design: .monospaced))
                                .foregroundStyle(
                                    BrutalistTheme.foreground.opacity(isDeleteHovered ? 1.0 : 0.72)
                                )
                                .frame(width: actionHitTargetSize, height: actionHitTargetSize)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in
                            isDeleteHovered = hovering
                        }
                        .help("Delete task")
                    }
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
        }
        .background(alignment: .leading) {
            HStack(spacing: 0) {
                Color.clear.frame(width: checkboxColumnWidth)
                Rectangle()
                    .fill(BrutalistTheme.foreground)
                    .frame(width: BrutalistTheme.borderWidth)
            }
        }
        .background(BrutalistTheme.background)
        .opacity(isDragging ? 0.55 : 1.0)
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.12)) {
                isRowHovered = hovering
            }
        }
        .onChange(of: isEditing) { _, editing in
            if editing {
                draftTitle = item.title
                isEditFieldFocused = true
            }
        }
        .contextMenu {
            Button("Edit Task") {
                draftTitle = item.title
                editingTaskID = item.id
                isEditFieldFocused = true
            }
            Button("Delete Task", role: .destructive, action: onDelete)
        }
    }

    private func commitInlineEdit() {
        let trimmed = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            editingTaskID = nil
        } else {
            onCommitEdit(trimmed)
        }
    }

    private var linkedAttributedTitle: AttributedString {
        var attributed = AttributedString(item.title)
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return attributed
        }
        let nsString = item.title as NSString
        let matches = detector.matches(in: item.title, options: [], range: NSRange(location: 0, length: nsString.length))

        for match in matches {
            guard let url = match.url,
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  let stringRange = Range(match.range, in: item.title),
                  let attrRange = Range(stringRange, in: attributed) else {
                continue
            }
            attributed[attrRange].link = url
            attributed[attrRange].underlineStyle = .single
            attributed[attrRange].foregroundColor = item.isCompleted ? BrutalistTheme.muted : BrutalistTheme.foreground
        }
        return attributed
    }
}

private struct EmptyTaskSlotRow: View {
    let checkboxColumnWidth: CGFloat
    let rowHeight: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            Color.clear
                .frame(width: checkboxColumnWidth, height: rowHeight)
            Color.clear
                .frame(maxWidth: .infinity, minHeight: rowHeight, maxHeight: rowHeight)
        }
        .background(alignment: .leading) {
            HStack(spacing: 0) {
                Color.clear.frame(width: checkboxColumnWidth)
                Rectangle()
                    .fill(BrutalistTheme.foreground)
                    .frame(width: BrutalistTheme.borderWidth)
            }
        }
        .background(BrutalistTheme.background)
    }
}

struct TagChipView: View {
    let tag: TodoTag

    var body: some View {
        Text(tag.name)
            .font(.system(size: 9, weight: .bold, design: .monospaced))
            .foregroundStyle(BrutalistTheme.contrastForeground(forHex: tag.hexColor))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Color(hex: tag.hexColor))
            .overlay(
                Rectangle()
                    .strokeBorder(BrutalistTheme.background, lineWidth: BrutalistTheme.borderWidth)
            )
            .background(
                Rectangle()
                    .fill(BrutalistTheme.foreground)
                    .offset(x: 1, y: 1)
            )
            .padding(.trailing, 1)
            .padding(.bottom, 1)
    }
}

// MARK: - Sharp 90-Degree Custom Tag Dropdown Panel

private struct TagDropdownPanel: View {
    @Bindable var store: TodoStore
    @Binding var selectedTagID: UUID?
    @Binding var isPresented: Bool

    @State private var newTagName: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if store.tags.isEmpty {
                Text("NO TAGS YET")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(BrutalistTheme.muted)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(store.tags) { tag in
                            TagDropdownRow(
                                tag: tag,
                                isSelected: selectedTagID == tag.id,
                                onSelect: {
                                    if selectedTagID == tag.id {
                                        selectedTagID = nil
                                    } else {
                                        selectedTagID = tag.id
                                    }
                                    isPresented = false
                                },
                                onDelete: {
                                    if selectedTagID == tag.id {
                                        selectedTagID = nil
                                    }
                                    store.deleteTag(tag.id)
                                }
                            )
                        }
                    }
                    .padding(10)
                }
                .frame(maxHeight: 150)
            }

            Rectangle()
                .fill(BrutalistTheme.foreground)
                .frame(height: BrutalistTheme.borderWidth)

            VStack(alignment: .leading, spacing: 6) {
                Text("NEW TAG")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(BrutalistTheme.foreground)

                HStack(spacing: 6) {
                    TextField(
                        "",
                        text: $newTagName,
                        prompt: Text("Tag name...")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(BrutalistTheme.muted)
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(BrutalistTheme.foreground)
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .background(BrutalistTheme.background)
                    .overlay(
                        Rectangle()
                            .strokeBorder(BrutalistTheme.foreground, lineWidth: BrutalistTheme.borderWidth)
                    )
                    .onSubmit {
                        createNewTag()
                    }

                    Button {
                        createNewTag()
                    } label: {
                        Text("ADD")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(BrutalistTheme.background)
                            .padding(.horizontal, 12)
                            .frame(height: 28)
                            .background(BrutalistTheme.foreground)
                    }
                    .buttonStyle(.plain)
                    .disabled(newTagName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(10)
            .background(BrutalistTheme.background)
        }
        .frame(width: 248)
        .background(BrutalistTheme.background)
        .overlay(
            Rectangle()
                .strokeBorder(BrutalistTheme.foreground, lineWidth: BrutalistTheme.borderWidth)
        )
        .clipShape(Rectangle())
    }

    private func createNewTag() {
        let trimmed = newTagName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let created = store.createTagWithAutoColor(name: trimmed) {
            selectedTagID = created.id
        }
        newTagName = ""
    }
}

private struct TagDropdownRow: View {
    let tag: TodoTag
    let isSelected: Bool
    let onSelect: () -> Void
    let onDelete: () -> Void

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: onSelect) {
                HStack(spacing: 8) {
                    Rectangle()
                        .fill(Color(hex: tag.hexColor))
                        .frame(width: 14, height: 14)
                        .overlay(
                            Rectangle()
                                .strokeBorder(
                                    isSelected ? BrutalistTheme.background : BrutalistTheme.foreground,
                                    lineWidth: BrutalistTheme.borderWidth
                                )
                        )

                    Text(tag.name)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(isSelected ? BrutalistTheme.background : BrutalistTheme.foreground)
                        .lineLimit(1)

                    Spacer(minLength: 18)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(isSelected ? BrutalistTheme.foreground : BrutalistTheme.background)
                .overlay(
                    Rectangle()
                        .strokeBorder(BrutalistTheme.foreground, lineWidth: BrutalistTheme.borderWidth)
                )
            }
            .buttonStyle(.plain)

            Button(action: onDelete) {
                Text("×")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(isSelected ? BrutalistTheme.background : BrutalistTheme.foreground)
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(2)
            .help("Delete tag")
        }
    }
}

#Preview {
    ContentView()
        .frame(width: 340, height: 462)
}
