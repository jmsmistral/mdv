import SwiftUI
import AppKit
import CoreServices
import UniformTypeIdentifiers

/// One frame of browser-style back/forward state: which file, plus where
/// we were scrolled to inside it. Same-doc fragment clicks push a snapshot
/// with the same `entry` but a different `topBlockIndex`, so ⌘H can scroll
/// back to where the user was before they jumped to the heading.
struct NavSnapshot: Equatable {
    let entry: WikiDocument
    let topBlockIndex: Int
}

private enum SidebarDisplayMode: String {
    case flat
    case tree
}

struct ContentView: View {
    @EnvironmentObject var wiki: WikiManager
    @EnvironmentObject var bookmarks: BookmarksManager
    @EnvironmentObject var themes: ThemeManager
    let initialURL: URL?

    init(initialURL: URL? = nil) {
        self.initialURL = initialURL
    }

    @State private var selectedEntry: WikiDocument?

    // Source of truth for the open document. `ParsedDocument` parses
    // `blocks` and `tocHeadings` once on construction; `rawMarkdown`
    // below is a thin getter/setter over `document.raw` so every
    // existing call site keeps the same shape. Before this, `blocks`
    // and `tocHeadings` were computed properties that re-split the
    // entire raw string on every access — and `.modifier(BlockTextSelection(
    // isHeading: isHeadingBlock(idx)))` per row meant a scroll tick did
    // O(N) full re-parses, pegging the main thread on
    // GraphHost.flushTransactions.
    @State private var document: ParsedDocument = .empty
    private var rawMarkdown: String {
        get { document.raw }
        nonmutating set {
            if newValue != document.raw {
                document = ParsedDocument(raw: newValue)
            }
        }
    }
    @State private var sidebarWidth: CGFloat = 240
    @State private var dragHandleHovered = false

    /// Sidebar collapse state. Defaults to false (sidebar open) on first
    /// launch; persists via @AppStorage so the user's choice survives
    /// quits. Toggled via View → Hide Sidebar (⌃⌘S), the hover-revealed
    /// chevron button on the drag handle, or the matching expand chevron
    /// in the left edge gutter when collapsed.
    @AppStorage("mdv_sidebar_collapsed") private var sidebarCollapsed: Bool = false
    /// Controls whether wiki documents use the original path-labelled flat
    /// list or an expandable directory hierarchy. Stored independently from
    /// collapse state so the chosen organization survives app relaunches.
    @AppStorage("mdv_sidebar_display_mode") private var sidebarDisplayMode: SidebarDisplayMode = .flat
    /// Directory disclosure state for the explicit tree rows. Keeping this
    /// view-local matches the previous OutlineGroup behavior while letting the
    /// whole folder row toggle expansion instead of only its chevron.
    @State private var expandedSidebarDirectories: Set<String> = []
    /// Explicit navigation can reveal a row even when selection stays on the
    /// same file (for example, a bookmark in a manually collapsed tree folder).
    @State private var sidebarRevealRequest = 0
    /// Tracks hover on the collapsed-state edge gutter so the expand
    /// chevron only reveals when the mouse approaches the left edge.
    @State private var edgeGutterHovered = false

    // TOC + Bookmarks (right inspector)
    @AppStorage("mdv_inspector_visible") private var inspectorVisible: Bool = false
    /// Temporary theme editor. It takes visual precedence over the persisted
    /// document inspector, which reappears when theme editing closes.
    @State private var themeEditorVisible: Bool = false
    @State private var themeDraft: MDVTheme?
    @State private var themeDraftBaseline: MDVTheme?
    @FocusState private var themeNameFocused: Bool
    @State private var pendingThemeAction: PendingThemeAction?
    @State private var themeUnsavedAlertVisible = false
    @State private var themeDeleteConfirmationVisible = false

    private enum PendingThemeAction {
        case select(String)
        case closeEditor
        case showDocumentInspector
        case create
        case clone
        case requestDelete
    }
    @State private var tocSelectedBlock: Int? = nil
    @State private var tocScrollTrigger: Int? = nil
    /// A one-shot reveal for explicit anchor navigation, independent of the
    /// heading highlight that follows ordinary article scrolling.
    @State private var tocRevealRequest: (id: UUID, path: String, heading: Int)?
    /// Pins the clicked TOC row while WebKit's smooth scroll emits intermediate
    /// top-block updates. Without this, a paragraph block can immediately
    /// replace the clicked heading and make the selection appear to flicker.
    @State private var tocSelectionLock: Int? = nil
    @State private var tocSelectionUnlockWork: DispatchWorkItem? = nil
    @State private var tocSearchQuery: String = ""
    @State private var tocSearchVisible: Bool = false
    @FocusState private var tocSearchFocused: Bool
    private let inspectorWidth: CGFloat = 240
    private let themeEditorWidth: CGFloat = 300

    // External editor (Edit button in toolbar)
    @AppStorage("mdv_editor_app_path") private var editorAppPath: String = ""

    /// User preference for SmartyPants-style typography. Default on. The
    /// effective state is gated by the current theme's
    /// `smartTypographyAllowed` flag — see `smartTypographyEnabled`.
    @AppStorage("mdv_smart_typography") private var userSmartTypography: Bool = true

    /// Whether `http(s)` images in markdown are fetched. Default off — a
    /// markdown viewer probably shouldn't be talking to arbitrary remote
    /// servers without consent (privacy + tracking-pixel hygiene). Toggle
    /// via View → Load Remote Images, or by clicking any remote-image
    /// placeholder in the rendered document.
    @AppStorage("mdv_load_remote_images") private var loadRemoteImages: Bool = false

    /// Watches the currently-loaded file so external-editor saves push
    /// fresh content into the viewer automatically.
    @State private var fileWatcher = FileWatcher()

    /// Browser-style back stack. Each entry pairs a HistoryEntry with the
    /// top-visible block index at the moment we left, so ⌘H restores
    /// both the file *and* the scroll position. Pushed by every
    /// navigation that changes the current view: cross-doc link clicks,
    /// sidebar selection, ⌘O, drag-drop, history search, bookmark jumps,
    /// and same-doc fragment clicks. ⌘H pops it. The
    /// `.onChange(of: selectedEntry)` handler in `body` covers cross-doc
    /// pushes; same-doc fragment pushes happen inline in `handleLinkClick`
    /// because `selectedEntry` doesn't change on a fragment-only click.
    /// `goBack` / `goForward` suppress the centralized push via
    /// `suppressBackStackPush` so stack walks don't push themselves back on.
    @State private var backStack: [NavSnapshot] = []
    /// Forward stack — populated when the user goes back, so ⌘L can
    /// re-enter what they just left. Cleared on any fresh navigation that
    /// branches the history (i.e. anything that pushes onto backStack).
    @State private var forwardStack: [NavSnapshot] = []
    @State private var helpReturnSnapshot: HelpReturnSnapshot? = nil
    /// Last value of `selectedEntry` — `.onChange` reads this to know
    /// what to push to `backStack`. macOS 13's single-arg onChange
    /// doesn't surface the old value directly.
    @State private var previousSelectedEntry: WikiDocument?
    /// Set true by `goBack` / `goForward` immediately before they mutate
    /// `selectedEntry` so the resulting onChange tick skips the backStack
    /// push. Cleared at the end of that tick.
    @State private var suppressBackStackPush = false
    /// If a fragment-bearing link triggers a cross-document load, the
    /// fragment is stashed here and consumed once `rawMarkdown` updates
    /// (the headings only exist after the file is read).
    @State private var pendingFragment: String? = nil

    // Bookmarks pane (lives below TOC inside the inspector)
    @AppStorage("mdv_bookmarks_height") private var bookmarksHeight: Double = 240
    @AppStorage("mdv_bookmarks_expanded") private var bookmarksExpandedRaw: Bool = false
    @State private var bookmarksDividerHovered = false
    @State private var dropTargetBookmarkID: Int64? = nil

    /// Block-indices currently visible in the markdown viewport. Updated via
    /// each block's .onAppear / .onDisappear. The minimum is the topmost
    /// visible block, which is what we anchor a new bookmark to.
    @State private var visibleBlocks: Set<Int> = []

    // Heading-click copy. Clicking a heading copies that heading's full
    // section (heading + content down to the next same-or-higher-level
    // heading) as raw markdown source. `flashingBlocks` paints a brief
    // accent fill on each block in the just-copied section as visual
    // confirmation, then auto-clears. Normal click-drag still selects
    // text via `.textSelection(.enabled)` — block-level selection is
    // intentionally gone (annoying in practice when you actually wanted
    // to grab a phrase).
    @State private var flashingBlocks: Set<Int> = []
    /// Workitem for the flash-clear timer, kept around so re-clicks can
    /// cancel and restart cleanly (otherwise rapid clicks would race the
    /// clear of an earlier flash).
    @State private var flashClearWork: DispatchWorkItem? = nil
    /// Block the mouse is currently hovering. Drives the bookmark-anchor
    /// indicator (subtle accent stripe + tint) so the user can see what
    /// ⌘D will bookmark — there's no caret in a viewer.
    @State private var hoveredBlock: Int? = nil
    /// When non-nil, the markdown view scrolls to this block on next layout.
    /// Used after loading a file via a bookmark / ⌘0 to land on the anchor.
    @State private var pendingAnchorBlock: Int? = nil
    /// Set by jumpTo(...) when the file is being reloaded; consumed once the
    /// new document's blocks are computed. We can't resolve the fingerprint
    /// against the document until rawMarkdown updates.
    @State private var pendingPostLoadAnchor: (blockIndex: Int, fingerprint: String)? = nil
    /// Mirror of `selectedEntry` updated *after* `loadCurrentEntry` runs, so
    /// we always know which file is currently in `rawMarkdown` independently
    /// of `selectedEntry` (which flips synchronously when a sidebar click /
    /// link / bookmark jump fires, before `loadCurrentEntry` mutates
    /// `rawMarkdown`). Used by the cross-doc onChange handler to identify
    /// the file being left so we can persist its scroll position before
    /// `rawMarkdown` flips to the new file.
    @State private var lastLoadedEntry: WikiDocument? = nil
    /// Set by `loadCurrentEntry` immediately before it mutates `rawMarkdown`.
    /// The `.onChange(of: rawMarkdown)` handler consumes this to decide
    /// whether to restore a saved scroll position. Gating on this flag means
    /// FileWatcher-driven reloads (the user is reading and the file gets
    /// rewritten by an external editor) do NOT snap the viewport back —
    /// FileWatcher mutates rawMarkdown directly, bypassing `loadCurrentEntry`.
    @State private var pendingScrollRestore: Bool = false
    @State private var suppressNextScrollRestore: Bool = false

    /// In-memory placeholder slot (⌘0). Holds "the spot I want to flip back to."
    /// Not persisted — pure per-window navigation state, like Vim's last-jump
    /// register but bidirectional.
    struct PlaceholderAnchor: Equatable {
        let path: String
        let title: String
        let blockIndex: Int
        let blockFingerprint: String
    }
    @State private var placeholder: PlaceholderAnchor? = nil

    /// Highlights "the bookmark you're currently on" in the panel. Set by
    /// loadBookmark / addBookmarkAtCurrentSpot; cleared by any non-bookmark
    /// file-open path (history click, drag-drop, ⌘O, Open-URL).
    @State private var currentBookmarkID: Int64? = nil
    /// Same idea for the ⌘0 placeholder row.
    @State private var placeholderIsCurrent: Bool = false
    /// Suppresses the clear-on-selectedEntry-change in onChange while a
    /// bookmark navigation is in flight (which itself flips selectedEntry).
    @State private var bookmarkNavInProgress: Bool = false

    struct TOCHeading: Identifiable {
        let level: Int
        let text: String
        let blockIndex: Int
        var id: Int { blockIndex }
    }

    // Zoom HUD: shown for ~0.9s whenever themes.fontScale changes,
    // dismissed via a debounced DispatchWorkItem so repeated ⌘= taps
    // keep the HUD visible without flicker.
    @State private var zoomHUDVisible = false
    @State private var zoomHUDDismiss: DispatchWorkItem?
    @State private var linkNotice: LinkNotice?
    @State private var linkNoticeDismiss: DispatchWorkItem?

    private struct LinkNotice: Identifiable, Equatable {
        let id = UUID()
        let title: String
        let detail: String
    }

    // Find
    @State private var isSearching = false
    @State private var query = ""
    @State private var matches: [SearchMatch] = []
    @State private var currentMatchIndex: Int = 0
    @State private var findScrollNonce: Int = 0
    @State private var findFieldRequestFocus: Bool = false
    @State private var articleFocusRequest: Int = 0
    @State private var pdfExportRequest: MarkdownPDFExportRequest?
    @State private var pdfExportDestination: URL?
    @State private var nextPDFExportRequestID = 0
    @State private var isExportingPDF = false
    @StateObject private var keyMonitor = KeyMonitor()
    @StateObject private var colorPanelEscapeMonitor = ColorPanelEscapeMonitor()
    @StateObject private var imagePreviewKeyMonitor = KeyMonitor()
    @State private var imagePreview: ImagePreview?
    @State private var attemptedRootRestore = false

    // Global (cross-wiki) search
    @State private var globalQuery: String = ""
    @State private var globalSearchVisible: Bool = false
    @State private var globalHits: [Database.SearchHit] = []
    @State private var globalSearchToken: Int = 0
    @State private var globalSelectedHitIndex: Int? = nil
    @FocusState private var globalSearchFocused: Bool
    @State private var fontPickerVisible = false

    private struct HelpReturnSnapshot {
        let root: URL
        let selectedPath: String?
        let topBlockIndex: Int
    }

    /// Tracks which pane the user most recently clicked into, so Cmd-F can route
    /// the find action correctly. SwiftUI's List on macOS doesn't reliably hand
    /// first-responder status to its underlying NSTableView, and `simultaneousGesture`
    /// loses to the text-selection gesture inside the markdown view — so we hook an
    /// NSEvent local mouse-down monitor and classify clicks by x-coordinate relative
    /// to the sidebar.
    enum PaneFocus { case sidebar, viewer }
    @StateObject private var paneTracker = PaneTracker()

    final class PaneTracker: ObservableObject {
        @Published var lastFocusedPane: PaneFocus = .viewer
        var sidebarRightEdge: CGFloat = 240
        private var monitor: Any?

