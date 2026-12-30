import Foundation
import XCTest
@testable import XiaoyaCore

final class MathStudyLogicTests: XCTestCase {
    func testSanitizeDigitsAndAnswerComparison() {
        XCTAssertEqual(MathScaffoldHelpers.sanitizeDigits(" ０８５ "), "085")
        XCTAssertTrue(MathScaffoldHelpers.answersMatch("085", expected: "85"))
        XCTAssertTrue(MathScaffoldHelpers.answersMatch("３１２", expected: "312"))
        XCTAssertFalse(MathScaffoldHelpers.answersMatch("75", expected: "85"))
        XCTAssertFalse(MathScaffoldHelpers.answersMatch("", expected: "85"))
    }

    func testClockFormatAndSpeedCardQualification() {
        XCTAssertEqual(MathScaffoldHelpers.formatClock(seconds: 0), "00:00")
        XCTAssertEqual(MathScaffoldHelpers.formatClock(seconds: 480), "08:00")
        XCTAssertEqual(MathScaffoldHelpers.formatClock(seconds: 125), "02:05")

        XCTAssertTrue(
            MathScaffoldHelpers.qualifiesForSpeedCard(
                mode: .timedSprint, totalCount: 20, correctCount: 20, durationMs: 360_000, usedAnyHint: false
            )
        )
        XCTAssertFalse(
            MathScaffoldHelpers.qualifiesForSpeedCard(
                mode: .timedSprint, totalCount: 20, correctCount: 19, durationMs: 360_000, usedAnyHint: false
            )
        )
        XCTAssertFalse(
            MathScaffoldHelpers.qualifiesForSpeedCard(
                mode: .timedSprint, totalCount: 20, correctCount: 20, durationMs: 481_000, usedAnyHint: false
            )
        )
        XCTAssertFalse(
            MathScaffoldHelpers.qualifiesForSpeedCard(
                mode: .timedSprint, totalCount: 20, correctCount: 20, durationMs: 300_000, usedAnyHint: true
            )
        )
    }

    func testPolymorphicPromptDecoding() throws {
        let mul2x2JSON = """
        {
          "a": 24, "b": 13, "bTensDigit": 1, "bTensVal": 10, "bOnes": 3,
          "partOnesExpr": "24 × 3", "partOnesExpected": "72",
          "partTensExpr": "24 × 10", "partTensExpected": "240",
          "partTensShifted": "24", "finalExpected": "312",
          "finalAddCarries": [{"toPlace": 2, "value": 1}],
          "alignmentTip": "第二行末位对准十位"
        }
        """
        let decodedMul = try JSONDecoder().decode(MathItemPrompt.self, from: Data(mul2x2JSON.utf8))
        XCTAssertEqual(decodedMul.partOnesExpected, "72")
        XCTAssertEqual(decodedMul.partTensShifted, "24")
        XCTAssertEqual(decodedMul.finalAddCarries?.first?.toPlace, 2)

        let doctorJSON = """
        {
          "headline": "算式小医生",
          "expression": "48 + 37",
          "targetErrorCode": "carry_missed",
          "steps": [
            {"index": 0, "title": "第 1 步", "content": "8+7=15", "isBug": false},
            {"index": 1, "title": "第 2 步", "content": "4+3=7", "isBug": true}
          ],
          "bugIndex": 1,
          "bugExplanation": "漏加进位 1",
          "expectedAnswer": "85"
        }
        """
        let decodedDoc = try JSONDecoder().decode(MathItemPrompt.self, from: Data(doctorJSON.utf8))
        XCTAssertEqual(decodedDoc.doctorSteps?.count, 2)
        XCTAssertEqual(decodedDoc.bugIndex, 1)
        XCTAssertNil(decodedDoc.verticalSteps)

        let verticalJSON = """
        {
          "op": "+", "top": 48, "bottom": 37, "answer": 85, "columns": 2,
          "requireCarryMark": true, "carryValue": 1, "carryColumnIndex": 1,
          "requireBorrowMark": false,
          "steps": [
            {"column": 0, "label": "算个位", "expr": "8 + 7", "digit": "5", "carryOut": 1}
          ]
        }
        """
        let decodedVert = try JSONDecoder().decode(MathItemPrompt.self, from: Data(verticalJSON.utf8))
        XCTAssertEqual(decodedVert.verticalSteps?.first?.digit, "5")
        XCTAssertEqual(decodedVert.requireCarryMark, true)
    }

