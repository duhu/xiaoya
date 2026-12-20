import AppKit
import SwiftUI
import WebKit
import XiaoyaCore
import XiaoyaPlatform
import XiaoyaUI

// MARK: - Locked-Down SVG Renderer (For Backend-Sanitized Mnemonic Illustrations)

struct XiaoyaSafeSVGView: NSViewRepresentable {
    let svgMarkup: String

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.setValue(false, forKey: "drawsBackground")
        webView.allowsMagnification = false
        webView.allowsBackForwardNavigationGestures = false
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        if context.coordinator.lastSVG == svgMarkup { return }
        context.coordinator.lastSVG = svgMarkup
        let html = """
        <!doctype html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src 'none';">
        <style>
          html, body {
            margin: 0; padding: 0; width: 100%; height: 100%;
            background: transparent; overflow: hidden;
            display: flex; align-items: center; justify-content: center;
          }
          svg {
            max-width: 100%; max-height: 100%;
            width: 100%; height: 100%;
            object-fit: contain;
          }
        </style>
        </head>
        <body>\(svgMarkup)</body>
        </html>
        """
        webView.loadHTMLString(html, baseURL: nil)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        var lastSVG: String = ""
    }
}

// MARK: - Target Word Highlighter for Example Sentences

struct EnglishHighlightedSentenceView: View {
    let sentence: String
    let targetWord: String
    let accent: Color

    var body: some View {
        Text(highlightedAttributedString)
            .font(XiaoyaType.rounded(15.5, weight: .regular))
            .foregroundStyle(XiaoyaPalette.ink)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
    }

    private var highlightedAttributedString: AttributedString {
        let cleanSentence = XiaoyaTextSanitizer.clean(sentence)
        var attributed = AttributedString(cleanSentence)
        let target = targetWord.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return attributed }

        let escaped = NSRegularExpression.escapedPattern(for: target)
        let pattern = target.contains(" ")
            ? "\\b\(escaped)\\b"
            : "\\b\(escaped)(?:s|es|ed|ing|er|est)?\\b"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return attributed
        }
        let nsSentence = cleanSentence as NSString
        let matches = regex.matches(in: cleanSentence, range: NSRange(location: 0, length: nsSentence.length))
        let highlightColor = XiaoyaAccentContrast(accent).onPaper

        for match in matches {
            if let range = Range(match.range, in: cleanSentence),
               let attrRange = Range(range, in: attributed) {
                attributed[attrRange].foregroundColor = highlightColor
                attributed[attrRange].font = XiaoyaType.rounded(15.5, weight: .bold)
            }
        }
        return attributed
    }
}

// MARK: - Full Floating Liquid Glass Overlay: 「查单词 · 英语词典」

@MainActor
struct NativeEnglishWordHelperOverlay: View {
    @ObservedObject var controller: EnglishWordHelperController
    @ObservedObject var windowManager: XiaoyaWindowManager
    let accent: Color
    let onClose: () -> Void

    @State private var presentationToken: UUID? = nil
    @State private var expandAllTextbooks: Bool = false
    @FocusState private var searchFocused: Bool

    private var ink: Color { XiaoyaPalette.ink }
    private var muted: Color { XiaoyaPalette.secondaryInk }
    private var subtleInk: Color { XiaoyaPalette.tertiaryInk }
    private var brandAccent: Color { accent }

    private var unifiedExamples: [EnglishExampleSentence] {
        controller.libraryExamples + controller.aiExamples
    }

    private var isVoiceTranscriptStatus: Bool {
        controller.statusText.hasPrefix("听到：") || controller.statusText.hasPrefix("听到「")
    }