        func install() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                guard let self else { return event }
                // Only classify clicks that land inside an actual content window.
                // Menu-bar items, popovers, etc. have nil event.window and would
                // otherwise misclassify by their screen-space x-coordinate.
                guard let window = event.window else { return event }
                let p = event.locationInWindow
                // Skip the title bar / toolbar strip — clicking the title doesn't
                // mean the user shifted focus into the viewer pane.
                let titleBarHeight: CGFloat = 52
                guard p.y < window.frame.height - titleBarHeight else { return event }
                self.lastFocusedPane = (p.x <= self.sidebarRightEdge) ? .sidebar : .viewer
                return event
            }
        }

        func uninstall() {
            if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        }

        deinit { uninstall() }
    }

    struct SearchMatch: Equatable {
        let blockIndex: Int
    }

    private struct SidebarTreeItem: Identifiable {
        let node: WikiTreeNode
        let depth: Int
        var id: String { node.id }
    }

    struct ImagePreview {
        let image: NSImage
        let title: String
        let sourceURL: URL?
    }

    final class KeyMonitor: ObservableObject {
        weak var window: NSWindow?
        private var monitor: Any?

        func install(onEscape: @escaping () -> Void) {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self,
                      let window = self.window,
                      event.window === window
                else { return event }
                if event.keyCode == 53 {
                    onEscape()
                    return nil
                }
                return event
            }
        }

        func uninstall() {
            if let m = monitor {
                NSEvent.removeMonitor(m)
                monitor = nil
            }
        }

        deinit { uninstall() }
    }

    /// `ColorPicker` presents AppKit's shared floating color panel. SwiftUI's
    /// `.onExitCommand` belongs to the main window, so Escape pressed while
    /// that panel is key does not reliably reach the theme editor. A local
    /// monitor closes only the visible color panel and consumes that Escape;
    /// all other Escape events continue through the normal responder chain.
    final class ColorPanelEscapeMonitor: ObservableObject {
        private var monitor: Any?

        func install() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                guard event.keyCode == 53, NSColorPanel.shared.isVisible else {
                    return event
                }
                NSColorPanel.shared.orderOut(nil)
                return nil
            }
        }

        func uninstall() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
            if NSColorPanel.shared.isVisible {
                NSColorPanel.shared.orderOut(nil)
            }
        }

        deinit { uninstall() }
    }


    private let minSidebarWidth: CGFloat = 180
    private let maxSidebarWidth: CGFloat = 400

    var body: some View {
        ZStack {
            // Solid theme color extending under the (transparent) title bar
            // and behind every pane. The pane backgrounds paint over this
            // for the rest of the window, so all that's left visible from
            // this layer is the strip behind the unified title-bar/toolbar.
            themes.current.background
                .ignoresSafeArea()
            layoutBody
            if let preview = imagePreview {
                imagePreviewOverlay(preview)
                    .zIndex(10)
            }
            if let notice = linkNotice {
                VStack {
                    linkNoticeView(notice)
                        .padding(.top, 18)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(9)
                .allowsHitTesting(false)
            }
        }
        .toolbarBackground(.hidden, for: .windowToolbar)
        .toolbarColorScheme(themes.current.isDark ? .dark : .light, for: .windowToolbar)
        .preferredColorScheme(themes.current.isDark ? .dark : .light)
        .environment(\.openURL, OpenURLAction { url in handleLinkClick(url) })
        .background(WindowAccessor { window in
            applyThemeToWindow(window)
            keyMonitor.window = window
            imagePreviewKeyMonitor.window = window
        })
        .onChange(of: themes.current) { _, _ in
            for window in NSApp.windows { applyThemeToWindow(window) }
        }
        .onChange(of: selectedEntry) { _ in
            // Cross-doc back-stack push. Skip if a stack walk
            // (goBack/goForward) is in progress, if there's no previous
            // entry (first load), or if the path didn't actually change
            // (history.add creates a fresh entry on every visit — those
            // re-visits shouldn't clutter the stack). `topVisibleBlock`
            // here still reflects the doc we're leaving because the new
            // doc's blocks haven't fired their onAppear yet — read the
            // computed property directly rather than mirroring it via
            // another .onChange (writing state from a render-driven
            // onChange triggers infinite re-render in SwiftUI).
            let leavingTop = topVisibleBlock
            defer {
                suppressBackStackPush = false
                previousSelectedEntry = selectedEntry
            }
            guard !suppressBackStackPush,
                  let prev = previousSelectedEntry,
                  prev.path != selectedEntry?.path else { return }
            backStack.append(NavSnapshot(entry: prev, topBlockIndex: leavingTop))
            forwardStack.removeAll()
        }
        .onExitCommand {
            handleEscapeShortcut()
        }
    }

    /// HStack + toolbar + every notification / lifecycle handler. Split out
    /// from `body` because the full modifier chain blew the SwiftUI
    /// type-checker's expression-complexity budget when theming modifiers
    /// were stacked on top.
    private var layoutBody: some View {
        HStack(spacing: 0) {
            if !sidebarCollapsed {
                sidebar
                    .frame(width: sidebarWidth)
                    .transition(.move(edge: .leading).combined(with: .opacity))

                dragHandle
            } else {
                edgeGutter
            }

            markdownView
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if themeEditorVisible {
                Divider()
                themeEditorPanel
                    .frame(width: themeEditorWidth)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            } else if inspectorVisible {
                Divider()
                inspectorPanel
                    .frame(width: inspectorWidth)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.22), value: themeEditorVisible)
        .animation(.easeOut(duration: 0.22), value: inspectorVisible)
        .animation(.easeOut(duration: 0.22), value: sidebarCollapsed)
        .navigationTitle(selectedEntry?.filename ?? "mdv")
        .toolbar { toolbarContent }
        .background(
            GlobalSearchKeyHandler(
                isActive: globalSearchVisible && globalSearchFocused,
                onEvent: handleGlobalSearchKey
            )
            .frame(width: 0, height: 0)
        )
        .modifier(NotificationHandlers(
            createMarkdownFile: createMarkdownFile,
            openFile: openFileDialog,
            openFileInNewWindow: openFileDialogInNewWindow,
            openURLInWindow: { url in openURLInCurrentWindow(url) },
            findInDocument: {
                if shouldRouteToGlobalSearch() { focusGlobalSearch() } else { openFind() }
            },
            searchHistory: focusGlobalSearch,
            toggleBookmark: addBookmarkAtCurrentSpot,
            openBookmarkSlot: { n in openBookmarkSlot(n) },
            setPlaceholder: setPlaceholder,
            jumpToPlaceholder: jumpToPlaceholder,
            chooseExternalEditor: pickEditor,
            openInExternalEditor: {
                if editorAppPath.isEmpty { pickEditor() } else { openCurrentFileInEditor() }
            },
            forgetExternalEditor: { editorAppPath = "" },
            navigateBack: goBack,
            navigateForward: goForward,
            toggleSidebar: toggleSidebar
        ))
        .onOpenURL { url in
            openURLInCurrentWindow(url)
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            handleDrop(providers)
        }
        .onChange(of: selectedEntry) { _ in
            wiki.saveSelectedPath(selectedEntry?.path)
            // Persist the leaving file's scroll position FIRST, before we touch
            // `rawMarkdown` via `loadCurrentEntry`. We deliberately use
            // `lastLoadedEntry` (mirror updated *after* loadCurrentEntry on
            // prior ticks) instead of `previousSelectedEntry` (which is
            // managed by the back-stack handler on `body` and whose
            // observation order vs. this handler isn't guaranteed). At this
            // point `rawMarkdown` and `blocks` still reflect that file.
            if let leaving = lastLoadedEntry, leaving.path != selectedEntry?.path {
                persistScrollPosition(for: leaving)
            }
            // Selection changed by something other than a bookmark/placeholder
            // jump? Then drop the "active bookmark" highlight.
            if !bookmarkNavInProgress {
                currentBookmarkID = nil
                placeholderIsCurrent = false
            }
            bookmarkNavInProgress = false
            loadCurrentEntry()
            lastLoadedEntry = selectedEntry
        }
        .onChange(of: rawMarkdown) { _ in
            if isSearching { recomputeMatches() }
            tocSelectionUnlockWork?.cancel()
            tocSelectionUnlockWork = nil
            tocSelectionLock = nil
            tocSelectedBlock = nil
            // Drop any in-progress copy flash on doc swap — block indices
            // no longer refer to the same content.
            flashClearWork?.cancel()
            flashingBlocks = []
            // Visible-block tracking carries indices from the leaving doc.
            // We can't just `removeAll()`: SwiftUI's `ForEach(id: \.offset)`
            // keeps blocks with the same offset mounted across a doc swap,
            // so their `.onAppear` does NOT refire on the new doc — wiping
            // the set leaves it permanently empty for indices that share
            // identity with the old doc, and `topVisibleBlock` collapses
            // to 0 even when the user is reading mid-document. Instead,
            // drop only the indices that don't exist in the new doc; the
            // surviving entries correctly reflect blocks still on screen
            // (because their views were never unmounted), and SwiftUI's
            // `.onAppear` / `.onDisappear` will manage the rest as the
            // user scrolls.
            visibleBlocks = visibleBlocks.filter { $0 < blocks.count }
            // Anchor precedence on a new document load:
            //   1. bookmark / placeholder jump (pendingPostLoadAnchor)
            //   2. fragment link click (pendingFragment)
            //   3. saved scroll position from a previous visit
            // Bookmarks set pendingAnchorBlock; fragments scroll asynchronously
            // via tocScrollTrigger. Either claims the spot — only restore the
            // saved scroll position if neither did.
            var anchorClaimed = false
            if let anchor = pendingPostLoadAnchor {
                let resolved = resolveBookmarkAnchor(
                    blocks: blocks,
                    storedIndex: anchor.blockIndex,
                    fingerprint: anchor.fingerprint
                )
                pendingPostLoadAnchor = nil
                pendingAnchorBlock = resolved
                requestTOCReveal(forAnchor: resolved)
                anchorClaimed = true
            }
            // Cross-document fragment scroll, deferred until headings exist.
            if let frag = pendingFragment {
                pendingFragment = nil
                // One runloop tick so tocHeadings is up-to-date for the new content.
                DispatchQueue.main.async { scrollToFragment(frag) }
                anchorClaimed = true
            }
            // Restore the scroll position on every fresh-from-disk load
            // (`pendingScrollRestore` is set by `loadCurrentEntry`).
            // FileWatcher reloads mutate rawMarkdown directly without
            // setting the flag, so external edits don't yank the viewport
            // back to where the user last left off.
            //
            // Always end up setting `pendingAnchorBlock` to *something*,
            // even on a never-visited file or an invalidated anchor —
            // ScrollView retains its offset across doc swaps, so leaving
            // `pendingAnchorBlock` nil leaves the user wherever the
            // previous doc was scrolled to. Defaulting to 0 (top of doc)
            // makes the landing deterministic.
            let shouldRestoreScroll = pendingScrollRestore && !anchorClaimed && !suppressNextScrollRestore
            pendingScrollRestore = false
            suppressNextScrollRestore = false
            if shouldRestoreScroll, let entry = selectedEntry {
                var landingBlock = 0
                if let saved = Database.shared.loadScrollPosition(path: entry.path),
                   saved.blockIndex > 0 {
                    // Two safety nets before honoring the saved anchor:
                    //   1. mtime — markdown files change behind our back
                    //      (user edits in another app, git checkout,
                    //      etc.). If the file's mtime differs from what
                    //      we recorded, treat the anchor as stale and
                    //      fall back to the top rather than dropping the
                    //      user into possibly-shifted content. The
                    //      fingerprint handles *small* edits; mtime is
                    //      the bigger hammer.
                    //   2. bounds — if the recorded index is past the
                    //      end of the (now shorter) document, fall back
                    //      to the top explicitly rather than silently
                    //      clamping to the last block.
                    let currentMtime = (try? FileManager.default.attributesOfItem(atPath: entry.path)[.modificationDate] as? Date)??.timeIntervalSince1970
                    let mtimeMatches = currentMtime.map { abs($0 - saved.fileMtime) < 1.0 } ?? false
                    let inBounds = saved.blockIndex < blocks.count
                    if mtimeMatches && inBounds {
                        landingBlock = resolveBookmarkAnchor(
                            blocks: blocks,
                            storedIndex: saved.blockIndex,
                            fingerprint: saved.blockFingerprint
                        )
                    }
                }
                pendingAnchorBlock = landingBlock
            }
        }
        .onAppear {
            paneTracker.sidebarRightEdge = sidebarCollapsed ? 0 : (sidebarWidth + 8) // include drag handle width
            paneTracker.install()
            keyMonitor.install(onEscape: { handleEscapeShortcut() })
            if let url = initialURL {
                loadFile(url)
            } else if !attemptedRootRestore {
                attemptedRootRestore = true
                switch wiki.restoreLastDirectory() {
                case .restored:
                    bookmarks.scope(to: wiki.rootURL)
                    selectPreferredWikiDocument()
                    indexWikiDocuments()
                case .missing(let path), .unreadable(let path):
                    showUnableToOpen(path)
                    bookmarks.scope(to: nil)
                    selectedEntry = nil
                    rawMarkdown = ""
                    fileWatcher.cancel()
                    indexWikiDocuments()
                case .noSavedRoot:
                    break
                }
            }
        }
        .onDisappear {
            // Window close / app quit: persist the current file's scroll
            // position so the next launch lands on the same spot.
            if let entry = selectedEntry {
                persistScrollPosition(for: entry)
            }
            paneTracker.uninstall()
            keyMonitor.uninstall()
        }
        .onChange(of: sidebarWidth) { newValue in
            if !sidebarCollapsed {
                paneTracker.sidebarRightEdge = newValue + 8
            }
        }
        .onChange(of: imagePreview != nil) { isOpen in
            if isOpen {
                imagePreviewKeyMonitor.install(onEscape: { imagePreview = nil })
            } else {
                imagePreviewKeyMonitor.uninstall()
            }
        }
    }

    /// Pushes the current theme into the host NSWindow. We let SwiftUI's
    /// `.toolbarBackground(...)` paint the unified title-bar/toolbar strip,
    /// and use the AppKit window only for things SwiftUI can't reach:
    ///
    /// - solid `backgroundColor` so empty regions / window edges show theme
    ///   instead of the desktop bleeding through
    /// - `appearance` so the traffic-light buttons and any remaining
    ///   system-tinted chrome flip with the theme's light/dark preference
    private func applyThemeToWindow(_ window: NSWindow) {
        let theme = themes.current
        let bg = NSColor(theme.background)

        window.styleMask.insert(.fullSizeContentView)
        window.titlebarAppearsTransparent = true
        window.isOpaque = true
        window.backgroundColor = bg
        window.appearance = NSAppearance(named: theme.isDark ? .darkAqua : .aqua)

        // SwiftUI's `.toolbarBackground(.hidden, for: .windowToolbar)`
        // only hides the *material*; the underlying NSView for the title
        // bar / toolbar strip is still opaque, paints itself with the
        // system frame color, and covers everything we did above. Force
        // its backing layer to the theme color so the strip actually
        // matches the rest of the window.
        //
        // The titlebar container view holds the traffic-light area AND
        // the toolbar items, so coloring it once handles the whole
        // unified strip. Walked from `closeButton.superview.superview`
        // because Apple's view-hierarchy class names (`_NSTitlebarView`,
        // `_NSTitlebarContainerView`) are private — the relative path is
        // the stable handle.
        if let titlebar = window.standardWindowButton(.closeButton)?.superview,
           let container = titlebar.superview {
            container.wantsLayer = true
            container.layer?.backgroundColor = bg.cgColor
            titlebar.wantsLayer = true
            titlebar.layer?.backgroundColor = bg.cgColor
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                if wiki.rootURL != nil {
                    Button(action: refreshWiki) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(themes.current.tertiaryText)
                            .frame(width: 18, height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(MDVButtonStyle())
                    .help("Refresh wiki")
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("Wiki")
                        .font(.system(size: 11, weight: .semibold))
                        .textCase(.uppercase)
                        .tracking(0.6)
                        .foregroundStyle(themes.current.tertiaryText)
                }
                Spacer()
                if wiki.rootURL != nil {
                    Button(action: toggleSidebarDisplayMode) {
                        Image(systemName: sidebarDisplayMode == .flat ? "list.bullet" : "list.bullet.indent")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(themes.current.tertiaryText)
                            .frame(width: 18, height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(MDVButtonStyle())
                    .help(sidebarDisplayMode == .flat ? "Show file tree" : "Show flat file list")
                    .accessibilityLabel(sidebarDisplayMode == .flat ? "Show file tree" : "Show flat file list")
                }
                if !globalSearchVisible {
                    Button {
                        withAnimation(.easeOut(duration: 0.20)) {
                            globalSearchVisible = true
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            globalSearchFocused = true
                        }
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(themes.current.tertiaryText)
                            .frame(width: 18, height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(MDVButtonStyle())
                    .help("Search wiki")
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 38, alignment: .center)

            if globalSearchVisible {
                sidebarSearchField
                    .padding(.horizontal, 10)
                    .padding(.bottom, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            if !globalQuery.isEmpty {
                globalSearchResults
            } else if wiki.rootURL == nil {
                emptyWikiRoot
            } else if wiki.documents.isEmpty {
                emptyWiki
            } else {
                wikiList
            }
        }
        .background(
            ZStack {
                themes.current.secondaryBackground
                themes.current.sidebarTint.opacity(themes.current.sidebarTintOpacity)
            }
        )
        .environment(\.colorScheme, themes.current.isDark ? .dark : .light)
        .tint(themes.current.accent)
    }

    private func closeSidebarSearch() {
        clearGlobalSearch()
        withAnimation(.easeOut(duration: 0.20)) {
            globalSearchVisible = false
        }
    }

    private var wikiList: some View {
        ScrollViewReader { proxy in
            List(selection: $selectedEntry) {
                if sidebarDisplayMode == .tree {
                    ForEach(visibleSidebarTreeItems) { item in
                        sidebarTreeRow(item)
                            .id(item.node.document?.path ?? item.id)
                    }
                } else {
                    ForEach(wiki.documents) { document in
                        sidebarRow(document)
                            .id(document.path)
                            .tag(document)
                            .contextMenu {
                                sidebarFileActions(for: document.path)
                            }
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .onAppear {
                revealSelectedSidebarDocument(using: proxy)
            }
            .onChange(of: selectedEntry?.path) { _, _ in
                revealSelectedSidebarDocument(using: proxy)
            }
            .onChange(of: sidebarDisplayMode) { _, _ in
                revealSelectedSidebarDocument(using: proxy)
            }
            .onChange(of: sidebarRevealRequest) { _, _ in
                revealSelectedSidebarDocument(using: proxy)
            }
        }
    }

    /// Keeps the active document represented by a visible, selected sidebar
    /// row. Tree mode first opens the complete parent chain; scrolling waits
    /// one short layout pass only when those new rows need to be materialized.
    private func revealSelectedSidebarDocument(using proxy: ScrollViewProxy) {
        guard let document = selectedEntry else { return }
        let path = document.path
        var needsTreeLayout = false

        if sidebarDisplayMode == .tree {
            let ancestors = WikiTreeNode.ancestorDirectoryIDs(for: document)
            let missingAncestors = ancestors.subtracting(expandedSidebarDirectories)
            if !missingAncestors.isEmpty {
                expandedSidebarDirectories.formUnion(missingAncestors)
                needsTreeLayout = true
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + (needsTreeLayout ? 0.05 : 0)) {
            guard selectedEntry?.path == path else { return }
            proxy.scrollTo(path)
        }
    }

    /// Flattens only the expanded portion of the derived wiki hierarchy. This
    /// gives directory rows an explicit disclosure binding, so their chevron,
    /// folder icon, name, and remaining row width can all perform the same
    /// expand/collapse action.
    private var visibleSidebarTreeItems: [SidebarTreeItem] {
        var result: [SidebarTreeItem] = []

        func append(_ nodes: [WikiTreeNode], depth: Int) {
            for node in nodes {
                result.append(SidebarTreeItem(node: node, depth: depth))
                if node.document == nil,
                   expandedSidebarDirectories.contains(node.id),
                   let children = node.children {
                    append(children, depth: depth + 1)
                }
            }
        }

        append(WikiTreeNode.build(from: wiki.documents), depth: 0)
        return result
    }

    private func toggleSidebarDisplayMode() {
        sidebarDisplayMode = sidebarDisplayMode == .flat ? .tree : .flat
    }

    @ViewBuilder
    private func sidebarTreeRow(_ item: SidebarTreeItem) -> some View {
        let node = item.node
        if let document = node.document {
            let isSelected = selectedEntry?.path == document.path
            HStack(spacing: 6) {
                Spacer()
                    .frame(width: CGFloat(item.depth * 14 + 12))
                Image(systemName: "doc.text")
                    .font(.system(size: 12))
                    .foregroundStyle(isSelected ? themes.current.selectedText : themes.current.secondaryText)
                    .frame(width: 14)
                Text(document.filename)
                    .font(.system(size: 13))
                    .foregroundStyle(isSelected ? themes.current.selectedText : themes.current.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.vertical, 1)
            .modifier(SidebarFileHighlight(selected: isSelected, accent: themes.current.accent))
            .tag(document)
            .help(document.relativePath)
            .contextMenu {
                sidebarFileActions(for: document.path)
            }
        } else {
            let isExpanded = expandedSidebarDirectories.contains(node.id)
            Button {
                withAnimation(.easeOut(duration: 0.16)) {
                    if isExpanded {
                        expandedSidebarDirectories.remove(node.id)
                    } else {
                        expandedSidebarDirectories.insert(node.id)
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Spacer()
                        .frame(width: CGFloat(item.depth * 14))
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(themes.current.secondaryText)
                        .frame(width: 10)
                    Image(systemName: "folder")
                        .font(.system(size: 12))
                        .foregroundStyle(themes.current.secondaryText)
                        .frame(width: 14)
                    Text(node.name)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(themes.current.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 25)
                .contentShape(Rectangle())
            }
            .buttonStyle(MDVButtonStyle())
            .listRowInsets(EdgeInsets())
            .help(node.relativePath)
        }
    }

    @ViewBuilder
    private func sidebarFileActions(for path: String) -> some View {
        let fileURL = URL(fileURLWithPath: path)
        Button("Reveal in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([fileURL])
        }
        Button("Copy") {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
                  !isDirectory.boolValue else {
                NSSound.beep()
                return
            }
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.writeObjects([fileURL as NSURL])
        }
        Button("Copy path") {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(path, forType: .string)
        }
    }

    // MARK: - Sidebar search field

    private var sidebarSearchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(themes.current.secondaryText)
            TextField("Search wiki", text: $globalQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(themes.current.text)
                .focused($globalSearchFocused)
                .onSubmit {
                    openSelectedGlobalHit()
                }
                .onExitCommand {
                    focusArticleAndDismissFindInputs()
                }
            Button(action: closeSidebarSearch) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(themes.current.tertiaryText)
            }
            .buttonStyle(MDVButtonStyle())
            .help("Close (esc)")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(themes.current.text.opacity(globalSearchFocused ? 0.10 : 0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(globalSearchFocused ? themes.current.accent.opacity(0.5) : Color.clear, lineWidth: 1)
        )
        .animation(.easeOut(duration: 0.12), value: globalSearchFocused)
        .onChange(of: globalQuery) { _ in
            globalSelectedHitIndex = nil
            runGlobalSearch()
        }
    }

    // MARK: - Global search results

    private var globalSearchResults: some View {
        Group {
            if globalHits.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text("No matches")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 0) {
                                Text("\(globalHits.count) match\(globalHits.count == 1 ? "" : "es")")
                                    .font(.system(size: 11, weight: .semibold))
                                    .textCase(.uppercase)
                                    .tracking(0.6)
                                    .foregroundStyle(.tertiary)
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.top, 4)
                            .padding(.bottom, 6)

                            ForEach(Array(globalHits.enumerated()), id: \.element.id) { index, hit in
                                hitRow(hit, isSelected: index == globalSelectedHitIndex)
                                    .id(hit.id)
                                    .contextMenu {
                                        Button("Open") { openHit(hit) }
                                        sidebarFileActions(for: hit.path)
                                    }
                            }
                        }
                        .padding(.bottom, 8)
                    }
                    .onChange(of: globalSelectedHitIndex) { index in
                        guard let index, globalHits.indices.contains(index) else { return }
                        withAnimation(.easeOut(duration: 0.14)) {
                            proxy.scrollTo(globalHits[index].id, anchor: .center)
                        }
                    }
                }
            }
        }
    }

    private func hitRow(_ hit: Database.SearchHit, isSelected: Bool) -> some View {
        let isCurrent = selectedEntry?.path == hit.path
        let fill = isCurrent
            ? themes.current.accent
            : (isSelected ? themes.current.accent.opacity(themes.current.isDark ? 0.22 : 0.14) : Color.clear)

        return Button {
            globalSelectedHitIndex = globalHits.firstIndex { $0.id == hit.id }
            openHit(hit)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 11))
                        .foregroundStyle(isCurrent ? themes.current.selectedText : Color.secondary)
                    Text(hit.filename)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isCurrent ? themes.current.selectedText : Color.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                }
                snippetView(hit.snippet, dim: isCurrent)
                    .font(.system(size: 11))
                    .foregroundStyle(isCurrent ? themes.current.selectedText.opacity(0.85) : Color.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Group {
                    let displayPath = wiki.document(path: hit.path)?.relativePath ?? prettyPath(hit.path)
                    if isCurrent {
                        Text(displayPath).foregroundStyle(themes.current.selectedText.opacity(0.7))
                    } else {
                        Text(displayPath).foregroundStyle(.tertiary)
                    }
                }
                .font(.system(size: 10))
                .lineLimit(1)
                .truncationMode(.head)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(fill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(isSelected && !isCurrent ? themes.current.accent.opacity(0.45) : Color.clear, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(MDVButtonStyle())
        .padding(.horizontal, 6)
    }

    /// Render an FTS5 snippet, bolding the marked match spans (delimited by U+0002/U+0003).
    private func snippetView(_ snippet: String, dim: Bool) -> Text {
        var out = Text("")
        var inMatch = false
        var buffer = ""
        let flush: (inout Text, String, Bool) -> Void = { acc, str, hl in
            guard !str.isEmpty else { return }
            if hl {
                acc = acc + Text(str).fontWeight(.semibold).foregroundColor(dim ? themes.current.selectedText : .primary)
            } else {
                acc = acc + Text(str)
            }
        }
        for ch in snippet {
            if ch == "\u{2}" {
                flush(&out, buffer, inMatch); buffer.removeAll()
                inMatch = true
            } else if ch == "\u{3}" {
                flush(&out, buffer, inMatch); buffer.removeAll()
                inMatch = false
            } else {
                buffer.append(ch)
            }
        }
        flush(&out, buffer, inMatch)
        return out
    }

    // MARK: - Global search actions

    private func runGlobalSearch() {
        let q = globalQuery
        globalSearchToken &+= 1
        let token = globalSearchToken
        guard !q.trimmingCharacters(in: .whitespaces).isEmpty else {
            globalHits = []
            globalSelectedHitIndex = nil
            return
        }
        let paths = Set(wiki.documents.map { $0.path })
        guard !paths.isEmpty else {
            globalHits = []
            globalSelectedHitIndex = nil
            return
        }
        Database.shared.search(query: q, paths: paths) { hits in
            // Drop stale results from a query the user has since edited.
            guard token == globalSearchToken else { return }
            globalHits = hits
            globalSelectedHitIndex = hits.isEmpty ? nil : 0
        }
    }

    private func handleGlobalSearchKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.charactersIgnoringModifiers?.lowercased()
        if flags.contains(.control),
           !flags.contains(.command),
           !flags.contains(.option),
           !flags.contains(.shift) {
            if key == "j" {
                moveGlobalSelection(by: 1)
                return true
            }
            if key == "k" {
                moveGlobalSelection(by: -1)
                return true
            }
            if key == "n" {
                nextMatch()
                return true
            }
            if key == "p" {
                previousMatch()
                return true
            }
        }
        if event.keyCode == 36 || event.keyCode == 76 {
            openSelectedGlobalHit()
            return true
        }
        return false
    }

    private func moveGlobalSelection(by delta: Int) {
        guard !globalHits.isEmpty else { return }
        let current = globalSelectedHitIndex ?? (delta > 0 ? -1 : globalHits.count)
        let next = min(max(current + delta, 0), globalHits.count - 1)
        guard next != globalSelectedHitIndex else { return }
        globalSelectedHitIndex = next
    }

    private func openSelectedGlobalHit() {
        guard !globalHits.isEmpty else { return }
        let index = globalSelectedHitIndex ?? 0
        guard globalHits.indices.contains(index) else {
            openHit(globalHits[0])
            return
        }
        openHit(globalHits[index])
    }

    private func openHit(_ hit: Database.SearchHit) {
        let q = globalQuery
        let changesDocument = selectedEntry?.path != hit.path
        currentMatchIndex = 0
        findScrollNonce &+= 1
        suppressNextScrollRestore = changesDocument
        tocScrollTrigger = nil
        if changesDocument {
            pendingAnchorBlock = nil
        }
        selectDocument(path: hit.path)
        // Keep the search field focused and the hit list visible so the user can
        // click multiple results in turn without re-typing. Seed the in-document find
        // with the same query so matches in the rendered article are highlighted.
        // recomputeMatches() runs explicitly because the findBar's onChange(of: query)
        // only fires while the bar is in the view hierarchy, but we set query before
        // isSearching flips on.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            query = q
            recomputeMatches()
            currentMatchIndex = 0
            findScrollNonce &+= 1
            withAnimation(.easeOut(duration: 0.18)) {
                isSearching = true
            }
            // The button click stole focus from the search field; restore it so the
            // user can keep typing or just hit ↑/↓ to walk through results.
            globalSearchFocused = true
        }
    }

    private func clearGlobalSearch() {
        globalQuery = ""
        globalHits = []
        globalSelectedHitIndex = nil
        globalSearchFocused = false
    }

    private func focusGlobalSearch() {
        if !globalSearchVisible {
            withAnimation(.easeOut(duration: 0.20)) {
                globalSearchVisible = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                globalSearchFocused = true
            }
        } else {
            globalSearchFocused = true
        }
    }

    /// Cmd-F is context-sensitive: if the user is currently working inside the sidebar
    /// (either list or search field), it focuses the global search. Anywhere else,
    /// it opens the in-document find bar.
    private func shouldRouteToGlobalSearch() -> Bool {
        if globalSearchFocused { return true }
        return paneTracker.lastFocusedPane == .sidebar
    }

    private func sidebarRow(_ document: WikiDocument) -> some View {
        let isSelected = selectedEntry?.path == document.path
        return HStack(spacing: 8) {
            Image(systemName: "doc.text")
                .font(.system(size: 13))
                .foregroundStyle(isSelected ? themes.current.selectedText : themes.current.secondaryText)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(document.filename)
                    .font(.system(size: 13))
                    .foregroundStyle(isSelected ? themes.current.selectedText : themes.current.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(document.relativeParentPath.isEmpty ? "Root" : document.relativeParentPath)
                    .font(.system(size: 11))
                    .foregroundStyle(isSelected ? themes.current.selectedText.opacity(0.82) : themes.current.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
        }
        .padding(.vertical, 2)
        .modifier(SidebarFileHighlight(selected: isSelected, accent: themes.current.accent))
    }

    private var emptyWikiRoot: some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: "folder")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(.tertiary)
            Text("No wiki open")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyWiki: some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(.tertiary)
            Text("No markdown files")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func prettyPath(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    // MARK: - Theme Menu (toolbar)

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button(action: goBack) {
                toolbarIcon(systemName: "chevron.left")
            }
            .buttonStyle(MDVButtonStyle())
            .help("Back (⌘H)")
            .disabled(!canNavigateBack)

            Button(action: goForward) {
                toolbarIcon(systemName: "chevron.right")
            }
            .buttonStyle(MDVButtonStyle())
            .help("Forward (⌘L)")
            .disabled(!canNavigateForward)
        }
        ToolbarItem(placement: .primaryAction) {
            Button(action: createMarkdownFile) {
                toolbarIcon(systemName: "plus")
            }
            .buttonStyle(MDVButtonStyle())
            .help("Add Markdown file (⌘N)")
            .disabled(wiki.rootURL == nil || isViewingHelp)
        }
        ToolbarItem(placement: .primaryAction) { editButton }
        ToolbarItem(placement: .primaryAction) { findButton }
        ToolbarItem(placement: .primaryAction) { themeMenu }
        ToolbarItem(placement: .primaryAction) { fontMenu }
        ToolbarItem(placement: .primaryAction) {
            Button {
                addBookmarkAtCurrentSpot()
            } label: {
                toolbarIcon(systemName: hasAnyBookmarkForCurrentFile ? "bookmark.fill" : "bookmark", isActive: hasAnyBookmarkForCurrentFile)
            }
            .buttonStyle(MDVButtonStyle())
            .help("Bookmark Current Spot (⌘D)")
            .disabled(selectedEntry == nil)
        }
        ToolbarItem(placement: .primaryAction) {
            Button(action: beginPDFExport) {
                toolbarIcon(systemName: "square.and.arrow.up")
            }
            .buttonStyle(MDVButtonStyle())
            .help(isExportingPDF ? "Exporting PDF…" : "Export Current Page as PDF…")
            .disabled(selectedEntry == nil || isViewingHelp || rawMarkdown.isEmpty || isExportingPDF)
        }
        ToolbarItem(placement: .primaryAction) {
            Button {
                if themeEditorVisible {
                    requestThemeAction(.showDocumentInspector)
                } else {
                    inspectorVisible.toggle()
                    if inspectorVisible { bookmarks.refreshFileExistence() }
                }
            } label: {
                toolbarIcon(
                    systemName: "sidebar.right",
                    isActive: inspectorVisible && !themeEditorVisible
                )
            }
            .buttonStyle(MDVButtonStyle())
            .help("Toggle Inspector (⌥⌘0)")
            .keyboardShortcut("0", modifiers: [.command, .option])
        }
    }

    /// Opens the temporary theme editor in the right-side panel. The regular
    /// document inspector is retained underneath and returns when this closes.
    private var themeMenu: some View {
        Button {
            if themeEditorVisible {
                requestThemeAction(.closeEditor)
            } else {
                fontPickerVisible = false
                themeEditorVisible = true
                beginThemeDraft()
            }
        } label: {
            toolbarIcon(systemName: "paintpalette", isActive: themeEditorVisible)
        }
        .buttonStyle(MDVButtonStyle())
        .help(themeMenuHelpText)
    }

    private var themeMenuHelpText: String {
        if themes.selectedID == ThemeManager.systemID {
            return "Theme: System — \(themes.current.name)"
        }
        return "Theme: \(themes.current.name)"
    }

    private var fontMenu: some View {
        Button {
            fontPickerVisible.toggle()
        } label: {
            toolbarIconText("A", isActive: fontPickerVisible)
        }
        .buttonStyle(MDVButtonStyle())
        .popover(isPresented: $fontPickerVisible, arrowEdge: .bottom) {
            fontPickerPopover
        }
        .help(fontMenuHelpText)
    }

    private var fontPickerPopover: some View {
        VStack(alignment: .leading, spacing: 4) {
            pickerRow(
                title: "Theme Default",
                subtitle: themes.themeDefaultFontName,
                isSelected: themes.selectedFontID == MDVFontOption.themeDefaultID
            ) {
                themes.setFontSelection(MDVFontOption.themeDefaultID)
                fontPickerVisible = false
            }

            Divider().padding(.vertical, 2)

            ForEach(MDVFontOption.all) { option in
                pickerRow(
                    title: option.name,
                    subtitle: themes.isThemeDefaultFont(option) ? "default" : nil,
                    isSelected: themes.selectedFontID == option.id
                ) {
                    themes.setFontSelection(option.id)
                    fontPickerVisible = false
                }
            }
        }
        .padding(8)
        .frame(width: 250)
    }

    private var fontMenuHelpText: String {
        if themes.selectedFontID == MDVFontOption.themeDefaultID {
            return "Font: Theme Default — \(themes.themeDefaultFontName)"
        }
        return "Font: \(themes.selectedFontName)"
    }

    private func toolbarIcon(systemName: String, isActive: Bool = false) -> some View {
        ToolbarIconChrome(isActive: isActive) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .regular))
        }
    }

    private func toolbarIconText(_ text: String, isActive: Bool = false) -> some View {
        ToolbarIconChrome(isActive: isActive) {
            Text(text)
                .font(.system(size: 14, weight: .semibold))
        }
    }

    private func pickerRow(
        title: String,
        subtitle: String?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        ToolbarPickerRow(
            title: title,
            subtitle: subtitle,
            isSelected: isSelected,
            action: action
        )
    }

    private var findButton: some View {
        Button {
            openFind()
        } label: {
            toolbarIcon(systemName: "magnifyingglass", isActive: isSearching)
        }
        .buttonStyle(MDVButtonStyle())
        .disabled(rawMarkdown.isEmpty)
        .help("Find in document (⌘F)")
    }

    // MARK: - External editor

    /// Toolbar button that opens the current file in the user's chosen
    /// external editor. First click (no editor saved yet) pops the picker;
    /// afterwards the choice is remembered in `@AppStorage`. The picker
    /// itself lives in the File menu so the toolbar stays single-purpose.
    private var editButton: some View {
        Button {
            if editorAppPath.isEmpty {
                pickEditor()
            } else {
                openCurrentFileInEditor()
            }
        } label: {
            toolbarIcon(systemName: "pencil")
        }
        .buttonStyle(MDVButtonStyle())
        .disabled(!editorAppPath.isEmpty && selectedEntry == nil)
        .help(editorAppPath.isEmpty
              ? "Edit (choose an external editor)"
              : "Edit in \(editorDisplayName(forAppPath: editorAppPath))")
    }

    private func editorDisplayName(forAppPath path: String) -> String {
        let url = URL(fileURLWithPath: path)
        if let bundle = Bundle(url: url),
           let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName")
                       ?? bundle.object(forInfoDictionaryKey: "CFBundleName")) as? String {
            return name
        }
        return url.deletingPathExtension().lastPathComponent
    }

    private func pickEditor() {
        let panel = NSOpenPanel()
        panel.title = "Choose External Editor"
        panel.message = "Pick an application to edit Markdown files in."
        panel.prompt = "Choose"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        if panel.runModal() == .OK, let url = panel.url {
            editorAppPath = url.path
            // If the user picked while a file is open, jump straight in —
            // it's what they were trying to do anyway.
            if selectedEntry != nil { openCurrentFileInEditor() }
        }
    }

    private func openCurrentFileInEditor() {
        guard let entry = selectedEntry else { return }
        openFileInEditor(URL(fileURLWithPath: entry.path))
    }

    private func openFileInEditor(_ fileURL: URL) {
        guard !editorAppPath.isEmpty else { pickEditor(); return }
        let appURL = URL(fileURLWithPath: editorAppPath)
        if launchEmacsEditor(appURL: appURL, fileURL: fileURL) {
            return
        }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.open([fileURL], withApplicationAt: appURL, configuration: cfg) { _, error in
            if let error = error {
                NSLog("[mdv] failed to open in editor: \(error)")
                DispatchQueue.main.async {
                    let alert = NSAlert()
                    alert.messageText = "Couldn't open in external editor"
                    alert.informativeText = error.localizedDescription
                    alert.addButton(withTitle: "Choose Different Editor…")
                    alert.addButton(withTitle: "Cancel")
                    if alert.runModal() == .alertFirstButtonReturn {
                        self.pickEditor()
                    }
                }
            }
        }
    }

    private func launchEmacsEditor(appURL: URL, fileURL: URL) -> Bool {
        guard isEmacsBundle(appURL),
              let executableURL = Bundle(url: appURL)?.executableURL else {
            return false
        }

        if let clientURL = emacsClientURL(for: appURL) {
            let process = Process()
            process.executableURL = clientURL
            process.arguments = ["-n", "-a", executableURL.path, fileURL.path]
            process.currentDirectoryURL = fileURL.deletingLastPathComponent()

            do {
                try process.run()
                activateRunningApplication(for: appURL)
                return true
            } catch {
                NSLog("[mdv] failed to launch emacsclient: \(error)")
            }
        }

        let process = Process()
        process.executableURL = executableURL
        process.arguments = [fileURL.path]
        process.currentDirectoryURL = fileURL.deletingLastPathComponent()

        do {
            try process.run()
            activateRunningApplication(for: appURL)
            return true
        } catch {
            NSLog("[mdv] failed to launch Emacs directly: \(error)")
            return false
        }
    }

    private func emacsClientURL(for appURL: URL) -> URL? {
        let candidates = [
            appURL.appendingPathComponent("Contents/MacOS/bin/emacsclient"),
            appURL.appendingPathComponent("Contents/MacOS/bin-arm64/emacsclient"),
            appURL.appendingPathComponent("Contents/MacOS/bin-x86_64/emacsclient"),
            URL(fileURLWithPath: "/opt/homebrew/bin/emacsclient"),
            URL(fileURLWithPath: "/usr/local/bin/emacsclient"),
            URL(fileURLWithPath: "/usr/bin/emacsclient"),
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    private func activateRunningApplication(for appURL: URL) {
        guard let bundleID = Bundle(url: appURL)?.bundleIdentifier else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            NSRunningApplication
                .runningApplications(withBundleIdentifier: bundleID)
                .first?
                .activate(options: [.activateAllWindows])
        }
    }

    private func isEmacsBundle(_ appURL: URL) -> Bool {
        let bundle = Bundle(url: appURL)
        let bundleID = bundle?.bundleIdentifier?.lowercased() ?? ""
        let bundleName = ((bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName")
                           ?? bundle?.object(forInfoDictionaryKey: "CFBundleName")) as? String
                          ?? appURL.deletingPathExtension().lastPathComponent)
            .lowercased()
        return bundleID.contains("emacs") || bundleName.contains("emacs")
    }

    // MARK: - Drag Handle

    private var dragHandle: some View {
        ZStack {
            Color.clear
                .frame(width: 8)
                .contentShape(Rectangle())
            Rectangle()
                .fill(dragHandleHovered ? themes.current.accent.opacity(0.5) : themes.current.divider)
                .frame(width: dragHandleHovered ? 2 : 1)
                .animation(.easeInOut(duration: 0.15), value: dragHandleHovered)

            // Hover-revealed collapse affordance: a small chevron-left button
            // that fades in only while the mouse is over the divider area.
            // The Button consumes its own click before the surrounding
            // DragGesture sees it, so drag-to-resize and click-to-collapse
            // coexist on the same 8pt strip without a mode toggle.
            collapseChevron(direction: .left, visible: dragHandleHovered) {
                toggleSidebar()
            }
        }
        .onHover { inside in
            dragHandleHovered = inside
        }
        .cursor(.resizeLeftRight)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let newWidth = sidebarWidth + value.translation.width
                    sidebarWidth = min(max(newWidth, minSidebarWidth), maxSidebarWidth)
                }
        )
    }

    /// Thin (6pt) hot zone painted on the left edge while the sidebar is
    /// collapsed. The chevron-right expand button stays visible at all
    /// times — when the sidebar is hidden there's no other cue that it
    /// can be brought back, so discoverability beats minimalism here.
    /// The 1pt accent-tinted stripe still only appears on hover so the
    /// edge isn't always wearing a visible rule.
    private var edgeGutter: some View {
        ZStack {
            Color.clear
                .frame(width: 6)
                .contentShape(Rectangle())
            Rectangle()
                .fill(edgeGutterHovered ? themes.current.accent.opacity(0.5) : Color.clear)
                .frame(width: edgeGutterHovered ? 2 : 1)
                .animation(.easeInOut(duration: 0.15), value: edgeGutterHovered)

            collapseChevron(direction: .right, visible: true) {
                toggleSidebar()
            }
        }
        .onHover { inside in
            edgeGutterHovered = inside
        }
    }

    /// Shared chevron button used by both the expanded-state drag handle
    /// (chevron points left → collapse) and the collapsed-state edge
    /// gutter (chevron points right → expand). Fades in/out on hover via
    /// `.opacity` so the surrounding strip doesn't reflow when the mouse
    /// arrives or leaves. Sized small (16×22) and placed in the top
    /// quarter of the strip — high enough to feel like an affordance, not
    /// a button bar.
    private enum ChevronDirection { case left, right }

    private func collapseChevron(direction: ChevronDirection, visible: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: direction == .left ? "chevron.left" : "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(themes.current.text.opacity(0.55))
                .frame(width: 16, height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(themes.current.background.opacity(0.85))
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .stroke(themes.current.divider, lineWidth: 0.5)
                        )
                )
        }
        .buttonStyle(MDVButtonStyle())
        .opacity(visible ? 1 : 0)
        .animation(.easeOut(duration: 0.18), value: visible)
        .help(direction == .left ? "Hide Sidebar (⌃⌘S)" : "Show Sidebar (⌃⌘S)")
        // Anchor near the top of the strip so the button is in a
        // glanceable, predictable spot — not floating in dead center.
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(.top, 14)
        .allowsHitTesting(visible)
    }

    private func toggleSidebar() {
        sidebarCollapsed.toggle()
        // Pane tracker classifies clicks by x-coord against the right edge
        // of the sidebar (drag handle included). Collapsed → 0 means every
        // click routes to the viewer pane, so ⌘F lands in the in-doc find.
        paneTracker.sidebarRightEdge = sidebarCollapsed ? 0 : (sidebarWidth + 8)
    }

    // MARK: - Markdown View

    private var markdownView: some View {
        Group {
            if rawMarkdown.isEmpty {
                emptyState
            } else {
                MarkdownWebView(
                    markdown: rawMarkdown,
                    blocks: blocks,
                    theme: themes.current,
                    fontScale: themes.fontScale,
                    documentPath: selectedEntry?.path,
                    documentDirectory: currentDocumentDirectory?.path,
                    wikiRoot: wiki.rootURL?.path,
                    loadRemoteImages: loadRemoteImages,
                    findQuery: isSearching ? query : "",
                    currentMatchIndex: currentMatchIndex,
                    findScrollNonce: findScrollNonce,
                    scrollTarget: tocScrollTrigger ?? pendingAnchorBlock,
                    fragmentTarget: nil,
                    focusRequest: articleFocusRequest,
                    pdfExportRequest: pdfExportRequest,
                    onTopBlockChanged: { idx in
                        visibleBlocks = [idx]
                        if tocSelectionLock == nil {
                            tocSelectedBlock = tocHeadingBlock(forVisibleBlock: idx)
                        }
                    },
                    onTopLevelSectionNavigation: { direction in
                        navigateTopLevelSection(by: direction)
                    },
                    onMatchesChanged: { blockIndexes in
                        let next = blockIndexes.map(SearchMatch.init(blockIndex:))
                        if next != matches {
                            matches = next
                            if currentMatchIndex >= next.count {
                                currentMatchIndex = max(0, next.count - 1)
                            }
                        }
                    },
                    onLinkClicked: { url in
                        handleWebLinkClick(url)
                    },
                    onImageClicked: { url, alt in
                        handleWebImageClick(url, title: alt)
                    },
                    onPDFExportFinished: { requestID, result in
                        finishPDFExport(requestID: requestID, result: result)
                    }
                )
                .onChange(of: tocScrollTrigger) { newValue in
                    guard newValue != nil else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        tocScrollTrigger = nil
                    }
                }
                .onChange(of: pendingAnchorBlock) { newValue in
                    guard newValue != nil else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        pendingAnchorBlock = nil
                    }
                }
            }
        }
        .background(themes.current.background)
        .environment(\.colorScheme, themes.current.isDark ? .dark : .light)
        .overlay(alignment: .top) {
            if isSearching {
                findBar
                    .padding(.horizontal, 12)
                    .padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .overlay(alignment: .center) {
            if zoomHUDVisible {
                zoomHUD
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }
        }
        .onChange(of: themes.fontScale) { _ in showZoomHUD() }
        .animation(.easeOut(duration: 0.20), value: isSearching)
        .animation(.easeOut(duration: 0.18), value: zoomHUDVisible)
    }

    private func articleWidth(for viewportWidth: CGFloat) -> CGFloat {
        guard let themeWidth = themes.current.articleMaxWidth else { return .infinity }
        guard viewportWidth > 0 else { return themeWidth }

        let wideBreakpoint = max(themeWidth + 360, 1400)
        guard viewportWidth >= wideBreakpoint else { return themeWidth }

        let expandedWidth = viewportWidth - 320
        let wideCap: CGFloat = 1600
        return min(max(themeWidth, expandedWidth), wideCap)
    }

    private func articleContentWidth(for viewportWidth: CGFloat) -> CGFloat {
        let width = articleWidth(for: viewportWidth)
        let resolvedWidth = width.isFinite ? width : viewportWidth
        return max(1, resolvedWidth - (themes.current.articleHorizontalPadding * 2) - 12)
    }

    /// macOS volume/brightness-style transient indicator. Centered over
    /// the content pane, fades in on zoom change, fades out ~0.9s after
    /// the last change.
    private var zoomHUD: some View {
        let pct = Int((themes.fontScale * 100).rounded())
        return Text("\(pct)%")
            .font(.system(size: 36, weight: .semibold, design: .rounded))
            .foregroundStyle(themes.current.text)
            .monospacedDigit()
            .padding(.horizontal, 28)
            .padding(.vertical, 18)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(themes.current.secondaryBackground.opacity(0.92))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(themes.current.border, lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(themes.current.isDark ? 0.45 : 0.18), radius: 14, y: 4)
            .allowsHitTesting(false)
    }

    private func linkNoticeView(_ notice: LinkNotice) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.orange)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 3) {
                Text(notice.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(themes.current.text)
                Text(notice.detail)
                    .font(.system(size: 12))
                    .foregroundStyle(themes.current.secondaryText)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: 520, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(themes.current.secondaryBackground.opacity(0.96))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(themes.current.border, lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(themes.current.isDark ? 0.35 : 0.14), radius: 12, y: 4)
    }

    private func openImagePreview(image: NSImage, title: String, sourceURL: URL?) {
        if isSearching { closeFind() }
        imagePreview = ImagePreview(image: image, title: title, sourceURL: sourceURL)
    }

    private func imagePreviewOverlay(_ preview: ImagePreview) -> some View {
        GeometryReader { geo in
            let captionHeight: CGFloat = (!preview.title.isEmpty || preview.sourceURL != nil) ? 46 : 0
            let available = CGSize(
                width: max(1, geo.size.width - 56),
                height: max(1, geo.size.height - captionHeight - 56)
            )
            let fitted = fittedImageSize(imageSize: preview.image.size, available: available)

            ZStack {
                Color.black.opacity(0.72)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        imagePreview = nil
                    }

                VStack(spacing: 10) {
                    Image(nsImage: preview.image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: fitted.width, height: fitted.height)
                        .contentShape(Rectangle())
                        .onTapGesture { }

                    if !preview.title.isEmpty || preview.sourceURL != nil {
                        Text(preview.title.isEmpty ? (preview.sourceURL?.lastPathComponent ?? "") : preview.title)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.88))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(
                                Capsule().fill(Color.black.opacity(0.35))
                            )
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .transition(.opacity)
    }

    private func fittedImageSize(imageSize: CGSize, available: CGSize) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0 else { return available }
        let scale = min(available.width / imageSize.width, available.height / imageSize.height, 1)
        return CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
    }

    private func showZoomHUD() {
        zoomHUDVisible = true
        zoomHUDDismiss?.cancel()
        let task = DispatchWorkItem {
            zoomHUDVisible = false
        }
        zoomHUDDismiss = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: task)
    }

    private func showLinkNotice(title: String, detail: String) {
        linkNoticeDismiss?.cancel()
        withAnimation(.easeOut(duration: 0.18)) {
            linkNotice = LinkNotice(title: title, detail: detail)
        }
        let task = DispatchWorkItem {
            withAnimation(.easeOut(duration: 0.18)) {
                linkNotice = nil
            }
        }
        linkNoticeDismiss = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2, execute: task)
    }

    private var blocks: [String] { document.blocks }

    // MARK: - Section copy

    /// True if the block at `idx` is an ATX heading (`#`, `##`, `###`).
    private func isHeadingBlock(_ idx: Int) -> Bool {
        tocHeadings.contains(where: { $0.blockIndex == idx })
    }

    /// Range of blocks that make up the section starting at the heading
    /// in `idx` — heading included, ending at the next heading of the
    /// *same or higher* level (or end of document). Mirrors how readers
    /// think about "this section": H2 ends at the next H2 or H1, not at
    /// the next H3.
    private func sectionRange(forHeadingAt idx: Int) -> Range<Int> {
        guard let h = tocHeadings.first(where: { $0.blockIndex == idx }) else {
            return idx..<idx + 1
        }
        let endIdx = tocHeadings.first(where: {
            $0.blockIndex > idx && $0.level <= h.level
        })?.blockIndex ?? blocks.count
        return idx..<endIdx
    }

    /// One-shot: copy the section starting at `idx` to the pasteboard
    /// (joined by `\n\n` so it round-trips back into another markdown
    /// doc), then briefly paint the section's blocks with the accent tint
    /// as visual confirmation. The flash auto-clears after 0.6s; a
    /// re-click cancels and restarts the clear so rapid copies don't
    /// race each other.
    private func copySection(headingAt idx: Int) {
        let span = sectionRange(forHeadingAt: idx)
        let text = span.compactMap { i in
            i < blocks.count ? blocks[i] : nil
        }.joined(separator: "\n\n")
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)

        // Visual confirmation flash.
        flashClearWork?.cancel()
        flashingBlocks = Set(span)
        let work = DispatchWorkItem {
            flashingBlocks = []
        }
        flashClearWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    // MARK: - Table of Contents

    private var tocHeadings: [TOCHeading] { document.tocHeadings }

    /// `tocHeadings`, optionally narrowed to entries matching `tocSearchQuery`
    /// (case-/diacritic-insensitive substring on the heading text). Empty
    /// query passes everything through.
    private var filteredTocHeadings: [TOCHeading] {
        let q = tocSearchQuery.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return tocHeadings }
        return tocHeadings.filter {
            $0.text.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    // MARK: - Theme editor inspector

    private var themeEditorPanel: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                themeCatalogPane
                    .frame(height: min(300, max(170, geometry.size.height * 0.42)))

                Rectangle()
                    .fill(themes.current.divider)
                    .overlay(themes.current.text.opacity(0.22))
                    .frame(height: 1)

                themeDetailsPane
                    .frame(maxHeight: .infinity)
            }
        }
        .background(themes.current.secondaryBackground)
        .environment(\.colorScheme, themes.current.isDark ? .dark : .light)
        .tint(themes.current.accent)
        .onAppear { colorPanelEscapeMonitor.install() }
        .onDisappear { colorPanelEscapeMonitor.uninstall() }
        .alert(
            "Save changes to \(themeDraftDisplayName)?",
            isPresented: $themeUnsavedAlertVisible
        ) {
            Button("Save") {
                resolvePendingThemeAction(savingChanges: true)
            }
            Button("Discard", role: .destructive) {
                resolvePendingThemeAction(savingChanges: false)
            }
            Button("Cancel", role: .cancel) {
                pendingThemeAction = nil
            }
        } message: {
            Text("Your live preview has changes that have not been saved.")
        }
        .confirmationDialog(
            "Delete \(themeDraftDisplayName)?",
            isPresented: $themeDeleteConfirmationVisible,
            titleVisibility: .visible
        ) {
            Button("Delete Theme", role: .destructive) {
                deleteSelectedCustomTheme()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently removes the custom theme. This action cannot be undone.")
        }
    }

    private var themeCatalogPane: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text("Themes")
                    .font(.system(size: 11, weight: .semibold))
                    .textCase(.uppercase)
                    .tracking(0.6)
                    .foregroundStyle(themes.current.tertiaryText)
                Spacer()
                Button {
                    requestThemeAction(.create)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(themes.current.tertiaryText)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(MDVButtonStyle())
                .accessibilityLabel("Create theme")
                .help("Create theme")
                Button {
                    requestThemeAction(.clone)
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(themes.current.tertiaryText)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(MDVButtonStyle())
                .disabled(themes.selectedThemeToDuplicate == nil)
                .accessibilityLabel("Duplicate selected theme")
                .help("Duplicate selected theme")
                Button {
                    requestThemeAction(.closeEditor)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(themes.current.tertiaryText)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(MDVButtonStyle())
                .help("Close theme editor")
            }
            .padding(.horizontal, 14)
            .frame(height: 38)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        themeSelectionRow(
                            id: ThemeManager.systemID,
                            name: ThemeManager.systemDisplayName,
                            subtitle: themes.selectedID == ThemeManager.systemID
                                ? themes.current.name
                                : "Follows macOS",
                            preview: themes.systemResolvedTheme
                        )
                        .id(ThemeManager.systemID)

                        themeSectionHeading("Built-in themes")
                        ForEach(MDVTheme.all) { theme in
                            themeSelectionRow(id: theme.id, name: theme.name, subtitle: nil, preview: theme)
                        }

                        if !themes.customThemes.isEmpty {
                            themeSectionHeading("Custom themes")
                            ForEach(themes.customThemes) { theme in
                                let selected = theme.id == themes.selectedID
                                let preview = selected ? (themeDraft ?? theme) : theme
                                themeSelectionRow(
                                    id: theme.id,
                                    name: preview.name.isEmpty ? "Untitled Theme" : preview.name,
                                    subtitle: selected && hasUnsavedThemeChanges ? "Unsaved" : nil,
                                    preview: preview
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
                }
                .onChange(of: themes.selectedID, initial: true) { _, id in
                    proxy.scrollTo(id)
                }
            }
        }
    }

    private func themeSectionHeading(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(themes.current.secondaryText)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 8)
        }
        .padding(.vertical, 4)
    }

    private func themeSelectionRow(
        id: String,
        name: String,
        subtitle: String?,
        preview: MDVTheme
    ) -> some View {
        let isSelected = themes.selectedID == id
        return Button {
            guard id != themes.selectedID else { return }
            requestThemeAction(.select(id))
        } label: {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .stroke(themes.current.secondaryText, lineWidth: 1)
                        .frame(width: 13, height: 13)
                    if isSelected {
                        Circle()
                            .fill(themes.current.accent)
                            .frame(width: 7, height: 7)
                    }
                }
                .frame(width: 16)

                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(preview.background)
                    .frame(width: 24, height: 18)
                    .overlay(alignment: .bottom) {
                        Rectangle()
                            .fill(preview.accent)
                            .frame(height: 5)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .stroke(preview.border, lineWidth: 1)
                    )

                VStack(alignment: .leading, spacing: 1) {
                    Text(name)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(themes.current.text)
                        .lineLimit(1)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 10))
                            .foregroundStyle(themes.current.tertiaryText)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, subtitle == nil ? 6 : 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected ? themes.current.accent.opacity(0.14) : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(MDVButtonStyle())
    }

    private var themeDetailsPane: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text("Theme details")
                    .font(.system(size: 11, weight: .semibold))
                    .textCase(.uppercase)
                    .tracking(0.6)
                    .foregroundStyle(themes.current.tertiaryText)
                Spacer()
                Button {
                    saveThemeDraft()
                } label: {
                    Text("Save")
                        .padding(.horizontal, 6)
                        .frame(height: 22)
                }
                .buttonStyle(MDVButtonStyle())
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(hasUnsavedThemeChanges ? themes.current.accent : themes.current.tertiaryText)
                .disabled(!hasUnsavedThemeChanges)
                .help("Save theme changes")
                if themes.selectedThemeIsCustom {
                    Button {
                        requestThemeAction(.requestDelete)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.red.opacity(0.85))
                            .frame(width: 18, height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(MDVButtonStyle())
                    .help("Delete custom theme")
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 38)
            .background(themes.current.background.opacity(0.5))

            if themes.selectedID == ThemeManager.systemID {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "circle.lefthalf.filled")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(themes.current.tertiaryText)
                    Text("System follows the macOS appearance and currently uses \(themes.current.name).")
                        .font(.system(size: 12))
                        .foregroundStyle(themes.current.secondaryText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
                .padding(18)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                themePaletteDetails
            }
        }
    }

    private var themePaletteDetails: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Theme name")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(themes.current.secondaryText)
                    HStack {
                        TextField("Theme name", text: selectedThemeNameBinding)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13))
                            .foregroundStyle(themes.current.text)
                            .focused($themeNameFocused)
                        if !themes.selectedThemeIsCustom {
                            Image(systemName: "lock")
                                .font(.system(size: 10))
                                .foregroundStyle(themes.current.secondaryText)
                                .help("Duplicate this theme to edit its palette")
                        }
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 29)
                    .background(themes.current.background, in: RoundedRectangle(cornerRadius: 6))
                    .overlay {
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(themeNameFocused ? themes.current.accent : themes.current.border,
                                          lineWidth: themeNameFocused ? 1.5 : 1)
                            .allowsHitTesting(false)
                    }

                    Toggle(isOn: selectedThemeIsDarkBinding) {
                        Text("Dark appearance")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(.system(size: 12))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .frame(minHeight: 26)
                    .modifier(ControlHover())
                }

                paletteSection("Navigation & selection") {
                    themeColorPicker("Accent", keyPath: \.accent)
                        .help("Background of selected files and accent for controls")
                    themeColorPicker("Selected text", keyPath: \.selectedText)
                        .help("Text and icons on the selected file or inspector row")
                    themeColorPicker("Sidebar tint", keyPath: \.sidebarTint)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text("Sidebar tint opacity")
                            Spacer()
                            Text(selectedSidebarTintOpacityBinding.wrappedValue, format: .percent.precision(.fractionLength(0)))
                                .monospacedDigit()
                                .foregroundStyle(themes.current.secondaryText)
                        }
                        Slider(value: selectedSidebarTintOpacityBinding, in: 0...1)
                            .accessibilityLabel("Sidebar tint opacity")
                            .controlSize(.small)
                            .modifier(ControlHover())
                    }
                    .font(.system(size: 12))
                    .padding(.top, 4)
                }

                paletteSection("Shared surfaces & text") {
                    themeColorPicker("Background", keyPath: \.background)
                    themeColorPicker("Raised background", keyPath: \.secondaryBackground)
                    themeColorPicker("Text", keyPath: \.text)
                    themeColorPicker("Secondary text", keyPath: \.secondaryText)
                    themeColorPicker("Muted text", keyPath: \.tertiaryText)
                    themeColorPicker("Borders", keyPath: \.border)
                    themeColorPicker("Dividers", keyPath: \.divider)
                }

                paletteSection("Article accents") {
                    themeColorPicker("Headings", keyPath: \.heading)
                    themeColorPicker("Links", keyPath: \.link)
                    themeColorPicker("Strong text", keyPath: \.strong)
                    themeColorPicker("Blockquote bar", keyPath: \.blockquoteBar)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 16)
            .disabled(!themes.selectedThemeIsCustom)
        }
    }

    private func paletteSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(themes.current.secondaryText)
                    .accessibilityAddTraits(.isHeader)
                    .fixedSize()
                Rectangle().fill(themes.current.divider).frame(height: 1)
            }
            content()
        }
    }

    private func themeColorPicker(
        _ title: String,
        keyPath: WritableKeyPath<MDVTheme, Color>
    ) -> some View {
        HStack(spacing: 12) {
            ColorPicker(
                title,
                selection: selectedThemeColorBinding(keyPath),
                supportsOpacity: false
            )
            .labelsHidden()
            .fixedSize()
            .modifier(ControlHover())
            .frame(width: 46, alignment: .leading)

            Text(title)
                .font(.system(size: 12))
            Spacer(minLength: 0)
        }
    }

    private var selectedThemeNameBinding: Binding<String> {
        Binding(
            get: { themeDraft?.name ?? "" },
            set: { value in mutateThemeDraft { $0.name = value } }
        )
    }

    private var selectedThemeIsDarkBinding: Binding<Bool> {
        Binding(
            get: { themeDraft?.isDark ?? themes.current.isDark },
            set: { value in mutateThemeDraft { $0.isDark = value } }
        )
    }

    private func selectedThemeColorBinding(
        _ keyPath: WritableKeyPath<MDVTheme, Color>
    ) -> Binding<Color> {
        Binding(
            get: {
                (themeDraft ?? themes.current)[keyPath: keyPath]
            },
            set: { value in
                mutateThemeDraft { $0[keyPath: keyPath] = value }
            }
        )
    }

    private var selectedSidebarTintOpacityBinding: Binding<Double> {
        Binding(
            get: { themeDraft?.sidebarTintOpacity ?? themes.current.sidebarTintOpacity },
            set: { value in mutateThemeDraft { $0.sidebarTintOpacity = value } }
        )
    }

    private var hasUnsavedThemeChanges: Bool {
        themes.selectedThemeIsCustom && themeDraft != themeDraftBaseline
    }

    private var themeDraftDisplayName: String {
        let name = themeDraft?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? "Untitled Theme" : "“\(name)”"
    }

    private func beginThemeDraft() {
        let saved = themes.selectedTheme
        themeDraftBaseline = saved
        themeDraft = saved
        themes.discardThemePreview()
    }

    private func mutateThemeDraft(_ update: (inout MDVTheme) -> Void) {
        guard themes.selectedThemeIsCustom, var draft = themeDraft, draft.id == themes.selectedID else { return }
        update(&draft)
        themeDraft = draft
        themes.previewTheme(draft)
    }

    private func saveThemeDraft() {
        guard let draft = themeDraft, hasUnsavedThemeChanges else { return }
        themes.saveTheme(draft)
        let saved = themes.selectedTheme ?? draft
        themeDraftBaseline = saved
        themeDraft = saved
    }

    private func discardThemeDraft() {
        themes.discardThemePreview()
        themeDraft = themeDraftBaseline
    }

    private func requestThemeAction(_ action: PendingThemeAction) {
        if hasUnsavedThemeChanges {
            pendingThemeAction = action
            themeUnsavedAlertVisible = true
        } else {
            performThemeAction(action)
        }
    }

    private func resolvePendingThemeAction(savingChanges: Bool) {
        let action = pendingThemeAction
        pendingThemeAction = nil
        if savingChanges {
            saveThemeDraft()
        } else {
            discardThemeDraft()
        }
        if let action {
            performThemeAction(action)
        }
    }

    private func performThemeAction(_ action: PendingThemeAction) {
        switch action {
        case .select(let id):
            themes.discardThemePreview()
            themes.setSelection(id)
            beginThemeDraft()
        case .closeEditor:
            themes.discardThemePreview()
            themeDraft = nil
            themeDraftBaseline = nil
            themeEditorVisible = false
        case .showDocumentInspector:
            themes.discardThemePreview()
            themeDraft = nil
            themeDraftBaseline = nil
            themeEditorVisible = false
            inspectorVisible = true
            bookmarks.refreshFileExistence()
        case .create:
            themes.discardThemePreview()
            themes.createTheme()
            beginThemeDraft()
        case .clone:
            themes.discardThemePreview()
            themes.cloneSelectedTheme()
            beginThemeDraft()
        case .requestDelete:
            themeDeleteConfirmationVisible = true
        }
    }

    private func deleteSelectedCustomTheme() {
        themes.discardThemePreview()
        guard themes.deleteSelectedCustomTheme() else { return }
        beginThemeDraft()
    }

    // MARK: - Right inspector (TOC + Bookmarks)

    private var inspectorPanel: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                tocPane
                    .frame(maxHeight: .infinity)

                if bookmarksExpandedRaw {
                    inspectorDivider(totalHeight: geo.size.height)
                }

                bookmarksHeader

                if bookmarksExpandedRaw {
                    bookmarksContent
                        .frame(height: clampedBookmarksHeight(total: geo.size.height))
                }
            }
        }
        .background(themes.current.secondaryBackground)
        .environment(\.colorScheme, themes.current.isDark ? .dark : .light)
        .tint(themes.current.accent)
    }

    private func clampedBookmarksHeight(total: CGFloat) -> CGFloat {
        let header: CGFloat = 32
        let minToc: CGFloat = 80
        let minBookmarks: CGFloat = 120
        let maxBookmarks = max(minBookmarks, total - minToc - header - 8)
        return min(max(CGFloat(bookmarksHeight), minBookmarks), maxBookmarks)
    }

    private func inspectorDivider(totalHeight: CGFloat) -> some View {
        ZStack {
            // 12pt-tall transparent hit-target so the divider is comfortably grabbable.
            // The visible 1pt rule is centered inside it.
            Color.clear
                .frame(height: 12)
                .contentShape(Rectangle())
            Rectangle()
                .fill(bookmarksDividerHovered ? themes.current.accent.opacity(0.5) : themes.current.divider)
                .frame(height: bookmarksDividerHovered ? 2 : 1)
                .animation(.easeInOut(duration: 0.15), value: bookmarksDividerHovered)
        }
        .onHover { inside in
            bookmarksDividerHovered = inside
        }
        .cursor(.resizeUpDown)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let header: CGFloat = 32
                    let minToc: CGFloat = 80
                    let minBookmarks: CGFloat = 120
                    let maxBookmarks = max(minBookmarks, totalHeight - minToc - header - 8)
                    let proposed = CGFloat(bookmarksHeight) - value.translation.height
                    bookmarksHeight = Double(min(max(proposed, minBookmarks), maxBookmarks))
                }
        )
    }

    private var tocPane: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text("On this page")
                    .font(.system(size: 11, weight: .semibold))
                    .textCase(.uppercase)
                    .tracking(0.6)
                    .foregroundStyle(themes.current.tertiaryText)
                Spacer()
                if !tocSearchVisible {
                    Button {
                        withAnimation(.easeOut(duration: 0.20)) {
                            tocSearchVisible = true
                        }
                        // Focus once the field has appeared. Without the
                        // delay SwiftUI hands the focus request to a view
                        // that doesn't yet exist and the field stays cold.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            tocSearchFocused = true
                        }
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(themes.current.tertiaryText)
                            .frame(width: 18, height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(MDVButtonStyle())
                    .help("Filter headings")
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 6)

            if tocSearchVisible {
                tocSearchField
                    .padding(.horizontal, 10)
                    .padding(.bottom, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            if tocHeadings.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "list.bullet.indent")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(themes.current.tertiaryText)
                    Text("No headings")
                        .font(.system(size: 12))
                        .foregroundStyle(themes.current.secondaryText)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredTocHeadings.isEmpty {
                VStack(spacing: 6) {
                    Spacer()
                    Text("No matches")
                        .font(.system(size: 12))
                        .foregroundStyle(themes.current.secondaryText)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 1) {
                            ForEach(filteredTocHeadings) { heading in
                                tocRow(heading)
                                    .id(heading.blockIndex)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                    }
                    .onAppear {
                        revealRequestedTOCHeading(using: proxy)
                    }
                    .onChange(of: tocRevealRequest?.id) { _, _ in
                        revealRequestedTOCHeading(using: proxy)
                    }
                }
            }
        }
    }

    private var tocSearchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(themes.current.secondaryText)
            TextField("Filter headings", text: $tocSearchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(themes.current.text)
                .focused($tocSearchFocused)
                .onExitCommand { focusArticleAndDismissFindInputs() }
            Button(action: closeTocSearch) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(themes.current.tertiaryText)
            }
            .buttonStyle(MDVButtonStyle())
            .help("Close (esc)")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(themes.current.text.opacity(tocSearchFocused ? 0.10 : 0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(tocSearchFocused ? themes.current.accent.opacity(0.5) : Color.clear, lineWidth: 1)
        )
    }

    private func closeTocSearch() {
        tocSearchQuery = ""
        tocSearchFocused = false
        withAnimation(.easeOut(duration: 0.20)) {
            tocSearchVisible = false
        }
    }

    // MARK: - Bookmarks pane

    private var bookmarksHeader: some View {
        Button {
            withAnimation(.easeOut(duration: 0.18)) {
                bookmarksExpandedRaw.toggle()
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: bookmarksExpandedRaw ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(themes.current.tertiaryText)
                    .frame(width: 10)
                Text("Bookmarks")
                    .font(.system(size: 11, weight: .semibold))
                    .textCase(.uppercase)
                    .tracking(0.6)
                    .foregroundStyle(themes.current.tertiaryText)
                Spacer()
                if !bookmarks.bookmarks.isEmpty {
                    Text("\(bookmarks.bookmarks.count)")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(themes.current.tertiaryText)
                        .monospacedDigit()
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(
                            Capsule().fill(themes.current.text.opacity(0.06))
                        )
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(height: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(MDVButtonStyle())
    }

    @ViewBuilder
    private var bookmarksContent: some View {
        if bookmarks.bookmarks.isEmpty && placeholder == nil {
            VStack(spacing: 8) {
                Spacer(minLength: 8)
                Image(systemName: "bookmark")
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(.tertiary)
                Text("No bookmarks")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                HStack(spacing: 4) {
                    Text("Press").font(.system(size: 10)).foregroundStyle(.tertiary)
                    keyCap("⌘"); keyCap("D")
                    Text("at a spot in any file").font(.system(size: 10)).foregroundStyle(.tertiary)
                }
                Spacer(minLength: 8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            bookmarksList
        }
    }

    private var bookmarksList: some View {
        // ScrollView + LazyVStack instead of List because SwiftUI List on macOS
        // doesn't fire .onMove from a plain mouse drag without an explicit drag
        // handle in the row. We use .draggable/.dropDestination (macOS 13+)
        // rather than .onDrag/.onDrop because the latter combo is broken on
        // macOS 14.x — drags from a Button don't fire reliably.
        ScrollView {
            LazyVStack(spacing: 1) {
                if let p = placeholder {
                    placeholderRow(p)
                        .padding(.bottom, 2)
                    Divider()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                }

                ForEach(Array(bookmarks.bookmarks.enumerated()), id: \.element.id) { (idx, bookmark) in
                    bookmarkRow(bookmark)
                        .contextMenu {
                            Button("Go to Bookmark") { loadBookmark(bookmark) }
                                .disabled(!bookmark.fileExists || !wiki.contains(path: bookmark.path))
                            Button("Reveal in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: bookmark.path)])
                            }
                            .disabled(!bookmark.fileExists)
                            Divider()
                            Button("Move Up") { bookmarks.moveBookmarkUp(id: bookmark.id) }
                                .disabled(idx == 0)
                            Button("Move Down") { bookmarks.moveBookmarkDown(id: bookmark.id) }
                                .disabled(idx >= bookmarks.bookmarks.count - 1)
                            Button("Move to Top") { bookmarks.moveBookmarkToStart(id: bookmark.id) }
                                .disabled(idx == 0)
                            Button("Move to Bottom") { bookmarks.moveBookmarkToEnd(id: bookmark.id) }
                                .disabled(idx >= bookmarks.bookmarks.count - 1)
                            Divider()
                            Button(role: .destructive) {
                                bookmarks.remove(id: bookmark.id)
                            } label: {
                                Text("Remove Bookmark")
                            }
                        }
                        .draggable("mdv-bookmark:\(bookmark.id)") {
                            bookmarkRow(bookmark)
                                .frame(width: inspectorWidth - 12)
                        }
                        .dropDestination(for: String.self) { items, _ in
                            handleBookmarkDrop(items, targetID: bookmark.id)
                        } isTargeted: { hovering in
                            if hovering {
                                dropTargetBookmarkID = bookmark.id
                            } else if dropTargetBookmarkID == bookmark.id {
                                dropTargetBookmarkID = nil
                            }
                        }
                }
                Color.clear
                    .frame(height: 24)
                    .dropDestination(for: String.self) { items, _ in
                        handleBookmarkDrop(items, targetID: nil)
                    }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
        }
    }

    private func placeholderRow(_ p: PlaceholderAnchor) -> some View {
        let missing = !FileManager.default.fileExists(atPath: p.path)
        let isCurrent = placeholderIsCurrent
        let theme = themes.current
        return Button {
            jumpToPlaceholder()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "pin.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(
                        missing ? Color.orange :
                        (isCurrent ? theme.selectedText : theme.accent)
                    )
                    .frame(width: 16)
                VStack(alignment: .leading, spacing: 1) {
                    Text(p.title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(
                            isCurrent ? theme.selectedText :
                            (missing ? Color.secondary : Color.primary)
                        )
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(URL(fileURLWithPath: p.path).lastPathComponent)
                        .font(.system(size: 10))
                        .foregroundStyle(isCurrent ? theme.selectedText.opacity(0.8) : .secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 4)
                hotkeyBadge(0, onAccent: isCurrent)
            }
            .opacity(missing && !isCurrent ? 0.6 : 1.0)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(
                        isCurrent ? theme.accent : theme.accent.opacity(0.08)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(isCurrent ? Color.clear : theme.accent.opacity(0.25), lineWidth: 0.5)
            )
            .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(MDVButtonStyle())
        .help("Placeholder — ⌘0 to jump here, ⇧⌘0 to overwrite")
        .contextMenu {
            Button("Clear Placeholder") { placeholder = nil }
        }
    }

    private func bookmarkRow(_ bookmark: Bookmark) -> some View {
        let slot = bookmarks.slotIndex(for: bookmark.id)
        let missing = !bookmark.fileExists
        let outsideWiki = !wiki.contains(path: bookmark.path)
        let dropHover = dropTargetBookmarkID == bookmark.id
        let isCurrent = currentBookmarkID == bookmark.id
        let filename = URL(fileURLWithPath: bookmark.path).lastPathComponent
        let theme = themes.current

        return Button {
            loadBookmark(bookmark)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: (missing || outsideWiki) ? "exclamationmark.triangle.fill" : "bookmark.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(
                        (missing || outsideWiki) ? Color.orange :
                        (isCurrent ? theme.selectedText : theme.accent.opacity(0.7))
                    )
                    .frame(width: 16)
                VStack(alignment: .leading, spacing: 1) {
                    Text(bookmark.title.isEmpty ? "(unnamed)" : bookmark.title)
                        .font(.system(size: 13))
                        .foregroundStyle(
                            isCurrent ? theme.selectedText :
                            ((missing || outsideWiki) ? Color.secondary : Color.primary)
                        )
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(filename)
                        .font(.system(size: 10))
                        .foregroundStyle(isCurrent ? theme.selectedText.opacity(0.8) : .secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 4)
                if let n = slot {
                    hotkeyBadge(n, onAccent: isCurrent)
                }
            }
            .opacity((missing || outsideWiki) && !isCurrent ? 0.6 : 1.0)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(
                        isCurrent ? theme.accent :
                        (dropHover ? theme.accent.opacity(0.18) : Color.clear)
                    )
            )
            .overlay(alignment: .top) {
                if dropHover {
                    Rectangle()
                        .fill(theme.accent)
                        .frame(height: 2)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(MDVButtonStyle())
        .disabled(missing || outsideWiki)
    }

    private func hotkeyBadge(_ n: Int, onAccent: Bool) -> some View {
        let theme = themes.current
        return HStack(spacing: 0) {
            Text("⌘")
                .font(.system(size: 9, weight: .bold, design: .rounded))
            Text("\(n)")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .monospacedDigit()
        }
        .foregroundStyle(onAccent ? theme.accent : theme.selectedText)
        .padding(.horizontal, 5)
        .padding(.vertical, 1)
        .background(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(onAccent ? theme.selectedText : theme.accent.opacity(0.85))
        )
    }

    private func tocRow(_ heading: TOCHeading) -> some View {
        let isCurrent = tocSelectedBlock == heading.blockIndex
        let leadingIndent: CGFloat = CGFloat(heading.level - 1) * 14
        let theme = themes.current
        let foreground: Color = {
            if isCurrent { return theme.selectedText }
            return heading.level == 1 ? theme.text : theme.secondaryText
        }()

        return Button {
            // Treat a TOC click like a same-doc fragment click: push a
            // snapshot of where we were so ⌘H can scroll back.
            pushSameDocSnapshot()
            navigateFromTOC(to: heading.blockIndex)
        } label: {
            HStack(spacing: 0) {
                Spacer().frame(width: leadingIndent)
                Text(heading.text)
                    .font(.system(size: 12, weight: heading.level == 1 ? .semibold : .regular))
                    .foregroundStyle(foreground)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(isCurrent ? theme.accent : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(MDVButtonStyle())
    }

    /// Returns the heading that owns the visible block. WebKit reports every
    /// Markdown block—not only headings—so comparing its raw index directly
    /// with a TOC row leaves the inspector with no selection whenever a
    /// paragraph is nearest the top edge.
    private func tocHeadingBlock(forVisibleBlock blockIndex: Int) -> Int? {
        tocHeadings.last(where: { $0.blockIndex <= blockIndex })?.blockIndex
    }

    private func requestTOCReveal(forAnchor blockIndex: Int) {
        guard let path = selectedEntry?.path,
              let heading = tocHeadingBlock(forVisibleBlock: blockIndex) else {
            tocRevealRequest = nil
            return
        }
        closeTocSearch()
        tocRevealRequest = (UUID(), path, heading)
    }

    private func revealRequestedTOCHeading(using proxy: ScrollViewProxy) {
        guard let request = tocRevealRequest else { return }
        // Let a newly loaded document or cleared heading filter lay out first.
        DispatchQueue.main.async {
            guard tocRevealRequest?.id == request.id,
                  selectedEntry?.path == request.path,
                  filteredTocHeadings.contains(where: { $0.blockIndex == request.heading }) else { return }
            proxy.scrollTo(request.heading, anchor: .center)
            tocRevealRequest = nil
        }
    }

    private func navigateFromTOC(to blockIndex: Int) {
        tocSelectionUnlockWork?.cancel()
        tocSelectionLock = blockIndex
        tocSelectedBlock = blockIndex
        tocScrollTrigger = blockIndex

        // `scrollIntoView(... behavior: "smooth")` emits several intermediate
        // IntersectionObserver updates. Keep the clicked row pinned until that
        // animation has settled; subsequent manual scrolling resumes ordinary
        // nearest-heading tracking.
        let work = DispatchWorkItem {
            guard tocSelectionLock == blockIndex else { return }
            tocSelectionLock = nil
            tocSelectionUnlockWork = nil
        }
        tocSelectionUnlockWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    /// Cycles through level-1 headings, matching the unindented top-level
    /// rows in the TOC. Use the pinned smooth-scroll target when present so
    /// rapid key repeats advance immediately instead of selecting the same
    /// heading until WebKit reports its new top-visible block.
    private func navigateTopLevelSection(by direction: Int) {
        let sections = tocHeadings.filter { $0.level == 1 }
        guard !sections.isEmpty, direction != 0 else { return }

        let referenceBlock = tocSelectionLock ?? topVisibleBlock
        let currentIndex = sections.lastIndex { $0.blockIndex <= referenceBlock }
        let targetIndex: Int
        if let currentIndex {
            targetIndex = (currentIndex + (direction > 0 ? 1 : -1) + sections.count) % sections.count
        } else {
            targetIndex = direction > 0 ? 0 : sections.count - 1
        }

        pushSameDocSnapshot()
        navigateFromTOC(to: sections[targetIndex].blockIndex)
    }

    // MARK: - Find Bar

    private var findBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            FindField(
                text: $query,
                placeholder: "Find",
                requestFocus: $findFieldRequestFocus,
                onSubmit: { nextMatch() },
                onEscape: { focusArticleAndDismissFindInputs() }
            )
            .frame(minWidth: 120)
            if !query.isEmpty {
                Text(matches.isEmpty ? "No matches" : "\(currentMatchIndex + 1) of \(matches.count)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Divider().frame(height: 16)
            Button(action: previousMatch) {
                Image(systemName: "chevron.up")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(MDVButtonStyle())
            .disabled(matches.isEmpty)
            .keyboardShortcut("g", modifiers: [.command, .shift])
            .help("Previous match (⇧⌘G)")
            Button(action: nextMatch) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(MDVButtonStyle())
            .disabled(matches.isEmpty)
            .keyboardShortcut("g", modifiers: .command)
            .help("Next match (⌘G)")
            Button(action: closeFind) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(MDVButtonStyle())
            .help("Close (esc)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(.regularMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.primary.opacity(0.12), lineWidth: 0.5)
        )
        .shadow(color: Color.black.opacity(0.18), radius: 10, x: 0, y: 4)
        .frame(maxWidth: 380)
        .onChange(of: query) { _ in
            recomputeMatches()
        }
    }

    /// Whether to apply SmartyPants-style typography on the next render.
    /// Honors both the user's preference and the active theme's opt-out
    /// (Phosphor and Standard Erin Light/Dark force this off).
    private var smartTypographyEnabled: Bool {
        userSmartTypography && themes.current.smartTypographyAllowed
    }

    /// Directory the currently-loaded markdown file lives in. Relative
    /// image URLs in `![alt](path)` are resolved against this so an
    /// adjacent `diagram.png` works the same as it does in any other
    /// markdown viewer / GitHub render.
    private var currentDocumentDirectory: URL? {
        guard let path = selectedEntry?.path else { return nil }
        return URL(fileURLWithPath: path).deletingLastPathComponent()
    }

    /// Intercepts link clicks. md-to-md (and `.markdown` / `.mdown`)
    /// navigates inside the viewer; everything else (https, mailto,
    /// data, file:// to non-markdown) falls through to the system
    /// handler so it lands in the user's default browser / app.
    private func handleLinkClick(_ url: URL) -> OpenURLAction.Result {
        let fragment = url.fragment

        // Same-document fragment (#section). Resolve to a heading and
        // scroll there. Push a snapshot of where we were so ⌘H can jump
        // back to it — selectedEntry doesn't change on a same-doc
        // fragment click, so the centralized onChange-based push won't
        // fire here.
        if url.scheme == nil, let frag = fragment, !frag.isEmpty,
           url.path.isEmpty {
            pushSameDocSnapshot()
            scrollToFragment(frag)
            return .handled
        }

        guard let resolved = resolveLocalLink(url) else {
            return .systemAction
        }

        // Local markdown should always be handled by mdv. If it is missing or
        // points outside the active wiki, keep the user in context and show an
        // in-app notice instead of handing the broken path to LaunchServices.
        if isMarkdownFile(resolved) {
            guard wiki.contains(path: resolved.path) else {
                showBrokenMarkdownLink(
                    clicked: url,
                    resolved: resolved,
                    reason: "That Markdown file is outside the current knowledge base."
                )
                return .handled
            }
            guard FileManager.default.fileExists(atPath: resolved.path) else {
                showBrokenMarkdownLink(
                    clicked: url,
                    resolved: resolved,
                    reason: "No Markdown file exists at that path."
                )
                return .handled
            }
            guard let doc = resolveWikiDocumentForLink(resolved) else {
                showBrokenMarkdownLink(
                    clicked: url,
                    resolved: resolved,
                    reason: "The file exists, but it is not in the current wiki index."
                )
                return .handled
            }
            // The back/forward stacks are managed centrally by the
            // `.onChange(of: selectedEntry)` handler in `body`, so a
            // link click that ends up calling `loadFile` will be pushed
            // there. Same-path "fragment only" clicks don't push because
            // the path comparison short-circuits.
            // Cross-document fragment: stash, scroll once the new
            // doc's blocks are computed. Same-document fragment falls
            // out as an immediate scroll because rawMarkdown won't
            // change.
            if let frag = fragment, !frag.isEmpty {
                if selectedEntry?.path == doc.path {
                    scrollToFragment(frag)
                } else {
                    pendingFragment = frag
                }
            }
            selectDocument(path: doc.path)
            return .handled
        }

        // Local non-markdown file → system handler (Preview, etc.).
        // Only if the file exists; otherwise fall through and let the
        // system put up its own "couldn't be opened" dialog with the
        // ORIGINAL URL so the user sees what they actually clicked.
        if resolved.isFileURL, FileManager.default.fileExists(atPath: resolved.path) {
            return .systemAction(resolved)
        }

        // Anything else (http, mailto, custom schemes, broken refs).
        return .systemAction
    }

    private func resolveLocalLink(_ url: URL) -> URL? {
        guard url.scheme == nil || url.scheme == "file" else { return nil }
        let rawPath = (url.path.removingPercentEncoding ?? url.path)
        guard !rawPath.isEmpty else { return nil }

        if rawPath.hasPrefix("/") {
            let absolute = URL(fileURLWithPath: rawPath).standardizedFileURL
            if FileManager.default.fileExists(atPath: absolute.path) || wiki.contains(path: absolute.path) {
                return absolute
            }
            if let root = wiki.rootURL {
                return root
                    .appendingPathComponent(String(rawPath.dropFirst()))
                    .standardizedFileURL
            }
            return absolute
        }

        let base = currentDocumentDirectory ?? wiki.rootURL
        guard let base else {
            return URL(fileURLWithPath: rawPath).standardizedFileURL
        }
        let joined = (base.path as NSString).appendingPathComponent(rawPath)
        return URL(fileURLWithPath: (joined as NSString).standardizingPath)
            .standardizedFileURL
    }

    private func resolveWikiDocumentForLink(_ url: URL) -> WikiDocument? {
        if let doc = wiki.document(path: url.path) { return doc }
        guard wiki.refresh() else { return nil }
        indexWikiDocuments()
        return wiki.document(path: url.path)
    }

    private func showBrokenMarkdownLink(clicked: URL, resolved: URL, reason: String) {
        let clickedText = clicked.relativeString.removingPercentEncoding ?? clicked.relativeString
        let display = clickedText.isEmpty ? resolved.lastPathComponent : clickedText
        showLinkNotice(
            title: "Markdown page not found",
            detail: "\(display) — \(reason)"
        )
    }

    private func handleWebLinkClick(_ url: URL) {
        _ = handleLinkClick(url)

        if let scheme = url.scheme, scheme != "file" {
            NSWorkspace.shared.open(url)
            return
        }

        guard !(url.scheme == nil && url.path.isEmpty && url.fragment != nil) else { return }
        guard let resolved = resolveLocalLink(url) else { return }

        if !isMarkdownFile(resolved),
           FileManager.default.fileExists(atPath: resolved.path) {
            NSWorkspace.shared.open(resolved)
        }
    }

    private func handleWebImageClick(_ url: URL, title: String) {
        guard url.scheme == MDVFileSchemeHandler.scheme else { return }
        let path = url.path.removingPercentEncoding ?? url.path
        let fileURL = URL(fileURLWithPath: path)
        guard let image = NSImage(contentsOf: fileURL) else { return }
        openImagePreview(
            image: image,
            title: title.isEmpty ? fileURL.lastPathComponent : title,
            sourceURL: fileURL
        )
    }

    private func goBack() {
        if isViewingHelp, let helpReturnSnapshot {
            restoreFromHelp(helpReturnSnapshot)
            return
        }
        guard let prev = backStack.popLast() else { return }
        if let current = selectedEntry {
            forwardStack.append(NavSnapshot(entry: current, topBlockIndex: topVisibleBlock))
        }
        applySnapshot(prev)
    }

    private func goForward() {
        guard let next = forwardStack.popLast() else { return }
        if let current = selectedEntry {
            backStack.append(NavSnapshot(entry: current, topBlockIndex: topVisibleBlock))
        }
        applySnapshot(next)
    }

    private var canNavigateBack: Bool {
        !backStack.isEmpty || (isViewingHelp && helpReturnSnapshot != nil)
    }

    private var canNavigateForward: Bool {
        !forwardStack.isEmpty
    }

    private var isViewingHelp: Bool {
        guard let path = selectedEntry?.path else { return false }
        return HelpManager.isHelpURL(URL(fileURLWithPath: path))
    }

    private func beginPDFExport() {
        guard let entry = selectedEntry,
              !isViewingHelp,
              !rawMarkdown.isEmpty,
              !isExportingPDF else {
            NSSound.beep()
            return
        }

        let sourceURL = URL(fileURLWithPath: entry.path)
        let panel = NSSavePanel()
        panel.title = "Export Page as PDF"
        panel.message = "Save the complete rendered page as a single PDF page."
        panel.prompt = "Export"
        panel.allowedContentTypes = [.pdf]
        panel.allowsOtherFileTypes = false
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.directoryURL = sourceURL.deletingLastPathComponent()
        panel.nameFieldStringValue = sourceURL.deletingPathExtension().lastPathComponent + ".pdf"

        guard panel.runModal() == .OK, var destination = panel.url else { return }
        if destination.pathExtension.isEmpty {
            destination.appendPathExtension("pdf")
        }

        nextPDFExportRequestID += 1
        let request = MarkdownPDFExportRequest(
            id: nextPDFExportRequestID,
            documentPath: entry.path
        )
        pdfExportDestination = destination.standardizedFileURL
        isExportingPDF = true
        pdfExportRequest = request
    }

    private func finishPDFExport(requestID: Int, result: Result<Data, Error>) {
        guard pdfExportRequest?.id == requestID else { return }
        defer {
            pdfExportRequest = nil
            pdfExportDestination = nil
            isExportingPDF = false
        }

        switch result {
        case .success(let data):
            guard let destination = pdfExportDestination else {
                showPDFExportError("The export destination is no longer available.")
                return
            }
            do {
                try data.write(to: destination, options: .atomic)
            } catch {
                showPDFExportError(error.localizedDescription)
            }
        case .failure(let error):
            showPDFExportError(error.localizedDescription)
        }
    }

    private func showPDFExportError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Couldn't export the PDF"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private func restoreFromHelp(_ snapshot: HelpReturnSnapshot) {
        helpReturnSnapshot = nil
        loadDirectory(snapshot.root, preferredPath: snapshot.selectedPath)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            pendingAnchorBlock = snapshot.topBlockIndex
        }
    }

    /// Push a snapshot of the current view onto `backStack` for a
    /// within-document jump (TOC click, same-doc fragment link). Clears
    /// the forward stack — a fresh jump branches the history. No-op when
    /// nothing is loaded yet.
    private func pushSameDocSnapshot() {
        guard let current = selectedEntry else { return }
        backStack.append(NavSnapshot(entry: current, topBlockIndex: topVisibleBlock))
        forwardStack.removeAll()
    }

    /// Restore a stack frame: switch the file (suppressing the centralized
    /// back-stack push so the walk doesn't push itself back on) and scroll
    /// to the captured block. Same-doc snapshots skip the file switch and
    /// just scroll.
    private func applySnapshot(_ snap: NavSnapshot) {
        if snap.entry.path == selectedEntry?.path {
            tocScrollTrigger = snap.topBlockIndex
        } else {
            suppressBackStackPush = true
            selectedEntry = snap.entry
            // The new doc's blocks aren't laid out synchronously;
            // pendingAnchorBlock is consumed by the ScrollViewReader
            // once the layout settles (~50ms — see its onChange handler).
            pendingAnchorBlock = snap.topBlockIndex
        }
    }

    /// Scrolls the markdown viewport to the heading whose GitHub-flavored
    /// slug matches `fragment`. No-op if there's no match (link is stale
    /// or pointed at something the parser didn't classify as a heading).
    private func scrollToFragment(_ fragment: String) {
        let target = headingSlug(fragment)
        guard let heading = tocHeadings.first(where: { headingSlug($0.text) == target }) else {
            return
        }
        tocScrollTrigger = heading.blockIndex
    }

    /// GitHub-style heading slug: lowercase, drop everything that isn't a
    /// letter, digit, hyphen, or underscore, and collapse runs of
    /// whitespace into single hyphens. Idempotent for already-slug input
    /// so it can be applied to both the URL fragment and the heading
    /// text without thinking about which is which.
    private func headingSlug(_ s: String) -> String {
        var out = ""
        var lastWasHyphen = false
        for ch in s.lowercased() {
            if ch.isLetter || ch.isNumber {
                out.append(ch)
                lastWasHyphen = false
            } else if ch == "-" || ch == "_" {
                if !out.isEmpty {
                    out.append(ch)
                    lastWasHyphen = (ch == "-")
                }
            } else if ch.isWhitespace {
                if !out.isEmpty && !lastWasHyphen {
                    out.append("-")
                    lastWasHyphen = true
                }
            }
        }
        while out.last == "-" || out.last == "_" { out.removeLast() }
        return out
    }

    private func recomputeMatches() {
        guard !query.isEmpty else {
            matches = []
            currentMatchIndex = 0
            return
        }
        var found: [SearchMatch] = []
        for (i, block) in blocks.enumerated() {
            var searchRange = block.startIndex..<block.endIndex
            while let r = block.range(of: query, options: .caseInsensitive, range: searchRange) {
                found.append(SearchMatch(blockIndex: i))
                searchRange = r.upperBound..<block.endIndex
            }
        }
        matches = found
        currentMatchIndex = 0
    }

    private func openFind() {
        withAnimation(.easeOut(duration: 0.2)) {
            isSearching = true
        }
        DispatchQueue.main.async {
            findFieldRequestFocus = true
        }
    }

    private func closeFind() {
        withAnimation(.easeOut(duration: 0.2)) {
            isSearching = false
        }
        query = ""
        matches = []
        currentMatchIndex = 0
    }

    /// Escape returns keyboard control to the rendered article from any of
    /// the app's search surfaces. Incrementing the request lets the WebKit
    /// representable perform first-responder work after SwiftUI removes the
    /// transient fields from the hierarchy.
    private func focusArticleAndDismissFindInputs() {
        if isSearching {
            closeFind()
        }
        if globalSearchVisible || !globalQuery.isEmpty {
            closeSidebarSearch()
        } else {
            globalSearchFocused = false
        }
        if tocSearchVisible || !tocSearchQuery.isEmpty {
            closeTocSearch()
        } else {
            tocSearchFocused = false
        }
        paneTracker.lastFocusedPane = .viewer
        articleFocusRequest &+= 1
    }

    private func handleEscapeShortcut() {
        if imagePreview != nil {
            imagePreview = nil
        } else if linkNotice != nil {
            linkNotice = nil
        } else if themeEditorVisible {
            requestThemeAction(.closeEditor)
        } else {
            focusArticleAndDismissFindInputs()
        }
    }

    private func nextMatch() {
        guard !matches.isEmpty else { return }
        currentMatchIndex = (currentMatchIndex + 1) % matches.count
    }

    private func previousMatch() {
        guard !matches.isEmpty else { return }
        currentMatchIndex = (currentMatchIndex - 1 + matches.count) % matches.count
    }

    private var emptyState: some View {
        VStack(spacing: 18) {
            Image(systemName: "doc.text")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(.tertiary)
            VStack(spacing: 6) {
                Text(wiki.rootURL == nil ? "No wiki open" : "No document selected")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    Text("Open a folder, drag one in, or press")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                    keyCap("⌘")
                    keyCap("O")
                }
            }
            Button(action: openFileDialog) {
                Text("Open Folder...")
                    .frame(minWidth: 100)
            }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            .modifier(ControlHover())
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func keyCap(_ s: String) -> some View {
        Text(s)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(.secondary)
            .frame(minWidth: 16)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.primary.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(Color.primary.opacity(0.12), lineWidth: 0.5)
            )
    }

    // MARK: - Actions

    private func createMarkdownFile() {
        guard let rootURL = wiki.rootURL, !isViewingHelp else {
            NSSound.beep()
            return
        }

        let panel = NSSavePanel()
        panel.title = "New Markdown File"
        panel.message = "Choose where to add the new page within the current wiki."
        panel.prompt = "Create"
        panel.allowedContentTypes = ["md", "markdown", "mdown", "mkd"].compactMap {
            UTType(filenameExtension: $0)
        }
        panel.allowsOtherFileTypes = false
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.nameFieldStringValue = "Untitled.md"
        panel.directoryURL = selectedEntry.map {
            URL(fileURLWithPath: $0.path).deletingLastPathComponent()
        } ?? rootURL

        guard panel.runModal() == .OK, var fileURL = panel.url else { return }
        if fileURL.pathExtension.isEmpty {
            fileURL.appendPathExtension("md")
        }
        fileURL = fileURL.standardizedFileURL

        guard wiki.contains(path: fileURL.path) else {
            showCreateMarkdownError(
                title: "Choose a location inside the current wiki",
                message: "The new Markdown file must be saved under:\n\(rootURL.path)"
            )
            DispatchQueue.main.async { createMarkdownFile() }
            return
        }

        guard isMarkdownFile(fileURL) else {
            showCreateMarkdownError(
                title: "Use a Markdown filename",
                message: "The filename must end in .md, .markdown, .mdown, or .mkd."
            )
            DispatchQueue.main.async { createMarkdownFile() }
            return
        }

        do {
            try Data().write(to: fileURL, options: .atomic)
        } catch {
            showCreateMarkdownError(
                title: "Couldn't create the Markdown file",
                message: error.localizedDescription
            )
            return
        }

        refreshWiki(selecting: fileURL.path)
        openFileInEditor(fileURL)
    }

    private func showCreateMarkdownError(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private func openFileDialog() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowedContentTypes = [.folder]
        panel.message = "Choose a folder of Markdown files"
        panel.prompt = "Open"

        guard panel.runModal() == .OK, let url = panel.url else { return }
        loadFile(url)
    }

    private func openFileDialogInNewWindow() {
        openFileDialog()
    }

    private func openURLInCurrentWindow(_ url: URL) {
        if HelpManager.isHelpURL(url) {
            openHelpDocument(url)
        } else {
            loadFile(url)
        }
    }

    private func openHelpDocument(_ url: URL) {
        if let root = wiki.rootURL,
           !isViewingHelp {
            helpReturnSnapshot = HelpReturnSnapshot(
                root: root,
                selectedPath: selectedEntry?.path,
                topBlockIndex: topVisibleBlock
            )
        }
        loadFile(url)
    }

    private func spawnNewWindow(with url: URL) {
        let view = ContentView(initialURL: url)
            .environmentObject(wiki)
            .environmentObject(bookmarks)
            .environmentObject(themes)
            .frame(minWidth: 760, minHeight: 520)
        let hosting = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.toolbarStyle = .unified
        window.titleVisibility = .visible
        window.setContentSize(NSSize(width: 1080, height: 720))
        window.title = url.lastPathComponent
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    private func loadFile(_ url: URL) {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return }
        if isDir.boolValue {
            loadDirectory(url)
            return
        }
        guard isMarkdownFile(url), FileManager.default.isReadableFile(atPath: url.path) else { return }
        loadDirectory(url.deletingLastPathComponent(), preferredPath: url.standardizedFileURL.path)
    }

    private func loadDirectory(_ url: URL, preferredPath: String? = nil) {
        persistCurrentScrollPosition()
        guard wiki.openDirectory(url) else {
            showUnableToOpen(url.path)
            return
        }
        bookmarks.scope(to: wiki.rootURL)
        backStack.removeAll()
        forwardStack.removeAll()
        previousSelectedEntry = nil
        selectPreferredWikiDocument(preferredPath: preferredPath)
        indexWikiDocuments()
    }

    private func refreshWiki() {
        refreshWiki(selecting: selectedEntry?.path)
    }

    private func refreshWiki(selecting preferredPath: String?) {
        persistCurrentScrollPosition()
        guard wiki.refresh() else {
            if let root = wiki.rootURL?.path {
                showUnableToOpen(root)
            }
            wiki.clearRoot()
            bookmarks.scope(to: nil)
            selectedEntry = nil
            rawMarkdown = ""
            fileWatcher.cancel()
            indexWikiDocuments()
            return
        }
        backStack.removeAll()
        forwardStack.removeAll()
        previousSelectedEntry = nil
        bookmarks.scope(to: wiki.rootURL)
        selectPreferredWikiDocument(preferredPath: preferredPath)
        indexWikiDocuments()
        if !globalQuery.isEmpty { runGlobalSearch() }
    }

    private func selectPreferredWikiDocument(preferredPath: String? = nil) {
        if let doc = wiki.preferredDocument(preferredPath: preferredPath) {
            selectedEntry = doc
            wiki.saveSelectedPath(doc.path)
            loadCurrentEntry()
            lastLoadedEntry = doc
        } else {
            selectedEntry = nil
            wiki.saveSelectedPath(nil)
            rawMarkdown = ""
            fileWatcher.cancel()
        }
    }

    private func selectDocument(path: String) {
        guard let doc = wiki.document(path: path) else {
            NSSound.beep()
            return
        }
        selectedEntry = doc
        wiki.saveSelectedPath(doc.path)
    }

    private func indexWikiDocuments() {
        let paths = wiki.documents.map { $0.path }
        Database.shared.replaceSearchIndex(paths: paths) {
            if !globalQuery.isEmpty {
                runGlobalSearch()
            }
        }
    }

    private func showUnableToOpen(_ path: String) {
        let alert = NSAlert()
        alert.messageText = "Unable to open \(path)"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private func isMarkdownFile(_ url: URL) -> Bool {
        ["md", "markdown", "mdown", "mkd"].contains(url.pathExtension.lowercased())
    }

    private func persistCurrentScrollPosition() {
        if let entry = selectedEntry {
            persistScrollPosition(for: entry)
        }
    }

    // MARK: - Bookmarks

    private var hasAnyBookmarkForCurrentFile: Bool {
        guard let path = selectedEntry?.path else { return false }
        return bookmarks.hasAnyBookmark(forPath: path)
    }

    /// Index of the topmost block currently visible in the markdown viewport.
    /// Falls back to 0 if nothing has reported visible yet.
    private var topVisibleBlock: Int {
        visibleBlocks.min() ?? 0
    }

    /// Compute a human-readable title for a block: nearest preceding ATX heading
    /// if there is one within reach, else the block's own first 40 chars.
    private func bookmarkTitle(forBlockAt index: Int) -> String {
        let docBlocks = self.blocks
        guard !docBlocks.isEmpty else { return "(empty)" }
        let clamped = max(0, min(index, docBlocks.count - 1))
        // Walk backwards looking for a heading. Cap the search so we don't
        // mislabel a deep-in-the-doc bookmark with a very distant section header.
        let lookback = 40
        for i in stride(from: clamped, through: max(0, clamped - lookback), by: -1) {
            let block = docBlocks[i].trimmingCharacters(in: .whitespacesAndNewlines)
            if block.hasPrefix("```") { continue }
            let prefix: String?
            if block.hasPrefix("### ") { prefix = "### " }
            else if block.hasPrefix("## ") { prefix = "## " }
            else if block.hasPrefix("# ") { prefix = "# " }
            else { prefix = nil }
            if let pfx = prefix {
                let firstLine = block.components(separatedBy: "\n").first ?? block
                return stripInlineMarkdown(String(firstLine.dropFirst(pfx.count)))
            }
        }
        // No heading nearby; use the block's own first content line as a label.
        let block = docBlocks[clamped]
        let firstLine = block.components(separatedBy: "\n").first ?? block
        let cleaned = stripInlineMarkdown(firstLine).trimmingCharacters(in: .whitespaces)
        if cleaned.isEmpty { return "(line \(clamped + 1))" }
        return String(cleaned.prefix(60))
    }

    private func currentAnchorTitle() -> String {
        bookmarkTitle(forBlockAt: topVisibleBlock)
    }

    private func currentBlockFingerprint() -> String {
        let docBlocks = self.blocks
        let idx = max(0, min(topVisibleBlock, docBlocks.count - 1))
        guard idx < docBlocks.count else { return "" }
        return bookmarkFingerprint(forBlock: docBlocks[idx])
    }

    private func addBookmarkAtCurrentSpot() {
        guard let entry = selectedEntry else { return }
        // Prefer whatever block the user is currently pointing at. The hover
        // highlight is the "you'll bookmark here" indicator; if no block is
        // hovered (e.g. user pressed ⌘D from a non-mouse path), fall back to
        // the topmost-visible block.
        let block = hoveredBlock ?? topVisibleBlock
        let docBlocks = blocks
        let fp = (block < docBlocks.count) ? bookmarkFingerprint(forBlock: docBlocks[block]) : ""
        let added = bookmarks.add(
            path: entry.path,
            title: bookmarkTitle(forBlockAt: block),
            blockIndex: block,
            fingerprint: fp
        )
        // The bookmark you just added is the one you're "on."
        if let id = added?.id {
            currentBookmarkID = id
            placeholderIsCurrent = false
        }
        if bookmarks.bookmarks.count == 1 {
            withAnimation(.easeOut(duration: 0.22)) {
                bookmarksExpandedRaw = true
                if themeEditorVisible {
                    requestThemeAction(.showDocumentInspector)
                } else {
                    inspectorVisible = true
                }
            }
        }
    }

    /// Jump to a bookmark's anchor. If the file is already loaded, just scroll.
    /// Otherwise reload the file and scroll once it lands.
    private func loadBookmark(_ bookmark: Bookmark) {
        guard wiki.contains(path: bookmark.path) else {
            NSSound.beep()
            return
        }
        if !bookmark.fileExists {
            bookmarks.refreshFileExistence()
            guard FileManager.default.fileExists(atPath: bookmark.path) else {
                NSSound.beep()
                return
            }
        }
        currentBookmarkID = bookmark.id
        placeholderIsCurrent = false
        bookmarkNavInProgress = true
        jumpTo(
            path: bookmark.path,
            blockIndex: bookmark.blockIndex,
            fingerprint: bookmark.blockFingerprint
        )
    }

    private func openBookmarkSlot(_ n: Int) {
        guard let bookmark = bookmarks.bookmark(forSlot: n) else {
            NSSound.beep()
            return
        }
        loadBookmark(bookmark)
    }

    /// Parse a dropped "mdv-bookmark:<id>" payload and reorder. `targetID == nil`
    /// means the drop landed on the tail spacer below the last row.
    private func handleBookmarkDrop(_ items: [String], targetID: Int64?) -> Bool {
        defer { dropTargetBookmarkID = nil }
        guard let str = items.first else { return false }
        let parts = str.components(separatedBy: ":")
        guard parts.count == 2, parts[0] == "mdv-bookmark", let id = Int64(parts[1]) else { return false }
        if let targetID = targetID,
           let dest = bookmarks.bookmarks.firstIndex(where: { $0.id == targetID }) {
            bookmarks.moveBookmark(id: id, toIndex: dest)
        } else {
            bookmarks.moveBookmarkToEnd(id: id)
        }
        return true
    }

    /// Common path for navigating to (path, anchor) — used by saved bookmarks
    /// and by the ⌘0 placeholder. If `path` matches the currently-loaded file
    /// we skip the reload and just scroll.
    private func jumpTo(path: String, blockIndex: Int, fingerprint: String) {
        guard wiki.contains(path: path),
              let document = wiki.document(path: path),
              FileManager.default.isReadableFile(atPath: document.path) else {
            bookmarkNavInProgress = false
            NSSound.beep()
            return
        }
        closeSidebarSearch()
        sidebarRevealRequest &+= 1
        if selectedEntry?.path == document.path {
            // No selection change will arrive to clear the navigation flag.
            bookmarkNavInProgress = false
            // Same file; resolve the anchor against the current document and scroll.
            let resolved = resolveBookmarkAnchor(
                blocks: blocks,
                storedIndex: blockIndex,
                fingerprint: fingerprint
            )
            pendingAnchorBlock = resolved
            requestTOCReveal(forAnchor: resolved)
        } else {
            // Select within the active wiki. loadFile opens a new wiki rooted
            // at the file's parent, dropping sibling folders and navigation history.
            // The selection handler loads the document and resolves this anchor.
            pendingPostLoadAnchor = (blockIndex, fingerprint)
            selectDocument(path: document.path)
        }
    }

    /// ⇧⌘0: capture current spot as the placeholder. Overwrites any prior value.
    private func setPlaceholder() {
        guard let entry = selectedEntry else { return }
        let block = hoveredBlock ?? topVisibleBlock
        let docBlocks = blocks
        let fp = (block < docBlocks.count) ? bookmarkFingerprint(forBlock: docBlocks[block]) : ""
        placeholder = PlaceholderAnchor(
            path: entry.path,
            title: bookmarkTitle(forBlockAt: block),
            blockIndex: block,
            blockFingerprint: fp
        )
        placeholderIsCurrent = true
        currentBookmarkID = nil
        // Make sure the user actually sees the row that just appeared.
        withAnimation(.easeOut(duration: 0.22)) {
            bookmarksExpandedRaw = true
            if themeEditorVisible {
                requestThemeAction(.showDocumentInspector)
            } else {
                inspectorVisible = true
            }
        }
    }

    /// ⌘0: jump to the placeholder if one is set; beep otherwise.
    private func jumpToPlaceholder() {
        guard let p = placeholder else {
            NSSound.beep()
            return
        }
        placeholderIsCurrent = true
        currentBookmarkID = nil
        bookmarkNavInProgress = true
        jumpTo(path: p.path, blockIndex: p.blockIndex, fingerprint: p.blockFingerprint)
    }

    private func loadCurrentEntry() {
        guard let entry = selectedEntry else {
            rawMarkdown = ""
            fileWatcher.cancel()
            return
        }
        let url = URL(fileURLWithPath: entry.path)
        // Mark the upcoming `rawMarkdown` change as a fresh load so the
        // rawMarkdown onChange handler will restore the saved scroll
        // anchor for this file (if any). FileWatcher takes a different
        // path that doesn't set this flag — its reloads should leave
        // the viewport where it is.
        pendingScrollRestore = true
        if let content = try? String(contentsOf: url, encoding: .utf8) {
            rawMarkdown = content
        } else {
            rawMarkdown = ""
        }
        // Re-arm the watcher for the (possibly new) selected file so an
        // external editor saving the file pushes the changes back into
        // the viewer without the user having to reopen.
        let watchedPath = entry.path
        fileWatcher.watch(path: watchedPath) {
            // Still on the same entry? Re-read from disk.
            guard let current = self.selectedEntry, current.path == watchedPath else { return }
            let fresh = (try? String(contentsOfFile: watchedPath, encoding: .utf8)) ?? ""
            if fresh != self.rawMarkdown {
                self.rawMarkdown = fresh
            }
        }
    }

    /// Persist the current scroll anchor for `entry`. Reads
    /// `topVisibleBlock` (== `visibleBlocks.min()`). `visibleBlocks` is
    /// safe to read here: it's only wiped by the `.onChange(of: rawMarkdown)`
    /// handler, which fires on the *next* runloop tick after
    /// `loadCurrentEntry` mutates `rawMarkdown`, well after we've
    /// already saved.
    ///
    /// Caller must invoke this BEFORE any code path that mutates `rawMarkdown`
    /// for a different file — otherwise `blocks` will already reflect the
    /// new file and the fingerprint will be wrong.
    private func persistScrollPosition(for entry: WikiDocument) {
        let docBlocks = blocks
        let idx = topVisibleBlock
        let fp = (idx >= 0 && idx < docBlocks.count)
            ? bookmarkFingerprint(forBlock: docBlocks[idx])
            : ""
        // Stamp the file's current mtime alongside the anchor — on restore we
        // compare to the file's mtime at load time and invalidate the anchor
        // if the file has changed under us. The fingerprint already gives us
        // resilience to *small* edits, but a wholesale rewrite could leave the
        // user dropped into nonsense.
        let mtime = (try? FileManager.default.attributesOfItem(atPath: entry.path)[.modificationDate] as? Date)??.timeIntervalSince1970 ?? 0
        Database.shared.saveScrollPosition(
            path: entry.path,
            blockIndex: idx,
            fingerprint: fp,
            fileMtime: mtime
        )
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        provider.loadItem(forTypeIdentifier: "public.file-url", options: nil) { item, _ in
            guard let data = item as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
            var isDir: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
            guard exists && (isDir.boolValue || isMarkdownFile(url)) else { return }
            DispatchQueue.main.async {
                loadFile(url)
            }
        }
        return true
    }
}

/// Parsed markdown document: raw text plus its derived `blocks` and
/// `tocHeadings`, computed once at construction. `ContentView` holds one
/// of these as `@State` and exposes `rawMarkdown` as a thin accessor over
/// `document.raw`, so existing read/write sites are unchanged but each
/// scroll tick reads `blocks`/`tocHeadings` in O(1) instead of re-splitting
/// the whole raw string per visible row.
fileprivate struct ParsedDocument: Equatable {
    let raw: String
    let blocks: [String]
    let tocHeadings: [ContentView.TOCHeading]

    static let empty = ParsedDocument(raw: "", blocks: [], tocHeadings: [])

    private init(raw: String, blocks: [String], tocHeadings: [ContentView.TOCHeading]) {
        self.raw = raw
        self.blocks = blocks
        self.tocHeadings = tocHeadings
    }

    init(raw: String) {
        let blocks = Self.parseBlocks(raw)
        self.init(
            raw: raw,
            blocks: blocks,
            tocHeadings: Self.parseTOC(blocks: blocks)
        )
    }

    // `blocks` and `tocHeadings` are pure functions of `raw`, so equality
    // on `raw` alone is sufficient and avoids walking two arrays.
    static func == (lhs: ParsedDocument, rhs: ParsedDocument) -> Bool {
        lhs.raw == rhs.raw
    }

    private static func parseBlocks(_ raw: String) -> [String] {
        // Fence-aware split. A blank line ends a paragraph block normally,
        // but blank lines inside fenced code or display math are part of that
        // block and must not split it. The web renderer relies on these mdv
        // block boundaries for bookmarks, scroll restoration, and find jumps.
        var result: [String] = []
        var current: [String] = []
        var fenceMarker: String? = nil  // nil outside, otherwise closing marker
        let lines = raw.components(separatedBy: "\n")

        func flush() {
            let joined = current.joined(separator: "\n")
                .trimmingCharacters(in: .newlines)
            if !joined.isEmpty { result.append(joined) }
            current.removeAll(keepingCapacity: true)
        }

        for line in lines {
            let trimmedStart = line.drop(while: { $0 == " " })
            if let marker = fenceMarker {
                current.append(line)
                if trimmedStart.hasPrefix(marker) {
                    fenceMarker = nil
                }
                continue
            }
            if trimmedStart.hasPrefix("```") {
                if !current.isEmpty { flush() }
                current.append(line)
                fenceMarker = "```"
                continue
            }
            if trimmedStart.hasPrefix("~~~") {
                if !current.isEmpty { flush() }
                current.append(line)
                fenceMarker = "~~~"
                continue
            }
            if line.trimmingCharacters(in: .whitespaces) == "$$" {
                if !current.isEmpty { flush() }
                current.append(line)
                fenceMarker = "$$"
                continue
            }
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                flush()
            } else {
                current.append(line)
            }
        }
        flush()
        return result
    }

    private static func parseTOC(blocks: [String]) -> [ContentView.TOCHeading] {
        var result: [ContentView.TOCHeading] = []
        for (idx, block) in blocks.enumerated() {
            let trimmed = block.trimmingCharacters(in: .whitespacesAndNewlines)
            // Skip fenced code blocks even if they start with #
            if trimmed.hasPrefix("```") { continue }
            let level: Int
            let prefix: String
            if trimmed.hasPrefix("### ") {
                level = 3; prefix = "### "
            } else if trimmed.hasPrefix("## ") {
                level = 2; prefix = "## "
            } else if trimmed.hasPrefix("# ") {
                level = 1; prefix = "# "
            } else {
                continue
            }
            // Single-line headings only
            let firstLine = trimmed.components(separatedBy: "\n").first ?? trimmed
            let raw = String(firstLine.dropFirst(prefix.count))
            let text = stripInlineMarkdown(raw)
            result.append(ContentView.TOCHeading(level: level, text: text, blockIndex: idx))
        }
        return result
    }
}

fileprivate func stripInlineMarkdown(_ s: String) -> String {
    var out = s
    // Trailing #'s of ATX headings
    out = out.replacingOccurrences(of: #"\s+#+\s*$"#, with: "", options: .regularExpression)
    // Inline code / bold / italic markers
    out = out.replacingOccurrences(of: "**", with: "")
    out = out.replacingOccurrences(of: "__", with: "")
    out = out.replacingOccurrences(of: "`", with: "")
    // Bare * and _ around words (single-char emphasis)
    out = out.replacingOccurrences(of: #"(?<!\\)\*"#, with: "", options: .regularExpression)
    out = out.replacingOccurrences(of: #"(?<![A-Za-z0-9])_(?=[^_]+_)"#, with: "", options: .regularExpression)
    // Markdown links [text](url) → text
    out = out.replacingOccurrences(
        of: #"\[([^\]]+)\]\([^)]+\)"#,
        with: "$1",
        options: .regularExpression
    )
    return out.trimmingCharacters(in: .whitespaces)
}

/// Per-block text-selection gating. Prose blocks have `.enabled` so the
/// user can drag-copy phrases as normal. Heading blocks have `.disabled`
/// so the parent `.textSelection(.enabled)` doesn't intercept clicks —
/// otherwise the heading-single-click copy handler never fires. Lifted
/// to a standalone modifier because inlining the conditional inside the
/// `ForEach` blew the SwiftUI type-checker's expression-complexity
/// budget for the surrounding view.
private struct BlockTextSelection: ViewModifier {
    let isHeading: Bool
    func body(content: Content) -> some View {
        if isHeading {
            content.textSelection(.disabled)
        } else {
            content.textSelection(.enabled)
        }
    }
}

// MARK: - Find text field

struct GlobalSearchKeyHandler: NSViewRepresentable {
    let isActive: Bool
    let onEvent: (NSEvent) -> Bool

    func makeNSView(context: Context) -> NSView {
        context.coordinator.install()
        return NSView(frame: .zero)
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.isActive = isActive
        context.coordinator.onEvent = onEvent
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(isActive: isActive, onEvent: onEvent)
    }

    final class Coordinator {
        var isActive: Bool
        var onEvent: (NSEvent) -> Bool
        private var monitor: Any?

        init(isActive: Bool, onEvent: @escaping (NSEvent) -> Bool) {
            self.isActive = isActive
            self.onEvent = onEvent
        }

        func install() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.isActive else { return event }
                return self.onEvent(event) ? nil : event
            }
        }

        deinit {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
        }
    }
}

struct FindField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    @Binding var requestFocus: Bool
    let onSubmit: () -> Void
    let onEscape: () -> Void

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.isBordered = false
        field.drawsBackground = false
        field.placeholderString = placeholder
        field.font = .systemFont(ofSize: 13)
        field.focusRingType = .none
        field.delegate = context.coordinator
        field.stringValue = text
        return field
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {
        if nsView.stringValue != text {
            nsView.stringValue = text
        }
        context.coordinator.onSubmit = onSubmit
        context.coordinator.onEscape = onEscape
        if requestFocus {
            DispatchQueue.main.async {
                nsView.window?.makeFirstResponder(nsView)
                requestFocus = false
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, onSubmit: onSubmit, onEscape: onEscape)
    }

    class Coordinator: NSObject, NSTextFieldDelegate {
        @Binding var text: String
        var onSubmit: () -> Void
        var onEscape: () -> Void

        init(text: Binding<String>, onSubmit: @escaping () -> Void, onEscape: @escaping () -> Void) {
            self._text = text
            self.onSubmit = onSubmit
            self.onEscape = onEscape
        }

        func controlTextDidChange(_ obj: Notification) {
            if let field = obj.object as? NSTextField {
                text = field.stringValue
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                onEscape()
                return true
            }
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                onSubmit()
                return true
            }
            return false
        }
    }
}

// MARK: - Visual Effect (vibrancy)

private struct ToolbarIconChrome<Content: View>: View {
    let isActive: Bool
    let content: Content

    init(isActive: Bool = false, @ViewBuilder content: () -> Content) {
        self.isActive = isActive
        self.content = content()
    }

    var body: some View {
        content
            .foregroundStyle(Color.primary)
            .frame(width: 30, height: 30)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isActive ? Color.primary.opacity(0.12) : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

private struct ToolbarPickerRow: View {
    let title: String
    let subtitle: String?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .semibold))
                    .opacity(isSelected ? 1 : 0)
                    .frame(width: 16)

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 0)
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected ? Color.primary.opacity(0.08) : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(MDVButtonStyle())
    }
}

struct VisualEffectView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .followsWindowActiveState
        view.isEmphasized = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

// MARK: - Window accessor

/// Hands the host NSWindow back to a SwiftUI closure once it's attached,
/// and again on every `updateNSView`. Used to push theme-derived
/// background / appearance / titlebar settings down to the AppKit window
/// since SwiftUI's Scene-level styling can't reach those properties.
struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        // .window is nil at make-time; defer to the next runloop tick so
        // SwiftUI has hooked the view into the window hierarchy.
        DispatchQueue.main.async {
            if let window = view.window { onWindow(window) }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            if let window = nsView.window { onWindow(window) }
        }
    }
}

// MARK: - Cursor rect

private extension View {
    func cursor(_ cursor: NSCursor) -> some View {
        overlay(CursorRect(cursor: cursor).allowsHitTesting(false))
    }
}

private struct CursorRect: NSViewRepresentable {
    let cursor: NSCursor

    func makeNSView(context: Context) -> CursorRectView {
        CursorRectView(cursor: cursor)
    }

    func updateNSView(_ nsView: CursorRectView, context: Context) {
        nsView.cursor = cursor
    }
}

private final class CursorRectView: NSView {
    var cursor: NSCursor {
        didSet {
            window?.invalidateCursorRects(for: self)
        }
    }

    init(cursor: NSCursor) {
        self.cursor = cursor
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        self.cursor = .arrow
        super.init(coder: coder)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: cursor)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.invalidateCursorRects(for: self)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        window?.invalidateCursorRects(for: self)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

// MARK: - Notification handlers

/// Bundles every NotificationCenter publisher the main view subscribes to
/// into a single ViewModifier. Splitting these out of `body` keeps the
/// SwiftUI expression below the type-checker's complexity budget — the
/// modifier chain lives inside `body(content:)` instead of dangling off
/// the `HStack`.
private struct NotificationHandlers: ViewModifier {
    let createMarkdownFile: () -> Void
    let openFile: () -> Void
    let openFileInNewWindow: () -> Void
    let openURLInWindow: (URL) -> Void
    let findInDocument: () -> Void
    let searchHistory: () -> Void
    let toggleBookmark: () -> Void
    let openBookmarkSlot: (Int) -> Void
    let setPlaceholder: () -> Void
    let jumpToPlaceholder: () -> Void
    let chooseExternalEditor: () -> Void
    let openInExternalEditor: () -> Void
    let forgetExternalEditor: () -> Void
    let navigateBack: () -> Void
    let navigateForward: () -> Void
    let toggleSidebar: () -> Void

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .toggleSidebar)) { _ in toggleSidebar() }
            .onReceive(NotificationCenter.default.publisher(for: .createMarkdownFile)) { _ in createMarkdownFile() }
            .onReceive(NotificationCenter.default.publisher(for: .openFile)) { _ in openFile() }
            .onReceive(NotificationCenter.default.publisher(for: .openFileInNewWindow)) { _ in openFileInNewWindow() }
            .onReceive(NotificationCenter.default.publisher(for: .openURLInWindow)) { notif in
                if let url = notif.object as? URL { openURLInWindow(url) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .findInDocument)) { _ in findInDocument() }
            .onReceive(NotificationCenter.default.publisher(for: .searchHistory)) { _ in searchHistory() }
            .onReceive(NotificationCenter.default.publisher(for: .toggleBookmark)) { _ in toggleBookmark() }
            .onReceive(NotificationCenter.default.publisher(for: .openBookmarkSlot)) { notif in
                if let n = notif.object as? Int { openBookmarkSlot(n) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .setPlaceholder)) { _ in setPlaceholder() }
            .onReceive(NotificationCenter.default.publisher(for: .jumpToPlaceholder)) { _ in jumpToPlaceholder() }
            .onReceive(NotificationCenter.default.publisher(for: .chooseExternalEditor)) { _ in chooseExternalEditor() }
            .onReceive(NotificationCenter.default.publisher(for: .openInExternalEditor)) { _ in openInExternalEditor() }
            .onReceive(NotificationCenter.default.publisher(for: .forgetExternalEditor)) { _ in forgetExternalEditor() }
            .onReceive(NotificationCenter.default.publisher(for: .navigateBack)) { _ in navigateBack() }
            .onReceive(NotificationCenter.default.publisher(for: .navigateForward)) { _ in navigateForward() }
    }
}

// MARK: - File watcher

/// Watches a single file path on disk and runs a callback on the main
/// queue whenever it changes (write, atomic rename-replace, deletion,
/// attribute change). Built on FSEvents — a path-based API that watches
/// the parent directory and reports per-file events, so atomic-rename
/// saves (VSCode, BBEdit, Sublime, Vim with backup) are handled
/// naturally without re-opening file descriptors.
final class FileWatcher {
    private var stream: FSEventStreamRef?
    fileprivate var onChange: (() -> Void)?
    fileprivate var watchedPathResolved: String = ""

    deinit { cancel() }

    func watch(path: String, _ onChange: @escaping () -> Void) {
        cancel()
        // Resolve symlinks once up front so the FSEvents callback can
        // compare paths cheaply. macOS frequently rewrites `/tmp` →
        // `/private/tmp` and editors that save to a canonical path will
        // fire events with the rewritten form.
        let resolved = (path as NSString).resolvingSymlinksInPath
        self.watchedPathResolved = resolved
        self.onChange = onChange

        let dir = (resolved as NSString).deletingLastPathComponent
        guard !dir.isEmpty else { return }

        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        let flags = UInt32(
            kFSEventStreamCreateFlagFileEvents |
            kFSEventStreamCreateFlagNoDefer |
            kFSEventStreamCreateFlagUseCFTypes
        )
        let callback: FSEventStreamCallback = { _, info, _, paths, _, _ in
            guard let info = info else { return }
            let watcher = Unmanaged<FileWatcher>.fromOpaque(info).takeUnretainedValue()
            let array = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as NSArray
            let target = watcher.watchedPathResolved
            var matched = false
            for case let raw as String in array {
                if (raw as NSString).resolvingSymlinksInPath == target {
                    matched = true
                    break
                }
            }
            guard matched, let onChange = watcher.onChange else { return }
            DispatchQueue.main.async(execute: onChange)
        }

        guard let created = FSEventStreamCreate(
            nil,
            callback,
            &context,
            [dir] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.05,                // 50ms coalescing — fast enough to feel "immediate"
            flags
        ) else {
            return
        }
        FSEventStreamSetDispatchQueue(created, DispatchQueue.main)
        FSEventStreamStart(created)
        self.stream = created
    }

    func cancel() {
        if let s = stream {
            FSEventStreamStop(s)
            FSEventStreamInvalidate(s)
            FSEventStreamRelease(s)
            stream = nil
        }
        onChange = nil
        watchedPathResolved = ""
    }
}
