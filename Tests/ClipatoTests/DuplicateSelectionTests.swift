import ClipatoCore
import Foundation
import XCTest
@testable import Clipato

final class DuplicateSelectionTests: XCTestCase {
    func testScanPreselectsParenthesizedCopiesEvenWhenTheyAppearBeforeTheOriginal() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Album (1) \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        let copy = folder.appendingPathComponent("9D3A4176(1).jpg")
        let original = folder.appendingPathComponent("9D3A4176.jpg")
        let fullWidth = folder.appendingPathComponent("9D3A4176（副本）-2.jpg")
        let plain = folder.appendingPathComponent("another.jpg")
        let unique = folder.appendingPathComponent("unique(1).jpg")
        for url in [copy, original, fullWidth, plain] { try Data("photo".utf8).write(to: url) }
        try Data("unique".utf8).write(to: unique)
        let groups = try FileDuplicateStep.execute(urls: [copy, unique, original, fullWidth, plain])

        let initial = DuplicateSelection.matching(in: groups, rule: .parenthesized, query: "")
        XCTAssertEqual(initial, [copy, fullWidth])
        XCTAssertTrue(DuplicateSelection.canTrash(initial, in: groups))
        XCTAssertEqual(DuplicateSelection.matching(in: groups, rule: .copies, query: ""), [copy, fullWidth, plain])
        XCTAssertEqual(DuplicateSelection.matching(in: groups, rule: .contains, query: "another"), [plain])
    }

    func testPreselectionKeepsOneWhenAllNamesHaveParenthesesAndIgnoresUnpairedMarks() {
        let first = URL(fileURLWithPath: "/a(1).png")
        let second = URL(fileURLWithPath: "/a（2）.png")
        let others = ["b(.png", "b).png", "b(1）.png", "b)(.png"].map { URL(fileURLWithPath: "/" + $0) }
        let groups = [DuplicateFileGroup(urls: [first, second], fileSize: 1, sha256: "a"),
                      DuplicateFileGroup(urls: others, fileSize: 2, sha256: "b")]

        let initial = DuplicateSelection.matching(in: groups, rule: .parenthesized, query: "")
        XCTAssertEqual(initial, [second])
        XCTAssertTrue(DuplicateSelection.canTrash(initial, in: groups))
        XCTAssertFalse(DuplicateSelection.canTrash(initial.union([first]), in: groups))
        XCTAssertEqual(DuplicateSelection.matching(in: groups, rule: .copies, query: ""), Set(others.dropFirst()).union([second]))
    }

    func testRulesApplyToRealDuplicateGroupsAndPreserveOneFileInEach() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = root.appendingPathComponent("Copies")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        let first = root.appendingPathComponent("Photo-COPY.JPG")
        let original = folder.appendingPathComponent("Photo.png")
        let second = folder.appendingPathComponent("Photo-copy.jpg")
        let other = folder.appendingPathComponent("花园-副本.JPG")
        let another = root.appendingPathComponent("花园-副本.jpg")
        let unique = folder.appendingPathComponent("Unique-copy.jpg")
        for url in [first, original, second] { try Data("photo".utf8).write(to: url) }
        for url in [other, another] { try Data("garden".utf8).write(to: url) }
        try Data("unique".utf8).write(to: unique)
        let groups = try FileDuplicateStep.execute(urls: [first, other, original, second, another, unique])

        XCTAssertTrue(DuplicateSelection.matching(in: groups, rule: .parenthesized, query: "").isEmpty)
        XCTAssertEqual(DuplicateSelection.matching(in: groups, rule: .copies, query: ""), [original, second, another])
        XCTAssertEqual(DuplicateSelection.matching(in: groups, rule: .contains, query: " cOpY "), [first, second])
        XCTAssertEqual(DuplicateSelection.matching(in: groups, rule: .contains, query: "Copies"), [])
        XCTAssertEqual(DuplicateSelection.matching(in: groups, rule: .suffix, query: "-副本"), [another])
        XCTAssertEqual(DuplicateSelection.matching(in: groups, rule: .suffix, query: "-copy.JPG"), [first, second])
        XCTAssertEqual(DuplicateSelection.matching(in: groups, rule: .suffix, query: "Photo"), [original])
        let jpgs = DuplicateSelection.matching(in: groups, rule: .fileExtension, query: " .JpG ")
        XCTAssertEqual(jpgs, [first, second, another])
        XCTAssertTrue(DuplicateSelection.canTrash(jpgs, in: groups))
        XCTAssertFalse(DuplicateSelection.canTrash(jpgs.union([other]), in: groups))
        XCTAssertFalse(DuplicateSelection.canTrash(jpgs.union([unique]), in: groups))
        XCTAssertFalse(DuplicateSelection.canTrash(jpgs, in: [try XCTUnwrap(groups.first)]))
    }

    func testEmptyRulesAndEmptySelectionCannotTrashFiles() {
        let groups = [DuplicateFileGroup(urls: [URL(fileURLWithPath: "/a"), URL(fileURLWithPath: "/b")],
                                         fileSize: 0, sha256: "")]
        for rule in [DuplicateSelection.Rule.suffix, .contains, .fileExtension] {
            XCTAssertTrue(DuplicateSelection.matching(in: groups, rule: rule, query: "  \n").isEmpty)
        }
        XCTAssertTrue(DuplicateSelection.matching(in: groups, rule: .fileExtension, query: ".").isEmpty)
        XCTAssertFalse(DuplicateSelection.canTrash([], in: groups))
    }
}
