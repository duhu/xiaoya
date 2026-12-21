import Foundation

// MARK: - 15-Day Final Exam Dictation & Recitation Sprint Data & Persistence

struct ChineseFinalSprintRecitation: Equatable, Sendable {
    let title: String
    let shortLabel: String
    let author: String
    let matchTitle: String
    let lines: [String]
    let dictationWords: [String]
    let isVerse: Bool
}

struct ChineseFinalSprintLevel: Identifiable, Equatable, Sendable {
    var id: Int { day }
    let day: Int
    let name: String
    let symbol: String
    let words: [String]
    let idiomStartIndex: Int?
    let recitation: ChineseFinalSprintRecitation

    var wordCountLabel: String {
        if let split = idiomStartIndex, split > 0, split < words.count {
            return "词语 \(split) + 成语 \(words.count - split)"
        }
        return "词语 \(words.count) 个"
    }
}

struct ChineseFinalSprintDayProgress: Codable, Equatable, Sendable {
    var wordsDone: Bool = false
    var wordsLastCorrect: Int? = nil
    var wordsLastTotal: Int? = nil
    var wordsCompletedDay: String? = nil
    var recitationDone: Bool = false
    var recitationCompletedDay: String? = nil
    var parentSigned: Bool = false
    var parentSignedDay: String? = nil

    var isCleared: Bool {
        (wordsDone && recitationDone) || parentSigned
    }

    var isPartial: Bool {
        !isCleared && (wordsDone || recitationDone)
    }
}

