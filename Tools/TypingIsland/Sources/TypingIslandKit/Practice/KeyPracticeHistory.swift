import Foundation

/// 只记录题目指定键的复习进度。每道题只处理第一次尝试，不保存实际输入。
struct KeyPracticeHistory: Codable {
    enum Outcome { case demonstration, independent, assisted }

    private struct Entry: Codable {
        var remaining = 0
        var struggled = false
        var independent = 0
        var interval = 1
        var due: Date
    }

    private var entries: [String: Entry] = [:]
    // 只排仍需巩固的目标键，每个键最多占一个位置。旧存档没有这个字段。
    private var pendingOrder: [String]?

    func hasSeen(_ key: Character) -> Bool {
        entries[String(key)] != nil
    }

    mutating func record(_ target: Character, outcome: Outcome, at date: Date,
                         calendar: Calendar = .current) {
        let day = calendar.startOfDay(for: date)
        func after(_ days: Int) -> Date {
            calendar.date(byAdding: .day, value: days, to: day) ?? day
        }
        let key = String(target)
        var entry = entries[key] ?? Entry(due: after(1))
        switch outcome {
        case .demonstration:
            break
        case .assisted:
            entry.remaining = 2
            entry.struggled = true
            entry.interval = 1
            entry.due = after(1)
        case .independent:
            entry.independent += 1
            if entry.remaining > 0 {
                entry.remaining -= 1
                entry.due = after(1)
            } else if entry.due <= date {
                // 与出题用同一到期时刻。更换时区后，原来的午夜可能落在本地白天。
                entry.struggled = false
                entry.interval = entry.interval == 1 ? 3 : 7
                entry.due = after(entry.interval)
            }
        }
        entries[key] = entry
        pendingOrder?.removeAll { $0 == key }
        if entry.remaining > 0 {
            if pendingOrder == nil { pendingOrder = [] }
            pendingOrder?.append(key)
        }
    }

    func practiceKeys(at date: Date) -> [Character] {
        let due = entries.filter { $0.value.remaining > 0 || $0.value.due <= date }
        let sorted = due.sorted { lhs, rhs in
            let a = lhs.value, b = rhs.value
            if a.struggled != b.struggled { return a.struggled }
            if a.due != b.due { return a.due < b.due }
            // 再次求助或还差一次独立命中，都排到队尾，让其他困难键也能轮到。
            if a.struggled, let pendingOrder {
                let left = pendingOrder.firstIndex(of: lhs.key) ?? -1
                let right = pendingOrder.firstIndex(of: rhs.key) ?? -1
                if left != right { return left < right }
            }
            if a.independent != b.independent { return a.independent < b.independent }
            return lhs.key < rhs.key
        }
        return Array(sorted.compactMap { name, _ -> Character? in
            guard name.count == 1, let key = name.first, KeyboardLayout.supports(key) else { return nil }
            return key
        }.prefix(6))
    }
}
