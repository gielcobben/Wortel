import AppKit
import SwiftUI

/// Files previewed in tabs rather than windows.
///
/// The same document and the same view as a preview window (PreviewDocument,
/// PreviewContent): a tab is a new place to show it, not a new kind of preview.
/// What a window gets from its titlebar (the mode control, the file's name) a
/// tab gets from a slim header of its own, and a tab can still become a window.
///
/// One tab per file: opening a file that's already in a tab brings that tab
/// forward, wherever it is. The one tab that changes its file is the preview
/// tab (`WorkspaceTabs.peek`), drawn with an italic title so it says so: a
/// file looked at from Changes or Files while a file is in front takes its
/// place, as in Xcode and VS Code. The preview window once followed the
/// selection with a pin, and that was taken out (docs/file-preview.md); this
/// one never follows over a terminal, and a double-click keeps it.
///
/// Documents are made the first time their tab is shown and let go when it
/// closes (or its session does, and no other session has the file open); a
/// document watches its file for as long as it lives, and nothing
/// else. A tab restored after a relaunch has no diff to show (the source it
/// came from was a moment's state) and opens on the file itself.
@MainActor
final class PreviewTabs {
    let settings = PreviewSettings()
    private let highlighter: (any DiffHighlighting)?
    private var documents: [String: Entry] = [:]
    /// Where each file's diff comes from, recorded when it's opened and used
    /// when its document is made.
    private var sources: [String: (diff: PreviewDiffSource, hasChanges: Bool)] = [:]
    /// The view a file arrived in, when it came from a window dragged back
    /// in: it opens on that rather than on the inferred one.
    private var arrivingModes: [String: PreviewMode] = [:]
    /// A line asked for before the file's document was made (its tab is
    /// made when it is first shown), handed to the document then.
    private var pendingLines: [String: Int] = [:]
    /// Files whose document opens without counting as a preview opened: the
    /// preview tab moving on to the next file is one look, not thirty.
    private var quietOpens: Set<String> = []
    /// Files by when their tab was last in front, newest first: which ones a
    /// row keeps built behind the one in front (`keptBuilt(of:)`).
    private var shown: [String] = []
    /// How many tabs a row keeps built besides the one in front. Each costs
    /// a layout on every resize and ⌘+, and a reload when its file changes,
    /// so it's the few you go back and forth between, not every tab visited.
    private static let keptBehind = 3
    /// Open a file a document links to (a link in rendered Markdown).
    var onOpenFile: ((URL) -> Void)?
    /// Show an `.html` file as the page it makes, in a browser tab.
    var onOpenPage: ((URL) -> Void)?
    /// Turn a tab into a window, on the view the tab was showing, its
    /// top-left at a point on screen when the tab was dragged out to one.
    var onOpenInWindow: ((URL, PreviewDiffSource, Bool, PreviewMode?, NSPoint?) -> Void)?

    private struct Entry {
        let document: PreviewDocument
        let find: PreviewFind
        /// Mark-up over the file, beside its find.
        let markup: MarkupSession
    }

    init(highlighter: (any DiffHighlighting)?) {
        self.highlighter = highlighter
    }

    /// The tab for a file, remembering where its diff comes from.
    func tab(for url: URL, diff: PreviewDiffSource, hasChanges: Bool,
             mode: PreviewMode? = nil, quiet: Bool = false) -> SideTab {
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        if documents[path] == nil {
            sources[path] = (diff, hasChanges)
            arrivingModes[path] = mode
            if quiet { quietOpens.insert(path) } else { quietOpens.remove(path) }
        }
        return .file(path)
    }

    /// Where an open file's diff comes from, and the view it's on.
    func diffSource(of path: String) -> PreviewDiffSource? {
        documents[path]?.document.diffSource ?? sources[path]?.diff
    }

    func mode(of path: String) -> PreviewMode? { documents[path]?.document.mode }

    /// A file's tab, already open, on another side of its diff (`retarget`).
    func retarget(_ path: String, diff: PreviewDiffSource, hasChanges: Bool) {
        sources[path] = (diff, hasChanges)
        documents[path]?.document.retarget(diff)
    }

    /// The document for a file's tab, made on first use.
    func document(for path: String) -> (document: PreviewDocument, find: PreviewFind) {
        if let entry = documents[path] { return (entry.document, entry.find) }
        let url = URL(fileURLWithPath: path)
        let source = sources[path] ?? (.none, false)
        let inferred = PreviewMode.inferred(for: url, hasChanges: source.hasChanges,
                                            hasDiffSource: source.diff.exists)
        let mode = arrivingModes.removeValue(forKey: path).flatMap {
            PreviewMode.available(for: url, hasDiffSource: source.diff.exists).contains($0) ? $0 : nil
        } ?? inferred
        if quietOpens.remove(path) == nil {
            Telemetry.capture(.previewOpened(mode: PreviewKind(mode), where: .tab))
        }
        let entry = Entry(
            document: PreviewDocument(url: url, diffSource: source.diff, mode: mode,
                                      highlighter: highlighter),
            find: PreviewFind(), markup: MarkupSession())
        documents[path] = entry
        if let line = pendingLines.removeValue(forKey: path) { entry.document.reveal(line: line) }
        return (entry.document, entry.find)
    }

