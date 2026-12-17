struct Prompt: Equatable, Sendable {
    let hint: String
    let keys: [Character]
    var isPractice = false
}

extension Prompt {
    init(_ text: String, hint: String = "") {
        self.init(hint: hint, keys: Array(text))
    }
}

struct Lesson: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let detail: String
    let symbol: String
    let prompts: [Prompt]

    private func replacingPrompts(_ prompts: [Prompt]) -> Lesson {
        Lesson(id: id, title: title, detail: detail, symbol: symbol, prompts: prompts)
    }

    /// 只插在完整题组之间，让英文单词和拼音保持连贯。重玩时不叠加上一局的复习题。
    func prepared(replay: Bool, practiceKeys: [Character], previousSet: Int? = nil) -> Lesson {
        if id == "review" { return self }
        let clean = replacingPrompts(prompts.filter { !$0.isPractice })
        let next = replay || id == "voyage" ? clean.replayed(previousSet: previousSet) : clean
        guard let review = Lesson.review(for: practiceKeys) else { return next }
        var mixed = next.prompts
        for (offset, drill) in review.prompts.prefix(2).enumerated() {
            let index = 1 + offset * 3
            guard index < mixed.count else { break }
            mixed.insert(Prompt(hint: "回港小练习", keys: drill.keys, isPractice: true), at: index)
        }
        return replacingPrompts(mixed)
    }

    /// 只在重玩时换题，保留第一次练习的示范和复习时选中的易错键。
    func replayed(previousSet: Int? = nil) -> Lesson {
        var next: [Prompt]
        switch id {
        case "home", "upper", "lower", "digits":
            guard let demo = prompts.first else { return self }
            next = [demo]
            for group in prompts.dropFirst().shuffled() {
                // 轮换起点，避开上一组的末键。保留空格位置和每个键原有的出现次数。
                let letters = group.keys.filter { $0 != " " }
                let starts = letters.indices.dropFirst().filter { letters[$0] != next.last?.keys.last }
                var offset = starts.randomElement() ?? 0
                let keys = group.keys.map { key -> Character in
                    if key == " " { return key }
                    defer { offset = (offset + 1) % letters.count }
                    return letters[offset]
                }
                next.append(Prompt(hint: group.hint, keys: keys))
            }
        case "words", "pinyin":
            let sets = wordSets
            let previous = previousSet ?? wordSetIndex
            guard let index = sets.indices.filter({ $0 != previous }).randomElement() else { return self }
            next = sets[index].shuffled()
            if id == "words" {
                for index in next.indices.dropLast() {
                    let word = next[index]
                    next[index] = Prompt(hint: word.hint, keys: word.keys + [" "])
                }
            }
        case "voyage":
            return .voyage()
        default:
            return self
        }
        return replacingPrompts(next)
    }

    private var wordSets: [[Prompt]] {
        switch id {
        case "words": Self.englishSets
        case "pinyin": Self.pinyinSets
        default: []
        }
    }

    /// 只保存题库中的词组编号，地图、结算和重新启动时都能排除上一套。
    var wordSetIndex: Int? {
        let sets = wordSets
        guard !sets.isEmpty else { return nil }
        let words = Set(prompts.filter { !$0.isPractice }.map(\.hint))
        return sets.firstIndex { Set($0.map(\.hint)) == words }
    }

    // 每套词都覆盖首次练习的字母。英文词间的空格在打乱后添加。
    private static let englishSets: [[Prompt]] = [
        [("STAR", "星星"), ("FOX", "狐狸"), ("BLUE", "蓝色"), ("HAND", "手"), ("ICE", "冰")],
        [("DOG", "小狗"), ("BEAR", "小熊"), ("DUCK", "鸭子"), ("HAT", "帽子"), ("FINS", "鱼鳍")],
        [("FROG", "青蛙"), ("BOAT", "小船"), ("SHIP", "大船"), ("CLOUD", "云朵"), ("HEN", "母鸡")],
        [("LEAF", "树叶"), ("HOUSE", "房子"), ("SAND", "沙子"), ("RICE", "米饭"), ("BATH", "洗澡")]
    ].map { words in
        words.map { word, meaning in Prompt(word, hint: "\(meaning) · \(word.lowercased())") }
    }

    private static let pinyinSets: [[Prompt]] = [
        [
            Prompt("XIAODAO", hint: "小岛 · xiǎo dǎo"), Prompt("HAIYANG", hint: "海洋 · hǎi yáng"),
            Prompt("MUCHUAN", hint: "木船 · mù chuán"), Prompt("SHULIN", hint: "树林 · shù lín")
        ],
        [
            Prompt("LANHUA", hint: "兰花 · lán huā"), Prompt("DENGTA", hint: "灯塔 · dēng tǎ"),
            Prompt("XIAOHU", hint: "小虎 · xiǎo hǔ"), Prompt("SHAYU", hint: "鲨鱼 · shā yú")
        ],
        [
            Prompt("YUNDUO", hint: "云朵 · yún duǒ"), Prompt("FEIJI", hint: "飞机 · fēi jī"),
            Prompt("LANHAI", hint: "蓝海 · lán hǎi"), Prompt("XIAOGOU", hint: "小狗 · xiǎo gǒu")
        ],
        [
            Prompt("DAHAI", hint: "大海 · dà hǎi"), Prompt("BOLANG", hint: "波浪 · bō làng"),
            Prompt("XIAOLU", hint: "小鹿 · xiǎo lù"), Prompt("BAIYUN", hint: "白云 · bái yún")
        ]
    ]

    /// 易错键按传入顺序取前六个，每组都要从食指定位键再找到目标键。
    static func review(for keys: [Character]) -> Lesson? {
        var targets: [Character] = []
        for key in keys where KeyboardLayout.supports(key) && !targets.contains(key) {
            targets.append(key)
            if targets.count == 6 { break }
        }
        guard !targets.isEmpty else { return nil }
        let prompts = targets.map { target -> Prompt in
            let anchor: Character = switch KeyboardLayout.finger(for: target) {
            case .leftPinky, .leftRing, .leftMiddle, .leftIndex, .leftThumb:
                target == "F" ? "J" : "F"
            case .rightPinky, .rightRing, .rightMiddle, .rightIndex, .rightThumb:
                target == "J" ? "F" : "J"
            }
            return Prompt(hint: "", keys: [target, anchor, target])
        }
        return Lesson(
            id: "review", title: "回港练习", detail: "再找一找容易按错的键",
            symbol: "arrow.counterclockwise", prompts: prompts
        )
    }

    /// 综合关每次出发都覆盖整个主键区，汉字和英文词仍按原顺序拼写。
    static func voyage() -> Lesson {
        let shuffled = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789").shuffled()
        let groups = stride(from: 0, to: shuffled.count, by: 6).map { start in
            Prompt(String(shuffled[start..<(start + 3)]) + " " + String(shuffled[(start + 3)..<(start + 6)]))
        }
        return Lesson(
            id: "voyage", title: "环岛飞行", detail: "随机挑战 · 字母、数字和词语", symbol: "airplane",
            prompts: [
                groups[0], groups[1], Prompt("WAVE", hint: "波浪 · wave"),
                groups[2], groups[3], Prompt("YUNDUO", hint: "云朵 · yún duǒ"),
                groups[4], groups[5], Prompt("XIAODAO", hint: "小岛 · xiǎo dǎo")
            ]
        )
    }

    static let all: [Lesson] = [
        Lesson(
            id: "anchors", title: "起航码头", detail: "食指找 F 和 J，拇指按空格", symbol: "sailboat.fill",
            prompts: [Prompt("FJFJ"), Prompt("F J"), Prompt("JJ FF")]
        ),
        Lesson(
            id: "home", title: "螃蟹沙滩", detail: "基准行 · 从食指走到小指", symbol: "water.waves",
            prompts: [Prompt("FDSA"), Prompt("JKL;"), Prompt("FGF JHJ"), Prompt("ASDF"), Prompt(";LKJ")]
        ),
        Lesson(
            id: "upper", title: "海鸥云梯", detail: "上排字母 · 手指向上伸", symbol: "bird.fill",
            prompts: [Prompt("QWERT"), Prompt("YUIOP"), Prompt("TR EQW"), Prompt("YU POI")]
        ),
        Lesson(
            id: "lower", title: "海龟浅湾", detail: "下排字母 · 手指向下弯", symbol: "tortoise.fill",
            prompts: [Prompt("ZXCV"), Prompt("BNM"), Prompt("VBCXZ"), Prompt("MN BV")]
        ),
        Lesson(
            id: "digits", title: "海豚水道", detail: "数字行 · 试试左右手交替", symbol: "star.fill",
            prompts: [Prompt("12345"), Prompt("67890"), Prompt("10 29"), Prompt("38 47 56")]
        ),
        Lesson(
            id: "words", title: "小猫渔村", detail: "英文短词 · 用空格隔开", symbol: "cat.fill",
            prompts: [
                Prompt("CAT ", hint: "小猫 · cat"),
                Prompt("FISH ", hint: "小鱼 · fish"),
                Prompt("BIRD ", hint: "小鸟 · bird"),
                Prompt("SUN ", hint: "太阳 · sun"),
                Prompt("SEA", hint: "大海 · sea")
            ]
        ),
        Lesson(
            id: "pinyin", title: "拼音珊瑚礁", detail: "看词打拼音，省略声调", symbol: "character.book.closed.fill",
            prompts: [
                Prompt("DAYU", hint: "大鱼 · dà yú"),
                Prompt("LANGHUA", hint: "浪花 · làng huā"),
                Prompt("HAIXING", hint: "海星 · hǎi xīng"),
                Prompt("XIAONIAO", hint: "小鸟 · xiǎo niǎo")
            ]
        ),
        voyage()
    ]
}