    func testMathWindowKernelDescriptorEnablesSidebar() {
        let descriptor = XiaoyaBuiltInAppCatalog.all.first { $0.id == XiaoyaBuiltInAppID.mathStudy }
        XCTAssertNotNil(descriptor)
        XCTAssertEqual(descriptor?.geometry.usesSidebarByDefault, true)
        XCTAssertEqual(descriptor?.geometry.defaultWidth, 1320)
    }

    func testPhase2G3S2PromptsAndPaperGradingDecoding() throws {
        let barJSON = """
        {
          "headline": "线段图", "story": "红花38朵蓝花27朵",
          "bar": {
            "totalLabel": "一共 ? 朵", "totalUnknown": true,
            "partALabel": "红花 38 朵", "partAUnknown": false,
            "partBLabel": "蓝花 27 朵", "partBUnknown": false
          },
          "candidates": [{"id": "add", "text": "部分 + 部分 = 总数", "isCorrect": true, "feedback": "对"}],
          "equationHint": "38 + 27 = [ ]", "finalExpected": "65"
        }
        """
        let bar = try JSONDecoder().decode(MathItemPrompt.self, from: Data(barJSON.utf8))
        XCTAssertEqual(bar.bar?.totalUnknown, true)
        XCTAssertEqual(bar.finalExpected, "65")

        let fracJSON = """
        {"headline": "分数", "story": "吃巧克力", "denom": 8, "n1": 3, "n2": 2, "op": "+", "hint": "分母不变", "finalExpected": "5"}
        """
        let frac = try JSONDecoder().decode(MathItemPrompt.self, from: Data(fracJSON.utf8))
        XCTAssertEqual(frac.denom, 8)
        XCTAssertEqual(frac.n1, 3)

        let gradeJSON = """
        {
          "sessionId": "mcs_123", "batchCode": "M1230-ABCD", "pageCount": 1,
          "durationMs": 2100, "overallComment": "工整", "photoIds": ["spc_1234567890abcdef"],
          "items": [{
            "itemId": "mci_1", "index": 0, "skillId": "f_add_carry_100",
            "expression": "48 + 37", "expectedAnswer": "85", "recognizedAnswer": "75",
            "isCorrect": false, "needsReview": false, "scratchNote": "未标进位",
            "errorCode": "carry_missed", "monsterName": "漏进位贪吃怪", "explanation": "十位漏进1"
          }]
        }
        """
        let grade = try JSONDecoder().decode(MathPaperPhotoGradeResponse.self, from: Data(gradeJSON.utf8))
        XCTAssertEqual(grade.batchCode, "M1230-ABCD")
        XCTAssertEqual(grade.items.first?.monsterName, "漏进位贪吃怪")

        let variantJSON = """
        {
          "mistakeId": "mm_1", "stem": "小明买了4本书", "expression": "95 - 18 × 4",
          "expectedAnswer": "23", "verifyExpr": "95 - 18 * 4",
          "solution": "先算乘法", "trapReminder": "别抢跑",
          "source": "ai_verified", "verifiedByPython": true
        }
        """
        let variant = try JSONDecoder().decode(MathVerifiedVariantResponse.self, from: Data(variantJSON.utf8))
        XCTAssertTrue(variant.verifiedByPython)
        XCTAssertEqual(variant.expectedAnswer, "23")
    }

