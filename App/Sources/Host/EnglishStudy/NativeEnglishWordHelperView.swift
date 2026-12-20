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
    private var brandAccent: Color { accent }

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
                        .frame(minWidth: 340, maxWidth: 460)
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
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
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

    // MARK: - Left Column: Headword, Phonics, Syllables & Illustration

    private var leftCardColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let word = controller.currentWord {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        wordMetaHeader(word)
                        XiaoyaHairlineDivider()
                        headwordAndPronunciationBlock(word)
                        if !word.phonics.isEmpty || !word.structureHint.isEmpty {
                            phonicsRulesBlock(word)
                        }
                        XiaoyaHairlineDivider()
                        illustrationBlock(word)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                emptyStageView
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .xiaoyaPaperCard(cornerRadius: 20, padding: 18)
    }

    private func wordMetaHeader(_ word: EnglishWordItem) -> some View {
        let dotColor: Color = word.status == "wrong"
            ? XiaoyaPalette.statusCoral
            : word.status == "learning"
                ? XiaoyaPalette.statusAmber
                : word.status == "mastered" ? brandAccent : XiaoyaPalette.tertiaryInk
        let letterCount = word.word.filter { $0.isLetter }.count
        let syllableCount = max(1, word.displayChunks.count)

        return HStack(spacing: 8) {
            HStack(spacing: 5) {
                Circle().fill(dotColor).frame(width: 7, height: 7)
                Text(word.statusLabel)
                    .font(XiaoyaType.rounded(13.5, weight: .semibold))
                    .foregroundStyle(muted)
            }
            Spacer(minLength: 4)
            Text("\(letterCount) 字母 · \(syllableCount) 音节")
                .font(XiaoyaType.mono(13.5, weight: .medium))
                .foregroundStyle(XiaoyaPalette.tertiaryInk)
        }
    }

    private func headwordAndPronunciationBlock(_ word: EnglishWordItem) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(XiaoyaTextSanitizer.clean(word.word))
                .font(XiaoyaType.rounded(34, weight: .bold))
                .foregroundStyle(ink)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)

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

            if !word.phoneticUs.isEmpty {
                Text("美  \(XiaoyaTextSanitizer.clean(word.phoneticUs))")
                    .font(XiaoyaType.mono(15, weight: .medium))
                    .foregroundStyle(muted)
                    .textSelection(.enabled)
            }

            HStack(spacing: 8) {
                Button {
                    controller.speakWord(word.word)
                } label: {
                    Label("美音朗读", systemImage: "speaker.wave.2.fill")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, emphasized: true, compact: true))

                Button {
                    controller.speakSyllables(for: word)
                } label: {
                    Label(
                        controller.isSpeaking && controller.activeSyllableIndex != nil ? "慢读中…" : "拆音慢读",
                        systemImage: "waveform"
                    )
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, emphasized: controller.activeSyllableIndex != nil, compact: true))
            }
        }
    }

    private func phonicsRulesBlock(_ word: EnglishWordItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("自然拼读拆解")
                .font(XiaoyaType.rounded(13.5, weight: .semibold))
                .foregroundStyle(XiaoyaPalette.tertiaryInk)

            if !word.phonics.isEmpty {
                ParentFlowLayout(spacing: 7, rowSpacing: 7) {
                    ForEach(word.phonics, id: \.self) { tip in
                        phonicsPill(for: tip)
                    }
                }
                let notes = word.phonics
                    .map { XiaoyaTextSanitizer.clean($0.tip) }
                    .filter { !$0.isEmpty }
                if !notes.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(notes.prefix(4).enumerated()), id: \.offset) { _, note in
                            Text("· \(note)")
                                .font(XiaoyaType.rounded(13.5))
                                .foregroundStyle(muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            if !word.structureHint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(XiaoyaTextSanitizer.clean(word.structureHint))
                    .font(XiaoyaType.rounded(13.5, weight: .medium))
                    .foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private func phonicsPill(for tip: EnglishPhonicsTip) -> some View {
        let part = XiaoyaTextSanitizer.clean(tip.part)
        let ipa = XiaoyaTextSanitizer.clean(tip.ipa)
        let label = part.isEmpty ? ipa : part
        if let urlPath = tip.playableAudioUrl {
            let isPlaying = controller.activePhonicsURL == urlPath
            Button {
                controller.playPhonicsTip(tip)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: isPlaying ? "speaker.wave.3.fill" : "speaker.wave.2")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isPlaying ? XiaoyaAccentContrast(brandAccent).onFill : XiaoyaAccentContrast(brandAccent).onPaper)
                    Text(label)
                        .font(XiaoyaType.rounded(13.5, weight: .semibold))
                        .foregroundStyle(isPlaying ? XiaoyaAccentContrast(brandAccent).onFill : ink)
                    if !part.isEmpty && !ipa.isEmpty {
                        Text(ipa)
                            .font(XiaoyaType.mono(13, weight: .regular))
                            .foregroundStyle(isPlaying ? XiaoyaAccentContrast(brandAccent).onFill.opacity(0.9) : XiaoyaPalette.tertiaryInk)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(isPlaying ? brandAccent : XiaoyaPalette.subtleSurface, in: Capsule())
                .overlay(
                    Capsule().strokeBorder(isPlaying ? brandAccent : XiaoyaPalette.hairline, lineWidth: 0.9)
                )
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()
            .help(tip.tip.isEmpty ? "点击试听标准音素" : XiaoyaTextSanitizer.clean(tip.tip))
        } else {
            HStack(spacing: 4) {
                Text(label)
                    .font(XiaoyaType.rounded(13.5, weight: .semibold))
                    .foregroundStyle(muted)
                if !part.isEmpty && !ipa.isEmpty {
                    Text(ipa)
                        .font(XiaoyaType.mono(13, weight: .regular))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(XiaoyaPalette.subtleSurface, in: Capsule())
            .help(XiaoyaTextSanitizer.clean(tip.tip))
        }
    }

    private func illustrationBlock(_ word: EnglishWordItem) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("图文联想示意图")
                .font(XiaoyaType.rounded(13.5, weight: .semibold))
                .foregroundStyle(XiaoyaPalette.tertiaryInk)

            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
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
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                        Text("正在准备示意图…")
                            .font(XiaoyaType.rounded(13.5))
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 172)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            if !word.mnemonicHint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "lightbulb")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(XiaoyaAccentContrast(brandAccent).onPaper)
                        .padding(.top, 2)
                    Text("巧记：\(XiaoyaTextSanitizer.clean(word.mnemonicHint))")
                        .font(XiaoyaType.rounded(14, weight: .medium))
                        .foregroundStyle(ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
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
                XiaoyaHairlineDivider()
                    .padding(.vertical, 6)
                VStack(spacing: 8) {
                    Text("最近查过")
                        .font(XiaoyaType.rounded(13.5, weight: .medium))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    ParentFlowLayout(spacing: 7, rowSpacing: 7) {
                        ForEach(controller.recentWords.prefix(6), id: \.self) { recent in
                            Button(recent) {
                                controller.lookupText(recent)
                            }
                            .buttonStyle(XiaoyaGlassPillButtonStyle(accent: brandAccent, isActive: false, compact: true))
                        }
                    }
                }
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

    // MARK: - Right Column: Definitions, Textbooks, Library & AI Examples, Voice Bar

    private var rightDictionaryColumn: some View {
        VStack(spacing: 12) {
            topCandidateOrStatusBar
            dictionaryDetailCard
            holdToTalkButton
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var topCandidateOrStatusBar: some View {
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
            .frame(height: 32)
        } else if !controller.statusText.isEmpty {
            HStack(spacing: 8) {
                Text(XiaoyaTextSanitizer.clean(controller.statusText))
                    .font(XiaoyaType.rounded(14, weight: .medium))
                    .foregroundStyle(controller.isStatusError ? XiaoyaPalette.statusAmber : muted)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if controller.currentWord != nil && !controller.recentWords.isEmpty {
                    ForEach(controller.recentWords.prefix(3).filter { $0.caseInsensitiveCompare(controller.currentWord?.word ?? "") != .orderedSame }, id: \.self) { recent in
                        Button(recent) {
                            controller.lookupText(recent)
                        }
                        .buttonStyle(XiaoyaGlassPillButtonStyle(accent: brandAccent, isActive: false, compact: true))
                    }
                }
            }
            .frame(height: 32)
            .padding(.horizontal, 4)
        }
    }

    private var dictionaryDetailCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let word = controller.currentWord {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 15) {
                        definitionsSection(word)
                        XiaoyaHairlineDivider()
                        textbooksSection
                        XiaoyaHairlineDivider()
                        examplesSection(word)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                VStack(spacing: 10) {
                    Text("这里会展示专业儿童词典解析")
                        .font(XiaoyaType.rounded(16, weight: .semibold))
                        .foregroundStyle(ink)
                    Text("包含精确拼写、自然拼读、词性与准确释义、所属教材与单元位置，以及词库例句和 2 条 AI 拓展例句。")
                        .font(XiaoyaType.rounded(14))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 380)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .xiaoyaPaperCard(cornerRadius: 20, padding: 18)
    }

    private func definitionsSection(_ word: EnglishWordItem) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("词性与释义")
                .font(XiaoyaType.rounded(13.5, weight: .semibold))
                .foregroundStyle(XiaoyaPalette.tertiaryInk)

            if !word.posList.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(word.posList.enumerated()), id: \.offset) { _, entry in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            if !entry.pos.trimmingCharacters(in: .whitespaces).isEmpty {
                                Text(XiaoyaTextSanitizer.clean(entry.pos))
                                    .font(XiaoyaType.mono(13.5, weight: .semibold))
                                    .foregroundStyle(XiaoyaAccentContrast(brandAccent).onPaper)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(brandAccent.opacity(0.10), in: Capsule())
                            }
                            Text(XiaoyaTextSanitizer.clean(entry.zh))
                                .font(XiaoyaType.rounded(17, weight: .semibold))
                                .foregroundStyle(ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            } else {
                Text(word.zhSummary.isEmpty ? "待补充释义" : XiaoyaTextSanitizer.clean(word.zhSummary))
                    .font(XiaoyaType.rounded(18, weight: .semibold))
                    .foregroundStyle(ink)
            }
        }
    }

    private var textbooksSection: some View {
        let items = controller.textbooks
        let visibleItems = expandAllTextbooks ? items : Array(items.prefix(4))
        let hiddenCount = max(0, items.count - visibleItems.count)

        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text("所属教材位置")
                    .font(XiaoyaType.rounded(13.5, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                if !items.isEmpty {
                    Text("共命中 \(items.count) 处")
                        .font(XiaoyaType.rounded(13, weight: .medium))
                        .foregroundStyle(muted)
                }
                Spacer()
            }

            if items.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    Text("课外拓展词（暂未收录在已导入教材中）")
                        .font(XiaoyaType.rounded(14))
                        .foregroundStyle(muted)
                }
                .padding(.vertical, 2)
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(visibleItems) { place in
                        HStack(alignment: .center, spacing: 9) {
                            Image(systemName: "book.closed.fill")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(place.tier == "primary" ? XiaoyaAccentContrast(brandAccent).onPaper : XiaoyaPalette.tertiaryInk)
                                .frame(width: 20)
                            Text(XiaoyaTextSanitizer.clean(place.locationLabel))
                                .font(XiaoyaType.rounded(14.5, weight: place.tier == "primary" ? .semibold : .medium))
                                .foregroundStyle(ink)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 6)
                            if !place.level.isEmpty {
                                Text(XiaoyaTextSanitizer.clean(place.level))
                                    .font(XiaoyaType.mono(13, weight: .medium))
                                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                            }
                        }
                    }

                    if hiddenCount > 0 {
                        Button("展开其余 \(hiddenCount) 处教材位置") {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                expandAllTextbooks = true
                            }
                        }
                        .buttonStyle(.plain)
                        .font(XiaoyaType.rounded(13.5, weight: .medium))
                        .foregroundStyle(XiaoyaAccentContrast(brandAccent).onPaper)
                        .xiaoyaPointerHover()
                        .padding(.top, 2)
                    } else if expandAllTextbooks && items.count > 4 {
                        Button("收起部分教材位置") {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                expandAllTextbooks = false
                            }
                        }
                        .buttonStyle(.plain)
                        .font(XiaoyaType.rounded(13.5, weight: .medium))
                        .foregroundStyle(muted)
                        .xiaoyaPointerHover()
                        .padding(.top, 2)
                    }
                }
            }
        }
    }

    private func examplesSection(_ word: EnglishWordItem) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                Text("语境例句")
                    .font(XiaoyaType.rounded(13.5, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                Spacer()
                Button {
                    controller.fetchAIExamples(refresh: true)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: controller.isLoadingAIExamples ? "hourglass" : "arrow.clockwise")
                            .font(.system(size: 13, weight: .semibold))
                        Text(controller.isLoadingAIExamples ? "生成中…" : "换 2 句 AI 例句")
                    }
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, compact: true))
                .disabled(controller.isLoadingAIExamples)
            }

            if !controller.libraryExamples.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("词库例句")
                        .font(XiaoyaType.rounded(13, weight: .medium))
                        .foregroundStyle(muted)
                    ForEach(controller.libraryExamples) { ex in
                        exampleRow(ex, targetWord: word.word)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("AI 拓展例句")
                    .font(XiaoyaType.rounded(13, weight: .medium))
                    .foregroundStyle(muted)

                if controller.isLoadingAIExamples && controller.aiExamples.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("正在为你补充 2 条生动的小学例句…")
                            .font(XiaoyaType.rounded(14))
                            .foregroundStyle(muted)
                    }
                    .padding(.vertical, 6)
                } else if !controller.aiExamples.isEmpty {
                    ForEach(controller.aiExamples) { ex in
                        exampleRow(ex, targetWord: word.word)
                    }
                } else if let err = controller.aiExamplesError {
                    HStack(spacing: 10) {
                        Text(XiaoyaTextSanitizer.clean(err))
                            .font(XiaoyaType.rounded(13.5))
                            .foregroundStyle(XiaoyaPalette.statusAmber)
                        Spacer()
                        Button("重试") {
                            controller.fetchAIExamples(refresh: true)
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, compact: true))
                    }
                    .padding(.vertical, 4)
                } else {
                    Text("点击右上角「换 2 句 AI 例句」，补充更多生活场景例句。")
                        .font(XiaoyaType.rounded(13.5))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                }
            }
        }
    }

    private func exampleRow(_ ex: EnglishExampleSentence, targetWord: String) -> some View {
        let isPlaying = controller.activeExampleId == ex.id
        return HStack(alignment: .top, spacing: 10) {
            Button {
                controller.speakExample(ex)
            } label: {
                Image(systemName: isPlaying ? "speaker.wave.3.fill" : "speaker.wave.2")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(isPlaying ? XiaoyaAccentContrast(brandAccent).onFill : XiaoyaAccentContrast(brandAccent).onPaper)
                    .frame(width: 30, height: 30)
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
                if !ex.sourceLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(XiaoyaTextSanitizer.clean(ex.sourceLabel))
                        .font(XiaoyaType.rounded(13, weight: .medium))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(isPlaying ? brandAccent.opacity(0.07) : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
