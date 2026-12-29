import Foundation
import Testing
@testable import XiaoyaCore

@Suite("Desktop Layout & Policy Validation")
struct DesktopLayoutTests {
    @Test("Desktop layout validator enforces grid bounds, allowed sizes, overlap, and retired widget compatibility")
    func desktopLayoutValidationRules() throws {
        let validDefault = DesktopCatalog.defaultLayout()
        try DesktopLayoutValidator.validate(validDefault)
        #expect(validDefault.widgets.map(\.type) == ["clock", "timer"])

        // Overlapping widgets rejected
        let overlapping = DesktopLayout(widgets: [
            DesktopWidgetInstance(id: "w1", type: "clock", col: 0, row: 0, colSpan: 4, rowSpan: 2),
            DesktopWidgetInstance(id: "w2", type: "timer", col: 3, row: 1, colSpan: 4, rowSpan: 3)
        ])
        #expect(throws: DesktopLayoutValidationError.overlappingWidgets("w1", "w2")) {
            try DesktopLayoutValidator.validate(overlapping)
        }

        // Unsupported widget size rejected
        let badSize = DesktopLayout(widgets: [
            DesktopWidgetInstance(id: "w1", type: "clock", col: 0, row: 0, colSpan: 1, rowSpan: 2)
        ])
        #expect(throws: DesktopLayoutValidationError.unsupportedWidgetSize(type: "clock", colSpan: 1, rowSpan: 2)) {
            try DesktopLayoutValidator.validate(badSize)
        }

        // Intermediate free-resize size within [min..max] allowed
        let freeResized = DesktopLayout(
            wallpaperBackdrop: WallpaperBackdrop(scrimOpacity: 0.25, blurRadius: 8),
            widgets: [
                DesktopWidgetInstance(
                    id: "w1",
                    type: "clock",
                    col: 0,
                    row: 0,
                    colSpan: 5,
                    rowSpan: 3,
                    settings: ["surface": .string("clear")]
                )
            ]
        )
        try DesktopLayoutValidator.validate(freeResized)

        // Duplicate singleton widget rejected
        let dupClock = DesktopLayout(widgets: [
            DesktopWidgetInstance(id: "c1", type: "clock", col: 0, row: 0, colSpan: 4, rowSpan: 2),
            DesktopWidgetInstance(id: "c2", type: "clock", col: 4, row: 0, colSpan: 4, rowSpan: 2)
        ])
        #expect(throws: DesktopLayoutValidationError.duplicateSingletonWidget("clock")) {
            try DesktopLayoutValidator.validate(dupClock)
        }

        // Retired web-app widgets load cleanly so persisted layouts can be normalized without reset
        let withRetired = DesktopLayout(
            columns: 64,
            rows: 40,
            widgets: [
                DesktopWidgetInstance(id: "c1", type: "clock", col: 0, row: 0, colSpan: 16, rowSpan: 8),
                DesktopWidgetInstance(id: "r1", type: "live-app", col: 20, row: 0, colSpan: 30, rowSpan: 20, settings: ["appId": .string("focus-timer")]),
                DesktopWidgetInstance(id: "r2", type: "app-summary", col: 0, row: 10, colSpan: 16, rowSpan: 12, settings: ["appId": .string("demo-reader")])
            ]
        )
        try DesktopLayoutValidator.validate(withRetired)

        // Unknown future widget preserved on legacy 12-col layouts as long as grid bounds are valid
        let futureWidget = DesktopLayout(widgets: [
            DesktopWidgetInstance(id: "c1", type: "clock", col: 0, row: 0, colSpan: 4, rowSpan: 2),
            DesktopWidgetInstance(id: "f1", type: "future-weather", col: 4, row: 0, colSpan: 4, rowSpan: 2)
        ])
        try DesktopLayoutValidator.validate(futureWidget)
    }

    @Test("LauncherPolicy decodes both modern and legacy policy JSONs with TTL bounds")
    func launcherPolicyDecoding() throws {
        let legacyJSON = Data("""
        {
          "schemaVersion": 1,
          "kioskEnabledByDefault": false,
          "parentGrantTtlSeconds": 180,
          "apps": { "demo-hello": { "enabled": true } }
        }
        """.utf8)
        let decoded = try JSONDecoder().decode(LauncherPolicy.self, from: legacyJSON)
        #expect(decoded.schemaVersion == 1)
        #expect(decoded.kioskEnabledByDefault == false)
        #expect(decoded.parentGrantTtlSeconds == 180)

        let badTtl = Data("""
        {
          "schemaVersion": 1,
          "parentGrantTtlSeconds": 10
        }
        """.utf8)
        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(LauncherPolicy.self, from: badTtl)
        }
    }
}
