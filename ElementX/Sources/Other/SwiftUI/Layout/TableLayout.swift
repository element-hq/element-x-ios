//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

/// A layout that arranges its subviews into a table, sizing the columns using the same approach as a browser's
/// automatic table layout. Each column has a minimum width (its widest unbreakable content, see
/// ``SwiftUI/View/tableLayoutMinimumCellWidth(_:)``) and a maximum width (its widest content without any wrapping):
/// - When the maximum widths fit, the columns use them.
/// - When the minimum widths don't fit, the columns use them and overflow.
/// - Otherwise each column gets its minimum width plus a share of the remaining space,
/// in proportion to how much wider its maximum width is than its minimum.
///
/// With no width proposed the columns use their minimum widths, making that the table's ideal width.
/// Every subview is placed at its position in the grid (see ``SwiftUI/View/tableLayoutCellPosition(row:column:rowSpan:columnSpan:)``),
/// and cells spanning several columns or rows widen them as needed to fit, sharing the extra space equally.
nonisolated struct TableLayout: Layout {
    struct Cache {
        var minimumWidths: [CGFloat]
        var maximumWidths: [CGFloat]
    }
    
    var spacing: CGFloat = 0
    
    func makeCache(subviews: Subviews) -> Cache {
        let columnCount = subviews.map { $0[Position.self].columns.upperBound }.max() ?? 0
        var cache = Cache(minimumWidths: Array(repeating: 0, count: columnCount),
                          maximumWidths: Array(repeating: 0, count: columnCount))
        
        // Single column cells go first so that spanning cells only add whatever extra width they still need.
        for subview in subviews.sorted(by: { $0[Position.self].columnSpan < $1[Position.self].columnSpan }) {
            let columns = subview[Position.self].columns
            // Rounded up so that the cell borders land on whole points.
            let maximumWidth = subview.sizeThatFits(.unspecified).width.rounded(.up)
            let minimumWidth = min(subview[MinimumWidth.self] ?? maximumWidth, maximumWidth)
            widen(&cache.minimumWidths, in: columns, toFit: minimumWidth)
            widen(&cache.maximumWidths, in: columns, toFit: maximumWidth)
        }
        
        // Spanning cells may have widened a column's minimum past its maximum.
        cache.maximumWidths = zip(cache.minimumWidths, cache.maximumWidths).map { max($0, $1) }
        
        return cache
    }
    
    func updateCache(_ cache: inout Cache, subviews: Subviews) {
        cache = makeCache(subviews: subviews)
    }
    
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let columnWidths = columnWidths(for: proposal.width, cache: cache)
        let rowHeights = rowHeights(for: columnWidths, subviews: subviews)
        
        return CGSize(width: length(of: columnWidths.indices, in: columnWidths),
                      height: length(of: rowHeights.indices, in: rowHeights))
    }
    
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let columnWidths = columnWidths(for: proposal.width, cache: cache)
        let rowHeights = rowHeights(for: columnWidths, subviews: subviews)
        
        for subview in subviews {
            let position = subview[Position.self]
            // The length up to a cell includes the spacing after the preceding one.
            let x = bounds.minX + length(of: 0..<position.column, in: columnWidths) + (position.column > 0 ? spacing : 0)
            let y = bounds.minY + length(of: 0..<position.row, in: rowHeights) + (position.row > 0 ? spacing : 0)
            subview.place(at: CGPoint(x: x, y: y),
                          proposal: ProposedViewSize(width: length(of: position.columns, in: columnWidths),
                                                     height: length(of: position.rows, in: rowHeights)))
        }
    }
    
    // MARK: - Private
    
    private func columnWidths(for width: CGFloat?, cache: Cache) -> [CGFloat] {
        guard let width else { return cache.minimumWidths }
        
        let availableWidth = width - spacing * CGFloat(cache.minimumWidths.count - 1)
        let minimumTotal = cache.minimumWidths.reduce(0, +)
        let maximumTotal = cache.maximumWidths.reduce(0, +)
        
        if maximumTotal <= availableWidth {
            return cache.maximumWidths
        } else if minimumTotal >= availableWidth {
            return cache.minimumWidths
        }
        
        let remainingWidth = availableWidth - minimumTotal
        return zip(cache.minimumWidths, cache.maximumWidths).map { minimumWidth, maximumWidth in
            // Rounded down so that the cell borders land on whole points.
            (minimumWidth + remainingWidth * (maximumWidth - minimumWidth) / (maximumTotal - minimumTotal)).rounded(.down)
        }
    }
    
    private func rowHeights(for columnWidths: [CGFloat], subviews: Subviews) -> [CGFloat] {
        let rowCount = subviews.map { $0[Position.self].rows.upperBound }.max() ?? 0
        var rowHeights = Array(repeating: CGFloat.zero, count: rowCount)
        
        // Single row cells go first so that spanning cells only add whatever extra height they still need.
        for subview in subviews.sorted(by: { $0[Position.self].rowSpan < $1[Position.self].rowSpan }) {
            let position = subview[Position.self]
            let height = subview.sizeThatFits(ProposedViewSize(width: length(of: position.columns, in: columnWidths), height: nil)).height
            widen(&rowHeights, in: position.rows, toFit: height)
        }
        
        return rowHeights
    }
    
    /// Shares out any extra length needed for the given tracks (and the spacing between them) to fit the target.
    private func widen(_ lengths: inout [CGFloat], in tracks: Range<Int>, toFit target: CGFloat) {
        let missingLength = target - length(of: tracks, in: lengths)
        guard missingLength > 0 else { return }
        
        // Rounded up so that the cell borders land on whole points.
        let extraLength = (missingLength / CGFloat(tracks.count)).rounded(.up)
        for track in tracks {
            lengths[track] += extraLength
        }
    }
    
    /// The combined length of the given tracks including the spacing between them.
    private func length(of tracks: Range<Int>, in lengths: [CGFloat]) -> CGFloat {
        lengths[tracks].reduce(0, +) + spacing * CGFloat(max(tracks.count - 1, 0))
    }
}

