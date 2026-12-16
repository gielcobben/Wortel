# Mark-up

Part of the app's architecture record; the index is in `macos/AGENTS.md`.
Paths are relative to `macos/`.

**Mark-up** (`Wortel/Markup/`) is pointing at what a preview shows and saying
something about it, for an agent to read. A button in the preview's header
(or View ▸ Mark Up, ⇧⌘M) turns it on. A click picks an element of a page, a
drag draws around anything, each mark gets a colour, a number and a picture
of its area, and a note bar at the bottom of the preview holds one sentence
with the marks in it as chips. Return copies plain text: the sentence, the
paths of the pictures, and the path of a details file. ⌘Return types the
same text into the prompt of the agent beside it, without Return (see
"When it ends"). Nothing is ever sent.

It works over every preview Wortel can see into: a page in a browser tab,
a file's source, its diff, rendered Markdown, an image, a PDF. In a file
tab, a preview window and a browser tab's Page · Source alike, and over a
PDF a browser tab is on. In a page a click picks an element, and in a PDF
the line of text under it; in a file a mark is a drawn area (picking a
line or a block, and the lines' own text in what is copied, is the plan's
next phase). The decisions and what was weighed are in
`../../docs/decisions.md` (2026-11-25, under Files, previews, browser).

## One layer, an adapter per kind of preview

The marks are drawn by one native view, `MarkupOverlayView`, laid over
whatever is previewed. It is a sibling of the preview, never a part of it:
a page can neither break the marks nor be changed by them, and a picture of
the preview has no mark in it unless one is drawn there on purpose.

What differs per kind of preview is how a mark stays on its content and how
a picture is taken. That is `MarkupSurface`, one adapter per kind. The layer
never asks what it is over.

| Kind | Drawn and scrolled by | Adapter |
| --- | --- | --- |
| A page | `WKWebView`; WebKit scrolls it in another process | `WebMarkupSurface`: an element, as the page's script reports it |
| Source, Diff | `DiffView`: an `NSScrollView` over an `NSTableView`, fixed row height | `LinesMarkupSurface`: a row |
| Rendered Markdown | A SwiftUI `ScrollView` over a `LazyVStack` | `BlocksMarkupSurface`: a block |
| An image, an SVG | `NSImageView`, scaled down to fit, in a scroll view a pinch magnifies (`ZoomingImageView`) | `ImageMarkupSurface`: the picture |
| A PDF | PDFKit's `PDFView` (`PDFPreview`): its own scroll view, zoomed by magnification | `PDFMarkupSurface`: a page, or a picked line of its text |
| A font, an archive | `QLPreviewView`, closed to us | None. No button there |

A mark (`Mark`) is tied to something of the preview's, and its shape is kept
in that thing's own units from its origin: `.thing` is the whole of a picked
element, `.area(box:ink:)` a drawn area and its ink. `MarkPlacement` says
where that thing is now (origin, size, the points per unit, and the part of
the view it may show in), and the layer and the pictures both draw from it.
So a mark moves and zooms with its content with no arithmetic of its own.

**Everything an adapter registers is added in `activate` and removed in
`deactivate`.** That rule is what makes "off costs nothing" checkable.

**Everything the layer calls on an adapter is a requirement of the
protocol**, never only a default in an extension of it. A member that is
only in an extension is the adapter's own when the adapter is held by its
type, and the extension's when it is held as `any MarkupSurface`, which is
how the layer holds it. `attach(to:)` was such a member: the file
adapters' tests called them by their type and passed, and in the app no
mark on a file was tied to anything (found by the owner's hand,
2026-11-25, and then reproduced with the layer mounted the way
`PreviewContent` mounts it). The tests hold every adapter by its protocol
now. Since 2026-11-26 the protocol has no extension at all: an adapter
with nothing to do for a requirement says so in a line (`attach(to:)` over
a page), every adapter answers the sixteen in the
order the protocol lists them, and one left out does not compile.

## Where things are

All of it is in `Wortel/Markup/`.

| For | Look in |
| --- | --- |
| What a mark is, where it is now, what is written down about it | `Mark.swift`: `Mark`, `MarkPen`, `MarkupTool`, `MarkPlacement`, `MarkReveal`, `MarkDetails`, `MarkText` |
| A stroke's geometry: click or drag, each pen's points and line, its area, a drawing's handles and what dragging one does | `MarkStroke.swift` |
| A mark drawn into a picture, a chip's colours, where a badge sits and when it is a pin, the picture of the whole | `MarkDrawing.swift`: `MarkDrawing`, `MarkBadge`, `MarkupPicture` |
| On and off, which marks exist, the note's text, Return | `MarkupSession.swift` |
| What is copied, and where its files go | `MarkupNote.swift`, `MarkupStore.swift` |
| The layer coming and going, its layout and the bar's place, the marks kept on their content, pins, scrolling handed on | `MarkupOverlayView.swift` |
| The pointer, the outline of what a click would pick, the press, Esc | `MarkupOverlayView+Mouse.swift` |
| A click picked, a stroke drawn, tied and pictured | `MarkupOverlayView+Marking.swift` |
| The Move tool: carrying, selecting, resizing | `MarkupOverlayView+Move.swift` |
| Space held while drawing: the stroke carried | `MarkupOverlayView+Space.swift` |
| One mark on screen, and the selection's outline and handles | `MarkLayer.swift`, `MarkSelectionLayer.swift` |
| The note bar: its card, the tools, Copy | `MarkupNoteBar.swift` |
| The note's text view and its layout | `NoteTextView.swift`: `NoteTextView`, `NoteLayoutManager`, `NoteLines` |
| A chip | `MarkChip.swift`: `MarkChipAttachment`, `MarkChipCell`, `MarkChip` |
| The header's button, and the layer's mount over a file | `MarkupButton.swift`, `MarkupOverlayHost.swift` |
| What an adapter answers, and the words it answers in | `MarkupSurface.swift`: `MarkupSurface`, `MarkTie`, `MarkPick`, `MarkCapture`, `MarkupWhole`, `MarkupCanvas` |
| A page | `WebMarkupSurface.swift`, `WebMarkupScript.swift`, `WebMarkReport.swift` |
| Source and Diff, rendered Markdown, an image | `LinesMarkupSurface.swift`, `BlocksMarkupSurface.swift`, `ImageMarkupSurface.swift` |
| A PDF, and its pages drawn for pictures | `PDFMarkupSurface.swift`: `PDFMarkupSurface`, `PDFPicture`; the preview is `Wortel/Preview/PDFPreview.swift` |
| What those three share: where they find a file's views, how they hear one move, what the two over a scroll view ask of it | `MarkupViews.swift`: `MarkupViews`, `ViewWatch` |
| Pictures of the app's own views | `ViewPicture.swift` |
| A mark's row or block known again after a rewrite | `MarkAnchor.swift` |

The tests are `WortelTests/MarkupTests.swift` (the parts with no window in
them), `WortelTests/MarkupFileTests.swift` (the file adapters against
the real views, in a window that is never shown) and
`WortelTests/MarkupOverlayTests.swift` (the layer, its bar and its session
over a preview that answers as the test says, the mouse handed to the
layer), and `WortelTests/MarkupPDFTests.swift` (a PDF's adapter and its
preview against PDFKit's real view, and a note made on one through the
layer and copied). A tested file is listed
in the test target in `project.yml`.

## A page

`WebMarkupScript` runs in a content world of Wortel's own
(`WebMarkupSurface.world`). It only reads, and scrolls when a mark is to be
brought into view: no element is added to the page, no attribute set. It
says what is under a point (through same-site frames and open shadow
roots; a frame from another site is one thing), remembers the element a
mark is tied to, and posts where those elements are whenever that may have
changed: a scroll anywhere in the page (one capturing listener a
document), a resize, the page changing itself (a `MutationObserver`, at
most once a frame). It listens only between `start`
and `stop` and posts nothing while there are no marks. A report is a flat
list of numbers, read by `WebMarkReport` as if it could be anything.

