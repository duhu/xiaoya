import Foundation
import XCTest
import XiaoyaCore
@testable import XiaoyaPlatform

final class DabingVoicePlatformTests: XCTestCase {
    func testTurnRequestAndResponseWireContractDecoding() throws {
        let request = PlatformDabingTurnRequest(
            transcript: "那蜜蜂的蜂呢",
            focusActive: false,
            history: [
                PlatformDabingHistoryItem(role: "user", text: "蝴蝶的蝶怎么写"),
                PlatformDabingHistoryItem(role: "assistant", text: "好呀，打开蝶字笔顺啦！", actionType: "lookup_hanzi"),
            ],
            deviceContext: PlatformDabingDeviceContext(
                childNickname: "小米",
                dayPeriod: "evening",
                dabingMode: "rest",
                bondLevel: 3,
                todayFocusRounds: 2,
                todayEnergy: 45,
                starBalance: 12,
                installedApps: [PlatformDabingAppDescriptor(id: "demo-reader", name: "语文朗读")],
                pendingHomeworks: [PlatformDabingHomeworkItem(id: "hw-1", subject: "数学", title: "口算 20 题")]
            )
        )
        let encoded = try JSONEncoder().encode(request)
        let decodedReq = try JSONDecoder().decode(PlatformDabingTurnRequest.self, from: encoded)
        XCTAssertEqual(decodedReq, request)

        let serverJSON = """
        {
          "replyText": "蜜蜂的蜂来啦，看大饼给你展示笔顺哦！",
          "emotion": "curious",
          "action": {
            "type": "lookup_hanzi",
            "params": { "query": "蜜蜂的蜂" }
          },
          "speech": {
            "speak": true,
            "cacheable": false,
            "style": "cheerful"
          },
          "meta": {
            "route": "cloud_fast",
            "model": "qwen-flash",
            "latencyMs": 580
          }
        }
        """
        let response = try JSONDecoder().decode(PlatformDabingTurnResponse.self, from: Data(serverJSON.utf8))
        let decision = response.toDecision()
        XCTAssertEqual(decision.replyText, "蜜蜂的蜂来啦，看大饼给你展示笔顺哦！")
        XCTAssertEqual(decision.emotion, .curious)
        XCTAssertEqual(decision.action, .lookupHanzi(query: "蜜蜂的蜂"))
        XCTAssertTrue(decision.speak)
        XCTAssertFalse(decision.cacheable)
        XCTAssertEqual(decision.route, .cloudFast)
    }

    func testTurnResponseDefaultsWhenOptionalFieldsOmitted() throws {
        let minimalJSON = """
        {"replyText": "大饼陪你一起加油！"}
        """
        let response = try JSONDecoder().decode(PlatformDabingTurnResponse.self, from: Data(minimalJSON.utf8))
        let decision = response.toDecision()
        XCTAssertEqual(decision.emotion, .happy)
        XCTAssertEqual(decision.action, .chatOnly)
        XCTAssertTrue(decision.speak)
        XCTAssertFalse(decision.cacheable)
    }
}
