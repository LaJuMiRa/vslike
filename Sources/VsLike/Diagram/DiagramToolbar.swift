import AppKit
import SwiftUI
import VsLikeKit

/// The floating glass tool bar of the diagram. Hovering a button shows what it does (with its shortcut) in a label
/// below the bar after a short delay; the system tooltip alone appeared late or not at all over the canvas.
struct DiagramToolbar: View {
    @Environment(Preferences.self) private var preferences
    @Bindable var model: DiagramEditorModel
    @Binding var zoom: Double
    let fit: () -> Void
    let exportPNG: () -> Void
    @State private var hint: String?
    @State private var pendingHint: String?
    @State private var hintFrames: [String: CGRect] = [:]

    private static let hintDelay = Duration.milliseconds(400)
    fileprivate static let coordinateSpace = "diagramToolbar"

    var body: some View {
        HStack(spacing: 2) {
            tool(.select, symbol: "cursorarrow", title: "Select and Move")
            Divider().frame(height: 18).padding(.horizontal, 4)
            tool(.create(.class), symbol: "c.square", title: "New Class")
            tool(.create(.interface), symbol: "i.square", title: "New Interface")
            tool(.create(.record), symbol: "r.square", title: "New Record")
            tool(.create(.struct), symbol: "s.square", title: "New Struct")
            tool(.create(.enum), symbol: "e.square", title: "New Enum")
            tool(.inherit, symbol: "arrow.up.right.and.arrow.down.left.rectangle", title: "Inherit or Implement: drag from the derived type to the base type")
            Divider().frame(height: 18).padding(.horizontal, 4)
            Menu {
                if model.missingTypes.isEmpty {
                    Text("All types are on the diagram")
                } else {
                    Button("Add All") { model.addExisting(model.missingTypes.map(\.fullName)) }
                    Divider()
                    ForEach(model.missingTypes) { type in
                        Button(type.displayName) { model.addExisting([type.fullName]) }
                    }
                }
            } label: {
                Image(systemName: "plus.rectangle.on.rectangle")
            }
            .menuIndicator(.hidden)
            .hint(String(localized: "Add existing types"), to: hover)
            Menu {
                ArrangeButtons(model: model)
            } label: {
                Image(systemName: "wand.and.rays")
            }
            .menuIndicator(.hidden)
            .hint(String(localized: "Arrange automatically"), to: hover)
            iconButton(model.layout.showGrid ? "grid" : "square.dashed", title: "Grid and snapping") {
                model.setGrid(show: !model.layout.showGrid, snap: !model.layout.showGrid)
            }
            Divider().frame(height: 18).padding(.horizontal, 4)
            iconButton("minus.magnifyingglass", title: "Zoom out") { zoom = max(0.2, zoom / 1.2) }
            Text("\(Int(zoom * 100)) %").font(.system(size: 11).monospacedDigit()).frame(width: 44)
            iconButton("plus.magnifyingglass", title: "Zoom in") { zoom = min(3, zoom * 1.2) }
            iconButton("arrow.up.left.and.down.right.magnifyingglass", title: "Fit to window", action: fit)
            Divider().frame(height: 18).padding(.horizontal, 4)
            iconButton("arrow.uturn.backward", title: "Undo (⌘Z)") { Task { await model.undo() } }
                .disabled(!model.canUndo)
            iconButton("arrow.uturn.forward", title: "Redo (⇧⌘Z)") { Task { await model.redo() } }
                .disabled(!model.canRedo)
            Menu {
                Button("Export as SVG…") {
                    let panel = NSSavePanel()
                    panel.nameFieldStringValue = model.name + ".svg"
                    panel.allowedContentTypes = [.svg]
                    panel.directoryURL = model.folder
                    if panel.runModal() == .OK, let url = panel.url {
                        try? model.exportSVG().write(to: url, atomically: true, encoding: .utf8)
                    }
                }
                Button("Export as PNG…", action: exportPNG)
            } label: {
                Image(systemName: "square.and.arrow.up")
            }
            .menuIndicator(.hidden)
            .hint(String(localized: "Export"), to: hover)
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .glassEffect(.regular, in: Capsule())
        .fixedSize()
        .coordinateSpace(.named(Self.coordinateSpace))
        .onPreferenceChange(HintFramesKey.self) { hintFrames = $0 }
        .overlay(alignment: .topLeading) {
            if preferences.diagramToolbarHints, let hint, let frame = hintFrames[hint] {
                // A 1-point anchor below the button's center; the label hangs centered from it.
                Color.clear
                    .frame(width: 1, height: 1)
                    .overlay(alignment: .top) { HintLabel(text: hint) }
                    .offset(x: frame.midX, y: frame.maxY + 10)
                    .allowsHitTesting(false)
            }
        }
    }

    private var hover: HintHover { HintHover(isEnabled: preferences.diagramToolbarHints, changed: hoverChanged) }

    /// Shows the hint after a short delay; while a hint is visible, moving to the next button switches at once.
    private func hoverChanged(_ text: String, _ inside: Bool) {
        if inside {
            pendingHint = text
            if hint != nil {
                hint = text
                return
            }
            Task {
                try? await Task.sleep(for: Self.hintDelay)
                if pendingHint == text { hint = text }
            }
        } else if pendingHint == text {
            pendingHint = nil
            hint = nil
        }
    }

    private func tool(_ tool: DiagramEditorModel.Tool, symbol: String, title: String.LocalizationValue) -> some View {
        let isActive = model.tool == tool
        let text = "\(String(localized: title)) (\(String(tool.shortcut).uppercased()))"
        return Button {
            model.tool = tool
        } label: {
            Image(systemName: symbol)
                .frame(width: 26, height: 24)
                .foregroundStyle(isActive ? .white : .primary)
                .background(isActive ? Color.vsAccent : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .hint(text, to: hover)
    }

    private func iconButton(_ symbol: String, title: String.LocalizationValue, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 26, height: 24)
        }
        .hint(String(localized: title), to: hover)
    }
}

/// Reports hover changes of a toolbar button together with its hint text; switched off in the settings.
private struct HintHover {
    let isEnabled: Bool
    let changed: (String, Bool) -> Void
}

private struct HintFramesKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

private extension View {
    /// Tooltip text for the system tooltip and the hover label of the diagram toolbar.
    func hint(_ text: String, to hover: HintHover) -> some View {
        self
            .help(hover.isEnabled ? text : "")
            .onHover { if hover.isEnabled { hover.changed(text, $0) } }
            .background {
                GeometryReader { geometry in
                    Color.clear.preference(key: HintFramesKey.self, value: [text: geometry.frame(in: .named(DiagramToolbar.coordinateSpace))])
                }
            }
    }
}

private struct HintLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.primary.opacity(0.12)) }
            .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
    }
}

/// The two automatic arrangements, for the tool bar menu and the canvas context menu.
struct ArrangeButtons: View {
    let model: DiagramEditorModel

    var body: some View {
        Button("Vertical: base types on top", systemImage: "arrow.down.to.line") { withAnimation(.snappy) { model.arrangeAll(.vertical) } }
        Button("Horizontal: base types on the left", systemImage: "arrow.right.to.line") { withAnimation(.snappy) { model.arrangeAll(.horizontal) } }
    }
}