**A page moves things with no word of it.** A transition or an animation
runs for its length with no event a step, and a picture that arrives late
pushes down what is under it; neither is a scroll, a resize or a mutation.
So whatever begins or ends such a move starts a look every frame
(`follow`): a transition's or an animation's own events, a `load` anywhere
in the document, a scroll (which is what most often sets a page moving),
turning mark-up on, and a mark being made. The look posts only when a
mark's place changed, goes on while an animation with an end is running
(`document.getAnimations()`, so a script's own animation counts) and for
400 ms after the last change, and then stops. The page itself growing or
shrinking is heard too (a `ResizeObserver` on the root), which is how
something arriving late is noticed when no mark is on it. Each mark's
element is watched for its size as well, and stops being watched only when
no mark is left on it (`release`): two areas over one paragraph share it,
and moving one of them away stopped the other hearing it (2026-11-26).

**What a page says about itself is not trusted.** An element's name, id,
selector and text are whatever the page's author wrote, and what is copied
is pasted into a terminal, and from there into an agent's prompt. Every
string from the page is cut to a length and passed through
`MarkText.clean` on its way in (`MarkText.fromPage`): control characters,
line and paragraph separators and invisible formatting characters are
removed, so a name cannot carry an escape sequence, end a bracketed paste
or start a line of its own. So is every character that draws as nothing
(Unicode's default-ignorable ones: the variation selectors, the combining
grapheme joiner, the Hangul fillers, the tag letters), but for a VS16 straight
after an emoji and a joiner between two, and a letter keeps eight combining
marks at most. The cut counts Unicode scalars, not characters: a letter and
400,000 marks after it is one character. Before this, an id of `x` and
400,000 variation selectors read `div #x` on the chip and reached the
clipboard and `details.json` whole, and an instruction spelled in them one
byte a selector came through byte for byte (found in review, 2026-11-27).
The script cuts what it sends too (`cut`: a name's words, id and class to
40 UTF-16 units). A selector is kept whole or not at all
(`MarkText.selectorFromPage`): one cut short or with a character taken out
finds something else. The script makes one only of ids and test ids that
are short and have nothing in them that does not show (`plain`), and goes
the way down to the element otherwise. The words themselves are the page's,
quoted and short; an agent reading them reads a page.

An element is followed by reference, so a fixed header's mark stays with
the header, and a mark inside a scrolling panel moves with the panel and is
cut off where the panel is (the report carries the clip). An element that
left the page is looked for again by its selector, since a page that draws
itself anew replaces its elements with like ones. One that is not found has
no place: its mark is not drawn, and its chip and its picture stay. A
selector is one that finds the element alone, or there is none.

**An element in a shadow root is found in that root.** Its selector is its
host's, then ` >>> `, then its own in the root (`selectorOf`), and `find`
walks it down one root at a time: `my-el:nth-of-type(1) >>> button:nth-of-type(1)`.
`>>>` is not CSS; it is there for `find` and for an agent to read. Before
this, a button in a web component's shadow root was given
`button:nth-of-type(1)`, which `document.querySelectorAll` finds in the
page's own tree, so `details.json` named another button, and when the
component drew itself anew the mark moved onto that button (found in
review, 2026-11-27; checked after in a harness with the real script: the
mark stays on the new button, and on one two shadow roots down). An
element in a frame keeps no selector to be found again by: `find` looks
from the top page.

**A drawn area follows the block under its middle**, not the element that
holds all of it (`blockUnder`). The element that holds an area whole is
often the whole column, and the column stays where it is when the text in
it moves: a paragraph added above, a picture arriving, the text set larger
or wrapped by a narrower window. Between two blocks the area takes one a
quarter of the way in from a side. A word in bold or a link is a run of a
line and not a block, so the paragraph is taken; a picture in a line is a
box of its own. Never a block inside a box that cuts off (a scrolling
panel, a frame) when the area reaches out of that box: it would be cut off
with it. What is copied still names the element that holds the area whole
and what lies inside it.

Measured 2026-11-25 (macOS 27.0.1, 120 Hz, a throwaway harness with a clear
window, scroll events handed to the web view):

- **A report reaches the app a median 0.6 ms after its scroll event** on an
  idle page (5.4 ms at most), and 14.6 ms (41 ms at most) on a page whose
  main thread was busy 40 of every 50 ms. So a mark lands in the same frame
  or the next, and trails for as long as the page stalls. Marks that are
  owed a report for longer than 50 ms are drawn faint until it comes
  (`MarkupOverlayView.scrollWheel`); a scroll at the page's end owes
  nothing (`WebMarkReport.wouldScroll`).
- **`takeSnapshot`'s rect is in the view's points from the top-left**,
  exact at 2x and under page zoom (an element at CSS 100, 200 is at 150,
  300 at zoom 1.5), and the web view is flipped. Past the view's edge a
  snapshot is white, so a mark's picture is the part of it that was
  showing.
- **`createPDF` holds the whole page without scrolling it**: a 6,000pt page
  in 8 ms, one page, the part below the fold included, a fixed header once
  at the top. That is the picture of the whole. Stitching scrolled tiles,
  as cmux does, was not needed. It is as wide as the page is laid out,
  times the page zoom, and the marks are placed in it at the zoom
  (`WebMarkReport.placementsInPicture`). Not at its width over the page's
  as the report gives it, which is the wider of the root's and the body's:
  with `html, body { overflow-x: hidden }` and a row wider than the view,
  the PDF was 800 wide, the page said 1,200, and every mark and every
  `bounds` was drawn two thirds of the way to the top-left (found in
  review; measured 2026-11-27 at zoom 1 and 1.5, with and without the rule,
  in standards and quirks mode: the PDF's width over the laid-out width
  was the zoom each time). The wider width is kept for whether a sideways
  scroll moves anything (`wouldScroll`).
- **The world is separate**: a global set in it is `undefined` to the page,
  and so is its message handler. It reaches a same-site frame's document.

**Turned on again, no mark is drawn until the page has said where it is
now** (`WebMarkupSurface.activate` forgets the last report). What the page
last said is from before mark-up went off, and it has scrolled since.

Checked the same day with the app's own layer, session, adapter and script
over a fixture page, driven by events handed to the layer: a click picked
the button (`button "Download for macOS"`, `#buy`, its styles), a drag drew
an area with the paragraph inside it, picks worked inside a scrolling panel,
on a fixed header and inside a frame; the marks followed a page scroll, the
panel's own scroll and page zoom; a replaced element was found again and a
removed one lost its place; the five pictures, the whole and the details
file were written; and the page's markup was unchanged. Not checked there:
how it feels under a hand (see "Not verified").

The layer is mounted in AppKit, in `WebViewContainer`, as a sibling above
the web view whose frame it follows. Not as a SwiftUI overlay on the tab:
the Web Inspector docks into that container and resizes the web view, and
the layer must cover the page and never the inspector.

While mark-up is on over a page (`BrowserPage.markupChanged`):

- The swipe back is off. Scrolling passes through the layer to the page,
  and a sideways scroll must not become a step back in history.
- The web view ignores the pointer moving (`BrowserWebView.isMarkingUp`). A
  view on top takes the clicks, but a web view hears the pointer through a
  tracking area, and would go on lighting what it passes and setting its
  own cursor.
- The web view never takes the keyboard: asked for it, it refuses and
  the note takes it a turn later (`BrowserWebView.becomeFirstResponder`,
  `keyboardWhileMarkingUp`). Everything that hands the keyboard back to
  what is in front (a click on the session in the sidebar, picking the
  tab, ⌘], closing find: `GitPanelModel.focusFront`, `BrowserFind.dismiss`)
  asks for the page, and before this the page then had every key typed
  for the note. A space scrolled it, and a shortcut of the page's own or
  a Return on a focused link took it elsewhere, which ends mark-up and
  drops the note with its marks (owner's report, 2026-11-27; the refusal
  and the hand-over measured in a harness with a real `WKWebView` that
  day: a space sent through the window scrolled the page 460pt before,
  and was typed into the note after, the page unmoved).
- A reload owed for a changed file waits (`fileChanged`, `reloadWhenShown`,
  `holdsReload`) until mark-up is off and the note has nothing in it that
  was not copied (`MarkupSession.hasUncopied`). A reload drops the note,
  and this one would do it mid-sentence, or after Esc, for an edit nobody
  at the page asked for. After a copy it runs at once: the agent was
  handed the note to edit the file, and the page shows what it did.
  A load that commits is the page anew, so whatever reload was owed is
  done with (`didCommit`), and none starts while a load is under way. A
  new address is heard before its load starts (measured 2026-11-26 in
  WebKit: a link, Back, a typed address), and mark-up ended there let go
  of the reload it held, which then started in the middle of the next
  page's load (found in review).