nonisolated extension TableLayout {
    /// The position of a cell within the grid.
    struct Position: LayoutValueKey {
        static let defaultValue = Position(row: 0, column: 0, rowSpan: 1, columnSpan: 1)
        
        let row: Int
        let column: Int
        let rowSpan: Int
        let columnSpan: Int
        
        var rows: Range<Int> {
            row..<row + rowSpan
        }
        
        var columns: Range<Int> {
            column..<column + columnSpan
        }
    }
    
    /// The minimum width of a cell, defaulting to its ideal width so that it never wraps.
    struct MinimumWidth: LayoutValueKey {
        static let defaultValue: CGFloat? = nil
    }
}

extension View {
    /// The position of this cell within a ``TableLayout``.
    func tableLayoutCellPosition(row: Int, column: Int, rowSpan: Int = 1, columnSpan: Int = 1) -> some View {
        layoutValue(key: TableLayout.Position.self, value: TableLayout.Position(row: row, column: column, rowSpan: rowSpan, columnSpan: columnSpan))
    }
    
    /// The narrowest this cell can be laid out within a ``TableLayout``, e.g. the width of its longest word.
    func tableLayoutMinimumCellWidth(_ width: CGFloat) -> some View {
        layoutValue(key: TableLayout.MinimumWidth.self, value: width)
    }
}

// MARK: - Previews

struct TableLayout_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Wide enough for every column's maximum width.
            table.frame(width: 360, alignment: .leading)
            // The remaining space is shared out after the minimum widths.
            table.frame(width: 220, alignment: .leading)
            // Too narrow for the minimum widths so the table overflows.
            table.frame(width: 120, alignment: .leading)
        }
        .padding()
        .previewLayout(.sizeThatFits)
    }
    
    static var table: some View {
        TableLayout(spacing: 1) {
            cell("Short", minimumWidth: 50)
                .tableLayoutCellPosition(row: 0, column: 0)
            cell("A much longer cell that wraps", minimumWidth: 70)
                .tableLayoutCellPosition(row: 0, column: 1)
            cell("Tall", minimumWidth: 40)
                .tableLayoutCellPosition(row: 0, column: 2, rowSpan: 2)
            cell("Fixed")
                .tableLayoutCellPosition(row: 1, column: 0)
            cell("Wraps", minimumWidth: 50)
                .tableLayoutCellPosition(row: 1, column: 1)
            cell("Spanning both columns", minimumWidth: 70)
                .tableLayoutCellPosition(row: 2, column: 0, columnSpan: 2)
            cell("End")
                .tableLayoutCellPosition(row: 2, column: 2)
        }
        .padding(1)
        .background(.compound.borderInteractiveSecondary)
    }
    
    static func cell(_ text: String, minimumWidth: CGFloat? = nil) -> some View {
        Text(text)
            .padding(4)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(.compound.bgCanvasDefault)
            .layoutValue(key: TableLayout.MinimumWidth.self, value: minimumWidth)
    }
}
