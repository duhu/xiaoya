import SwiftUI
import TypingIslandKit

@main
struct TypingIslandApp: App {
    private let title = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "小芽键盘岛"

    var body: some Scene {
        Window(Text(verbatim: title), id: "island") {
            TypingIslandView()
        }
        .defaultSize(width: 1180, height: 760)
        .windowResizability(.contentMinSize)
    }
}
