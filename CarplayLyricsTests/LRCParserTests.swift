import XCTest

final class LRCParserTests: XCTestCase {
    func testParsesTimestampsAndText() {
        let lines = LRCParser.parse("""
        [00:01.50] first line
        [01:02.345] second line
        [02:03] third line
        """)
        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(lines[0].startTime, 1.5, accuracy: 0.001)
        XCTAssertEqual(lines[0].text, "first line")
        XCTAssertEqual(lines[1].startTime, 62.345, accuracy: 0.001)
        XCTAssertEqual(lines[2].startTime, 123, accuracy: 0.001)
    }

    func testMultipleTimestampsOnOneLine() {
        let lines = LRCParser.parse("[00:10.00][00:20.00] chorus")
        XCTAssertEqual(lines.map(\.startTime), [10, 20])
        XCTAssertEqual(lines.map(\.text), ["chorus", "chorus"])
    }

    func testIgnoresMetadataAndSorts() {
        let lines = LRCParser.parse("""
        [ti:Song title]
        [ar:Artist]
        [00:30.00] later
        [00:05.00] earlier
        """)
        XCTAssertEqual(lines.map(\.text), ["earlier", "later"])
    }

    func testCurrentIndex() {
        let lines = LRCParser.parse("""
        [00:05.00] a
        [00:10.00] b
        [00:15.00] c
        """)
        XCTAssertNil(LRCParser.currentIndex(in: lines, at: 0))
        XCTAssertEqual(LRCParser.currentIndex(in: lines, at: 5), 0)
        XCTAssertEqual(LRCParser.currentIndex(in: lines, at: 14.9), 1)
        XCTAssertEqual(LRCParser.currentIndex(in: lines, at: 999), 2)
    }
}
