//
//  SwitcherView.swift
//  OmniSwitch
//
//  Copyright (C) 2026 Orbit
//
//  This program is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 3 of the License, or
//  (at your option) any later version.
//
//  This program is distributed in the hope that it will be useful,
//  but WITHOUT ANY WARRANTY; without even the implied warranty of
//  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//  GNU General Public License for more details.
//
//  You should have received a copy of the GNU General Public License
//  along with this program.  If not, see <https://www.gnu.org/licenses/>.
//

import SwiftUI
import AppKit

/// Mouse click action collection: injected by OverlayController, reusing the same execution logic as keyboard hits.
struct SwitcherActions {
    var selectApp: (AppEntry) -> Void
    var selectWindow: (WindowInfo) -> Void
    var pasteClip: (ClipboardHistory.Item) -> Void
    var pasteSnippet: (Snippet) -> Void
    var openLink: (QuickLink) -> Void
    var runCommand: (Command) -> Void
    var enterClipboard: () -> Void
    var enterSnippets: () -> Void
    var enterLinks: () -> Void
    var enterCommands: () -> Void

    static let noop = SwitcherActions(selectApp: { _ in }, selectWindow: { _ in },
                                      pasteClip: { _ in }, pasteSnippet: { _ in }, openLink: { _ in },
                                      runCommand: { _ in },
                                      enterClipboard: {}, enterSnippets: {}, enterLinks: {}, enterCommands: {})
}

/// Two-level switching panel (state machine described in SwitcherViewModel):
///  - First screen `.apps`: top area shows App grid; bottom area shows paste zone split into left/right columns, **directly tiling the most recent items** (numbered 1, 2, 3…).
///    Entry key acts as prefix: entry key + number for direct selection (V, 1); press the entry key twice (V, V) to enter the second layer. Mouse clicks on cards are equivalent to keyboard input.
///  - Second screen `.windows / .clipboard / .snippets`: full grid, select by index or click, ⌫ to go back.
struct SwitcherView: View {
    @ObservedObject var viewModel: SwitcherViewModel
    var actions: SwitcherActions = .noop

    /// Number of items directly tiled per column on the first screen (rest go to the second layer).
    private let firstLayerCount = 4
    /// The link row is wider, so it can tile more items.
    private let linkFirstLayerCount = 6

