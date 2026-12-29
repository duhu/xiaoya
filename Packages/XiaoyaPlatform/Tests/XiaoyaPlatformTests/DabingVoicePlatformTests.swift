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
                installedApps: [PlatformDabingAppDescriptor(id: XiaoyaBuiltInAppID.chineseStudy, name: "小芽语文")],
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

    func testVoiceScopeRegistryPersistsAcrossRestartAndGuardsAgainstFailoverPollution() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("xiaoya-voice-scope-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let fileURL = tmpDir.appendingPathComponent("resolved_voices.json")

        var registry = PlatformVoiceScopeRegistry.load(from: fileURL)
        XCTAssertEqual(registry.cacheScope(forRole: "dictation", modelRevision: 25), "dictation-r25")
        XCTAssertEqual(registry.playbackSpeed(forRole: "dictation", modelRevision: 25), 1.0)

        let primary = registry.record(
            voiceId: "dictation:qwen3-tts-flash:Cherry:abcd1234",
            playbackSpeed: 0.9,
            forRole: "dictation",
            modelRevision: 25,
            isFailover: false
        )
        XCTAssertTrue(primary.changed)
        XCTAssertEqual(primary.scope, "dictation-r25-dictation:qwen3-tts-flash:Cherry:abcd1234")
        registry.save(to: fileURL)

        // Repeat primary update is idempotent (changed == false)
        let repeatPrimary = registry.record(
            voiceId: "dictation:qwen3-tts-flash:Cherry:abcd1234",
            playbackSpeed: 0.9,
            forRole: "dictation",
            modelRevision: 25,
            isFailover: false
        )
        XCTAssertFalse(repeatPrimary.changed)

        // Transient failover returns isolated scope without overwriting primary role mapping
        let failover = registry.record(
            voiceId: "dictation:mimo-v2.5-tts:mimo_default:9999eeee",
            playbackSpeed: 1.0,
            forRole: "dictation",
            modelRevision: 25,
            isFailover: true
        )
        XCTAssertFalse(failover.changed)
        XCTAssertEqual(failover.scope, "dictation-r25-dictation:mimo-v2.5-tts:mimo_default:9999eeee")
        XCTAssertEqual(
            registry.cacheScope(forRole: "dictation", modelRevision: 25),
            "dictation-r25-dictation:qwen3-tts-flash:Cherry:abcd1234"
        )
        XCTAssertEqual(registry.playbackSpeed(forRole: "dictation", modelRevision: 25), 0.9, accuracy: 0.001)

        // Simulated cold app restart reloads persisted scope so first word immediately hits disk cache
        let reloaded = PlatformVoiceScopeRegistry.load(from: fileURL)
        XCTAssertEqual(
            reloaded.cacheScope(forRole: "dictation", modelRevision: 25),
            "dictation-r25-dictation:qwen3-tts-flash:Cherry:abcd1234"
        )
        XCTAssertEqual(reloaded.playbackSpeed(forRole: "dictation", modelRevision: 25), 0.9, accuracy: 0.001)

        // Model revision bump cleanly invalidates old scope
        XCTAssertEqual(reloaded.cacheScope(forRole: "dictation", modelRevision: 26), "dictation-r26")
    }
}