- A load the page makes by itself waits the same way
  (`BrowserAddress.pageLoad`, asked in `decidePolicyFor action`): a dev
  server reloading after an agent's edit, or sending the page to the file
  that was edited. A reload is owed as `reloadWhenShown`, a load elsewhere
  as `heldLoad`, the last one asked for wins, and `makeWhatWasOwed` makes
  it once: when the page shows, when mark-up goes off (a copy turns it
  off), and when a load finishes (one under way at the copy left it
  waiting, found in review). Wortel's own loads (⌘R, Back, Forward, the
  address field) let go of the note first (`letGo`) and are never held.
  While mark-up is on, everything else that loads the main frame is the
  page's, a script's `history.back()` too. After Esc a link, a form, a
  step through history and any load within 5 seconds of a click or key
  on the page (`BrowserWebView.personActed`: WebKit reports a button whose
  script sets `location` like a dev server's reload) are the person's and
  go through. A frame, a POST and a new fragment always do. Words with
  no mark hold nothing (`hasUncopied` needs a mark): Copy needs one, so
  "it loads when you copy" would never come true. While a load waits
  (`waitsToLoad`), Reload in the header has a dot and the note bar says
  "The page changed. It loads when you copy." (`MarkupSession.pageChanged`,
  in the tool row, absent where it does not fit). Why, and what was
  measured, is in `docs/decisions.md` (2026-11-27).
- ⌘+ and ⌘R still reach the page with the keyboard in the note
  (`BrowserTabs.page(holding:)` counts the note as its page's). ⌘[ and
  ⌘] do not: they are Back and Forward only with the keyboard in the web
  view itself (`AppDelegate.historyBrowserPage`), and from the note move
  between areas, as from anywhere else. A step back from the note ended
  mark-up and dropped a note that may never have been copied (found in
  review, 2026-11-26).

## A file

One mount covers a file tab, a preview window and a page's source:
`PreviewContent` lays `MarkupOverlayHost` over its content, under the find
bar, while its session is on (and not over a tab kept built behind the one
in front). SwiftUI places the layer here, over views SwiftUI also places, so
a file's adapters convert through the layer (`attach(to:)`) and assume no
shared origin.

**A view emptied under its marks keeps the note in sight.** The layer is
over the view of the file it was turned on in for as long as mark-up is
on (`MarkupSession.isShown(over:)`), also once that view has nothing
left to mark: a diff the agent emptied by putting the file back, a file
cleared. Its marks have no place there, as a deleted line's mark has
none (`MarkupViews.emptied`), and the note, the tools and the header's
button stay (`isOffered(over:)`), so Esc or the button turns it off
where it is. The layer showed only while there was something to mark,
and nothing turned mark-up off when there was not: the bar, the marks
and the button went, mark-up stayed on behind them, and the next view
of the file dropped a note nobody could see (found in review,
2026-11-26). A diff also has nothing to mark for the moment it is read
again after every rewrite of the file (`diffLoaded` is false), and the
layer was taken down and made anew each time; it stays now. Shown by
`MarkupFileTests` with a real repository and document, against the old
rule and the new.

A file tab's views are rebuilt whenever the tab comes back from behind
others, and its marks must not be. So the adapter lives with the session,
and the views sign in to `MarkupViews` as they are made: `DiffView` its
table, `MarkdownView` the view that stands for its stack, `ImagePreview`
its image view. Weak, all of it.

A file's session is one per path, app-wide (`PreviewTabs`), so the same
file in two windows, or in two splits of one, is one note with a layer
over each preview. Each preview signs in its own views, and what the
adapter reads is the one under the layer the marks are on now
(`MarkupViews.layer`, set by `attach`): in that layer's window, the one
most of the layer lies over. The adapter has one layer to place and tie
through, so one layer has the marks (`session.overlay`): the one last
shown or used. A press, a scroll, a chip's click or the window coming to
the front hands them over (`MarkupOverlayView.claim`). The other layer
keeps its note bar on the same note and draws no marks, since placed
through the other preview they would be wrong there; when the layer with
the marks goes, the other takes them (`hide`). Before, the views were one
slot each, which the last preview to update took, and the last layer
shown took the adapter: a mark drawn in one window was tied through the
other's table, to whatever line was at that height there, and when the
newer layer went it let the adapter go, so the one left drew no new mark
and stopped following its scroll. Found in review, shown in
`MarkupFileTests` (two windows, one table each) and `MarkupOverlayTests`
(two layers on one note), 2026-11-27.

- **Source and Diff** (`LinesMarkupSurface`). A mark is tied to a row, and
  the row's height is its unit, so ⌘+ scales it with the text. The clip
  view's bounds notification moves the marks in the frame the rows move.
  A file is rewritten under its preview all day, so a mark remembers what
  its row held (`DiffView.Coordinator.key(ofRow:)`: the text and which side
  of a diff, not the number) and what the four rows either side of it held
  (`MarkAnchor`), and after a change looks for that row within 400 either
  way. Code is full of lines that read the same, so of the rows that hold
  what the mark's did, the one whose neighbours agree most is its row,
  then the nearest. Where several hold it and none has a neighbour left,
  the mark has no place: a guess would put it on the wrong line. A line
  that is gone has no place either; its chip and picture stay, and it is
  found if the line comes back. A mark looks for its row when the rows
  change and when its layer comes back (`activate`), since the file may
  have been rewritten while mark-up was off. The whole file is pictured
  by scrolling the table a screen at a time and putting the scroll back,
  all in one turn of the run loop, so nothing on screen moves
  (`ViewPicture.tiles`). As wide as the view, so one very long line does
  not shrink the rest.
- **An image** (`ImageMarkupSurface`). Every mark is in the picture's own
  points; a resize moves it, and so does a pinch or a scroll, heard on the
  scroll view's clip view (since 2026-11-30, when images learned to zoom).
  Zoomed, a mark shows only inside the scroll view, and a chip scrolls the
  picture to its mark. A mark's picture is cut from the file's
  own pixels, not from the screen: a screenshot shown at half its size
  gives four times what the screen has. An SVG is drawn at twice its
  size.
- **Rendered Markdown** (`BlocksMarkupSurface`). A mark is tied to a block,
  as an offset from the block's corner. Not to a place in the document: the
  stack is lazy, blocks above the view have guessed heights, and every
  guess corrected moves what is below it (`MainArea` records the same for a
  reader's place). `MarkdownView` reports each built block's frame in the
  stack through a second preference, empty unless mark-up is on. A frame in
  the stack does not change when the document scrolls, so scrolling costs
  no SwiftUI update. A block that is not built has no frame and its mark is
  not drawn, which is right: it is out of view. A block is known again
  after a rewrite the way a row is (`MarkAnchor`, 60 blocks either way),
  and looked for when the blocks change and when the layer comes back.
- **The picture of the whole, for Markdown, is what is in view**, and the
  copied text calls it a part. Measured 2026-11-25: scrolled 4,000pt down,
  the stack had drawn nothing by the end of that turn of the run loop and
  had drawn it a moment later. So a document could only be pictured whole
  by being seen to scroll from end to end. Each mark has its own picture
  either way.

A mark's picture is 4,096 pixels a side at most (`ViewPicture.mostPixels`),
and a picture with no pixels of its own is never drawn larger than that. An
image's size is what its file declares: an SVG that says it is 100,000
points wide must not be drawn into a bitmap of 200,000.

Pictures of the app's own views are `cacheDisplay` on the clip view, which
has no scroller in it, laid on the page's colour: a file's views draw no
background of their own, and a picture of one alone would be dark text on
nothing.

Checked 2026-11-25 in `MarkupFileTests`, against the real table and image
view in a window that is never shown: a mark follows its row through a
scroll, finds its line after three lines are added above it, loses its
place when the line is deleted and has it back when it returns, and grows
with the text; a picture of an area has the rows in it; a 200-line file is
pictured whole with a tinted row where it is in the file, and the scroll
is back where it was; an image's mark is in the picture's points and its
picture in its pixels. And against the real `MarkdownView` in a clear
window: frames for the 9 built blocks of 129, a mark tied to its block,
moved by a scroll in the same call, a picture with the text in it.

A drawn mark is tied to the row or the block its ink starts on
(`MarkStroke.inkCorner`), not to the corner of its area. The area has
9.5pt of room around the ink (15 for the highlighter), half a 19pt row,
so a box drawn tight around a line from its upper half, or the
highlighter along one, was tied to the line above, and so was a box
around an item of a tight list. The mark was drawn where it was drawn,
but it followed the wrong line from then on: rewrite that line and the
mark lost its place or went with it. The tests had
handed the adapters boxes with no room. Found in review and shown in
`MarkupFileTests` with the areas the layer really makes, 2026-11-27.

## A PDF

A PDF was Quick Look's until 2026-11-27, and closed to mark-up. It is
Wortel's own view now (`PDFPreview`, a `PDFView` in continuous mode), in
a file tab, a preview window, and over a browser tab that is on a PDF
(`BrowserPage.pdf`, below). The layer is mounted over it as over any file
(`PreviewContent`), and the adapter is `PDFMarkupSurface`.

- **A drawn area is tied to its page**, in the page's points from its
  top-left corner as shown: the unit is PDFKit's `scaleFactor`, and the
  origin the page's corner, both read through `PDFView.convert`. PDFKit
  zooms by magnifying its own scroll view (`PDFScrollView`, measured
  2026-11-27), so the clip view's bounds change for a scroll and for a
  zoom alike, in the frame the pages move: one `ViewWatch` hears both. The
  layer hands scrolling and pinching to that scroll view (`view`). The
  page is the one the ink starts on, or the nearest to it, as a row is
  for source. Its words inside the area are written down (`details.text`,
  a line at a time) with its page (`details.page`, from 1).
- **A click picks the line of text under it**, as a click on a page picks
  an element, and a click where no text is picks nothing. The outline
  while the pointer moves is the line. The mark is `line "…"` with the
  line's first 48 characters, and its words, page and box go in the
  details file. A line is read from where the text is drawn
  (`PDFLines`), not taken from PDFKit, whose lines are runs of text as
  the file stores them. A PDF printed from a browser stores "Behind the
  scenes until it matters" as `Behind`, `t`, `he scenes u`, `n`, `t`, `i`,
  `l`, `i`, `t matt`, … with no spaces: a space is the gap between two
  runs. On 49 real PDFs (CVs and letters printed from a browser, an
  invoice made from HTML, measured 2026-11-29), PDFKit's lines made a
  click pick a run, sometimes one letter, and a picked line's words were
  not in the page's text to find it by again. So runs on one row that
  nearly touch are one line (a row is told by its first run), a gap a
  fifth of a line's height wide is a space, and runs further apart than
  a line is tall stay apart: two columns, the cells of a table. A run
  that holds a line break is split there, and a piece PDFKit gives a box
  far taller than a line (a paragraph's last full stop, an invisible `0`,
  boxes 90 to 290 points tall there) is measured a character at a time.
  On those 49 files every line read as on the page, every one was
  picked and found again after a reload, and a page's lines took 1 to 8
  ms. A drawn area's words are the lines whose middle it holds.
- **A PDF built again under its marks** (LaTeX, a report, an agent's
  invoice) is read again by its preview, which keeps its place (below).
  A picked line looks for its words among the lines of its page, then up
  to three pages either side, nearest first; where its page has them more than once, the
  one nearest where it was, if one is clearly nearer, and otherwise no
  place, as a line of source has none when it cannot tell. A drawn area
  stays on its page where it was, and has no place once its page is
  gone: a page has no rows to follow, and what is drawn around in a PDF
  is often a figure with no words of its own.
- **A picture is drawn from the page itself.** `cacheDisplay` gives a
  blank picture of a `PDFView` (measured 2026-11-27: PDFKit draws its
  pages in layers of its own), and the page drawn anew is as sharp as it
  is asked to be. A mark's picture is two pixels a point of the page at
  least (`capture`), the pages under it on the colour around them. Each
  page is drawn through the affine map `PDFView.convert` gives for three
  of its points (`PDFPicture.Page`), so a page turned or cropped is drawn
  as it is shown, with no rule of its own here; it is a `CGPDFPage` drawn
  on white, which is all the picture of the whole needs off the main
  thread.
- **The picture of the whole is the pages with marks on them**, one under
  the other in page order with 16 points between, in their own points:
  what the note is about, not the hundred pages around it. It is `all`
  in what is copied. Past twelve screens tall it is a part, as for any
  file (`MarkupPicture.part`).
- While it is marked up the `PDFView` takes no pointer of its own
  (`PreviewPDFView.isMarkingUp`): PDFKit hears the pointer move through a
  tracking area of its own and would set the text cursor under the
  crosshair.

**A page has round corners and a shadow, on a grey backdrop** (owner's
ask, 2026-11-29): 6 points of round on screen at any zoom, a soft round
shadow, and a light grey behind the pages in light mode
(`Chrome.pageBackdrop`), where white paper on the preview's white had no
edge but PDFKit's shadow. `PageEdge`, laid over each page by PDFKit's page
overlay (macOS 14), fills each corner outside the round with the backdrop
and lays the shadow round the page; PDFKit's own shadow is square and is
off. The shadow is a small picture drawn once and stretched round the page
(`PageShadow`, nine-slice), with the page's round cut out of it: a layer's
own shadow, masked off the page, is drawn by the window server alone and
is in no picture of the view, so it could not be looked at before it was
shown. Nothing between a page and the scroll view clips (measured), so it
shows past the page. The gap between pages is wider than PDFKit's (10
points of the page above and below, 8 either side, and more when the
pages are shown small, so it stays wider on screen than the shadow
reaches: `PDFPreviewCoordinator.margins`, set where Wortel sets the zoom;
a pinch keeps the last): at a narrow split's zoom PDFKit's 9.5 was 4
points on screen, and one page's shadow lay on the next. A place can be
in a gap (less than nothing down a page), and is put back by scrolling
to it: a PDF opens on page 1 with the gap over it, a zoom keeps the gap,
and a page asked for shows the gap over it. No line round the page: under the shadow a hairline read as a
second, lighter ring (looked at enlarged). The overlay takes no click.
None of it is in mark-up's pictures, which are of the PDF.

**The preview** (`PDFPreview`) fits the pages to the width, never past
twice their size (a wide window fitted a letter page 2.7 times over),
times its own zoom (`PictureZoom`, since 2026-11-30): ⌘+ and ⌘− step from
the scale on screen, ⌘0 fits again. A pinch is any scale that is not the
last one Wortel set; it is taken into the zoom at a resize, and kept as
the same scale through a rebuild. Before, a pinch was any scale that was
not the fit, and PDFKit's drift as the margins changed passed for one. It reads the file whole off the main thread and
never maps it: the next build truncates it. A read that is no PDF leaves
the last good one on screen, or, for a first read, waits for the next
write: pdfTeX writes the catalog last, and a truncated PDF opened at no
cut point (measured in review, 2026-11-27). Quick Look, which can ask
for a password, takes a PDF that is locked, a file named `.pdf` that is
no PDF (a Git LFS pointer), and one that says it is a PDF and has not
opened 2 seconds on (`PDFPreviewCoordinator.patience`); a new write
tries again (`PreviewDocument.pdfUnreadable`), and there is no Mark Up
or ⌘F over Quick Look. Rebuilt, it opens on the page and the point on
it that were at the top of the view, and across it when zoomed wider
than the view; a tab made again opens on the page and how far down it,
noted in the document's `visibleLine` and `visibleOffset`, which are a
line and a distance for every other preview. A `path.pdf:3` ⌘-clicked in
a terminal opens on page 3, without the mode switch a diff makes for a
line (which ended mark-up). ⌘F searches the PDF's words off the main
thread (300 pages took half a second on the main thread, a stall at
every key): a pause in typing first (120 ms), the file parsed once a
version on a queue of its own, one match after another up to 2,000
("1 of 2000+"), and a search overtaken by the next key stops where it
is. Five keys each parsing and searching a 1,000-page PDF held 4 GB at
once (measured in review, 2026-11-27). It marks every match on the
pages as Preview does and steps through them (`PreviewFind.search(by:)`,
`found`); found again after a rebuild, the matches are marked and the
reader is not moved. A link in it goes where `PDFLink` says, never where
PDFKit would send it: PDFKit opens any link with `NSWorkspace`, and a
PDF's link to a `.command` ran it (found in review, 2026-11-27). A web
address goes to the browser, as from rendered Markdown, a file is shown
in the Finder, and another app's scheme does nothing. Over a browser
tab, a link does what a link on the page does (below).

**Over a browser tab on a PDF** (`BrowserPage.pdf`), the page is covered
with the same preview, as Page · Source covers a page with its file.
WebKit shows a PDF main frame with a plugin that is closed to the page's
scripts (measured 2026-11-27, macOS 27.0.1): the whole PDF is one
`<embed>` to them, its scroll and its zoom raise no event they can hear,
and nothing public gives the app its bytes. Mark-up over it tied every
mark to the `<embed>`, and the marks stayed where they were drawn while
the PDF scrolled under them. **Only a PDF on this Mac is covered by
itself** (`BrowserPDF.coversByItself`): a `file:` one, and one from a
server of the Mac's own (`localhost`, `*.localhost`, `127.x.x.x`,
`::1`), which is an agent's work. A PDF from any other site stays in
WebKit's viewer, read in WebKit's sandboxed process, and the header's
Mark Up (and ⇧⌘M) is what brings it into Wortel's view, read by PDFKit in
the app itself, with mark-up turned on there once it shows
(`offersPDFCover`, `markUpPDF`); a reload of that PDF keeps it there, and
the page going elsewhere ends it. Covering every PDF a page loaded put
any website's PDF before PDFKit in the process that holds the terminals
(security review, 2026-11-29; checked in a throwaway copy that day: a
PDF from `127.0.0.1` was fetched and covered, the same PDF by the name
`127.0.0.1.nip.io` was not). A `file:` PDF is read where it is, and
followed as it is rewritten. A PDF from a server is fetched once more
by the tab's own web view, as a download nobody sees
(`BrowserPDF.download`, `WKWebView.startDownload`): the page's cookies as
WebKit scopes them, its redirects, and its exemption from App Transport
Security. The first version used the app's `URLSession`, which ATS
stopped for any plain-http host but `localhost` (`shop.test` failed
before a request went out), which sent a cookie of `example.com` to its
subdomains, and which carried the cookies through a redirect to another
host (all found in review, 2026-11-27). It goes into
`…/Caches/<bundle id>/PDF/`, each time the page loads it, only when
what comes back is a PDF, refused at once when the server says it is
over 256 MB and cancelled when more arrives, and moved over the file in
one step. The note names the page's address. A PDF a POST made, or one
that cannot be fetched, is WebKit's to show and has no Mark Up; a failed
fetch takes an old cover away, so a newer page is not hidden behind it.
The cover goes when the page goes elsewhere, and a fragment is not
elsewhere: one that names a page (`#page=40`) opens the cover there.
While covered, the web view takes no keyboard (`isCovered`, for Page ·
Source too): keys typed to the hidden page went to WebKit, and ⌘[ was
then Back, which took the cover and its note away (found in review). A
link in the PDF loads in the tab, where its sign-in is, and another
app's link is asked about, as on the page. Files are swept at launch
and when a tab makes one, by name, skipping those tabs hold, once an
hour old.

## Off, something changes, on again

The owner's report (2026-11-25): mark-up turned off, a scroll, mark-up on
again, and sometimes the marks were not where they belonged. Turning it
off takes the layer and the adapter's observers away, so whatever changes
meanwhile is heard by nobody. A scroll alone was not it. Measured for
every kind of preview, a scroll while off (40pt, a screen, out of view and
back, at the top and far down, glided and jumped) left every mark on its
content within 0.5pt from the first frame the layer drew. What did move
marks, each measured the same day in throwaway harnesses (the real views,
adapters and layer in a clear window; the ink read from the layer's own
sublayers at the end of every turn of the run loop, which is what the
window server is told; the content found again by its pixels in a picture
of the preview, or for a page by asking the element):

| Kind | What happened while off, or on | Before | After |
| --- | --- | --- | --- |
| Source | 3 lines added above the marks while off | 57pt (3 rows) above their lines, for good | on them |
| Source | The same while on | 95pt (5 rows) above: another line that read the same | on them |
| Source | 2 functions removed above, while on | 228 and 266pt below | on them |
| Markdown | 3 paragraphs added above while off | 226 and 395pt above their paragraphs, for good | on them |
| A page | A paragraph added above two drawn areas | 76pt above their words | on them |
| A page | A picture arriving late above them | 180pt above | on them |
| A page | ⌘+ to 1.5 with drawn areas 1,500pt down | 195 and 209pt off their paragraphs | on them |
| A page | The window made narrower | up to 204pt off | on them |
| A page | A fixed header sliding away over 300 ms | its mark left 30pt off | follows it |
| A page | The same, mark-up turned on 60 ms into the slide | 10pt off, for good | follows it |
| A page | A button moved 50px by a CSS animation, or by a script's after a scroll | 50pt off, for good | follows it |
| A page | A scroll while off, on a page whose main thread is busy | 40pt off for a frame (17 ms), then right | not drawn, then right |
| An image | A resize, a tab behind another, the view made anew | on it | on it |

"For good" is until the next scroll or change that happened to be heard.

Three causes, and what changed:

- **A file's marks were not looked for again when the layer came back.**
  The adapters only heard of a rewrite while they were listening. After
  Esc mark-up is off with the note kept (after a copy too, until
  2026-11-30), and the agent working beside it edits that very file. For Markdown the document says where its
  blocks are before the new layer is in its window, so nothing was heard
  after either. Now `activate` looks for every mark's row or block.
- **A row was known by its text alone.** In code the nearest line that
  reads the same is often another one. Now by its neighbours too
  (`MarkAnchor`).
- **A page was only asked when it scrolled, resized or changed itself.**
  It moves things without doing any of those, and a drawn area was tied
  to whatever held all of it, which is often the column. Now the script
  looks while something moves (`follow`), an area follows the block under
  its middle, and the last report is forgotten when mark-up is turned on.

Two traps for the next person. A fixture whose lines all differ: the first
tests numbered their lines, every one unlike the rest, and a mark found
its line every time. And looking for this in the scroll: what changes
while mark-up is off is the file or the page, and a harness that only
scrolls finds every mark in its place.

Also checked, and right before and after: the type size changed while off
(the same placement as changed while on, for source, Markdown and a page),
a tab kept built behind another and one made anew, a file rewritten while
on, scrolling with mark-up on a step at a time (Markdown in 25pt steps and
in jumps of thousands of points, source in 13pt steps: 0.2pt at most, one
turn of the run loop after each step), and a document with pictures in it.

## When it ends

There is no lock on the header. When what was marked up goes elsewhere,
mark-up ends and the marks and the note are dropped (`MarkupSession.end`):
a new address or a route change (`webView.url`; a `pushState` route is no
load, so it cannot wait as a page's own load does), a load committed
(`didCommit`, which a reload is, by the person or by the page once the
note let go), a load that failed (the page is behind
a notice then, where mark-up could be neither seen nor turned off),
Page · Source, the page's process dying, the tab closing (its source's
mark-up with it: an open note's folder is one the sweep skips); and for
a file, another of Diff · Source · Rendered
(`PreviewContent`, and `MarkupSession.prepare`), its tab or window
closing. A file rewritten on disk is not elsewhere: the marks stay, each
where its line or block now is, and a diff emptied by it keeps its note
(see "A file"). One rule covers what the person does and what a page does
by itself, which nothing could lock anyway.

A new fragment alone is not a new address (`BrowserAddress.isElsewhere`).
WebKit reports a new fragment, `replaceState` and `pushState` only as a
new `url`, never as a load (measured 2026-11-26), and a docs site
rewrites the fragment as the page scrolls past its headings: without
this, scrolling with mark-up on ended it. A new path or query ends it.

Esc only turns it off (`turnOff`): the note is kept, and turning mark-up on
again finds it. ⌘A then ⌫ in the note clears it. A copy (Return or
⌘Return) turns it off too, and the note is done with: turning mark-up on
again starts a new one (`sent`, dropped in `turnOn`). Not dropped at the
copy itself, which would empty the bar and take the marks while the layer
is still fading out. The tool in hand stays. A note changed while the
pictures were being written (words, a mark made or moved) was not sent as
it is, and keeps; told by what it holds, not by a count of edits, so a
letter typed and taken out again does not keep a note already sent. Until 2026-11-30 a copied note
was kept until the page loaded again, and a copied note holds no reload,
so whether it was there next time was whether the agent's edit had
reloaded the page (a `file:` page, a dev server's full reload) or not
(CSS, a hot update): it came and went at random to the person.

Turned off over a page, the layer fades out (`leave`) and is in its window
for that moment, taking no click (`isLeaving`: no hit, no press). A click
on the page then came to the layer, was swallowed, and picked an element
for a mark the session would never add, which the page's script kept
(found in review, shown in `MarkupOverlayTests`, 2026-11-27).

A copy still being made when mark-up ends lands nowhere, even once a
newer copy has started: each copy takes a number and `end` moves it on.

While a copy is being made a small spinner stands in for the key of the
button it was made from, "Copy" or "Claude" staying beside it, and the
other button dims (`isCopying`, which tells every layer's bar when it
changes, `copyIntoPrompt` for which of the two, and
`NoteActionButton.busySlot`). With no key shown it takes the button's
middle. It was the system's small spinner over the whole blue button at
first, which the owner found too big for it. On a page that is most of a
second: WebKit renders the whole page as a PDF, and the picture of the
whole is drawn and encoded from it. Until 2026-11-29 nothing told the bar
the copy had started, so the spinner was built and never shown.

**⌘Return puts the note in the agent's prompt** instead of on the
clipboard (`copyNote(intoPrompt:)`, `MarkupSession.agentPrompt`,
`AppDelegate.agentPrompt(for:)`). The same note, made the same way, typed
into the terminal of the session the note's window shows, as ⌘Y types a
prompt: a paste, bracketed when the program asked for that, and **never
Return**. That terminal comes to the front of the main row and gets the
keyboard. Where typing in would do the wrong thing the note is copied as
Return copies it: a preview window (no session), no agent running (a shell
would hold the note as a command line), an agent asleep, an agent that
does not say what it is doing (`SessionManager.reports`: no OSC 7501 in
this run), or one asking something (`SessionManager.isAsking`: it said
`blocked`, or a "needs input" stands), where the text could answer it.
Only a reporting agent's question can be seen with its session in front:
any other "needs input" is cleared by looking at the session, which the
person is, so a note could land in Gemini CLI's or aider's permission
prompt and answer it. So those agents, and an older Claude Code or Codex,
get a copy and no button. A working agent is typed
into: the note waits in its input. The session is taken at the key
(`MarkupSession.agentSession`) and asked about again when the pictures are
done (`agentPrompt(window, id)`): it must still be the one in front, its
agent still running, awake and not asking, or the note is copied. Taken
only at the end, a switch to another session during the second a page's
picture takes put the note in that session's agent (found in review,
2026-11-29). The button is not there while the agent is asking, since
⌘Return would copy; a question raised with the bar already up is caught
by the second look. The header's checkmark ("Copied") shows only when the
note went on the clipboard. The note's text view takes ⌘Return as a key equivalent,
before the menus (`NoteTextView.onCommandReturn`).

## The note

`MarkupSession` is one per preview, beside its find. It holds no view: the
layer comes and goes with the tab, the session stays.

**The note's text says which marks exist.** A mark is a chip in the text
(`MarkChipAttachment`), so deleting the chip removes the mark and undoing
that brings both back (`textStorage(_:didProcessEditing:…)`), with nothing
kept in step by hand. A number is never reused while its chip can come
back. With every chip taken out (Clear, or ⌫ on the last one) the count
starts over at 1, and only when the next mark is made: that is when the
cleared marks are let go, with the undo that could have brought them
back. It started over at the press, before the preview had said whether
anything was under it, so one click on nothing after Clear took the
note's whole undo (found in review, shown in `MarkupOverlayTests`,
2026-11-27).

**What the bar is made of.** One card (`MarkupNoteBar.card`): the
`.popover` material, over it a ground of the page's raised colour at 86%,
one hairline for an edge and a shadow under it. The card's layer is what
cuts all of it to the bar's shape (16pt continuous corners) and carries the
edge as its border, so the material, the ground and the line end on the
same pixel. The edge is one pixel of the screen it is on (`1 /
backingScaleFactor`), black or white at 16%. The shadow is set through the
view's `shadow`: AppKit owns a view's layer and puts a shadow set on the
layer back to none, which is why the first bar had no shadow at all. At
the row's end are Copy and, while a reporting agent is running awake in
the session the window shows, a button named after it ("↑ Claude",
"↑ Codex", "↑ opencode": `AppDelegate.agentName`):
`NoteActionButton`, grey (`Chrome.selectedFill`, a step up under the
pointer and again pressed), 28pt high with 8pt corners, each with its key
in it as a menu row has its shortcut (12pt, tertiary). Its words, glyphs
and keys are `Chrome.textOnGlass` and its three siblings, not the
system's label colours: the bar is inside the window's glass, where a
view's appearance is the vibrant one, and there the tertiary label colour
is an opaque 25% grey made to be blended with the glass. Drawn plainly on
the button's fill (about 33% grey in dark), the keys came out darker than
the button and could not be read; a test window with no glass, plain dark,
drew them right, which is how three renders passed while the app was
wrong (2026-11-29). In a narrow column
the keys go first, then the words, leaving each its 14pt glyph. Neither is
pressed by a key: Return and ⌘Return are the note's. Copy was the system's
default button until 2026-11-29, which drew it blue, the only blue button
in the app, and took Return from the whole window: the key window offers
every key to its views before the first responder, and a key that climbs
the responder chain to the window presses its default button, so Return in
the address field, the find field or a terminal in another split copied
the note instead (found in review, shown with the real bar in a harness,
2026-11-26). The agent's button is asked for at every `update` (a
keystroke, a mark, the bar put in a window), so an agent started while the
bar is up shows at the next one. The bar floats 16pt from the preview's
edges (12 in a column under 420pt), 640pt wide at most.

