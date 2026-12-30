import Testing
@testable import XiaoyaCore

@Suite("DesktopLayoutProjector proportional relative positioning")
struct DesktopLayoutProjectorTests {
    @Test("Repack an earlier widget if its centered anchor blocks the second widget")
    func repackTallWidgets() throws {
        let saved = DesktopLayout(columns: 80, rows: 40, widgets: [
            .init(id: "clock", type: "clock", col: 27, row: 4, colSpan: 26, rowSpan: 16),
            .init(id: "timer", type: "timer", col: 25, row: 20, colSpan: 30, rowSpan: 19)
        ])
        let result = DesktopLayoutProjector.project(layout: saved, toColumns: 54, rows: 36)
        #expect(result.map(\.rowSpan) == [16, 19])
        #expect(result.map(\.colSpan) == [26, 30])
        try DesktopLayoutValidator.validate(.init(columns: 54, rows: 36, widgets: result))
    }

    @Test("Preserves exact coordinates when viewport matches saved reference grid")
    func exactMatchIdentity() {
        let widgets = [
            DesktopWidgetInstance(id: "clock", type: "clock", col: 28, row: 14, colSpan: 16, rowSpan: 10),
            DesktopWidgetInstance(id: "tree", type: "my-tree", col: 56, row: 24, colSpan: 12, rowSpan: 12)
        ]
        let layout = DesktopLayout(columns: 72, rows: 38, widgets: widgets)
        let projected = DesktopLayoutProjector.project(layout: layout, toColumns: 72, rows: 38)
        #expect(projected == widgets)
    }

    @Test("Centered widget stays centered when expanding from windowed to fullscreen and shrinking back")
    func centeredWidgetStaysCentered() {
        // Windowed 72x38: 16x10 widget centered at col = (72-16)/2 = 28, row = (38-10)/2 = 14
        let clock = DesktopWidgetInstance(id: "clock", type: "clock", col: 28, row: 14, colSpan: 16, rowSpan: 10)
        let layout = DesktopLayout(columns: 72, rows: 38, widgets: [clock])

        // Fullscreen 120x66: expected center col = (120-16)/2 = 52, row = (66-10)/2 = 28
        let expanded = DesktopLayoutProjector.project(layout: layout, toColumns: 120, rows: 66)
        #expect(expanded.count == 1)
        #expect(expanded[0].col == 52)
        #expect(expanded[0].row == 28)
        #expect(expanded[0].colSpan == 16)
        #expect(expanded[0].rowSpan == 10)

        // Shrinking back to 72x38 restores exact original placement (non-destructive)
        let restored = DesktopLayoutProjector.project(layout: layout, toColumns: 72, rows: 38)
        #expect(restored == [clock])
    }

    @Test("Corner widgets remain anchored to all four edges across display sizes without clipping")
    func cornerWidgetsStayAnchored() {
        let widgets = [
            DesktopWidgetInstance(id: "tl", type: "clock", col: 0, row: 0, colSpan: 12, rowSpan: 8),
            DesktopWidgetInstance(id: "tr", type: "timer", col: 104, row: 0, colSpan: 16, rowSpan: 10),
            DesktopWidgetInstance(id: "bl", type: "today-tasks", col: 0, row: 48, colSpan: 16, rowSpan: 16),
            DesktopWidgetInstance(id: "br", type: "my-tree", col: 108, row: 52, colSpan: 12, rowSpan: 12)
        ]
        let layout = DesktopLayout(columns: 120, rows: 64, widgets: widgets)

        // Shrink onto a compact 64x36 window
        let small = DesktopLayoutProjector.project(layout: layout, toColumns: 64, rows: 36)
        let byId = Dictionary(uniqueKeysWithValues: small.map { ($0.id, $0) })

        #expect(byId["tl"]?.col == 0 && byId["tl"]?.row == 0)
        #expect(byId["tr"]?.col == 64 - 16 && byId["tr"]?.row == 0)
        #expect(byId["bl"]?.col == 0 && byId["bl"]?.row == 36 - 16)
        #expect(byId["br"]?.col == 64 - 12 && byId["br"]?.row == 36 - 12)
    }

    @Test("Tight viewports resolve collisions without overlapping and preserve widget order")
    func collisionAvoidanceOnCompactViewport() {
        let widgets = [
            DesktopWidgetInstance(id: "a", type: "clock", col: 10, row: 10, colSpan: 16, rowSpan: 10),
            DesktopWidgetInstance(id: "b", type: "timer", col: 28, row: 10, colSpan: 16, rowSpan: 10),
            DesktopWidgetInstance(id: "c", type: "my-tree", col: 46, row: 10, colSpan: 16, rowSpan: 10)
        ]
        let layout = DesktopLayout(columns: 80, rows: 40, widgets: widgets)

        // Narrow to 40x30 where all 3 cannot sit side-by-side in one row
        let projected = DesktopLayoutProjector.project(layout: layout, toColumns: 40, rows: 30)
        #expect(projected.map(\.id) == ["a", "b", "c"])

        for i in 0..<projected.count {
            let a = projected[i]
            #expect(a.col >= 0 && a.col + a.colSpan <= 40)
            #expect(a.row >= 0 && a.row + a.rowSpan <= 30)
            for j in (i + 1)..<projected.count {
                let b = projected[j]
                let overlaps = a.col < (b.col + b.colSpan) && (a.col + a.colSpan) > b.col
                    && a.row < (b.row + b.rowSpan) && (a.row + a.rowSpan) > b.row
                #expect(!overlaps)
            }
        }
    }
}
