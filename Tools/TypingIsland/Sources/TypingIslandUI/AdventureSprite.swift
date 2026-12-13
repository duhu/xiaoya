import SwiftUI

enum AdventureSprite: CaseIterable {
    case boat, chest, treasure, fish, turtle, dolphin, palm, cottage, lighthouse
    case star, key, buoy, dock, crate, sand

    static func reward(for level: Int) -> Self {
        let list: [Self] = [.key, .treasure, .fish, .turtle, .dolphin, .palm, .cottage, .lighthouse]
        return list.indices.contains(level) ? list[level] : .star
    }

    var image: Image { Self.frames[self] ?? IslandArt.dabing }

    // 图集各格保留独立边界，避免把临近道具的桅杆、尾巴等带进来。
    private static let frames: [Self: Image] = [
        .boat: IslandArt.sprite("Voyage", CGRect(x: 28, y: 0, width: 377, height: 414)),
        .chest: IslandArt.sprite("Voyage", CGRect(x: 432, y: 63, width: 381, height: 332)),
        .treasure: IslandArt.sprite("Voyage", CGRect(x: 859, y: 14, width: 376, height: 396)),
        .fish: IslandArt.sprite("Voyage", CGRect(x: 7, y: 429, width: 401, height: 348)),
        .turtle: IslandArt.sprite("Voyage", CGRect(x: 412, y: 431, width: 410, height: 348)),
        .dolphin: IslandArt.sprite("Voyage", CGRect(x: 840, y: 420, width: 414, height: 359)),
        .palm: IslandArt.sprite("Voyage", CGRect(x: 12, y: 790, width: 385, height: 461)),
        .cottage: IslandArt.sprite("Voyage", CGRect(x: 398, y: 798, width: 445, height: 455)),
        .lighthouse: IslandArt.sprite("Voyage", CGRect(x: 852, y: 780, width: 400, height: 474)),
        .star: IslandArt.sprite("Loot", CGRect(x: 70, y: 75, width: 404, height: 397)),
        .key: IslandArt.sprite("Loot", CGRect(x: 536, y: 52, width: 454, height: 446)),
        .buoy: IslandArt.sprite("Loot", CGRect(x: 1040, y: 80, width: 449, height: 394)),
        .dock: IslandArt.sprite("Loot", CGRect(x: 38, y: 516, width: 480, height: 480)),
        .crate: IslandArt.sprite("Loot", CGRect(x: 550, y: 530, width: 435, height: 447)),
        .sand: IslandArt.sprite("Loot", CGRect(x: 1012, y: 610, width: 497, height: 315))
    ]

    func view(_ size: CGFloat) -> some View {
        image.resizable().scaledToFit()
            .frame(width: size, height: size)
            .shadow(color: Color.deepSea.opacity(0.23), radius: 3, y: 4)
            .accessibilityHidden(true)
    }
}