    var body: some View {
        VStack(spacing: 0) {
            header
            if viewModel.stage == .apps && !viewModel.screenRecordingGranted { permissionBanner }
            Divider()
            GeometryReader { geo in
                ZStack {
                    switch viewModel.stage {
                    case .apps:
                        appsScreen(geo.size)
                            .transition(.scale(scale: 0.94).combined(with: .opacity))
                    case .windows:
                        if let app = viewModel.drilledApp {
                            windowsGrid(app, geo.size)
                                .transition(.scale(scale: 1.06).combined(with: .opacity))
                        }
                    case .clipboard:
                        clipboardScreen(geo.size)
                            .transition(.scale(scale: 1.06).combined(with: .opacity))
                    case .snippets:
                        snippetsScreen(geo.size)
                            .transition(.scale(scale: 1.06).combined(with: .opacity))
                    case .links:
                        linksScreen(geo.size)
                            .transition(.scale(scale: 1.06).combined(with: .opacity))
                    case .commands:
                        commandsScreen(geo.size)
                            .transition(.scale(scale: 1.06).combined(with: .opacity))
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.06)))
    }

    private func up(_ c: Character) -> String { String(c).uppercased() }

    /// When text is too long, keep only the head and tail: first `head` characters + … + last `tail` characters.
    private func middleTruncated(_ s: String, head: Int = 24, tail: Int = 12) -> String {
        let flat = s.replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if flat.count <= head + tail + 1 { return flat }
        return "\(flat.prefix(head))…\(flat.suffix(tail))"
    }

    // MARK: First Screen (top App grid + bottom 2x2 grid: Clipboard/Snippets + Links/Commands)

    private func appsScreen(_ size: CGSize) -> some View {
        let pasteH: CGFloat = 150
        let bottomRowH: CGFloat = 100
        let bottomTotalH: CGFloat = pasteH + bottomRowH + 26
        let topH = max(120, size.height - bottomTotalH - 54)
        return VStack(spacing: 0) {
            appsGrid(CGSize(width: size.width, height: topH))
            Divider().padding(.horizontal, 20).padding(.vertical, 11)
            pasteBar()
                .frame(width: size.width, height: pasteH)
            // Second row: Quick Links (left) + Custom Commands (right)
            HStack(alignment: .top, spacing: 16) {
                linksBarCompact()
                commandsBarCompact()
            }
            .padding(.horizontal, 20)
            .frame(width: size.width, height: bottomRowH)
            .padding(.top, 10)
            .padding(.bottom, 16)
        }
        .frame(width: size.width, height: size.height)
    }

    private func appsGrid(_ size: CGSize) -> some View {
        let m = gridMetrics(count: viewModel.apps.count, in: size)
        return gridLayout(viewModel.apps, in: size, metrics: m) { app in
            Card(pid: app.pid,
                 title: app.appName,
                 keyText: app.letter.map { up($0) } ?? "",
                 countBadge: app.isMulti ? app.windows.count : nil,
                 thumbnail: viewModel.thumbnails[app.windows[0].id],
                 metrics: m,
                 cascade: app.isMulti)
            .clickable(corner: 14) { actions.selectApp(app) }
        }
    }

    private func windowsGrid(_ app: AppEntry, _ size: CGSize) -> some View {
        let m = gridMetrics(count: app.windows.count, in: size)
        let indexed = app.windows.enumerated().map { IndexedWindow(index: $0.offset, window: $0.element) }
        return gridLayout(indexed, in: size, metrics: m) { iw in
            Card(pid: iw.window.pid,
                 title: iw.window.title.isEmpty ? iw.window.appName : iw.window.title,
                 keyText: up(LabelEngine.indexChar(iw.index)),
                 countBadge: nil,
                 thumbnail: viewModel.thumbnails[iw.window.id],
                 metrics: m,
                 cascade: false)
            .clickable(corner: 14) { actions.selectWindow(iw.window) }
        }
    }

    // MARK: Second Screen: Clipboard History (by number / click)

    @ViewBuilder
    private func clipboardScreen(_ size: CGSize) -> some View {
        if viewModel.clipItems.isEmpty {
            emptyScreen("Clipboard history is empty", hint: "Copy some text or images and come back")
        } else {
            let m = gridMetrics(count: viewModel.clipItems.count, in: size)
            let indexed = viewModel.clipItems.enumerated().map { IndexedClip(index: $0.offset, item: $0.element) }
            gridLayout(indexed, in: size, metrics: m) { ic in
                SnipCard(keyText: up(LabelEngine.indexChar(ic.index)),
                         title: ic.item.isImage ? "Image" : "Text",
                         systemIcon: ic.item.isImage ? "photo" : "doc.on.clipboard",
                         text: ic.item.text,
                         image: ic.item.image,
                         metrics: m)
                .clickable(corner: 14) { actions.pasteClip(ic.item) }
            }
        }
    }

    // MARK: Second Screen: Snippets (by number / click)

    @ViewBuilder
    private func snippetsScreen(_ size: CGSize) -> some View {
        if viewModel.snippetItems.isEmpty {
            emptyScreen("No snippets yet", hint: "Add them in Settings → Snippets")
        } else {
            let m = gridMetrics(count: viewModel.snippetItems.count, in: size)
            let indexed = viewModel.snippetItems.enumerated().map { IndexedSnippet(index: $0.offset, snippet: $0.element) }
            gridLayout(indexed, in: size, metrics: m) { item in
                SnipCard(keyText: up(LabelEngine.indexChar(item.index)),
                         title: item.snippet.name.isEmpty ? "Untitled" : item.snippet.name,
                         systemIcon: item.snippet.kind == .image ? "photo" : "text.alignleft",
                         text: item.snippet.kind == .image ? nil : item.snippet.text,
                         image: item.snippet.kind == .image ? SnippetStore.shared.image(for: item.snippet) : nil,
                         metrics: m)
                .clickable(corner: 14) { actions.pasteSnippet(item.snippet) }
            }
        }
    }

    // MARK: Second Screen: Quick Links (by number / click to open)

    @ViewBuilder
    private func linksScreen(_ size: CGSize) -> some View {
        if viewModel.linkItems.isEmpty {
            emptyScreen("No quick links yet", hint: "Add them in Settings → Links")
        } else {
            let m = gridMetrics(count: viewModel.linkItems.count, in: size)
            let indexed = viewModel.linkItems.enumerated().map { IndexedLink(index: $0.offset, link: $0.element) }
            gridLayout(indexed, in: size, metrics: m) { il in
                SnipCard(keyText: up(LabelEngine.indexChar(il.index)),
                         title: il.link.name.isEmpty ? il.link.url : il.link.name,
                         systemIcon: "globe",
                         text: il.link.url,
                         image: nil,
                         metrics: m)
                .clickable(corner: 14) { actions.openLink(il.link) }
            }
        }
    }

    // MARK: Second Screen: Custom Commands (by number / click to execute)

    @ViewBuilder
    private func commandsScreen(_ size: CGSize) -> some View {
        if viewModel.commandItems.isEmpty {
            emptyScreen("No commands yet", hint: "Add shell commands in Settings → Commands")
        } else {
            let m = gridMetrics(count: viewModel.commandItems.count, in: size)
            let indexed = viewModel.commandItems.enumerated().map { IndexedCommand(index: $0.offset, command: $0.element) }
            gridLayout(indexed, in: size, metrics: m) { ic in
                SnipCard(keyText: up(LabelEngine.indexChar(ic.index)),
                         title: ic.command.name.isEmpty ? ic.command.command : ic.command.name,
                         systemIcon: "terminal",
                         text: ic.command.command,
                         image: nil,
                         metrics: m)
                .clickable(corner: 14) { actions.runCommand(ic.command) }
            }
        }
    }

    private func emptyScreen(_ title: String, hint: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "tray").font(.system(size: 40)).foregroundStyle(.secondary)
            Text(title).font(.headline)
            Text(hint).font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func gridLayout<Item: Identifiable, Cell: View>(
        _ items: [Item], in size: CGSize, metrics m: GridMetrics, @ViewBuilder cell: @escaping (Item) -> Cell
    ) -> some View {
        let rows = items.chunked(into: max(1, m.columns))
        // When the grid is too tall to fit (too many cards), align to the top and clip so the
        // overflow rows are cut off at the bottom instead of overlapping the zones below or
        // having the first row's header clipped by centering. Otherwise center as usual.
        let cardH = m.thumbH + Card.vChrome
        let contentH = CGFloat(rows.count) * cardH + CGFloat(max(0, rows.count - 1)) * 18
        let overflow = contentH > size.height
        return VStack(spacing: 18) {
            ForEach(Array(rows.enumerated()), id: \.offset) { pair in
                HStack(alignment: .top, spacing: 18) {
                    ForEach(pair.element) { cell($0) }
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: overflow ? .top : .center)
        .clipped()
    }

    // MARK: Paste Zone (first screen bottom: left/right columns, directly tiled for selection)

    private func pasteBar() -> some View {
        HStack(alignment: .top, spacing: 16) {
            PasteColumn(title: "Clipboard", icon: "doc.on.clipboard",
                        entryKey: up(viewModel.clipboardKey),
                        active: viewModel.pending == .clipboard,
                        accent: false,
                        emptyHint: "Nothing yet — copied items show up here",
                        items: clipFirstLayer,
                        total: viewModel.clipItems.count,
                        onSelect: { actions.pasteClip(viewModel.clipItems[$0]) },
                        onMore: { actions.enterClipboard() })
            PasteColumn(title: "Snippets", icon: "text.alignleft",
                        entryKey: up(viewModel.snippetKey),
                        active: viewModel.pending == .snippet,
                        accent: false,
                        emptyHint: "Add in Settings → Snippets",
                        items: snippetFirstLayer,
                        total: viewModel.snippetItems.count,
                        onSelect: { actions.pasteSnippet(viewModel.snippetItems[$0]) },
                        onMore: { actions.enterSnippets() })
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
    }

    // MARK: Quick Links Row + Commands Row (second row of the bottom 2x2 grid on the first screen)

    private func linksBarCompact() -> some View {
        CompactBottomBar(title: "Quick Links", icon: "link",
                        entryKey: up(viewModel.linkKey),
                        active: viewModel.pending == .link,
                        emptyHint: "Add in Settings → Links",
                        total: viewModel.linkItems.count,
                        items: linkFirstLayer,
                        onSelect: { actions.openLink(viewModel.linkItems[$0]) },
                        onMore: { actions.enterLinks() })
    }

    private func commandsBarCompact() -> some View {
        CompactBottomBar(title: "Commands", icon: "terminal",
                        entryKey: up(viewModel.commandKey),
                        active: viewModel.pending == .command,
                        emptyHint: "Add in Settings → Commands",
                        total: viewModel.commandItems.count,
                        items: commandFirstLayer,
                        onSelect: { actions.runCommand(viewModel.commandItems[$0]) },
                        onMore: { actions.enterCommands() })
    }

    private var linkFirstLayer: [CompactChipData] {
        viewModel.linkItems.prefix(linkFirstLayerCount).enumerated().map { (i, l) in
            CompactChipData(id: l.id, index: i, badge: up(LabelEngine.indexChar(i)),
                         name: l.name.isEmpty ? l.url : l.name, detail: l.url)
        }
    }

    private var commandFirstLayer: [CompactChipData] {
        viewModel.commandItems.prefix(linkFirstLayerCount).enumerated().map { (i, cmd) in
            CompactChipData(id: cmd.id, index: i, badge: up(LabelEngine.indexChar(i)),
                         name: cmd.name.isEmpty ? cmd.command : cmd.name, detail: cmd.command)
        }
    }

    private var clipFirstLayer: [PasteCell] {
        viewModel.clipItems.prefix(firstLayerCount).enumerated().map { (i, it) in
            PasteCell(index: i, badge: up(LabelEngine.indexChar(i)),
                      isImage: it.isImage,
                      text: it.isImage ? "" : middleTruncated(it.text ?? ""),
                      image: it.image)
        }
    }

    private var snippetFirstLayer: [PasteCell] {
        viewModel.snippetItems.prefix(firstLayerCount).enumerated().map { (i, s) in
            let body = s.name.isEmpty ? s.text : s.name
            return PasteCell(index: i, badge: up(LabelEngine.indexChar(i)),
                             isImage: s.kind == .image,
                             text: s.kind == .image ? (s.name.isEmpty ? "Image" : s.name) : middleTruncated(body),
                             image: s.kind == .image ? SnippetStore.shared.image(for: s) : nil)
        }
    }

    // MARK: Header (text changes per current stage)

    private var header: some View {
        HStack(spacing: 8) {
            switch viewModel.stage {
            case .apps:
                Image(systemName: "rectangle.on.rectangle.angled").foregroundStyle(.secondary)
                Text("Switch Windows").font(.system(.title3, design: .rounded).weight(.semibold))
                Text("· Press an app's letter to switch · \(up(viewModel.clipboardKey))/\(up(viewModel.snippetKey))/\(up(viewModel.linkKey))/\(up(viewModel.commandKey)) for clipboard / snippet / link / command (or click)")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("\(viewModel.apps.count) apps").font(.caption).foregroundStyle(.tertiary)
            case .windows:
                backButton
                Text(viewModel.drilledApp?.appName ?? "").font(.system(.title3, design: .rounded).weight(.semibold))
                Text("· Press a number or click to pick a window · ⌫ Back").font(.caption).foregroundStyle(.secondary)
                Spacer()
            case .clipboard:
                backButton
                Text("Clipboard").font(.system(.title3, design: .rounded).weight(.semibold))
                Text("· Press a number or click to paste into the previous app · ⌫ Back").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("\(viewModel.clipItems.count) items").font(.caption).foregroundStyle(.tertiary)
            case .snippets:
                backButton
                Text("Snippets").font(.system(.title3, design: .rounded).weight(.semibold))
                Text("· Press a number or click to paste · ⌫ Back").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("\(viewModel.snippetItems.count) items").font(.caption).foregroundStyle(.tertiary)
            case .links:
                backButton
                Text("Quick Links").font(.system(.title3, design: .rounded).weight(.semibold))
                Text("· Press a number or click to open · ⌫ Back").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("\(viewModel.linkItems.count) links").font(.caption).foregroundStyle(.tertiary)
            case .commands:
                backButton
                Text("Commands").font(.system(.title3, design: .rounded).weight(.semibold))
                Text("· Press a number or click to run · ⌫ Back").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("\(viewModel.commandItems.count) commands").font(.caption).foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
    }

    private var backButton: some View {
        Button { _ = viewModel.back() } label: {
            Image(systemName: "chevron.backward").foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
    }

    private var permissionBanner: some View {
        Button {
            Permissions.requestScreenRecording()
            Permissions.openScreenRecordingSettings()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text("Enable Screen Recording to show thumbnails and window titles (restart the app after granting)").font(.caption)
                Spacer()
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 18).padding(.vertical, 8).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(Color.orange.opacity(0.12))
    }
}

// MARK: - Click Modifier (hover highlight + pointer cursor + tap)

private struct Clickable: ViewModifier {
    var corner: CGFloat
    let action: () -> Void
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .overlay(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: hovering ? 2.5 : 0)
            )
            .contentShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .pointerStyle(.link)
            .onHover { hovering = $0 }
            .onTapGesture(perform: action)
            .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

private extension View {
    func clickable(corner: CGFloat, _ action: @escaping () -> Void) -> some View {
        modifier(Clickable(corner: corner, action: action))
    }
}

// MARK: - Grid sizing solver (maximize N equal cards to fit one screen)

private struct GridMetrics {
    let columns: Int
    let thumbW: CGFloat
    let thumbH: CGFloat
}

private func gridMetrics(count: Int, in size: CGSize) -> GridMetrics {
    let outer: CGFloat = 28, gap: CGFloat = 18
    let usableW = max(1, size.width - outer * 2)
    let usableH = max(1, size.height - outer * 2)
    let N = max(1, count)
    let minThumbW = Card.minHeaderContentW   // never narrower than logo + key badge

    var bestW: CGFloat = 0
    var bestC = 1
    for c in 1...N {
        let r = Int(ceil(Double(N) / Double(c)))
        let cardW = (usableW - CGFloat(c - 1) * gap) / CGFloat(c)
        let cardH = (usableH - CGFloat(r - 1) * gap) / CGFloat(r)
        let twByW = cardW - Card.hChrome
        let twByH = (cardH - Card.vChrome) * 16 / 10
        let tw = min(twByW, twByH)
        if tw > bestW { bestW = tw; bestC = c }
    }
    // Best fit is wide enough to host a full header: use it as-is.
    if bestW >= minThumbW {
        let tw = min(bestW, 460)
        return GridMetrics(columns: bestC, thumbW: tw, thumbH: tw * 10 / 16)
    }
    // Too many cards to fit at full size. Pin the thumbnail width to the minimum that still
    // fits the logo + key badge, and fit as many such cards per row as the width allows.
    // Overflow rows clip at the bottom (see gridLayout), but every visible card keeps a
    // complete header — logo on the left, key badge on the right.
    let cols = max(1, Int((usableW + gap) / (minThumbW + Card.hChrome + gap)))
    return GridMetrics(columns: cols, thumbW: minThumbW, thumbH: minThumbW * 10 / 16)
}

// MARK: - Card (shared by App grid / Window grid)

private struct Card: View {
    static let logoSize: CGFloat = 33        // Top logo size
    static let contentPad: CGFloat = 12      // Uniform card padding
    static let headerThumbGap: CGFloat = 10  // Gap between header bar and thumbnail
    static let headerSpacing: CGFloat = 6    // Spacing between logo / title / key badge in the header
    static let keyBadgeW: CGFloat = 30       // Upper-bound width of a single-character KeyBadge
    static var headerH: CGFloat { logoSize } // Header height = logo height
    static var hChrome: CGFloat { contentPad * 2 }
    static var vChrome: CGFloat { contentPad * 2 + headerH + headerThumbGap }
    /// Minimum header content width (= thumbnail width) that still fits the logo + key badge
    /// with the title fully collapsed. The grid never makes a card narrower than this.
    static var minHeaderContentW: CGFloat { logoSize + headerSpacing * 2 + keyBadgeW }

    let pid: pid_t
    let title: String
    let keyText: String
    let countBadge: Int?
    let thumbnail: NSImage?
    let metrics: GridMetrics
    let cascade: Bool

    private let cardCorner: CGFloat = 14
    private var cardFill: Color { Color(nsColor: .controlBackgroundColor) }  // Opaque card background
    private var strokeColor: Color { Color.primary.opacity(0.08) }
    private var cardWidth: CGFloat { metrics.thumbW + Card.hChrome }
    private var cardHeight: CGFloat { metrics.thumbH + Card.vChrome }

    var body: some View {
        // Cascade uses .background to draw, without changing card layout size (multi-window same size as single)
        card.background { if cascade { deckStack } }
    }

    private var card: some View {
        VStack(spacing: Card.headerThumbGap) {
            HStack(spacing: Card.headerSpacing) {
                AppLogo(pid: pid, size: Card.logoSize)
                    .layoutPriority(1)
                // Title (+ optional window count) is the only flexible element: it soaks up the
                // leftover width and collapses to zero on narrow cards, so the logo and the key
                // badge always keep their full size and are never pushed out and clipped.
                HStack(spacing: 4) {
                    Text(title.isEmpty ? " " : title)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1).truncationMode(.tail)
                    if let n = countBadge {
                        Text("·\(n)").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(0)
                if !keyText.isEmpty {
                    KeyBadge(text: keyText).layoutPriority(1)   // Apps with no letter assigned hide the key badge (mouse-only)
                }
            }
            .frame(height: Card.headerH)

            thumb
                .frame(width: metrics.thumbW, height: metrics.thumbH)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .padding(Card.contentPad)
        .frame(width: cardWidth, height: cardHeight)
        .background(cardFill)
        .clipShape(RoundedRectangle(cornerRadius: cardCorner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: cardCorner, style: .continuous).strokeBorder(strokeColor))
        .shadow(color: .black.opacity(0.16), radius: 8, x: 0, y: 4)
    }

    private var thumb: some View {
        Group {
            if let thumbnail {
                Image(nsImage: thumbnail).resizable().aspectRatio(contentMode: .fit)
            } else {
                AppLogo(pid: pid, size: min(metrics.thumbW, metrics.thumbH) * 0.4)
            }
        }
        .frame(width: metrics.thumbW, height: metrics.thumbH)
    }

    /// Clean cascade: same card background + uniform stroke, offset to bottom-right.
    @ViewBuilder private var deckStack: some View {
        let shape = RoundedRectangle(cornerRadius: cardCorner, style: .continuous)
        ZStack {
            if (countBadge ?? 0) >= 3 {
                shape.fill(cardFill).overlay(shape.strokeBorder(strokeColor)).offset(x: 10, y: 10)
            }
            shape.fill(cardFill).overlay(shape.strokeBorder(strokeColor)).offset(x: 5, y: 5)
        }
        .shadow(color: .black.opacity(0.10), radius: 4, x: 0, y: 2)
    }
}

// MARK: - Paste Content Card (shared by Clipboard History / Snippets in second-level grid)

private struct SnipCard: View {
    let keyText: String
    let title: String
    let systemIcon: String
    let text: String?
    let image: NSImage?
    let metrics: GridMetrics

    private let cardCorner: CGFloat = 14
    private var cardFill: Color { Color(nsColor: .controlBackgroundColor) }
    private var strokeColor: Color { Color.primary.opacity(0.08) }
    private var cardWidth: CGFloat { metrics.thumbW + Card.hChrome }
    private var cardHeight: CGFloat { metrics.thumbH + Card.vChrome }

    var body: some View {
        VStack(spacing: Card.headerThumbGap) {
            HStack(spacing: Card.headerSpacing) {
                Image(systemName: systemIcon).font(.system(size: 15)).foregroundStyle(.secondary)
                    .frame(width: Card.logoSize, height: Card.logoSize)
                    .layoutPriority(1)
                Text(title.isEmpty ? " " : title)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .layoutPriority(0)
                KeyBadge(text: keyText).layoutPriority(1)
            }
            .frame(height: Card.headerH)

            preview
                .frame(width: metrics.thumbW, height: metrics.thumbH)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .padding(Card.contentPad)
        .frame(width: cardWidth, height: cardHeight)
        .background(cardFill)
        .clipShape(RoundedRectangle(cornerRadius: cardCorner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: cardCorner, style: .continuous).strokeBorder(strokeColor))
        .shadow(color: .black.opacity(0.16), radius: 8, x: 0, y: 4)
    }

    @ViewBuilder private var preview: some View {
        if let image {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
        } else {
            ZStack {
                Color.primary.opacity(0.04)
                Text((text?.isEmpty == false) ? text! : "(empty)")
                    .font(.system(size: 12))
                    .lineLimit(8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(8)
            }
        }
    }
}

// MARK: - Paste Entry Bar (first screen bottom left/right columns: directly tiled selectable items)

private struct PasteCell: Identifiable {
    let id = UUID()
    let index: Int
    let badge: String
    let isImage: Bool
    let text: String
    let image: NSImage?
}

private struct PasteColumn: View {
    let title: String
    let icon: String
    let entryKey: String
    let active: Bool
    let accent: Bool
    let emptyHint: String
    let items: [PasteCell]
    let total: Int
    let onSelect: (Int) -> Void
    let onMore: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: icon).foregroundStyle(active ? Color.accentColor : .secondary)
                Text(title).font(.system(size: 13, weight: .semibold))
                KeyBadge(text: entryKey)
                Spacer()
                if total > items.count {
                    Text(active ? "All" : "\(total) total")
                        .font(.caption2).foregroundStyle(active ? Color.accentColor : .secondary)
                } else if active {
                    Text("Press a number").font(.caption2).foregroundStyle(Color.accentColor)
                }
            }
            if items.isEmpty {
                Text(emptyHint).font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else {
                HStack(spacing: 8) {
                    ForEach(items) { cell in
                        MiniPasteCard(cell: cell).clickable(corner: 10) { onSelect(cell.index) }
                    }
                    if total > items.count {
                        MoreChip(count: total - items.count, key: entryKey).clickable(corner: 10) { onMore() }
                    }
                    Spacer(minLength: 0)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(active ? Color.accentColor : (accent ? Color.accentColor.opacity(0.4) : Color.primary.opacity(0.1)),
                              lineWidth: active ? 2 : 1)
        )
    }
}

private struct MiniPasteCard: View {
    let cell: PasteCell

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                MiniBadge(text: cell.badge)
                Image(systemName: cell.isImage ? "photo" : "text.alignleft")
                    .font(.system(size: 10)).foregroundStyle(.tertiary)
                Spacer(minLength: 0)
            }
            preview
        }
        .padding(8)
        .frame(maxWidth: 180, minHeight: 96, maxHeight: 96, alignment: .topLeading)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.primary.opacity(0.1)))
    }

    @ViewBuilder private var preview: some View {
        if let img = cell.image {
            Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
        } else {
            Text(cell.text.isEmpty ? "(empty)" : cell.text)
                .font(.system(size: 11)).lineLimit(3)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

private struct MoreChip: View {
    let count: Int
    let key: String
    var body: some View {
        VStack(spacing: 6) {
            Text("+\(count)").font(.system(size: 16, weight: .bold, design: .rounded)).foregroundStyle(.secondary)
            HStack(spacing: 3) {        // Double key badge indicating the entry key can be pressed twice to enter the full list
                MiniBadge(text: key)
                MiniBadge(text: key)
            }
        }
        .frame(width: 72, height: 96)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

// MARK: - 2x2 Bottom Bar (first screen: one column each side, second row = Links + Commands)

private struct CompactChipData: Identifiable {
    let id: UUID
    let index: Int
    let badge: String
    let name: String
    let detail: String
}

/// Compact bar in the bottom half of the first screen's 2x2 grid (Links / Commands).
private struct CompactBottomBar: View {
    let title: String
    let icon: String
    let entryKey: String
    let active: Bool
    let emptyHint: String
    let total: Int
    let items: [CompactChipData]
    let onSelect: (Int) -> Void
    let onMore: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: icon).foregroundStyle(active ? Color.accentColor : .secondary)
                Text(title).font(.system(size: 13, weight: .semibold))
                KeyBadge(text: entryKey)
                Spacer()
                if total > items.count {
                    Text(active ? "All" : "\(total) total")
                        .font(.caption2).foregroundStyle(active ? Color.accentColor : .secondary)
                } else if active {
                    Text("Press a number").font(.caption2).foregroundStyle(Color.accentColor)
                }
            }
            if items.isEmpty {
                Text(emptyHint).font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else {
                HStack(spacing: 8) {
                    ForEach(items) { cell in
                        CompactChip(cell: cell).clickable(corner: 10) { onSelect(cell.index) }
                    }
                    if total > items.count {
                        MoreChip(count: total - items.count, key: entryKey).clickable(corner: 10) { onMore() }
                    }
                    Spacer(minLength: 0)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(active ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: active ? 2 : 1)
        )
    }
}

private struct CompactChip: View {
    let cell: CompactChipData

    var body: some View {
        HStack(spacing: 7) {
            MiniBadge(text: cell.badge)
            Image(systemName: "terminal").font(.system(size: 12)).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(cell.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                if !cell.detail.isEmpty {
                    Text(cell.detail).font(.system(size: 10)).foregroundStyle(.tertiary).lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: 220, minHeight: 44, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.primary.opacity(0.1)))
    }
}

// MARK: - Reusable Subviews

private struct AppLogo: View {
    let pid: pid_t
    let size: CGFloat
    var body: some View {
        Group {
            if let icon = NSRunningApplication(processIdentifier: pid)?.icon {
                Image(nsImage: icon).resizable()
            } else {
                Image(systemName: "app.dashed").resizable().foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
    }
}

private struct KeyBadge: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(.subheadline, design: .rounded).weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.white.opacity(0.22)))
    }
}

private struct MiniBadge: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(minWidth: 16)
            .padding(.horizontal, 4).padding(.vertical, 1)
            .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
}

private struct IndexedWindow: Identifiable {
    let index: Int
    let window: WindowInfo
    var id: CGWindowID { window.id }
}

private struct IndexedClip: Identifiable {
    let index: Int
    let item: ClipboardHistory.Item
    var id: UUID { item.id }
}

private struct IndexedSnippet: Identifiable {
    let index: Int
    let snippet: Snippet
    var id: UUID { snippet.id }
}

private struct IndexedLink: Identifiable {
    let index: Int
    let link: QuickLink
    var id: UUID { link.id }
}

private struct IndexedCommand: Identifiable {
    let index: Int
    let command: Command
    var id: UUID { command.id }
}

private extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        return stride(from: 0, to: count, by: size).map { Array(self[$0 ..< Swift.min($0 + size, count)]) }
    }
}