It was the system's glass (`NSGlassEffectView`) for a day, and is not any
more (`docs/decisions.md`, 2026-11-25): glass let a page's text through as
a smear behind the note's own, and its rim is soft by design where the
owner wanted an edge.

**The words are read against the ground, not against the material.** A
material alone lets a page's text through: seen by the owner over a README,
and again in a capture with a paragraph under the bar. At 86% a little of
the page still shows, which is what says the bar floats.

**The pointer over the bar is the arrow** (a cursor rect over the whole
bar; the text keeps its I-beam). The preview around it has the crosshair,
and a button has no pointer of its own to put back.

**Over rendered Markdown the bar lines up with the reading column**: the
column and the bar's own 16pt padding more either side, so the note's
words start under the document's and the bar stands a little proud of the
text (`MarkupSurface.readingColumn`, which only the Markdown adapter
answers, from any built block's frame; `MarkupOverlayView.barSpan`). In a
window too narrow for that it is centred. Elsewhere it is centred, 640pt
at most. The column is asked for on every report from the adapter and
compared with where the bar is. The first version compared it with the
column the bar was last laid out to, which was the stale one, so the bar
took its place only at the first scroll. Measured in the real Markdown
mount at 380, 640, 900 and 1,300pt on 2026-11-25: in place from the first
look, and unmoved by a scroll.

**The caret of a note come back to is at its end.** A layer made anew has
a text view made anew, whose caret is at the start, and a new mark's chip
goes where the caret is: after Esc and back, or a tab come back from
behind another, every new mark landed before the sentence (found by a run
over a page, an image and Markdown, 2026-11-25).

**A chip can be clicked.** It is selected as one character is (⌫ removes
it, typing replaces it), and its mark is brought into view if it is not
(`MarkupSurface.reveal`). A new mark's chip goes in after what is
selected, never in place of it: a drawing is not typing, and with a chip
selected it would otherwise delete the mark that chip stood for (found by
the first trial of the click, 2026-11-25).

What is brought into view is **the mark's own box, into the part of the
preview the note bar leaves showing** (`MarkReveal`): the layer passes how
much of the bottom the bar covers, from the bar's top down. A mark wholly
there already does not move. One that is not is centred in that part; one
larger than it shows its top-left. A page does this in its script, in each
scrolling box and same-site frame around the mark and then the window,
eased (at once with Reduce Motion), and counts a fixed or sticky header or
footer the mark is not inside as covering what is under it. A table and a
document scroll at once. A Markdown block that is not built has no frame:
the document's scroll reader takes it to the middle
(`MarkupViews.revealBlock`, not eased), and the mark is placed exactly when
the block reports its frame, within a second of the click.

The first version brought the thing a mark is tied to into the whole
view: a page `scrollIntoView` on the element, a table the row a third of
the way down, Markdown the block to the middle. Measured with the real
views and a real mouse-down on the chip (2026-11-25), that failed in four
ways. A box drawn on a page was then tied to the element that holds all
of it (it now follows the block under its middle, see "Off, something
changes, on again"; the box's own place is still what is revealed),
here a 3,512pt article, and centring that left the box 350 to 1,300pt
above the view, even when it had been in view. A mark under the note bar,
or under a page's fixed header, was inside the view and nothing scrolled
(a paragraph 10pt under a 48pt header; a line's mark wholly under the bar).
A table's mark over eight lines whose first line showed was left with the
rest under the bar, and Markdown centred a 1,262pt code block with the
mark near its foot 300pt below the view. And a page's element hidden in
its scrolling box or frame while the box was on screen counted as in view.
Not causes, measured the same day: a resize (the page is measured at the
click), page zoom 1.5, a second click while the first scroll eases, and
the click itself (a chip is hit at both edges, on any line of the note).
An eased `scrollTo` for an unbuilt block was tried and dropped: it went on
past the exact placing and left the mark 130pt lower.

After the change, over a page (a fixed header, a scrolling panel, a frame,
800 and 420pt wide, zoom 1 and 1.5), a source table and rendered Markdown
(700 and 460pt), every mark ended inside that part, centred within 2pt
where it moved, and a mark already there did not move. A Markdown block
not built was in place 8 ms after the click. Those are off-screen
windows with events handed to the views; how the eased page scroll looks
under a hand was not seen.

**A selected chip looks like a selected token**, as Mail's address tokens
and `NSTokenField` do: solid in its mark's colour, its number and name on
it, and no selection painted behind or around it. The system's selection
was a block of the line's height and the chip's width with its gaps, with
the capsule floating in it; the owner did not like it. A chip is drawn by
its own cell (`MarkChipCell`), which asks the text view whether its
character is selected, and the note's layout (`NoteLayoutManager`) clips
the chips out of every selection fill, so words in the same selection
keep the system's highlight. This holds for a chip clicked alone, a
dragged or Shift-arrow range with words in it, and ⌘A. A change of
selection, of first responder or of key window redraws the chips it
touched (`NoteTextView.setSelectedRanges`), since a cell is not drawn
again for a change of selection alone. What selection means is unchanged:
typing replaces a selected chip and ⌫ removes it.

The colours are `MarkDrawing.chip(_:selected:emphasised:)`, pure and
tested. Selected where typing would go: the mark's colour, solid, with
white words where white has 3:1 on it and near-black where it does not.
Measured on macOS 27, light and dark: white is 3.2 to 4.2 on red, blue,
purple and pink, and 1.9 to 2.3 on orange, green and teal, which get
black (over 9). No mark colour reaches 4.5 with white. Selected in a window
that is not key, or with the keyboard elsewhere: the fill at 40% with the
label's colour for the words, as the system dims a selection it is not
acting on (at 50%, white on orange, green and teal in the dark was under
4.5 over the bar). One trap found on the way: `fillBackgroundRectArray`
hands over the layout manager's own scratch array, and asking it for a
chip's rect first wrote over the selection's rects, so the selection was
filled over that chip alone. The rects are copied before anything else.

**The pointer over a chip is the arrow**, since a chip is clicked and not
typed into; over the words and the gaps between them it is the I-beam
(`NoteTextView.cursor(at:)`). It is set on every move over a chip, and the
text view's own handling of the move is skipped there, since that is what
would put the I-beam back. The arrow covers the chip's 3pt clear edges
too.

A chip has 3pt of clear room either side, as part of itself, so two chips
or a chip and a word do not touch. A chip that starts a line has none
before it (`MarkChipCell.cellFrame(for:…)`, which the typesetter asks with
the chip's place on the line), so its capsule starts where the words of
the other lines do; with the room it stood 3pt in from them, which the
owner saw. The text is lifted to the middle of its
line: a line is 22pt to hold a chip, the caret is as tall as the line, and
with the text at the line's foot the caret stood well above it.

**Every line has its baseline where a line of words has it**, 19pt from
the line's top before the text's 3pt lift (`NoteLines`, the layout's
delegate). The typesetter put a line with a chip on it 3pt higher, at 16,
though the line stayed 22pt: the
chip counted as taller than the words. The words on that line rose with
it, so in a note of several lines the gaps between lines of words were
25pt after a chip's line and 19pt before one, the chip touched the line
above (it stood 1pt over its own line's top), and the caret, drawn at the
middle of the line, was 3pt low against the words. Measured with the real
bar in an off-screen window on 2026-11-26, before and after: every line's
words 16pt down from its top, every chip from 2pt under its line's top to
its foot, so two chips one above the other are 2pt apart (they were half
a point).
A chip's own words sit on the sentence's baseline; they were a point
under it. The system's `NSTokenField`, drawn the same way as a reference,
keeps its lines evenly spaced with tokens on them, and stands a token
that starts a line about 4pt in, which here was the thing seen as wrong.

The bar's padding was measured too and left as it is: the first line's
box starts 14pt under the bar's top (its words' ascenders at 17.6, a
chip at 15.4), the tools start 8pt under the last line's box, and they end
10pt over the bar's foot, where their glyphs end about 17pt over it, which
is what the eye compares with the words above.
`NoteTextView` also draws the caret itself at the text's height, which a
text view honours when a subclass draws it; whether macOS 27's own caret
view does was not seen, since a caret shows only in a key window.

A trash button clears the whole note while there is one and the row has
room for it; it is an edit of the text like any other, so ⌘Z brings it all
back. A press on the bar beside the text puts the keyboard in the note.

To look at the bar as it is really drawn, an off-screen `cacheDisplay`
render is not enough: it shows no material and no shadow. A window kept
off the edge of every screen, read back with `CGWindowListCreateImage` for
that one window (through `dlsym`: the SDK marks the call unavailable, and
for a window of one's own it needs no Screen Recording permission), shows
both. That is how the missing shadow was found (2026-11-25).

The bar is `MarkupNoteBar`: an `NSTextView` on an explicit TextKit 1 stack
over the session's `NSTextStorage`, so undo, spelling, dictation and input
methods are the system's. It has its own `UndoManager`, for the reason
`CommitMessageEditor` gives, and takes ⌘A, ⌘C, ⌘V, ⌘X and ⌘Z itself, since
those are the terminal's in `wortel.conf` and not on the menu. Return in
the note copies, ⇧Return and ⌥Return make a line, Esc goes back one step (see
"The tools"). Pasting is plain text only, and Writing Tools are off: both
would put a chip in the text with no mark behind it, or take one out.
`NoteTextView.paste` reads the words off the clipboard and types them in
itself, as one edit. Until 2026-11-30 it handed over to the system's
`pasteAsPlainText`, which with `.string` the only type the note reads
does nothing at all (the same mismatch as for drops, below): ⌘V, Edit ▸
Paste and the context menu's Paste put nothing in the note (the owner's
report; measured in a bare text view, and shown through the window in
`MarkupOverlayTests`).

Nothing can be dropped into the note, which is what keeps a chip from
being dragged into words. A text view takes a drop only in a type it both
reads and lists as a drop type, and the note reads words as
`public.utf8-plain-text` where the system's list names them by the older
`NSStringPboardType`. So a selection with a chip in it, dragged within the
note, slides back; dragged out it is words, as ⌘C makes them. Checked on
2026-11-27 with the real bar, its own `dragSelection` and drop methods:
nothing changed. With drops let in, the chip landed as its name and its
mark was gone, so a change that lets drops in has to carry the chip.

The undo stack outlives a bar while another bar is on the note. A tab
moving rows has its new layer up before the old one goes, and the old
bar's going cleared the undo the new bar was already using. A text view's
undo edits the text through whichever text view is on it when it runs:
measured 2026-11-27 with two text views on one text and zombies on, undo
went through the second after the first had gone and asked nothing of the
first. The last bar to go still clears it.

## A mark that has left the view leaves a pin

A badge sits on its mark's corner, and is held inside what the mark may
show in (`MarkBadge.spot`). While any of the mark shows, it is the circle
it always is, at the edge if the corner is past it. Once none of the mark
shows, the badge stays at the edge the mark left by and becomes a pin: a
drop, the circle with a point (`MarkBadge.point`, drawn under the badge by
`MarkLayer`), 15.5pt from its middle to its tip and 3pt clear of the edge.
The point is toward the nearest of the mark, not its corner, so a mark
straight above is pointed straight up at however wide it is, and one
inside a box that scrolls sideways is pointed at sideways.

A press on a pin brings its mark into view, with any tool in hand: the
same `reveal` a chip's click asks for. So a drawing cannot begin on a pin.
Only on a pin that is drawn: a mark whose content is gone is hidden, and
its pin stayed where it last was, invisible, taking presses (and over
Markdown scrolling back to where the block had been). `pinned(at:)` asks
only the marks that are shown (found in review, shown in
`MarkupOverlayTests`, 2026-11-27).

A pin for a mark below the view is kept above the note bar, which floats
over the foot of the preview: under the bar it pointed at nothing anyone
could see. Only a pin the bar is over (its circle, and its point where
that reaches sideways): the bar does not span the view, and a pin beside
it stays on the bottom edge. Every pin was
lifted to the bar's height at first, and with a few lines in the note,
pins left and right of the bar hung in the middle of the page, at no
edge at all (the owner, 2026-11-29). Only the ink is cut off where its content is (`MarkLayer`
cuts a sublayer of its own); a badge is always whole. A picked element's
outline is drawn just outside it, so on a side where the element meets
the edge it is cut off at (the last row of a card that clips, a header
flush with the window) the whole stroke was outside and that side
vanished: there it runs just inside instead (`MarkDrawing.outlineRect`,
the owner's report, 2026-11-30). A side the element goes on past the
edge by is still cut, which says it goes on. Where what the mark
may show in is too small to hold it, 37pt each way for a pin and 20pt for
a circle, the badge stands in as much of the view round it as it takes,
above the bar where there is room (`MarkBadge.spot`, `seen`). A mark in a
box that clips, a card or the window drawn on wortel.sh, leaves with its
box: what was left of the box at the top of the view was a strip a few
points tall, the pin in it showed its point and not its number, and once
the box had gone there was no pin at all (the owner, 2026-11-26). Measured
then over the built site and a fixture page, 900 by 700 and 1400 by 900,
light and dark: a mark in the hero's window with the stage's last 8pt at
the top, and with the stage gone, a pin cut to 0% before and whole after;
a mark in a 180pt card that clips the same; marks on a fixed header, a
sticky heading and the page itself unchanged. And pins that would sit on one another are lined up side by
side along their edge, the lowest number keeping its place
(`MarkupOverlayView.spreadPins`): marks drawn down one side of a page all
leave by the same place, and a pile of pins shows one number. A pin that
lining up slides under the bar goes up over it, and one slid past the
bar's end goes back down to its edge, then lines up again in that row.
A pin that moved is aimed at its mark again from where it now stands, and
a row stops at the view's right edge, where its last pins pile up rather
than run out of sight.

Circles at the edge were what there was first. Scrolled past a few marks
they were a row of dots along the header that said only that marks were
somewhere (the owner, 2026-11-25, who asked for a drop). The shape was
drawn to a picture at every angle and looked at: sides that leave the
circle along the circle's own direction, so there is no shoulder, and
arrive at the tip from outside the straight line to it, so the drop is
full and not a flame. Not seen in the app. The pictures that are copied
keep circles: nothing is out of view in a picture.

## The tools

Five, in a row along the bottom of the note bar with Copy at its other end
(`MarkupTool`, `MarkupNoteBar`): a box, the pen, an arrow, a highlighter,
and after a divider the one that moves a drawing (over the screen the
order differs, "The screen"). Tab and ⇧Tab step through them. The box is first and is
what is in hand to begin with: most marks say "this area", and a box says
it exactly where a hand's loop is rough. They are the chrome's own
glyph buttons (`HoverFillButton`: 28pt, 8pt corners, a 14pt glyph), the one
in hand lit. The tool is the session's, so it is still in hand when a tab
comes back.

- **A pen is how an area is drawn**, and the mark remembers which
  (`Mark.pen`, `MarkPen`). The pen and the highlighter keep the hand's own
  line, a box its two corners, an arrow its two ends
  (`MarkStroke.points(for:drawn:straight:)`), and `MarkStroke.path(for:through:)`
  makes the line of them, for the layer on screen and for every picture
  alike. A highlighter is 14pt wide at 35%, its ends cut square. A box is
  the pen's solid 3pt line with 4pt corners. It was a 2pt dashed line for
  a day, to tell it from a picked element's solid outline; the owner saw
  both and kept the solid line (`docs/decisions.md`, 2026-11-25). What
  still tells the two apart: a picked element's outline is 2pt and sits
  just outside the element, and its badge is on the element's corner; a
  box is 3pt, drawn where the hand put it, with its badge where the drag
  began.
- **Shift straightens** the pen, the highlighter and the arrow: a line in
  steps of 45 degrees. It does nothing to a box being drawn: an area does
  not need to be square, and a rectangle says it as well (the owner,
  2026-11-25). Resizing a box by a handle is different: there Shift keeps
  its proportions, as it does everywhere on a Mac.
- **Space carries the stroke being drawn**, as in a design tool: held
  mid-drag, the box keeps its size, the arrow its length and angle and the
  pen's line its shape, and they go with the pointer, whole inside the
  layer; let go, the drag draws on from there. Every point of the press is
  moved by what the pointer moved, so the last one stays under it (until
  the layer's edge stops the stroke) and nothing jumps (`MarkupOverlayView+Space.swift`). The keyboard is the
  note's, so Space is heard by a local key monitor that lives from the
  press until Space comes up, past the mouse-up: a key held a moment
  longer than the button repeats, and each repeat typed a space into the
  note. Only a Space that went down in the press carries. One already
  held when it began typed its first space before the press, but its
  repeats are taken from the first one in the press until it comes up,
  and it carries nothing: the press draws (until 2026-12-01 they typed a
  row of spaces into the note). One still down from the press before is
  not typed either, and carries nothing. A press
  that has not left its click is not carried (its mouse-up would pick what
  is under the moved point), though the Space is still taken, since press,
  Space, then move is the natural order and the carry starts once the drag
  has left its click. A carry is measured from where it began, so a stroke
  held at the layer's edge is back under the pointer's offset as soon as
  the pointer is, with no drift for the overshoot. A window losing the
  keyboard lets the monitor go, since the key would come up elsewhere, and
  it is not put back if the window is key again before the mouse-up: Space
  then types into the note for the rest of that drag. Known limits: let go
  of Space with the stroke held at an edge and the drag draws on from the
  pointer, so a box or arrow takes up what the pointer overshot; Fn or
  Globe with Space is the system's (input source), as ⌘, ⌃ and ⌥ are. Asked for by the
  owner 2026-12-01; checked in `MarkupOverlayTests` the same day with
  events handed to the layer, and by hand the same day.
- **A taken Space still reaches the note through the text input
  system.** The monitor returning nil keeps the key from the note's
  `keyDown`, but `NSTextInputContext` has it too and calls `insertText`
  with a space for every press and repeat, the taken Space as
  `NSApp.currentEvent` (measured 2026-12-01: 20 Space events, 20 spaces
  in the note). The monitor runs before the key is dispatched, so while a
  Space it took is down (`spaceDown`) a Space keyDown being handled is
  that one, and `NoteTextView.insertText` lets in no `" "` while that is
  so (`took`). Matching the events by timestamp was tried first and
  dropped: the input system's copy rounds it. Only the space is refused:
  what a Space ends in an input method or a dead key is the method's, and
  a chip is an attachment and always goes in. ⌘, ⌃, ⌥ and Globe with
  Space are not taken, their repeats included.
- **A mark is called by what it was drawn with**: "area 2", "box 3",
  "arrow 4", "highlight 5", on its chip and in what is copied, and
  `details.json` has it as `shape`.
- **A click still picks an element** of a page with any pen in hand. Only a
  drag draws.
- **A click on an element already picked makes no second mark.** Its chip
  is selected in the note instead (`MarkupNoteBar.selectChip`, scrolled
  into view in a long note), and no number is used: the overlay takes one
  before it asks and gives it back. The overlay names the picked marks
  whose chips are in the note (`MarkupSurface.pick(_:at:unless:reply:)`),
  the script answers `{already: n}` when the clicked element is one of
  theirs, and the adapter turns that into `MarkPick.already`, trusting
  only a number it asked about. Only picked marks count: a drawing is tied
  to an element too, as its anchor, and that element can still be picked.
  A picked mark whose chip was deleted does not count either, so its
  element can be picked again. No reveal: the element was just clicked
  where it is. Checked 2026-11-25 with the real adapter and script over a
  fixture page: the button clicked twice is one mark and the next number
  is still 2, with chip 1 selected; a paragraph with a box drawn on it is
  picked as a new mark, and a second click on it selects that chip; the
  button picked again after its chip was deleted is a new mark.
- **Move** takes a drawn mark by anywhere in its box and carries it. Let
  go, it is tied again to what is under it there (the same call that tied
  it first) and pictured again; it keeps its number and its chip. A picked
  element is not moved: it is where its element is. With Move in hand the
  pointer is the arrow, and a hand over a drawing. While it is carried,
  what moves under it moves under it: the drawing stays with the pointer
  and is let go where it was drawn (`MarkupOverlayView.held`, which
  `place` leaves alone). It jumped back by however far it had been
  carried whenever the marks were placed again mid-drag, a page's report
  or the note growing a line, since setting a transformed layer's frame
  takes the transform off its position; and let go after the content had
  moved, it landed where the content took it (found in review, shown in
  `MarkupOverlayTests`, 2026-11-27).
- **Move also selects and resizes.** A press on a drawn mark selects it,
  and nothing about it changes until the press has travelled 4pt, so a
  click never nudges it. A box, a pen line or a highlight shows a 1pt
  accent outline round its ink and four 9pt handles (white, a 1pt accent
  edge, taken from 20pt around); under 16pt a side only the bottom-right
  one, since four would crowd it. An arrow shows a handle on each end and
  no outline. A corner scales the points about the opposite corner: Shift
  keeps the proportions, Option scales about the middle, and past the
  opposite corner it mirrors. Never under 8pt on its longer side, and a
  line stays as wide as it was. An arrow's end moves alone, in steps of 45
  degrees with Shift. Let go, it is tied and pictured again as a move is.
  The geometry is `MarkStroke.handles`, `handle(at:)` and `resized`, pure
  and tested; the layer only hands the mouse to them
  (`MarkupOverlayView+Move.swift`). The selection is a layer of the
  overlay (`MarkSelectionLayer`), placed again whenever the marks are, and
  is in no picture.
- **Esc goes one step at a time**: what is in hand (a drawing being
  carried, a handle, a stroke) is put back, then the selection is
  dropped, then mark-up is left (`MarkupOverlayView.stepBack`).
- **The pointer on a chip shows its mark**: every other mark stands back
  to a quarter while it rests there (`pointOut`).

Checked 2026-11-25 with the layer mounted the way a file tab mounts it,
events handed to it as the mouse would: a box, an arrow drawn level with
Shift held, a highlighter stroke, the box moved 60 by 40 and pictured where
it landed, and a drag with Move in hand on nothing drawing nothing. And for
selecting and resizing: a click selected the box and did not move it; its
bottom-right handle dragged by (40, 30) grew it by that; Shift kept its
proportions and Option scaled it about its middle; Esc with a handle in
hand put it back, the next Esc dropped the selection, the one after left
mark-up; an arrow's tip moved and its tail did not; the handles moved with
a 34pt scroll.

Not built, from what tldraw does (its select tool's source, read the same
day): rotation, handles on the sides, arrow keys to nudge (the keyboard is
in the note), dragging a copy out with Option, snapping guides, a bend in
an arrow. Known gaps: Shift or Option pressed mid-drag takes effect at the
next movement, since the layer is not the first responder and hears no
change of modifiers; before macOS 15 there is no public diagonal resize
pointer and a handle shows the crosshair.

Tried and taken out (2026-11-26): the pen making a rough loop, box, line
or arrow a clean one on letting go, as Preview's Sketch pen does. It
worked for 94 real loops in 100 at best, and a shape that comes
sometimes is worse than one that never does. What was measured and why
it went is in `../../../docs/decisions.md`.

## What is copied, and where it goes

`MarkupNote.copied` makes the text:

```
Make button "Download for macOS" (/…/Markup/2026-11-25/3/1.png) the same blue as area 2 (/…/2.png)

Page: http://localhost:4321/pricing
All marks: /…/whole.png
Details: /…/details.json
```

- A mark's picture is taken when the mark is made and written at once, so
  a note holds paths and no bitmaps. A picked element's is the element with
  8pt of room, clean. A drawn area's has its ink on it and what is around
  it: 32pt more a side, and never less than 360 by 160 (`MarkStroke.pictured`),
  so the picture can be placed without another.
- `whole.png` is the whole page with every mark and badge drawn on it
  natively (`MarkupPicture.whole`), 1,600 pixels wide at most. Past 12
  screens tall it is the stretch from a screen above the first mark to a
  screen below the last, and the line says "The part with the marks". For
  rendered Markdown it says "What was in view". Whichever it is, a mark
  that is not in the picture is named: "What was in view (area 1 is not in
  it)".
- `details.json` (`MarkupDetailsFile`) has, per mark, its number, colour,
  name, picture and place, and for a page's element its tag, text,
  selector, key styles and HTML; for an area, what lies inside it.
- A second copy of the same note writes `whole-2.png` and `details-2.json`.
- A picture's name is never used twice in a note's folder: a drawing moved
  is pictured again as `3-2.png`, and so is a mark that is 1 again after
  every chip was deleted. A path once copied shows what it showed.

`MarkupStore` puts them in `~/Library/Caches/<bundle id>/Markup/<day>/<n>/`:
no space in the path, no folder macOS asks permission for, and none it
empties by itself. A test copy has a bundle id of its own, so a folder of
its own. A note's folder is removed seven days after its last write, at
launch (with the pasted images) and whenever a new note's folder is made;
the folders of notes still open are skipped. Removed, not moved to the
Trash. Every sweep runs on `MarkupStore.queue`, the one the pictures are
written on. A note's folder is made on the main thread, and makes its
day's folder again on every try, since a sweep removes a day it finds
empty and a day just made is empty until its first note is in it.

Both of those last two come from the first note an agent read, the
owner's, pasted into the session that built this (2026-11-25). The agent
opened all four files unasked and found both places in the file. What it
could not do: find the first mark in the picture of the whole, which the
line called "the part with the marks" and which showed only the second;
and place the second mark from its own picture, which was a loop at a
paragraph's edge and showed half of two words.

## The screen (a prototype)

On `main` since 2026-12-02, in the beta 2026.49.1b1 the same day, and released in 2026.50.1. ⇧⌘M is taken system-wide
(`GlobalHotkey.startMarkUp`, a Carbon hot key like ⌃⌥⌘., so no
Accessibility), on the key that types an m in the layout in use, and again
when the layout changes: by position, a French keyboard's was ",". While Wortel is in front and View ▸ Mark Up can act, it
does what the menu does, through the menu item so a preview window's own
answer counts. Anywhere else it marks up the screen (`ScreenMarkup`).

- **Clear glass over the live screen.** The first version froze a still
  of the screen (`301181ef`); the owner wanted the apps to go on working
  under the marks. Now the display under the pointer gets a clear
  borderless panel of Wortel's on every Space (`ScreenMarkupPanel`), at
  `.statusBar` level: above the Dock and the menu bar, below the tooltip
  and menu windows, so a native tooltip shows over the note bar instead
  of half under it. Not `isFloatingPanel`: setting it puts the level back
  to floating, and the glass was then listed as a window and lit as one.
  The panel never makes Wortel the front app, so the app being marked up
  looks active in its pictures and gets its clicks.
- **The pointer.** A window takes the pointer all over or not at all, so
  a timer at 60 a second (`tick`) decides: the glass takes it with a pen
  or Move in hand, lets it through to the apps with **Use Apps**
  (`MarkupTool.through`), and always takes it over the note bar or for a
  press that began on the glass. Only a pen outlines the window under the
  pointer; the layer's own tracking is always on over the screen, and it
  lit windows under Use Apps until it was told the same (2026-12-02).
- **The tools over the screen** come in another order
  (`MarkupTool.bar(overScreen:)`): Use Apps first, then Move, a divider,
  then the pens. Box is still what is in hand when the glass comes. Tab
  and ⇧Tab step through the tools in the bar's order, round at the ends,
  over a preview as well; the note has no use for a tab.
- **The same layer, note and copy.** `MarkupOverlayView` on the glass,
  with `ScreenMarkupSurface` as its adapter. A click picks the window
  under it (`ScreenWindow.list`: the window server's list, front to back,
  layers 0 up to the Dock's and never the Dock's own windows, since the
  Dock has a window the size of the screen at its level while it shows;
  measured 2026-12-01), as ⇧⌘4 then Space does: `Ikoon window
  "Untitled"`. A drawn mark is on the window under its middle, an arrow
  on the window under its tip (`tie(_:to:at:)`), and it moves with that
  window and is not drawn while the window is minimised, closed or on
  another Space (`follow`). A picked window's picture is that window
  alone (`SCContentFilter(desktopIndependentWindow:)`, no shadow), whole
  even where another covers it; a drawn mark's picture is cut from the
  display without the glass. The picture of the whole is each mark and
  48 points round it, or a picked window and 16 round it, inside the
  screen: one line boxed in a mail client is not the whole inbox. The
  line under the sentence is `Screen: Ikoon, Safari`, and the details
  file has `screen` with the same apps.
- **Leaving.** Return copies and Esc (or ⇧⌘M again) takes the glass away;
  the note is not kept, since its pictures are of other apps, but a copy
  still being written lands first (`end`). ⌘Return types the note into
  the agent of the session in front of Wortel's own window and brings
  Wortel to the front for you to send it.
- **Screen Recording.** Needed for the pictures and a window's title. A
  press without it opens System Settings at the Screen Recording list and
  puts one small card at the foot of its window (`PermissionDragHelp`),
  Wortel's icon, "Drag Wortel into the top list"
  over "under Screen & System Audio Recording" (the list's heading, which
  is "Screen Recording" before macOS 15; the pane has a second list, for
  audio only, so "the list above" did not say which), and ×; the whole
  card is the handle, and its last line says what else the grant gives
  (a tooltip for a day: a panel of an app that is not active shows none).
  A click on it, not a drag, brings System Settings back to the front at
  the pane (through the pane's URL: an app that is not active may not
  hand the front to another since macOS 14), since the card floats over
  windows that have come over System Settings. It sits by System
  Settings' largest window, not its front one: the "Quit & Reopen" alert
  macOS shows after the grant is a window of its own, and the card sat
  on it. A drop the list took closes the card, since until Wortel is
  reopened it cannot see the grant and would wait over that alert. Only
  a drop inside System Settings' window counts: let go on the Desktop or
  a terminal, the icon is taken and nothing is granted. Hidden with ⌘H,
  System Settings hides the card too. macOS's own
  prompt is not used: it is shown once ever, and leaves you at the list
  to find Wortel with its + button. The card appears with System
  Settings' window, under the list's column (or inside the window's foot
  when the screen has no room under it), and follows it. Tried on
  2026-12-02 and changed twice: the first waited for the window and gave
  up after 5 s, so a slow start showed nothing; the second was up before
  System Settings and was a big card of three parts. Now it waits as long
  as System Settings is starting (20 s at most) and goes when the grant
  is on, on its ×, or when System Settings' window closes (closing it
  does not quit System Settings, and the card stayed over the desk).
  One press in several showed no card, with nothing kept to say why;
  the likely case is a System Settings still running with no window,
  which the request for the pane does not always bring back, so a pane
  with no window 1.5 s on is asked for again, once. Each step is logged
  at notice level (`log show --last 1h --predicate 'category ==
  "permission-card"'`, and `"screen-markup"` for the press itself). After PermissionFlow
  (MIT): the drag carries the app as Finder's would, and the card lets
  the pointer through while a drag is on, so it never covers the drop.
  A terminal's grant is shared by every program run in it (macOS charges
  a child to its responsible app), which is the real cost of this, and
  the card says so. Not tried by a hand as of 2026-12-02: the drop into
  the list, and whether a grant needs Wortel restarted before
  `CGPreflightScreenCaptureAccess` says yes.
- **What never goes into the picture** (a review, 2026-12-02). A mark
  whose window left the screen, or that a window has come over since it
  was made (`Tie.under`), is left out of the whole, and the note says it
  is not in it; with none left there is no whole, never the display. A
  picked window is drawn from its own picture over the screen's.
- **The keyboard is the note's, and nothing else of Wortel's** (the same
  review). The app behind looks in front, so a ⌘ or ⌃ key the note does
  not take goes nowhere (`GlassKey`): ⇧⌘W ended a session out of sight.
  The glass takes the keyboard back when Wortel's own command or an agent
  brings a window forward, not when you click elsewhere. AppKit calls
  Wortel active meanwhile, so attention asks `appBehindGlass` too, or a
  session in view behind the glass raised nothing.
- **A copy waits for its pictures** (`awaitingPicture`), four seconds at
  most: Return a moment after a click sent the mark without one. This
  holds for previews too.
- **Odds and ends.** The bar sits above a Dock along the bottom. Hiding
  Wortel leaves the glass. A display unplugged or resized ends mark-up
  and its note. A press that began in an app stays the app's over the
  bar, so a drag and drop crosses it.
- **Not counted.** `MarkupSession.counts` is false: a "screen" place would
  be a change to what wortel.sh/privacy lists.

Tested in `ScreenMarkupTests` with a desk made in the test (a pick, a
pick of the same window again, the desk, the outline of the part of a
window that shows, a drawing that follows its window, a window that
left, a picked window pictured alone, an arrow on the window it points
at, the whole cut to the marks, the copied line), and Tab in
`MarkupTests`. Used by the owner on one display, 2026-12-01 and 02.
Not tried by a hand: a full-screen app's Space, a second display, a
display change while the glass is up, and what the review of 2026-12-02
changed.

## What it costs

Off: a `MarkupSession` per page whose header has been drawn (a flag and
empty lists), one button, one flag check in the web view's pointer methods.
No layer, no script in any page, no message handler, no observer, no timer.

On, with its tab behind another, its column closed or its session not the
one showing: the layer has left its window and let go of everything, the
page's listeners included. A layer put back in a window takes up again
exactly what it let go of (the note's text in its text view, the frame it
follows); the first version took up neither, and a layer put back showed an
empty note that took no typing and no new marks. What stays is the note's text and the names of
its pictures. Off, with a note kept, the page's script holds which elements
the marks are on and nothing runs.

There is no repeating timer anywhere in it. A page's script asks for a
frame at a time while something in the page moves and for 400 ms after
(`follow`), with mark-up on and a mark made; a page that is still is not
looked at.

## Not verified

- The off, change, on measurements above in the app itself. They are from
  harnesses that mount the real views, adapters and layer; scrolls were
  made by setting the scroll position, not by a hand, and the app was not
  driven. Whether the owner's report was one of the causes found is not
  known: none of them needs a scroll.
- How long a real site keeps the page's script looking (`follow`). On the
  fixture it stops 400 ms after the last move.
- A drawn area's block in a page with frames from its own site and shadow
  roots: the code goes through them, and only a plain document was
  measured.
- How the marks follow a page under a hand: a trackpad, a wheel mouse,
  momentum, the bounce at a page's end. The numbers above are from events
  handed to a web view in a clear window.
- The crosshair over a page that sets cursors of its own, and that the
  page stops lighting what the pointer passes.
- Return while an input method is composing (Japanese, Pinyin).
- Return typed in a key window. That the address field, a terminal and a
  view that hands keys on no longer copy was shown by asking the key
  window's key-equivalent pass and its responder chain directly, in a clear
  window that is not key, not with a typed key.
- A layer taken out of its window and put back by the app itself. The
  harness moved the real layer's container out and back, into the same
  window and another; no path in the app that does so was found or driven.
- The note bar's caret and the pointer over it: each needs a key window
  or a real pointer. The bar and the marks were
  captured as really drawn on macOS 27 over a paragraph, light and dark, at
  260, 384 and 640pt, and its corner looked at enlarged; such a capture is
  of an inactive window.
- The pointer over a chip. Which cursor the note would set at a point (a
  chip, its clear edge, a word, a gap, past the line's end) was checked in
  the real file mount on 2026-11-25; the pointer itself, and that it does
  not flicker, need a real pointer in a key window.
- A selected chip in a key window. Captured as really drawn on 2026-11-25,
  light and dark, a chip alone, a range of two chips and the word between,
  ⌘A, and the selection moved off a chip; the solid look only with a
  window that answers `isKeyWindow` with yes, since a capture's window is
  not key.
- The note's even lines with an input method's text being composed, and
  the blinking caret beside a chip that starts a line. The layout was
  read back and captured on 2026-11-26 (a line, the owner's two lines, a
  note that starts with a chip, six lines, a chip selected, ⌘A); nothing
  was typed by a hand.
- A note past six lines, typed by a hand: that it scrolls under a
  trackpad, follows the caret, opens at the caret when its layer comes
  back, and keeps a place scrolled back to through a resize. Tested on
  2026-11-27 with the note's own text view in a window that is never
  shown. Until then its text view never grew past the box (its largest
  size was zero), so the words ran on below the bar and nothing scrolled.
- That Claude Code and Codex each read a picture from the cache folder
  without asking.
- In the app, as of 2026-11-26: ⌘[ from the note moving between areas, a
  held reload not starting after ⌘R or a link, and the note over an
  emptied diff. The first two were read through and the WebKit order
  measured in a harness; the third is tested with a real document but not
  with the layer drawn over it.

- In the app: mark-up over a PDF under a hand (a trackpad's scroll and
  pinch handed on through the layer, the crosshair over PDFKit's text),
  and a browser tab on a PDF from a server. The adapter, the preview and a
  note made through the layer and copied are tested against PDFKit's real
  view in a window that is never shown (`MarkupPDFTests`), and the fetch
  against a server the test answers for; WebKit's side was measured in a
  harness on 2026-11-27.

## Known limits

- A frame from another site is picked as one thing.
- The note takes the keyboard, so the page sees a blur: a menu that closes
  when the page loses focus cannot be marked open.
- A mark on content that scrolls under a sticky header draws over the
  header.
- A chip's click cannot bring a mark into view inside a frame from another
  site, or past the side of a view that does not scroll sideways (a box
  drawn in a wider window): it is moved up or down only.
- The last of a page sits under the note bar when scrolled to its end.
- A script's own animation that nothing announces (started by a timer:
  no scroll, no change to the page, no event) is followed from the next
  thing that is heard, not from its start. Measured 2026-11-25: a button
  moved 50px that way keeps its mark 50pt off until then.
- A mark on a line or a block that reads the same as others, with every
  neighbour rewritten too, is not drawn.
- Marks and notes are memory only, gone after a relaunch.
- A drawn area on a PDF stays where it was on its page when the PDF is
  built again, whatever moved there. A picked line follows its words, and
  is lost when they were changed.
- A PDF in a frame of a page, not the page itself, is WebKit's, and is
  marked up as the page's one element.
- A PDF with turned pages (`/Rotate 90`) keeps its page through a
  rebuild, not its place down the page.
- A browser tab's PDF from a server is covered once it is fetched again:
  read in WebKit's view meanwhile, the cover opens on page 1 (or the page
  the address names). WebKit's scroll in its PDF is not the app's to read.
- The same PDF in two windows has one find between them, as a file has:
  the matches are marked in the window that searched last.
- In a file, a mark does not follow a code block or a wide table scrolled
  sideways inside a Markdown document, and a paragraph rewrapped by a
  narrower window moves under its mark.
- A file open in two sessions has one note between them, as it has one
  find. With both in view at once (two windows, or two splits) the marks
  are drawn over one of them, the one last used, and the other shows the
  note with no marks until it is pressed, scrolled or brought to the
  front. Not tried by hand in the app: the tests drive two layers and two
  tables in windows that are never shown.
