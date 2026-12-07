import Foundation

/// Projects persisted desktop widget placements from their saved reference grid
/// `(layout.columns, layout.rows)` onto the live viewport grid `(targetCols, targetRows)`
/// while preserving each widget's relative position and physical size.
public enum DesktopLayoutProjector {
    public static func project(
        layout: DesktopLayout,
        toColumns targetCols: Int,
        rows targetRows: Int
    ) -> [DesktopWidgetInstance] {
        guard targetCols > 0, targetRows > 0, !layout.widgets.isEmpty else {
            return layout.widgets
        }

        let maxRequiredCols = layout.widgets.map { $0.col + $0.colSpan }.max() ?? 0
        let maxRequiredRows = layout.widgets.map { $0.row + $0.rowSpan }.max() ?? 0
        let refCols = max(1, max(layout.columns, maxRequiredCols))
        let refRows = max(1, max(layout.rows ?? max(16, maxRequiredRows), maxRequiredRows))

        // Exact 1:1 fast path when viewport matches the saved reference grid and nothing overflows.
        if refCols == targetCols, refRows == targetRows,
           layout.widgets.allSatisfy({
               $0.col >= 0 && $0.row >= 0 &&
               $0.col + $0.colSpan <= targetCols &&
               $0.row + $0.rowSpan <= targetRows
           }) {
            return layout.widgets
        }

        struct Candidate {
            let originalIndex: Int
            let widget: DesktopWidgetInstance
            let colSpan: Int
            let rowSpan: Int
            let idealCol: Int
            let idealRow: Int
        }

        let candidates: [Candidate] = layout.widgets.enumerated().map { idx, widget in
            let w = max(1, min(widget.colSpan, targetCols))
            let h = max(1, min(widget.rowSpan, targetRows))

            let refFreeX = max(0, refCols - widget.colSpan)
            let refFreeY = max(0, refRows - widget.rowSpan)
            let targetFreeX = max(0, targetCols - w)
            let targetFreeY = max(0, targetRows - h)

            let u: Double = refFreeX > 0
                ? min(1.0, max(0.0, Double(widget.col) / Double(refFreeX)))
                : 0.0
            let v: Double = refFreeY > 0
                ? min(1.0, max(0.0, Double(widget.row) / Double(refFreeY)))
                : 0.0

            let idealCol = min(targetFreeX, max(0, Int((u * Double(targetFreeX)).rounded())))
            let idealRow = min(targetFreeY, max(0, Int((v * Double(targetFreeY)).rounded())))
            return Candidate(
                originalIndex: idx,
                widget: widget,
                colSpan: w,
                rowSpan: h,
                idealCol: idealCol,
                idealRow: idealRow
            )
        }

        // Place in deterministic top-to-bottom, left-to-right order to minimize displacement on tight viewports.
        let ordered = candidates.sorted { lhs, rhs in
            if lhs.idealRow != rhs.idealRow { return lhs.idealRow < rhs.idealRow }
            if lhs.idealCol != rhs.idealCol { return lhs.idealCol < rhs.idealCol }
            return lhs.originalIndex < rhs.originalIndex
        }

        var placedRects: [(col: Int, row: Int, w: Int, h: Int)] = []
        placedRects.reserveCapacity(ordered.count)
        var results = Array<DesktopWidgetInstance?>(repeating: nil, count: layout.widgets.count)

        for item in ordered {
            let slot = nearestOpenSlot(
                idealCol: item.idealCol,
                idealRow: item.idealRow,
                colSpan: item.colSpan,
                rowSpan: item.rowSpan,
                targetCols: targetCols,
                targetRows: targetRows,
                occupied: placedRects
            ) ?? (item.idealCol, item.idealRow)

            placedRects.append((slot.0, slot.1, item.colSpan, item.rowSpan))
            results[item.originalIndex] = DesktopWidgetInstance(
                id: item.widget.id,
                type: item.widget.type,
                col: slot.0,
                row: slot.1,
                colSpan: item.colSpan,
                rowSpan: item.rowSpan,
                settings: item.widget.settings
            )
        }

        return results.compactMap { $0 }
    }

    private static func nearestOpenSlot(
        idealCol: Int,
        idealRow: Int,
        colSpan: Int,
        rowSpan: Int,
        targetCols: Int,
        targetRows: Int,
        occupied: [(col: Int, row: Int, w: Int, h: Int)]
    ) -> (Int, Int)? {
        let maxCol = max(0, targetCols - colSpan)
        let maxRow = max(0, targetRows - rowSpan)

        func fits(_ col: Int, _ row: Int) -> Bool {
            for rect in occupied {
                if col < rect.col + rect.w && col + colSpan > rect.col &&
                   row < rect.row + rect.h && row + rowSpan > rect.row {
                    return false
                }
            }
            return true
        }

        if fits(idealCol, idealRow) {
            return (idealCol, idealRow)
        }

        var best: (col: Int, row: Int, distSq: Int)?
        for row in 0...maxRow {
            let dy = row - idealRow
            let dySq = dy * dy
            if let current = best, dySq >= current.distSq { continue }
            for col in 0...maxCol {
                let dx = col - idealCol
                let distSq = dx * dx + dySq
                if let current = best, distSq >= current.distSq { continue }
                if fits(col, row) {
                    best = (col, row, distSq)
                }
            }
        }
        return best.map { ($0.col, $0.row) }
    }
}
