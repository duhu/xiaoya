import SwiftUI
import Testing
@testable import XiaoyaUI

@Suite("XiaoyaUI Design & Motion System Invariants")
struct XiaoyaDesignSystemTests {
    @Test("Typography scale enforces 13pt child eye-care floor and monotonic hierarchy")
    func typographyScaleInvariants() {
        #expect(XiaoyaType.floor >= 13)
        #expect(XiaoyaType.caption >= XiaoyaType.floor)
        #expect(XiaoyaType.subhead >= XiaoyaType.caption)
        #expect(XiaoyaType.body >= XiaoyaType.subhead)
        #expect(XiaoyaType.sectionTitle >= XiaoyaType.body)
        #expect(XiaoyaType.cardTitle >= XiaoyaType.sectionTitle)
        #expect(XiaoyaType.pageTitle >= XiaoyaType.cardTitle)
        #expect(XiaoyaType.hanzi >= 21)
    }

    @Test("XiaoyaTextSanitizer strips native color emojis while preserving Chinese and ASCII text")
    func textSanitizerStripsEmojis() {
        let dirty = "🎒 今日任务 ⭐ 苹果🍎 100分！"
        let cleaned = XiaoyaTextSanitizer.clean(dirty)
        #expect(cleaned == "今日任务 苹果 100分！")

        let plain = "每日默写：春眠不觉晓（第3课）"
        #expect(XiaoyaTextSanitizer.clean(plain) == plain)

        let variationSelector = "提醒⚠️ 完成✅"
        let cleanedVS = XiaoyaTextSanitizer.clean(variationSelector)
        #expect(!cleanedVS.contains("\u{FE0F}"))
        #expect(cleanedVS == "提醒 完成")
    }

    @Test("XiaoyaAccentContrast adapts foreground polarity for dark vs bright accents")
    func accentContrastPolarity() {
        let darkForest = XiaoyaAccentContrast(Color(red: 0.12, green: 0.48, blue: 0.36))
        let brightYellow = XiaoyaAccentContrast(Color(red: 0.98, green: 0.92, blue: 0.40))
        let env = EnvironmentValues()

        let darkFill = darkForest.onFill.resolve(in: env)
        #expect(darkFill.linearRed > 0.8 && darkFill.linearGreen > 0.8 && darkFill.linearBlue > 0.8)

        let brightFill = brightYellow.onFill.resolve(in: env)
        #expect(brightFill.linearRed < 0.3 && brightFill.linearGreen < 0.3 && brightFill.linearBlue < 0.3)
    }

    @Test("XiaoyaMotion respects Reduce Motion accessibility setting")
    func motionReduceMotionFallback() {
        #expect(XiaoyaMotion.resolve(XiaoyaMotion.playful, reduceMotion: true) == XiaoyaMotion.reduced)
        #expect(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: false) == XiaoyaMotion.panel)
    }
}
