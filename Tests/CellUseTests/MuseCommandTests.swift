import XCTest
@testable import CellUse

final class MuseCommandTests: XCTestCase {
    func testLogicalPointsMapToFractions() {
        let mapped = MuseCoordinates.fraction(x: 195, y: 422, width: 390, height: 844)
        XCTAssertEqual(mapped?.x ?? -1, 0.5, accuracy: 0.0001)
        XCTAssertEqual(mapped?.y ?? -1, 0.5, accuracy: 0.0001)
    }

    func testNormalizedFractionsPassThrough() {
        let mapped = MuseCoordinates.fraction(x: 0.25, y: 0.75, width: 390, height: 844)
        XCTAssertEqual(mapped?.x ?? -1, 0.25, accuracy: 0.0001)
        XCTAssertEqual(mapped?.y ?? -1, 0.75, accuracy: 0.0001)
    }

    func testOutOfRangePointsClampInsideUnitSquare() {
        let mapped = MuseCoordinates.fraction(x: 900, y: -10, width: 390, height: 844)
        XCTAssertEqual(mapped?.x ?? -1, 0.999, accuracy: 0.0001)
        XCTAssertEqual(mapped?.y ?? -1, 0.0, accuracy: 0.0001)
    }

    func testTapParamsDecodeLogicalCoordinates() {
        let point = MuseCoordinates.point(params: ["x": 39, "y": 84.4], width: 390, height: 844)
        XCTAssertEqual(point?.x ?? -1, 0.1, accuracy: 0.0001)
        XCTAssertEqual(point?.y ?? -1, 0.1, accuracy: 0.0001)
    }

    func testLabelMatchPrefersExactThenSubstring() {
        let hits = [
            MuseOCRHit(text: "Battery Health", x: 0.4, y: 0.3, w: 0.2, h: 0.04),
            MuseOCRHit(text: "Battery", x: 0.4, y: 0.2, w: 0.2, h: 0.04),
            MuseOCRHit(text: "battery", x: 0.4, y: 0.5, w: 0.2, h: 0.04)
        ]
        XCTAssertEqual(MuseLabelMatch.find("Battery", in: hits)?.y, 0.2)
        XCTAssertEqual(MuseLabelMatch.find("Battery", in: hits, index: 1)?.y, 0.5)
        XCTAssertEqual(MuseLabelMatch.find("Health", in: hits)?.text, "Battery Health")
        XCTAssertNil(MuseLabelMatch.find("Wi-Fi", in: hits))
    }

    func testArabicAndEmojiUsePasteRoute() {
        XCTAssertEqual(MuseTyping.route(for: "Hello 20!"), .ascii)
        XCTAssertEqual(MuseTyping.route(for: "مرحبا"), .paste)
        XCTAssertEqual(MuseTyping.route(for: "ok 👍"), .paste)
    }

    func testAsciiChunksRespectSkyDiveLimit() {
        let chunks = MuseTyping.asciiChunks(String(repeating: "a", count: 40))
        XCTAssertEqual(chunks.count, 2)
        XCTAssertEqual(chunks[0].count, 32)
        XCTAssertEqual(chunks[1].count, 8)
    }

    func testSwipeDirectionAndExplicitPoints() {
        let up = MuseSwipe.endpoints(params: ["direction": "up"], width: 390, height: 844)
        XCTAssertEqual(up?.fromY ?? 0, 0.72, accuracy: 0.0001)
        XCTAssertEqual(up?.toY ?? 0, 0.28, accuracy: 0.0001)
        let custom = MuseSwipe.endpoints(
            params: ["from_x": 100, "from_y": 200, "to_x": 100, "to_y": 600],
            width: 400, height: 800)
        XCTAssertEqual(custom?.fromX ?? 0, 0.25, accuracy: 0.0001)
        XCTAssertEqual(custom?.toY ?? 0, 0.75, accuracy: 0.0001)
        XCTAssertNil(MuseSwipe.endpoints(params: ["direction": "spin"], width: 390, height: 844))
    }

    func testSupportedCommandsIncludeRequiredSet() {
        for name in ["phone.screen", "phone.tap", "phone.type", "phone.key", "phone.swipe",
                     "phone.open", "phone.home", "phone.back", "device.health", "device.guide"] {
            XCTAssertTrue(MuseCommand.supported.contains(name), name)
        }
    }
}
