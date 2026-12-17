//
//  ShelfItemView.swift
//  boringNotch
//
//  Created by Alexander on 2025-09-24.
//

import SwiftUI
import AppKit

struct ShelfView: View {
    @EnvironmentObject var vm: BoringViewModel
    @StateObject var tvm = ShelfStateViewModel.shared
    @StateObject var selection = ShelfSelectionModel.shared
    @StateObject private var quickLookService = QuickLookService()
    /// Ghosts for the "Taşındı · Geri al" chip in place of real moves; set
    /// only by the page renderer.
    var undoChipFixture: [ShelfMoveGhost]? = nil
    private let spacing: CGFloat = 8

    var body: some View {
        HStack(spacing: 12) {
            panel
                .onDrop(of: [.fileURL, .url, .data], isTargeted: $vm.dragDetectorTargeting) { providers in
                    handleDrop(providers: providers)
                }
        }
        // Bind Quick Look to shelf selection
        .onChange(of: selection.selectedIDs) {
            updateQuickLookSelection()
        }
        .quickLookPresenter(using: quickLookService)
    }
    
    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard !selection.isDragging else { return false }
        vm.dropEvent = true
        ShelfStateViewModel.shared.load(providers)
        return true
    }
    
    private func updateQuickLookSelection() {
        guard quickLookService.isQuickLookOpen && !selection.selectedIDs.isEmpty else { return }
        
        let selectedItems = selection.selectedItems(in: tvm.items)
        let urls: [URL] = selectedItems.compactMap { item in
            item.fileURL
        }
        
        if !urls.isEmpty {
            quickLookService.updateSelection(urls: urls)
        }
    }

    var panel: some View {
        // The page's tile, with a dashed edge: it takes drops.
        RoundedRectangle(cornerRadius: PageTokens.tileRadius, style: .continuous)
            .fill(vm.dragDetectorTargeting ? PageTokens.tileFillSelected : PageTokens.tileFill)
            .strokeBorder(
                vm.dragDetectorTargeting
                    ? PageTokens.accent
                    : Color.white.opacity(0.14),
                style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [5, 4])
            )
            .overlay {
                content
                    .padding(.horizontal, 12)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
            }
            // Keep the undo chip clear of file names and the bottom edge.
            .overlay(alignment: .bottom) {
                ShelfMoveUndoChip(model: tvm.moveUndo, fixture: undoChipFixture)
                    .padding(.horizontal, 40)
                    .offset(y: PanelLayout.bottomInset - 6)
            }
            .transaction { transaction in
                transaction.animation = vm.animation
            }
            .contentShape(Rectangle())
            .onTapGesture { selection.clear() }
    }

    var content: some View {
        Group {
            if tvm.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray.and.arrow.down")
                        .symbolVariant(.fill)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.white, .gray)
                        .font(.system(size: 24))
                    
                    Text("Drop files here")
                        .foregroundStyle(PageTokens.textPrimary)
                        .font(PageTokens.sectionTitle)
                }
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: spacing) {
                        ForEach(tvm.items) { item in
                            ShelfItemView(item: item)
                                .environmentObject(quickLookService)
                        }
                    }
                }
                .padding(-spacing)
                .scrollIndicators(.never)
                .onDrop(of: [.fileURL, .url, .data], isTargeted: $vm.dragDetectorTargeting) { providers in
                    handleDrop(providers: providers)
                }
            }
        }
        .onAppear {
            ShelfStateViewModel.shared.cleanupInvalidItems()
        }
    }
}