    /// A file's document if its tab has made one, without making it.
    func existingDocument(for path: String) -> PreviewDocument? { documents[path]?.document }

    /// Mark-up for a file's tab: its document's, made with it.
    func markup(for path: String) -> MarkupSession? {
        _ = document(for: path)
        return documents[path]?.markup
    }

    /// Show `line` in a file's tab: now if its document exists, else when it
    /// is made.
    func reveal(line: Int, in url: URL) {
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        if let entry = documents[path] {
            entry.document.reveal(line: line)
        } else {
            pendingLines[path] = line
        }
    }

    func hasDocument(for path: String) -> Bool { documents[path] != nil }

    /// A file's source for a browser tab's Page · Source: a document of that
    /// tab's own, not one of these. A file tab's document is made, kept
    /// built and let go by its tab; this one lives and dies with the page it
    /// is the source of, whether or not the file also has a tab.
    func sourceDocument(for url: URL) -> PreviewDocument {
        PreviewDocument(url: url, mode: .source, highlighter: highlighter)
    }

    /// A file's tab came to the front.
    func noteShown(_ path: String) {
        shown.removeAll { $0 == path }
        shown.insert(path, at: 0)
    }

    /// Which of a row's files to keep built behind the one in front: the most
    /// recently shown, and only text. A Quick Look preview kept built goes on
    /// playing a video nobody can see.
    func keptBuilt(of row: [String]) -> Set<String> {
        let inRow = Set(row)
        return Set(shown.lazy.filter {
            inRow.contains($0) && self.documents[$0].map { !$0.document.isBinary } == true
        }.prefix(Self.keptBehind))
    }

    /// A file's tab closed: stop watching it.
    func forget(_ path: String) {
        documents[path]?.markup.end()
        documents[path] = nil
        sources[path] = nil
        arrivingModes[path] = nil
        pendingLines[path] = nil
        quietOpens.remove(path)
        shown.removeAll { $0 == path }
    }

    func openInWindow(_ path: String, at topLeft: NSPoint? = nil) {
        let source = sources[path] ?? (documents[path]?.document.diffSource ?? .none, false)
        onOpenInWindow?(URL(fileURLWithPath: path), source.diff, source.hasChanges,
                        documents[path]?.document.mode, topLeft)
    }
}

/// One file's tab: a slim header and the preview itself.
struct PreviewTab: View {
    let tabs: PreviewTabs
    let path: String

    var body: some View {
        let (document, find) = tabs.document(for: path)
        // Back where you left it. The document outlives its view (a session
        // switch, or a tab not kept built behind the others, rebuilds the view
        // and keeps the document), and it has been noting its place all along,
        // for the mode switch; a fresh view opens on the anchor, so the anchor
        // is that place, to the point. A view that is still alive takes no
        // notice: each applies its anchor once, on arriving.
        let _ = document.anchorLine = document.visibleLine
        let _ = document.anchorOffset = document.visibleOffset
        VStack(spacing: 0) {
            let markup = tabs.markup(for: path)
            PreviewTabHeader(document: document, markup: markup, openPage: tabs.onOpenPage,
                             openInWindow: { tabs.openInWindow(path) })
            PreviewContent(document: document, find: find, settings: tabs.settings,
                           onOpenFile: tabs.onOpenFile, markup: markup)
        }
        // A tab replaces its document when it shows a different file.
        .id(path)
    }
}

