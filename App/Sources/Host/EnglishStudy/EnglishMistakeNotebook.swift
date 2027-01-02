import SwiftUI
import XiaoyaCore
import XiaoyaPlatform
import XiaoyaUI

struct EnglishMistakeNotebook: View {
    @ObservedObject var controller: EnglishStudyController
    let accent: Color

    @State private var query = ""
    @State private var level = "all"

    private var filteredWords: [EnglishWordItem] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return controller.mistakeWords.filter { word in
            (level == "all" || (level == "three") == word.isThreeSkills) &&
            (search.isEmpty || word.word.localizedCaseInsensitiveContains(search) || word.zhSummary.contains(search))
        }
    }

    var body: some View {
        let words = filteredWords
        let practice = Array(words.prefix(40))
        let paper = Array(words.lazy.filter { !$0.isThreeSkills }.prefix(40))
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("错题本")
                        .font(XiaoyaType.rounded(XiaoyaType.pageTitle, weight: .bold))
                    Text("待巩固 \(controller.mistakeWords.count) 词 · 三会词只练听读，不参加纸默")
                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                Spacer()
                Button("听音选义 \(practice.count) 词") {
                    controller.openTraining(.listenToZh, explicitCards: practice.map(\.asTrainingCard), title: "错题本 · 听音选义")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                .disabled(practice.isEmpty)
                Button("纸上默写 \(paper.count) 词") {
                    Task {
                        await controller.startDictation(kind: "dictation_once", wordIds: paper.map(\.id),
                                                        title: "错题本 · 纸上默写", planContext: "manual_drill")
                    }
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                .disabled(paper.isEmpty)
            }
            HStack {
                TextField("搜索英文或中文释义", text: $query)
                    .textFieldStyle(.roundedBorder)
                Picker("范围", selection: $level) {
                    Text("全部").tag("all")
                    Text("四会").tag("four")
                    Text("三会").tag("three")
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 195)
                Text("\(words.count) 词")
                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
            if words.count > 40 {
                Text("每次练习取筛选结果中符合题型的前 40 词。")
                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
            if words.isEmpty {
                Text(controller.mistakeWords.isEmpty ? "暂无待巩固的错词" : "没有符合当前筛选的错词")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(words) { word in
                        row(word)
                        XiaoyaHairlineDivider()
                    }
                }
            }
        }
        .foregroundStyle(XiaoyaPalette.ink)
        .xiaoyaPaperCard(cornerRadius: 18, padding: 20)
    }

    private func row(_ word: EnglishWordItem) -> some View {
        HStack(spacing: 12) {
            Button { controller.speakWord(word.word) } label: {
                Image(systemName: "speaker.wave.2.fill").foregroundStyle(accent)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("朗读 " + word.word)
            VStack(alignment: .leading, spacing: 4) {
                Text(word.word)
                    .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .semibold))
                Text(word.zhSummary)
                    .font(XiaoyaType.rounded(XiaoyaType.body))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text("\(word.isThreeSkills ? "三会" : "四会") · 累计错 \(word.wrongCount + (word.recognitionWrongCount ?? 0)) 次")
                let next = word.plannedDay ?? word.nextReviewDay
                Text(next.isEmpty ? "待排期" : "复习日 \(next)")
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
            .font(XiaoyaType.rounded(XiaoyaType.caption))
            Button("练这个词") {
                controller.openTraining(.listenToZh, explicitCards: [word.asTrainingCard], title: "错题本 · 听音选义")
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
        }
        .padding(.vertical, 12)
    }
}