enum ChineseFinalSprintCatalog {
    static let allLevels: [ChineseFinalSprintLevel] = [
        ChineseFinalSprintLevel(
            day: 1,
            name: "小种子关",
            symbol: "leaf",
            words: [
                "山坡", "指甲", "庭院", "阵地",
                "注意", "皮球", "生物", "急急忙忙",
                "盛开", "搬家", "邮票", "当然",
                "学校", "得到", "散发", "大自然",
            ],
            idiomStartIndex: nil,
            recitation: ChineseFinalSprintRecitation(
                title: "所见",
                shortLabel: "《所见》",
                author: "清·袁枚",
                matchTitle: "所见",
                lines: [
                    "牧童骑黄牛，歌声振林樾。",
                    "意欲捕鸣蝉，忽然闭口立。",
                ],
                dictationWords: [],
                isVerse: true
            )
        ),
        ChineseFinalSprintLevel(
            day: 2,
            name: "小嫩芽关",
            symbol: "leaf.fill",
            words: [
                "战斗", "屋子", "茂密", "从事",
                "凉爽", "玩耍", "秋风", "井然有序",
                "刚才", "美妙", "飘扬", "衣服",
                "打扫", "打响", "漂亮", "肥料",
            ],
            idiomStartIndex: nil,
            recitation: ChineseFinalSprintRecitation(
                title: "望洞庭",
                shortLabel: "《望洞庭》",
                author: "唐·刘禹锡",
                matchTitle: "望洞庭",
                lines: [
                    "湖光秋月两相和，潭面无风镜未磨。",
                    "遥望洞庭山水翠，白银盘里一青螺。",
                ],
                dictationWords: [],
                isVerse: true
            )
        ),
        ChineseFinalSprintLevel(
            day: 3,
            name: "四叶草关",
            symbol: "sparkle",
            words: [
                "成就", "果树", "一本正经", "精神",
                "放晴", "知觉", "音乐家", "课文",
                "所以", "干净", "当头一棒", "意思",
                "祖国", "学期", "菊花", "使劲",
            ],
            idiomStartIndex: nil,
            recitation: ChineseFinalSprintRecitation(
                title: "山行",
                shortLabel: "《山行》",
                author: "唐·杜牧",
                matchTitle: "山行",
                lines: [
                    "远上寒山石径斜，白云生处有人家。",
                    "停车坐爱枫林晚，霜叶红于二月花。",
                ],
                dictationWords: [],
                isVerse: true
            )
        ),
        ChineseFinalSprintLevel(
            day: 4,
            name: "向日葵关",
            symbol: "sun.max.fill",
            words: [
                "觉得", "牙齿", "捕捉", "眼眶",
                "普通", "汽笛", "刻苦", "吃力",
                "布满", "鲤鱼", "清凉", "捕鱼",
                "昆虫", "功课", "肚皮", "野兔",
                "目瞪口呆", "让步", "出海", "兴奋",
                "再见", "条纹", "鲫鱼", "炎热",
                "草地", "万物", "放学", "食物",
                "景色", "耳闻目睹", "条件",
                "银光闪闪", "手术台", "母鸡",
                "周身", "鲨鱼", "枫树", "蒲公英",
            ],
            idiomStartIndex: nil,
            recitation: ChineseFinalSprintRecitation(
                title: "四季词语",
                shortLabel: "四季词语",
                author: "语文园地二 · 词句段运用",
                matchTitle: "词句段运用·四季词语",
                lines: [
                    "春天：暖和、春光明媚、春暖花开、鸟语花香",
                    "夏天：炎热、烈日炎炎、挥汗如雨、绿树成荫",
                    "秋天：凉爽、秋高气爽、秋风习习、天高云淡",
                    "冬天：寒冷、冰天雪地、滴水成冰、大雪纷飞",
                ],
                dictationWords: [
                    "暖和", "春光明媚", "春暖花开", "鸟语花香",
                    "炎热", "烈日炎炎", "挥汗如雨", "绿树成荫",
                    "凉爽", "秋高气爽", "秋风习习", "天高云淡",
                    "寒冷", "冰天雪地", "滴水成冰", "大雪纷飞",
                ],
                isVerse: false
            )
        ),
        ChineseFinalSprintLevel(
            day: 5,
            name: "蛋宝宝关",
            symbol: "star.circle.fill",
            words: [
                "植物", "明朗", "光亮", "手风琴",
                "声音", "要是", "东北", "伤员",
                "因此", "事业", "考试", "仙子",
                "钓鱼", "千姿百态", "地面", "申请",
            ],
            idiomStartIndex: nil,
            recitation: ChineseFinalSprintRecitation(
                title: "舟夜书所见",
                shortLabel: "《舟夜书所见》",
                author: "清·查慎行",
                matchTitle: "舟夜书所见",
                lines: [
                    "月黑见渔灯，孤光一点萤。",
                    "微微风簇浪，散作满河星。",
                ],
                dictationWords: [],
                isVerse: true
            )
        ),
        ChineseFinalSprintLevel(
            day: 6,
            name: "小白兔关",
            symbol: "hare.fill",
            words: [
                "歌手", "招引", "可怜", "密密层层",
                "陆续", "恒心", "发展", "平均",
                "频频", "观察", "鲜美", "亮晶晶",
                "介绍", "感受", "热闹", "最好",
            ],
            idiomStartIndex: nil,
            recitation: ChineseFinalSprintRecitation(
                title: "夜书所见",
                shortLabel: "《夜书所见》",
                author: "宋·叶绍翁",
                matchTitle: "夜书所见",
                lines: [
                    "萧萧梧叶送寒声，江上秋风动客情。",
                    "知有儿童挑促织，夜深篱落一灯明。",
                ],
                dictationWords: [],
                isVerse: true
            )
        ),
        ChineseFinalSprintLevel(
            day: 7,
            name: "小狐狸关",
            symbol: "pawprint.fill",
            words: [
                "严严实实", "血丝", "神圣", "海滨",
                "再三", "气味", "合拢", "池塘",
                "落叶", "主旨", "温柔", "古老",
                "科学", "视线", "匆匆", "萌发",
            ],
            idiomStartIndex: nil,
            recitation: ChineseFinalSprintRecitation(
                title: "名句 4 句",
                shortLabel: "名句 4 句",
                author: "语文园地三 · 日积月累",
                matchTitle: "语文园地三·日积月累（名言）",
                lines: [
                    "不迁怒，不贰过。——《论语》",
                    "爱人若爱其身。——《墨子》",
                    "仁者爱人，有礼者敬人。——《孟子》",
                    "与人善言，暖于布帛；伤人以言，深于矛戟。——《荀子》",
                ],
                dictationWords: [],
                isVerse: false
            )
        ),
        ChineseFinalSprintLevel(
            day: 8,
            name: "大熊猫关",
            symbol: "heart.circle.fill",
            words: [
                "街道", "同意", "香甜", "张开",
                "秋高气爽", "图案", "占领", "合奏",
                "粗壮", "旅行", "山谷", "医生",
                "妥当", "交界", "难得", "松果",
            ],
            idiomStartIndex: nil,
            recitation: ChineseFinalSprintRecitation(
                title: "采莲曲",
                shortLabel: "《采莲曲》",
                author: "唐·王昌龄",
                matchTitle: "采莲曲",
                lines: [
                    "荷叶罗裙一色裁，芙蓉向脸两边开。",
                    "乱入池中看不见，闻歌始觉有人来。",
                ],
                dictationWords: [],
                isVerse: true
            )
        ),
        ChineseFinalSprintLevel(
            day: 9,
            name: "小熊仔关",
            symbol: "teddybear.fill",
            words: [
                "母亲", "威力", "洁白", "答应",
                "照射", "赶忙", "阁楼", "机帆船",
                "努力", "门板", "优美", "画册",
                "排列", "外祖父", "乐器", "轰响",
            ],
            idiomStartIndex: nil,
            recitation: ChineseFinalSprintRecitation(
                title: "名句 3 句",
                shortLabel: "名句 3 句",
                author: "语文园地四 · 日积月累",
                matchTitle: "语文园地四·日积月累（谚语）",
                lines: [
                    "人心齐，泰山移。",
                    "二人同心，其利断金。",
                    "三个臭皮匠，顶个诸葛亮。",
                ],
                dictationWords: [],
                isVerse: false
            )
        ),
        ChineseFinalSprintLevel(
            day: 10,
            name: "小黄鸡关",
            symbol: "bird.fill",
            words: [
                "做梦", "各种各样", "迅速", "培植",
                "来来往往", "满分", "准备", "物产",
                "无穷", "规则", "船夫", "屋顶",
                "阵雨", "来得及", "花坛", "争分夺秒",
            ],
            idiomStartIndex: nil,
            recitation: ChineseFinalSprintRecitation(
                title: "早发白帝城",
                shortLabel: "《早发白帝城》",
                author: "唐·李白",
                matchTitle: "早发白帝城",
                lines: [
                    "朝辞白帝彩云间，千里江陵一日还。",
                    "两岸猿声啼不住，轻舟已过万重山。",
                ],
                dictationWords: [],
                isVerse: true
            )
        ),
        ChineseFinalSprintLevel(
            day: 11,
            name: "独角兽关",
            symbol: "wand.and.stars",
            words: [
                "厘米", "朝阳", "国家", "旁边",
                "交错", "奥秘", "凌乱", "羽毛",
                "河流", "湿润", "救命", "显得",
                "连续", "葫芦", "渔民", "地位",
            ],
            idiomStartIndex: nil,
            recitation: ChineseFinalSprintRecitation(
                title: "鹿柴",
                shortLabel: "《鹿柴》",
                author: "唐·王维",
                matchTitle: "鹿柴",
                lines: [
                    "空山不见人，但闻人语响。",
                    "返景入深林，复照青苔上。",
                ],
                dictationWords: [],
                isVerse: true
            )
        ),
        ChineseFinalSprintLevel(
            day: 12,
            name: "小鲸鱼关",
            symbol: "fish.fill",
            words: [
                "暴风雨", "岩石", "无尽", "歌唱",
                "翠绿", "轻快", "风笛", "大吃一惊",
                "苍翠", "怒目圆睁", "声明", "贝壳",
                "环节", "安心", "鹿角", "田螺",
            ],
            idiomStartIndex: nil,
            recitation: ChineseFinalSprintRecitation(
                title: "望天门山",
                shortLabel: "《望天门山》",
                author: "唐·李白",
                matchTitle: "望天门山",
                lines: [
                    "天门中断楚江开，碧水东流至此回。",
                    "两岸青山相对出，孤帆一片日边来。",
                ],
                dictationWords: [],
                isVerse: true
            )
        ),
        ChineseFinalSprintLevel(
            day: 13,
            name: "小博士关",
            symbol: "graduationcap.fill",
            words: [
                "迟到", "静悄悄", "合唱", "狂欢",
                "尾巴", "药材", "眨眼", "神仙",
                "理睬", "难度", "低头", "成群结队",
                "螃蟹", "秋天", "翠鸟", "水塘",
            ],
            idiomStartIndex: nil,
            recitation: ChineseFinalSprintRecitation(
                title: "饮湖上初晴后雨",
                shortLabel: "《饮湖上初晴后雨》",
                author: "宋·苏轼",
                matchTitle: "饮湖上初晴后雨",
                lines: [
                    "水光潋滟晴方好，山色空蒙雨亦奇。",
                    "欲把西湖比西子，淡妆浓抹总相宜。",
                ],
                dictationWords: [],
                isVerse: true
            )
        ),
        ChineseFinalSprintLevel(
            day: 14,
            name: "小龙王关",
            symbol: "crown.fill",
            words: [
                "沉思", "老师", "消化", "宝库",
                "百发百中", "百战百胜", "百依百顺", "耳目一新",
                "四面八方", "四通八达", "四平八稳", "赏心悦目",
                "七嘴八舌", "七上八下", "七手八脚", "目不转睛",
            ],
            idiomStartIndex: 4,
            recitation: ChineseFinalSprintRecitation(
                title: "司马光",
                shortLabel: "《司马光》",
                author: "《宋史·司马光传》",
                matchTitle: "司马光",
                lines: [
                    "群儿戏于庭，一儿登瓮，足跌没水中。众皆弃去，光持石击瓮破之，水迸，儿得活。",
                ],
                dictationWords: [],
                isVerse: true
            )
        ),
        ChineseFinalSprintLevel(
            day: 15,
            name: "金奖杯关",
            symbol: "trophy.fill",
            words: [
                "喜爱", "倒映", "闪闪发光", "乏力",
                "充满", "枝干", "要好", "起来",
                "转告", "车轴", "水平线", "值班",
                "丰收", "风景", "游玩", "尽头",
            ],
            idiomStartIndex: nil,
            recitation: ChineseFinalSprintRecitation(
                title: "名句 3 句",
                shortLabel: "名句 3 句",
                author: "语文园地八 · 日积月累",
                matchTitle: "语文园地八·日积月累（名言）",
                lines: [
                    "士不可以不弘毅，任重而道远。——《论语》",
                    "志不强者智不达，言不信者行不果。——《墨子》",
                    "锲而舍之，朽木不折；锲而不舍，金石可镂。——《荀子》",
                ],
                dictationWords: [],
                isVerse: false
            )
        ),
    ]

    static func level(for day: Int) -> ChineseFinalSprintLevel? {
        allLevels.first { $0.day == day }
    }

    static var totalWordCount: Int {
        allLevels.reduce(0) { $0 + $1.words.count }
    }
}

enum ChineseFinalSprintProgressStore {
    private static let keyPrefix = "xiaoya.chineseStudy.finalSprint.v1."

    static func load(scopeKey: String) -> [Int: ChineseFinalSprintDayProgress] {
        let key = keyPrefix + (scopeKey.isEmpty ? "local" : scopeKey)
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([String: ChineseFinalSprintDayProgress].self, from: data) else {
            return [:]
        }
        var result: [Int: ChineseFinalSprintDayProgress] = [:]
        for (k, v) in decoded {
            if let day = Int(k) {
                result[day] = v
            }
        }
        return result
    }

    static func save(_ progress: [Int: ChineseFinalSprintDayProgress], scopeKey: String) {
        let key = keyPrefix + (scopeKey.isEmpty ? "local" : scopeKey)
        var encodedMap: [String: ChineseFinalSprintDayProgress] = [:]
        for (day, value) in progress {
            encodedMap[String(day)] = value
        }
        if let data = try? JSONEncoder().encode(encodedMap) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