/// The header a preview window gets from its titlebar: the file's name (its
/// folder on hover), the mode control when there's a choice, and the way out
/// into a window. Laid out like the source-control tabs' RepoHeader.
private struct PreviewTabHeader: View {
    @Bindable var document: PreviewDocument
    let markup: MarkupSession?
    let openPage: ((URL) -> Void)?
    let openInWindow: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(document.requestedURL.lastPathComponent)
                .font(.system(size: 13))
                .lineLimit(1)
                .truncationMode(.middle)
                .help(document.requestedURL.path)
                // The tab's menu, from the name as well: the file's actions
                // where the file is named.
                .overlay(RightClickCatcher(onRightClick: {}, makeMenu: {
                    let menu = NSMenu()
                    menu.addPreviewFileItems(for: document.url)
                    return menu
                }))
            Spacer(minLength: 8)
            // A binary file draws the same picture in every mode, so there is
            // no choice to offer (the window's row hides its switch likewise).
            if !document.isBinary, document.availableModes.count > 1 {
                ModeSwitch(modes: document.availableModes, selection: $document.mode)
            }
            OpenAsPageButton(document: document, open: openPage)
            OpenInEditorButton(document: document)
            Button(action: openInWindow) {
                Image(systemName: "macwindow.badge.plus")
                    .font(.system(size: 13))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(HoverFillStyle())
            .foregroundStyle(.secondary)
            .help("Open in New Window")
            // Last at the right, as in a browser tab. Absent where there is
            // nothing to mark: Quick Look, an empty file, no changes. Unless
            // mark-up is on, which it stays while a diff is emptied under it.
            if let markup, markup.isOffered(over: document) {
                MarkupButton(session: markup, prepare: { markup.prepare(for: document) })
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .frame(height: 34)
    }
}

/// Diff · Source · Rendered, drawn like the tab rows rather than as a system
/// segmented control: the one in front is a raised pill with a hairline, the
/// rest are quiet text. A blue segmented control was the only accent in the
/// chrome, and it said "control" louder than anything around it. A preview
/// window's titlebar row uses it too (PreviewWindowBar), and a browser tab on
/// a file for Page · Source, which is why it takes any kind of mode.
///
/// Settings ▸ Appearance uses it for System · Light · Dark, as a control on
/// the page rather than in a tab row: there each part has a glyph, the parts
/// share the width they are given, and it is a control's 28pt high.
struct ModeSwitch<Mode: Hashable>: View {
    let modes: [Mode]
    @Binding var selection: Mode
    let title: (Mode) -> String
    /// A glyph before each name. Nil: names only.
    var symbol: ((Mode) -> String)?
    /// The parts share the switch's width equally, instead of each being as
    /// wide as its name.
    var fillsWidth = false
    /// A part's height; the switch is 4pt more.
    var partHeight: CGFloat = 22

    var body: some View {
        HStack(spacing: 2) {
            ForEach(modes, id: \.self) { mode in
                let selected = mode == selection
                Button {
                    selection = mode
                } label: {
                    HStack(spacing: 5) {
                        if let symbol {
                            Image(systemName: symbol(mode))
                                .font(.system(size: 11.5, weight: selected ? .medium : .regular))
                        }
                        Text(title(mode))
                            .font(.system(size: 12, weight: selected ? .medium : .regular))
                    }
                    .foregroundStyle(selected ? .primary : .secondary)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: fillsWidth ? .infinity : nil)
                    .frame(height: partHeight)
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color(nsColor: Chrome.raised))
                                .shadow(color: .black.opacity(0.06), radius: 1, y: 0.5)
                                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(Color(nsColor: Chrome.hairlineStrong), lineWidth: 0.5))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(Color(nsColor: Chrome.hoverFill)))
    }
}

extension ModeSwitch where Mode == PreviewMode {
    init(modes: [PreviewMode], selection: Binding<PreviewMode>) {
        self.init(modes: modes, selection: selection, title: \.title)
    }
}

/// Open the file in its default app, at the line you're on
/// (`ExternalEditor`). Absent when the file has no app to offer, or its app
/// would act on it rather than show it.
struct OpenInEditorButton: View {
    let document: PreviewDocument
    var size: CGFloat = 24

    var body: some View {
        if let app = ExternalEditor.app(for: document.url) {
            Button {
                ExternalEditor.open(document.url, line: document.lineForEditor, in: app)
            } label: {
                Image(systemName: "arrow.up.forward.app")
                    .font(.system(size: 13))
                    .frame(width: size, height: size)
                    .contentShape(Rectangle())
            }
            .buttonStyle(HoverFillStyle())
            .foregroundStyle(.secondary)
            .help("Open in \(app.name)")
            .accessibilityLabel("Open in \(app.name)")
        }
    }
}

/// Show an `.html` file as the page it makes, in a browser tab: the way from
/// a file's text to its page, wherever the file is shown. Absent for every
/// other kind of file.
struct OpenAsPageButton: View {
    let document: PreviewDocument
    var size: CGFloat = 24
    let open: ((URL) -> Void)?

    var body: some View {
        if let open, BrowserAddress.isPage(document.url) {
            Button { open(document.url) } label: {
                Image(systemName: "globe")
                    .font(.system(size: 13))
                    .frame(width: size, height: size)
                    .contentShape(Rectangle())
            }
            .buttonStyle(HoverFillStyle())
            .foregroundStyle(.secondary)
            .help("Open as Page")
            .accessibilityLabel("Open as Page")
        }
    }
}

/// A plain button that fills lightly under the pointer, as the titlebar's do.
struct HoverFillStyle: ButtonStyle {
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color(nsColor: configuration.isPressed ? Chrome.selectedFill
                                     : hovering ? Chrome.hoverFill : .clear)))
            .onHover { hovering = $0 }
    }
}