    func testWeakPointsAndStagedMasteryDecoding() throws {
        let wpJSON = """
        {
          "childId": "child_dev",
          "totalWeakPointsCount": 1,
          "knowledgeWeakPoints": [{
            "id": "kp_math_g3s1_u01_parens",
            "name": "含有小括号的两步混合运算",
            "gradeStage": "小学三年级上",
            "totalWrongCount": 8,
            "mistakeCount": 3,
            "activeMistakeCount": 2,
            "dueMistakeCount": 2,
            "calcWrongCount": 5,
            "lastWrongAt": 1735555555000,
            "mappedSkillId": "g3a_mixed_ops",
            "availableBankCount": 4,
            "recommendedRoute": "scaffold_and_pack",
            "savedPitfallNote": "先划小括号再动笔",
            "suggestedTips": ["先算括号里"],
            "sampleMistakes": [{"id": "mm_1", "question": "(80-32)÷6", "mastery": 1, "source": "课堂练习", "hasFigure": false}]
          }],
          "errorWeakPoints": [{
            "errorCode": "order_left_to_right",
            "name": "从左往右抢跑怪",
            "shortLabel": "抢跑怪",
            "prescription": "先划第一步再算",
            "totalWrongCount": 6,
            "activeMonsterId": "mem_1",
            "mappedSkillId": "g3a_mixed_ops",
            "streakClean": 1,
            "streakGoal": 3,
            "sampleExpression": "90 - 21 × 4",
            "isActive": true
          }]
        }
        """
        let wp = try JSONDecoder().decode(MathWeakPointsResponse.self, from: Data(wpJSON.utf8))
        XCTAssertEqual(wp.knowledgeWeakPoints.first?.totalWrongCount, 8)
        XCTAssertEqual(wp.knowledgeWeakPoints.first?.supportsPaperCalcDrill, true)
        XCTAssertEqual(wp.errorWeakPoints.first?.errorCode, "order_left_to_right")

        let nbJSON = """
        {
          "childId": "child_dev",
          "mistakes": [{
            "id": "mm_1", "revision": 2, "topic": "第一单元", "source": "《学霸》",
            "question": "(80 - 32) ÷ 6", "answer": "8", "mastery": 2,
            "knowledgePointId": "kp_math_g3s1_u01_parens",
            "knowledgePointName": "含有小括号的两步混合运算",
            "figureAssetPaths": ["assets/ab/0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef.png"],
            "pitfallNote": "先划小括号"
          }],
          "reviewOutcome": {
            "mistakeId": "mm_1", "previousMastery": 1, "newMastery": 2,
            "nextReviewAt": 1736160355000, "stageMessage": "变式验真过关！升级到 Lv.2",
            "cardAwarded": true
          }
        }
        """
        let nb = try JSONDecoder().decode(MathDeviceNotebookResponse.self, from: Data(nbJSON.utf8))
        XCTAssertEqual(nb.mistakes.first?.statusLabel, "Lv.2 待终检")
        XCTAssertEqual(nb.mistakes.first?.displayKnowledgePoint, "含有小括号的两步混合运算")
        XCTAssertEqual(nb.reviewOutcome?.newMastery, 2)

        let pendingJSON = """
        {
          "packId": "mwp_0123456789abcdef0123456789abcdef",
          "dimension": "kp",
          "targetKey": "kp_math_g3s1_u01_parens",
          "targetName": "含有小括号的两步混合运算",
          "routeKind": "scaffold_mix",
          "mappedSkillId": "g3a_mixed_ops",
          "day": "2026-12-30",
          "totalCount": 6,
          "createdMs": 1735555555000
        }
        """
        let pending = try JSONDecoder().decode(MathPendingWeakPack.self, from: Data(pendingJSON.utf8))
        XCTAssertEqual(pending.id, pending.packId)
        XCTAssertEqual(pending.totalCount, 6)
    }
}
