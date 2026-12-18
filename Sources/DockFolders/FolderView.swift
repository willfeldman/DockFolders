import SwiftUI
import AppKit

/// Set DF_NOGLASS=1 to draw a flat fill instead of Liquid Glass (for debug snapshots).
private let useGlass = ProcessInfo.processInfo.environment["DF_NOGLASS"] == nil

/// The whole screen: a dimmed backdrop, with the open folder growing out of its Dock tile.
struct FolderRootView: View {
    var model: FolderModel
    let controller: FolderPanelController

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.opacity(model.isOpen ? 0.22 : 0)
                .contentShape(Rectangle())
                .onTapGesture { controller.close() }

            FolderCard(model: model, controller: controller)
                .frame(width: Metrics.cardWidth, height: Metrics.cardHeight, alignment: .top)
                .scaleEffect(model.isOpen ? 1 : 0.1, anchor: model.layout.anchor)
                .opacity(model.isOpen ? 1 : 0)
                .offset(x: model.layout.origin.x, y: model.layout.origin.y)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
    }
}

/// Title above, glass grid below — the open folder itself.
struct FolderCard: View {
    @Bindable var model: FolderModel
    let controller: FolderPanelController

    @State private var page = 0
    @State private var scroll = ScrollPosition(edge: .leading)

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Metrics.glassRadius, style: .continuous)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.titleSpacing) {
            FolderTitle(model: model, controller: controller)
                .frame(height: Metrics.titleHeight)
                .padding(.horizontal, Metrics.glassPadding.leading + 8)

            VStack(spacing: 0) {
                grid
                PageDots(count: model.pageCount, current: page) { target in
                    withAnimation(.snappy) { scroll.scrollTo(x: CGFloat(target) * Metrics.pageWidth) }
                }
                .frame(height: Metrics.dotsHeight)
            }
            .padding(Metrics.glassPadding)
            .frame(width: Metrics.cardWidth, height: Metrics.glassHeight)
            .modifier(GlassBody(shape: shape))
        }
        .onChange(of: model.isOpen) { _, open in
            if open { scroll.scrollTo(edge: .leading) }
        }
        .onChange(of: model.selection) { _, selection in
            guard let selection else { return }
            let target = selection / Metrics.pageSize
            if target != page { withAnimation(.snappy) { scroll.scrollTo(x: CGFloat(target) * Metrics.pageWidth) } }
        }
    }

    @ViewBuilder private var grid: some View {
        if model.items.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "square.grid.3x3")
                    .font(.system(size: 30, weight: .light))
                Text("No Apps Yet")
                    .font(.headline)
                Text("Click + to choose apps, or drag them\nonto this folder in the Dock.")
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(.secondary)
            .frame(width: Metrics.pageWidth, height: Metrics.gridHeight)
        } else {
            ScrollView(.horizontal) {
                if model.isEditing {
                    // Edit mode: icons jiggle, show a remove badge, and can be dragged into a new order.
                    PagedGrid {
                        ForEach(model.items) { item in
                            ItemCell(item: item, editing: true, selected: false, controller: controller)
                        }
                        .reorderable()
                    }
                    .reorderContainer(for: FolderItem.self) { difference in
                        var target: String?
                        if case .before(let id) = difference.destination.position { target = id }
                        controller.move(difference.sources, before: target)
                    }
                } else {
                    PagedGrid {
                        ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                            ItemCell(item: item, editing: false, selected: model.selection == index, controller: controller)
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.paging)
            .scrollPosition($scroll)
            .scrollDisabled(model.pageCount < 2)
            .onScrollGeometryChange(for: Int.self) { geometry in
                Int((geometry.contentOffset.x / Metrics.pageWidth).rounded())
            } action: { _, new in
                page = max(0, min(new, model.pageCount - 1))
            }
            .frame(width: Metrics.pageWidth, height: Metrics.gridHeight)
        }
    }
}

private struct GlassBody: ViewModifier {
    let shape: RoundedRectangle

    func body(content: Content) -> some View {
        if useGlass {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background(Color(white: 0.92).opacity(0.92), in: shape)
        }
    }
}