    var body: some View {
        let geometrySpec = windowManager.descriptor(for: XiaoyaBuiltInAppID.englishWordHelper)?.geometry
            ?? XiaoyaWindowGeometrySpec(
                defaultWidth: 1080,
                defaultHeight: 690,
                minWidth: 820,
                minHeight: 540,
                allowsResize: true,
                allowsFullscreen: false,
                allowsMinimize: false,
                usesSidebarByDefault: false
            )

        XiaoyaWindowShell(
            appId: XiaoyaBuiltInAppID.englishWordHelper,
            title: "查单词",
            subtitle: "中英互查 · 自然拼读 · 教材定位 · 例句",
            symbol: "text.book.closed.fill",
            accent: brandAccent,
            geometrySpec: geometrySpec,
            isFullscreen: false,
            usePaperStage: true,
            stagePadding: 20,
            savedRect: windowManager.savedFrames[XiaoyaBuiltInAppID.englishWordHelper],
            onCommitRect: { rect in
                windowManager.commitFrame(rect, forAppId: XiaoyaBuiltInAppID.englishWordHelper)
            },
            onCenterReset: {
                windowManager.centerAndResetFrame(forAppId: XiaoyaBuiltInAppID.englishWordHelper)
            },
            onClose: onClose,
            headerLeading: {
                headerSearchField
            },
            content: {
                HStack(alignment: .top, spacing: 16) {
                    leftCardColumn
                        .frame(minWidth: 340, maxWidth: 448)
                        .frame(maxHeight: .infinity)
                    rightDictionaryColumn
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            },
            overlayLayer: {
                if controller.isRecording {
                    listeningOverlay
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
        )
        .onExitCommand {
            onClose()
        }
        .onChange(of: controller.currentWord?.normalizedWord) { _, _ in
            expandAllTextbooks = false
        }
        .onAppear {
            if presentationToken == nil {
                presentationToken = controller.registerPresentation()
            }
        }
        .onDisappear {
            if let token = presentationToken {
                presentationToken = nil
                controller.unregisterPresentation(token)
            }
            controller.endHoldToTalk(forceCancel: true)
            controller.stopSpeech()
        }
    }

    // MARK: - Top Frosted Search Bar

    private var headerSearchField: some View {
        let canLookup = !controller.isBusy && !controller.queryInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(muted)
            TextField("输入英文单词或中文释义（如 elephant / 蝴蝶）回车查词", text: $controller.queryInput)
                .textFieldStyle(.plain)
                .font(XiaoyaType.rounded(15))
                .foregroundStyle(ink)
                .focused($searchFocused)
                .onSubmit {
                    controller.lookupText(controller.queryInput)
                }
            if !controller.queryInput.isEmpty {
                Button {
                    controller.queryInput = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(subtleInk)
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
            }
            Button(controller.isBusy ? "查词中" : "查词") {
                controller.lookupText(controller.queryInput)
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, emphasized: canLookup, compact: true))
            .disabled(!canLookup)
        }
        .padding(.leading, 13)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
        .frame(maxWidth: 480)
        .xiaoyaFrostedHUD(in: Capsule())
    }

    // MARK: - Left Card: Hero Spelling, Phonics Syllables, Audio & Generous Illustration

    private var leftCardColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let word = controller.currentWord {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        headwordAndPronunciationBlock(word)
                        illustrationBlock(word)
                        if !word.phonics.isEmpty {
                            phonemeStrip(word)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                emptyStageView
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .xiaoyaPaperCard(cornerRadius: 20, padding: 20)
    }

    private func headwordAndPronunciationBlock(_ word: EnglishWordItem) -> some View {
        let dotColor: Color = word.status == "wrong"
            ? XiaoyaPalette.statusCoral
            : word.status == "learning"
                ? XiaoyaPalette.statusAmber
                : word.status == "mastered" ? brandAccent : subtleInk
        let letterCount = word.word.filter { $0.isLetter }.count

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(XiaoyaTextSanitizer.clean(word.word))
                    .font(XiaoyaType.rounded(40, weight: .bold))
                    .foregroundStyle(ink)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    Circle().fill(dotColor).frame(width: 6, height: 6)
                    Text("\(word.statusLabel) · \(letterCount)字母")
                        .font(XiaoyaType.rounded(13, weight: .medium))
                        .foregroundStyle(subtleInk)
                        .lineLimit(1)
                }
            }

            if word.displayChunks.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    EnglishPhonicsSyllableBlocksView(
                        chunks: word.displayChunks,
                        accent: brandAccent,
                        size: .compact,
                        showSeparator: true,
                        activeIndex: controller.activeSyllableIndex,
                        onTapChunk: { _ in
                            controller.speakSyllables(for: word)
                        }
                    )
                    .padding(.vertical, 2)
                }
            }