/// The folder's name. Click it to rename, as on iOS.
private struct FolderTitle: View {
    @Bindable var model: FolderModel
    let controller: FolderPanelController

    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if model.isRenaming {
                    TextField("Name", text: $draft)
                        .textFieldStyle(.plain)
                        .focused($focused)
                        .onSubmit { controller.rename(to: draft) }
                        .onExitCommand { model.isRenaming = false }
                        .onAppear {
                            draft = model.config.name
                            focused = true
                        }
                        .onChange(of: focused) { _, isFocused in
                            if !isFocused && model.isRenaming { controller.rename(to: draft) }
                        }
                } else {
                    Text(model.config.name)
                        .lineLimit(1)
                        .contentShape(Rectangle())
                        .onTapGesture { model.isRenaming = true }
                        .help("Click to rename")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityHint("Renames the folder")
                }
            }
            .font(.system(size: 30, weight: .bold))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.35), radius: 6, y: 1)

            Spacer(minLength: 0)

            if model.isEditing {
                Group {
                    Button { controller.chooseItemsToAdd() } label: {
                        Image(systemName: "plus").frame(width: 18, height: 22)
                    }
                    .help("Add apps")
                    .accessibilityLabel("Add apps")

                    Button { controller.stopEditing() } label: {
                        Image(systemName: "checkmark").frame(width: 18, height: 22)
                    }
                    .help("Done")
                    .accessibilityLabel("Done")
                    .disabled(model.items.isEmpty)
                }
                .font(.system(size: 14, weight: .semibold))
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .transition(.scale.combined(with: .opacity))
            }
        }
    }
}

/// One icon and its name.
private struct ItemCell: View {
    let item: FolderItem
    let editing: Bool
    let selected: Bool
    let controller: FolderPanelController

    @State private var pressed = false
    // A different rhythm per icon, so they don't jiggle in step.
    private var phase: Double { Double(abs(item.id.hashValue) % 100) / 100 * .pi * 2 }

    var body: some View {
        if editing {
            TimelineView(.animation) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                content.rotationEffect(.degrees(sin(t * 22 + phase) * 1.7))
            }
        } else {
            content
                .scaleEffect(pressed ? 0.92 : 1)
                .brightness(pressed ? -0.1 : 0)
                .animation(.snappy(duration: 0.15), value: pressed)
                .onTapGesture { controller.launch(item) }
                .onLongPressGesture(minimumDuration: 0.5, maximumDistance: 10) {
                    controller.startEditing()
                } onPressingChanged: { pressed = $0 }
                .contextMenu {
                    Button("Open") { controller.launch(item) }
                    Button("Show in Finder") { controller.showInFinder(item) }
                    Divider()
                    Button("Edit Folder") { controller.startEditing() }
                    Button("Remove from Folder", role: .destructive) { controller.remove(item) }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(item.name)
                .accessibilityAddTraits(.isButton)
        }
    }

    private var content: some View {
        VStack(spacing: 2) {
            Image(nsImage: item.icon)
                .resizable()
                .interpolation(.high)
                .frame(width: Metrics.icon, height: Metrics.icon)
                .overlay(alignment: .topLeading) {
                    if editing {
                        Button { controller.remove(item) } label: {
                            Image(systemName: "minus")
                                .font(.system(size: 12, weight: .heavy))
                                .foregroundStyle(.black.opacity(0.8))
                                .frame(width: 22, height: 22)
                                .background(Color(white: 0.8), in: Circle())
                                .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
                        }
                        .buttonStyle(.plain)
                        .offset(x: -1, y: -1)
                        .accessibilityLabel("Remove \(item.name)")
                    }
                }
            Text(item.name)
                .font(.system(size: 12))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: Metrics.cell.width - 8)
        }
        .frame(width: Metrics.cell.width, height: Metrics.cell.height)
        .background {
            if selected {
                RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.primary.opacity(0.12))
            }
        }
        .contentShape(Rectangle())
    }
}

/// Lays icons out page by page: three across, three down, then on to the next page to the right.
private struct PagedGrid: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let pages = max(1, Int(ceil(Double(subviews.count) / Double(Metrics.pageSize))))
        return CGSize(width: CGFloat(pages) * Metrics.pageWidth, height: Metrics.gridHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, subview) in subviews.enumerated() {
            let page = index / Metrics.pageSize
            let slot = index % Metrics.pageSize
            let column = page * Metrics.columns + slot % Metrics.columns
            let row = slot / Metrics.columns
            subview.place(at: CGPoint(x: bounds.minX + CGFloat(column) * Metrics.cell.width,
                                      y: bounds.minY + CGFloat(row) * Metrics.cell.height),
                          proposal: ProposedViewSize(Metrics.cell))
        }
    }
}

private struct PageDots: View {
    let count: Int
    let current: Int
    let select: (Int) -> Void

    var body: some View {
        HStack(spacing: 7) {
            if count > 1 {
                ForEach(0..<count, id: \.self) { index in
                    Circle()
                        .fill(.primary.opacity(index == current ? 0.75 : 0.25))
                        .frame(width: 6, height: 6)
                        .contentShape(Rectangle().inset(by: -6))
                        .onTapGesture { select(index) }
                        .accessibilityLabel("Page \(index + 1)")
                        .accessibilityAddTraits(.isButton)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }
}