            HStack(spacing: 8) {
                if !word.phoneticUs.isEmpty {
                    Text("美 \(XiaoyaTextSanitizer.clean(word.phoneticUs))")
                        .font(XiaoyaType.mono(15, weight: .medium))
                        .foregroundStyle(muted)
                        .textSelection(.enabled)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Button {
                    controller.speakWord(word.word)
                } label: {
                    Label("美音", systemImage: "speaker.wave.2.fill")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, emphasized: true, compact: true))

                Button {
                    controller.speakSyllables(for: word)
                } label: {
                    Label(
                        controller.isSpeaking && controller.activeSyllableIndex != nil ? "慢读中" : "慢读",
                        systemImage: "waveform"
                    )
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, emphasized: controller.activeSyllableIndex != nil, compact: true))
            }
        }
    }

    private func illustrationBlock(_ word: EnglishWordItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(XiaoyaPalette.warmPaper)

                if let image = controller.wordImages[word.imageUrl] {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .padding(10)
                } else if let svg = controller.wordSVGs[word.imageUrl] {
                    XiaoyaSafeSVGView(svgMarkup: svg)
                        .allowsHitTesting(false)
                        .padding(8)
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "photo")
                            .font(.system(size: 24, weight: .regular))
                            .foregroundStyle(subtleInk)
                        Text("正在准备示意图…")
                            .font(XiaoyaType.rounded(13))
                            .foregroundStyle(subtleInk)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 204)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            if !word.mnemonicHint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "lightbulb")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(subtleInk)
                        .padding(.top, 2)
                    Text(XiaoyaTextSanitizer.clean(word.mnemonicHint))
                        .font(XiaoyaType.rounded(13.5, weight: .regular))
                        .foregroundStyle(muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 2)
            }
        }
        .padding(.top, 2)
    }

    private func phonemeStrip(_ word: EnglishWordItem) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("点读音素")
                .font(XiaoyaType.rounded(13, weight: .medium))
                .foregroundStyle(subtleInk)
                .padding(.top, 5)
                .fixedSize()

            ParentFlowLayout(spacing: 6, rowSpacing: 6) {
                ForEach(word.phonics, id: \.self) { tip in
                    phonicsPill(for: tip)
                }
            }
        }
        .padding(.top, 2)
    }

    @ViewBuilder
    private func phonicsPill(for tip: EnglishPhonicsTip) -> some View {
        let part = XiaoyaTextSanitizer.clean(tip.part)
        let ipa = XiaoyaTextSanitizer.clean(tip.ipa)
        let label = part.isEmpty ? ipa : part
        let tooltip = tip.tip.isEmpty ? "点击试听标准音素" : XiaoyaTextSanitizer.clean(tip.tip)

        if let urlPath = tip.playableAudioUrl {
            let isPlaying = controller.activePhonicsURL == urlPath
            Button {
                controller.playPhonicsTip(tip)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: isPlaying ? "speaker.wave.3.fill" : "speaker.wave.2")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(isPlaying ? XiaoyaAccentContrast(brandAccent).onFill : muted)
                    Text(label)
                        .font(XiaoyaType.rounded(13, weight: .semibold))
                        .foregroundStyle(isPlaying ? XiaoyaAccentContrast(brandAccent).onFill : muted)
                    if !part.isEmpty && !ipa.isEmpty {
                        Text(ipa)
                            .font(XiaoyaType.mono(13, weight: .regular))
                            .foregroundStyle(isPlaying ? XiaoyaAccentContrast(brandAccent).onFill.opacity(0.9) : subtleInk)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(isPlaying ? brandAccent : XiaoyaPalette.subtleSurface, in: Capsule())
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()
            .help(tooltip)
        } else {
            HStack(spacing: 4) {
                Text(label)
                    .font(XiaoyaType.rounded(13, weight: .medium))
                    .foregroundStyle(muted)
                if !part.isEmpty && !ipa.isEmpty {
                    Text(ipa)
                        .font(XiaoyaType.mono(13, weight: .regular))
                        .foregroundStyle(subtleInk)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(XiaoyaPalette.subtleSurface, in: Capsule())
            .help(tooltip)
        }
    }

    private var emptyStageView: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 8)
            Image(systemName: "text.book.closed")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(XiaoyaAccentContrast(brandAccent).onPaper)
                .frame(width: 56, height: 56)
                .background(brandAccent.opacity(0.10), in: Circle())

            Text("有单词不认识？")
                .font(XiaoyaType.rounded(24, weight: .semibold))
                .foregroundStyle(ink)

            Text("输入英文单词或中文词语，或按住右下角按钮直接问我")
                .font(XiaoyaType.rounded(14))
                .foregroundStyle(muted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)

            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    starterPill("elephant")
                    starterPill("calendar")
                }
                HStack(spacing: 8) {
                    starterPill("蝴蝶用英语怎么说")
                    starterPill("急救")
                }
            }
            .padding(.top, 4)

            if !controller.recentWords.isEmpty {
                HStack(spacing: 6) {
                    Text("最近：")
                        .font(XiaoyaType.rounded(13, weight: .medium))
                        .foregroundStyle(subtleInk)
                    ForEach(controller.recentWords.prefix(4), id: \.self) { recent in
                        Button(recent) {
                            controller.lookupText(recent)
                        }
                        .buttonStyle(.plain)
                        .font(XiaoyaType.rounded(13, weight: .medium))
                        .foregroundStyle(muted)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(XiaoyaPalette.subtleSurface, in: Capsule())
                        .xiaoyaPointerHover()
                    }
                }
                .padding(.top, 10)
            }

            Spacer(minLength: 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func starterPill(_ query: String) -> some View {
        Button {
            controller.lookupText(query)
        } label: {
            Text("「\(query)」")
        }
        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, emphasized: true, compact: true))
    }

    // MARK: - Right Column: Hero Core Meaning, Unified Examples, Grouped Weakened Metadata

    private var rightDictionaryColumn: some View {
        VStack(spacing: 12) {
            topCandidateOrRecentStrip
            dictionaryDetailCard
            holdToTalkButton
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var topCandidateOrRecentStrip: some View {
        if controller.candidates.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(controller.candidates) { cand in
                        let isActive = controller.currentWord?.normalizedWord == cand.normalizedWord
                        Button {
                            controller.selectCandidate(cand)
                        } label: {
                            Text(cand.zhSummary.isEmpty ? cand.word : "\(cand.word) · \(cand.zhSummary)")
                        }
                        .buttonStyle(XiaoyaGlassPillButtonStyle(accent: brandAccent, isActive: isActive, compact: true))
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(height: 30)
        } else if controller.isStatusError || isVoiceTranscriptStatus {
            HStack {
                Text(XiaoyaTextSanitizer.clean(controller.statusText))
                    .font(XiaoyaType.rounded(13.5, weight: .medium))
                    .foregroundStyle(controller.isStatusError ? XiaoyaPalette.statusAmber : muted)
                    .lineLimit(1)
                Spacer()
            }
            .frame(height: 26)
            .padding(.horizontal, 4)
        } else if controller.currentWord != nil {
            let others = controller.recentWords
                .filter { $0.caseInsensitiveCompare(controller.currentWord?.word ?? "") != .orderedSame }
                .prefix(4)
            if !others.isEmpty {
                HStack(spacing: 6) {
                    Text("最近：")
                        .font(XiaoyaType.rounded(13, weight: .medium))
                        .foregroundStyle(subtleInk)
                    ForEach(Array(others), id: \.self) { recent in
                        Button(recent) {
                            controller.lookupText(recent)
                        }
                        .buttonStyle(.plain)
                        .font(XiaoyaType.rounded(13, weight: .medium))
                        .foregroundStyle(muted)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(XiaoyaPalette.subtleSurface, in: Capsule())
                        .xiaoyaPointerHover()
                    }
                    Spacer()
                }
                .frame(height: 26)
                .padding(.horizontal, 2)
            }
        }
    }

    private var dictionaryDetailCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let word = controller.currentWord {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 15) {
                        definitionsSection(word)
                        XiaoyaHairlineDivider()
                        examplesSection(word)
                        XiaoyaHairlineDivider()
                        groupedMetadataFooter(word)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                VStack(spacing: 10) {
                    Text("专业儿童词典解析")
                        .font(XiaoyaType.rounded(18, weight: .semibold))
                        .foregroundStyle(ink)
                    Text("精确拼写、自然拼读、核心释义、教材收录位置，以及词库与 AI 拓展例句。")
                        .font(XiaoyaType.rounded(14))
                        .foregroundStyle(subtleInk)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 360)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .xiaoyaPaperCard(cornerRadius: 20, padding: 20)
    }

    private func definitionsSection(_ word: EnglishWordItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if !word.posList.isEmpty {
                ForEach(Array(word.posList.enumerated()), id: \.offset) { index, entry in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        if !entry.pos.trimmingCharacters(in: .whitespaces).isEmpty {
                            Text(XiaoyaTextSanitizer.clean(entry.pos))
                                .font(XiaoyaType.mono(13.5, weight: .semibold))
                                .foregroundStyle(XiaoyaAccentContrast(brandAccent).onPaper)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2.5)
                                .background(brandAccent.opacity(0.10), in: Capsule())
                        }
                        Text(XiaoyaTextSanitizer.clean(entry.zh))
                            .font(XiaoyaType.rounded(index == 0 ? 22 : 16.5, weight: index == 0 ? .bold : .semibold))
                            .foregroundStyle(ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else {
                Text(word.zhSummary.isEmpty ? "待补充释义" : XiaoyaTextSanitizer.clean(word.zhSummary))
                    .font(XiaoyaType.rounded(22, weight: .bold))
                    .foregroundStyle(ink)
            }
        }
    }

    private func examplesSection(_ word: EnglishWordItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("例句")
                    .font(XiaoyaType.rounded(13.5, weight: .semibold))
                    .foregroundStyle(subtleInk)
                Spacer()
                Button {
                    controller.fetchAIExamples(refresh: true)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: controller.isLoadingAIExamples ? "hourglass" : "arrow.clockwise")
                            .font(.system(size: 13, weight: .medium))
                        Text(controller.isLoadingAIExamples ? "生成中…" : "换 2 句")
                            .font(XiaoyaType.rounded(13, weight: .medium))
                    }
                    .foregroundStyle(controller.isLoadingAIExamples ? subtleInk : muted)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                }
                .buttonStyle(.plain)
                .disabled(controller.isLoadingAIExamples)
                .xiaoyaPointerHover(enabled: !controller.isLoadingAIExamples)
                .help("用 AI 生成 2 条新的生活场景例句")
            }

            if !unifiedExamples.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(unifiedExamples) { ex in
                        exampleRow(ex, targetWord: word.word)
                    }
                }
            }

            if controller.isLoadingAIExamples && controller.aiExamples.isEmpty {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("正在补充 2 条 AI 例句…")
                        .font(XiaoyaType.rounded(13.5))
                        .foregroundStyle(subtleInk)
                }
                .padding(.vertical, 4)
            } else if let err = controller.aiExamplesError, controller.aiExamples.isEmpty {
                HStack(spacing: 10) {
                    Text(XiaoyaTextSanitizer.clean(err))
                        .font(XiaoyaType.rounded(13.5))
                        .foregroundStyle(XiaoyaPalette.statusAmber)
                        .lineLimit(1)
                    Spacer()
                    Button("重试") {
                        controller.fetchAIExamples(refresh: true)
                    }
                    .buttonStyle(.plain)
                    .font(XiaoyaType.rounded(13.5, weight: .semibold))
                    .foregroundStyle(XiaoyaAccentContrast(brandAccent).onPaper)
                    .xiaoyaPointerHover()
                }
                .padding(.vertical, 2)
            } else if unifiedExamples.isEmpty {
                Text("暂无例句，点击右上角「换 2 句」生成生活场景例句。")
                    .font(XiaoyaType.rounded(13.5))
                    .foregroundStyle(subtleInk)
            }
        }
    }

    private func exampleRow(_ ex: EnglishExampleSentence, targetWord: String) -> some View {
        let isPlaying = controller.activeExampleId == ex.id
        let badgeText: String = {
            if ex.source == "library" { return "词库" }
            let trimmedScene = (ex.scene ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmedScene.isEmpty ? "AI" : trimmedScene
        }()

        return HStack(alignment: .top, spacing: 10) {
            Button {
                controller.speakExample(ex)
            } label: {
                Image(systemName: isPlaying ? "speaker.wave.3.fill" : "speaker.wave.2")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isPlaying ? XiaoyaAccentContrast(brandAccent).onFill : XiaoyaAccentContrast(brandAccent).onPaper)
                    .frame(width: 28, height: 28)
                    .background(isPlaying ? brandAccent : XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()
            .help("朗读这条例句")

            VStack(alignment: .leading, spacing: 3) {
                EnglishHighlightedSentenceView(sentence: ex.en, targetWord: targetWord, accent: brandAccent)
                if !ex.zh.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(XiaoyaTextSanitizer.clean(ex.zh))
                        .font(XiaoyaType.rounded(13.5))
                        .foregroundStyle(muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(XiaoyaTextSanitizer.clean(badgeText))
                .font(XiaoyaType.rounded(13, weight: .medium))
                .foregroundStyle(subtleInk)
                .padding(.top, 2)
                .fixedSize()
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 6)
        .background(isPlaying ? brandAccent.opacity(0.07) : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func groupedMetadataFooter(_ word: EnglishWordItem) -> some View {
        let items = controller.textbooks
        let visibleItems = expandAllTextbooks ? items : Array(items.prefix(3))
        let hiddenCount = max(0, items.count - visibleItems.count)

        return VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .top, spacing: 8) {
                Text("教材收录")
                    .font(XiaoyaType.rounded(13, weight: .medium))
                    .foregroundStyle(subtleInk)
                    .padding(.top, 4)
                    .fixedSize()

                if items.isEmpty {
                    Text("课外拓展词")
                        .font(XiaoyaType.rounded(13))
                        .foregroundStyle(subtleInk)
                        .padding(.top, 4)
                } else {
                    ParentFlowLayout(spacing: 6, rowSpacing: 6) {
                        ForEach(visibleItems) { place in
                            HStack(spacing: 5) {
                                if place.tier == "primary" {
                                    Circle()
                                        .fill(brandAccent.opacity(0.72))
                                        .frame(width: 5, height: 5)
                                }
                                Text(compactTextbookLabel(place))
                                    .font(XiaoyaType.rounded(13, weight: .medium))
                                    .foregroundStyle(muted)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                            .background(XiaoyaPalette.subtleSurface, in: Capsule())
                            .help(XiaoyaTextSanitizer.clean(place.locationLabel))
                        }

                        if hiddenCount > 0 {
                            Button("+\(hiddenCount) 本") {
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    expandAllTextbooks = true
                                }
                            }
                            .buttonStyle(.plain)
                            .font(XiaoyaType.rounded(13, weight: .medium))
                            .foregroundStyle(muted)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                            .background(XiaoyaPalette.subtleSurface, in: Capsule())
                            .xiaoyaPointerHover()
                        } else if expandAllTextbooks && items.count > 3 {
                            Button("收起") {
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    expandAllTextbooks = false
                                }
                            }
                            .buttonStyle(.plain)
                            .font(XiaoyaType.rounded(13, weight: .medium))
                            .foregroundStyle(subtleInk)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                            .background(XiaoyaPalette.subtleSurface, in: Capsule())
                            .xiaoyaPointerHover()
                        }
                    }
                }
            }

            if !word.structureHint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("构词提示：\(XiaoyaTextSanitizer.clean(word.structureHint))")
                    .font(XiaoyaType.rounded(13))
                    .foregroundStyle(subtleInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func compactTextbookLabel(_ place: EnglishTextbookPlacement) -> String {
        let book = XiaoyaTextSanitizer.clean(place.bookTitle.isEmpty ? place.bookCode : place.bookTitle)
        let detail = [place.unitTag, place.lessonTag]
            .map { XiaoyaTextSanitizer.clean($0) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return detail.isEmpty ? book : "\(book) · \(detail)"
    }

    // MARK: - Single Primary Solid CTA: Hold-to-Talk Voice Button

    private var holdToTalkButton: some View {
        let title: String = {
            if controller.isBusy { return "正在识别并查找单词…" }
            if !controller.isRecording {
                return controller.isMousePTTReady ? "按住说话查词（支持鼠标语音键）" : "按住说话，问英文或中文单词"
            }
            return controller.isCancelZone ? "松开取消提问" : "松开立即查单词"
        }()
        let tint: Color = controller.isCancelZone ? XiaoyaPalette.statusCoral : brandAccent

        return HStack(spacing: 8) {
            Image(systemName: "mic.fill")
                .font(.system(size: 15, weight: .semibold))
            Text(title)
                .font(XiaoyaType.rounded(15, weight: .semibold))
        }
        .foregroundStyle(XiaoyaAccentContrast(tint).onFill)
        .frame(maxWidth: .infinity)
        .frame(height: 46)
        .background(
            LinearGradient(
                colors: [tint.opacity(0.98), tint.opacity(0.90)],
                startPoint: .top,
                endPoint: .bottom
            ),
            in: Capsule()
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.32), Color.white.opacity(0.05)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.85
                )
        )
        .shadow(color: tint.opacity(0.22), radius: 8, y: 3)
        .contentShape(Capsule())
        .xiaoyaPointerHover(enabled: !controller.isBusy)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard !controller.isBusy else { return }
                    if !controller.isRecording {
                        controller.beginHoldToTalk()
                    }
                    controller.updateHoldCancelZone(value.translation.height < -80)
                }
                .onEnded { _ in
                    controller.endHoldToTalk()
                }
        )
    }

    private var listeningOverlay: some View {
        let tint = controller.isCancelZone ? Color(red: 0.878, green: 0.329, blue: 0.173) : brandAccent
        return ZStack {
            Color(red: 0.063, green: 0.149, blue: 0.118).opacity(0.32)
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))

            VStack(spacing: 14) {
                ZStack {
                    Circle().fill(tint.opacity(0.16)).frame(width: 96 + 48 * controller.micLevel)
                    Circle().fill(tint.opacity(0.30)).frame(width: 84 + 24 * controller.micLevel)
                    Circle().fill(tint).frame(width: 74, height: 74)
                    Image(systemName: "mic.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(height: 112)

                Text(controller.isCancelZone ? "松开取消" : "正在听你说…")
                    .font(XiaoyaType.rounded(21, weight: .bold))
                    .foregroundStyle(.white)
                Text(controller.isCancelZone ? "向下移回继续说话" : "松手立即查单词 · 上滑取消")
                    .font(XiaoyaType.rounded(13.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.82))
            }
            .frame(width: 300, height: 240)
            .background(
                (controller.isCancelZone ? Color(red: 0.298, green: 0.114, blue: 0.082) : Color(red: 0.082, green: 0.220, blue: 0.180)).opacity(0.95),
                in: RoundedRectangle(cornerRadius: 26, style: .continuous)
            )
            .shadow(color: .black.opacity(0.28), radius: 18, y: 8)
        }
    }
}

// MARK: - Permanent Desktop Widget: 「查单词」 (Quick En/Zh Lookup + Hold-to-Talk)

@MainActor
struct NativeGlassWordWidget: View {
    @ObservedObject var controller: EnglishWordHelperController
    let accent: Color
    let onExpandFullOverlay: () -> Void

    @Environment(\.xiaoyaWidgetPrimaryInk) private var widgetPrimaryInk
    @Environment(\.xiaoyaWidgetSecondaryInk) private var widgetSecondaryInk
    @Environment(\.xiaoyaWidgetIsDarkGlass) private var isDarkGlass

    @State private var quickText: String = ""

    private var ink: Color { widgetPrimaryInk }
    private var muted: Color { widgetSecondaryInk }
    private var innerSurfaceFill: Color { isDarkGlass ? Color.white.opacity(0.14) : Color.white.opacity(0.68) }
    private var chipSurfaceFill: Color { isDarkGlass ? Color.white.opacity(0.12) : Color.white.opacity(0.60) }

    var body: some View {
        XiaoyaWidgetCardShell(surface: .glass) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "text.book.closed.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(accent)
                    Text("查单词")
                        .font(XiaoyaType.rounded(16, weight: .bold))
                        .foregroundStyle(ink)
                    if let word = controller.currentWord, !word.phoneticUs.isEmpty {
                        Text(word.phoneticUs)
                            .font(XiaoyaType.mono(13, weight: .medium))
                            .foregroundStyle(muted)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Button(action: onExpandFullOverlay) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(muted)
                            .frame(width: 24, height: 24)
                            .background(chipSurfaceFill, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                    .help("展开完整英语词典浮层")
                }

                HStack(spacing: 4) {
                    TextField("输英文或中文查词", text: $quickText)
                        .textFieldStyle(.plain)
                        .font(XiaoyaType.rounded(14.5, weight: .medium))
                        .foregroundStyle(ink)
                        .onSubmit { submitQuickLookup() }
                    Button(action: submitQuickLookup) {
                        Image(systemName: "arrow.right.circle.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(isDarkGlass ? accent : XiaoyaAccentContrast(accent).onPaper)
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(innerSurfaceFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                if let word = controller.currentWord {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            if word.displayChunks.count > 1 {
                                EnglishPhonicsSyllableBlocksView(
                                    chunks: word.displayChunks,
                                    accent: accent,
                                    size: .mini,
                                    showSeparator: true
                                )
                            } else {
                                Text(word.word)
                                    .font(XiaoyaType.rounded(17, weight: .bold))
                                    .foregroundStyle(ink)
                            }
                            Text("\(word.primaryPos) \(word.zhSummary)")
                                .font(XiaoyaType.rounded(13.5))
                                .foregroundStyle(muted)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Button {
                            controller.speakWord(word.word)
                        } label: {
                            Image(systemName: "speaker.wave.2.fill")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(isDarkGlass ? accent : XiaoyaAccentContrast(accent).onPaper)
                                .frame(width: 28, height: 28)
                                .background(chipSurfaceFill, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()
                    }
                } else {
                    HStack(spacing: 5) {
                        ForEach(controller.recentWords.prefix(3), id: \.self) { recent in
                            Button(recent) {
                                controller.lookupText(recent)
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
                            .font(XiaoyaType.rounded(13, weight: .semibold))
                            .foregroundStyle(ink)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(chipSurfaceFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }

                Spacer(minLength: 0)

                HStack(spacing: 5) {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 14, weight: .bold))
                    Text(controller.isBusy ? "识别中…" : (controller.isRecording ? "松手查单词" : "按住问单词"))
                        .font(XiaoyaType.rounded(14, weight: .bold))
                        .lineLimit(1)
                }
                .foregroundStyle(controller.isRecording ? .white : XiaoyaAccentContrast(accent).onFill)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(
                    (controller.isRecording ? XiaoyaPalette.statusAmber : accent),
                    in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                )
                .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .xiaoyaPointerHover()
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            guard !controller.isBusy else { return }
                            if !controller.isRecording { controller.beginHoldToTalk() }
                            controller.updateHoldCancelZone(val.translation.height < -60)
                        }
                        .onEnded { _ in
                            controller.endHoldToTalk()
                        }
                )
            }
            .padding(12)
        }
        .onDisappear {
            controller.endHoldToTalk(forceCancel: true)
        }
    }

    private func submitQuickLookup() {
        let q = quickText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        controller.lookupText(q)
        quickText = ""
    }
}
