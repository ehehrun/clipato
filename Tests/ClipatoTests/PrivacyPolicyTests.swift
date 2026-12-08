import Foundation
import XCTest
@testable import Clipato

final class PrivacyPolicyTests: XCTestCase {
    func testEverySelectableLanguageHasAnOfflineNoticeWithCurrentContactAndNoExternalLinks() throws {
        let notices: [AppLanguage: (name: String, date: String, logs: String)] = [
            .english: ("PrivacyPolicy.en", "December 2, 2026", "Turning off automation or enabling Privacy Mode does not erase existing logs"),
            .simplifiedChinese: ("PrivacyPolicy.zh-CN", "2026 年 12 月 2 日", "关闭自动化或开启隐私模式不会删除已有日志"),
            .traditionalChinese: ("PrivacyPolicy.zh-Hant", "2026 年 12 月 2 日", "關閉自動化或開啟隱私模式不會刪除既有記錄"),
            .japanese: ("PrivacyPolicy.ja", "2026年12月2日", "既存のログは削除されず"),
            .korean: ("PrivacyPolicy.ko", "2026년 12월 2일", "기존 로그는 삭제되지 않으며"),
            .tibetan: ("PrivacyPolicy.bo", "2026 ལོའི་ཟླ་12 ཚེས་2", "རང་འགུལ་སྒོ་བརྒྱབ་པའམ་གསང་བ་སྲུང་སྐྱོབ་རྣམ་པ་སྒོ་ཕྱེ་བས་ཡོད་མུས་ཟིན་ཐོ་མི་གསུབ")
        ]
        XCTAssertEqual(Set(notices.keys), Set(AppLanguage.allCases.filter { $0 != .system }))
        for (_, (name, date, logs)) in notices {
            let url = try XCTUnwrap(LanguageSettings.resourceBundle.url(forResource: name, withExtension: "txt"))
            let text = try String(contentsOf: url, encoding: .utf8)
            XCTAssertTrue(text.hasPrefix("Clipato"), name)
            XCTAssertTrue(text.contains(date), name)
            XCTAssertTrue(text.contains("ehehrun@kodify.vip"), name)
            XCTAssertFalse(text.localizedCaseInsensitiveContains("draft"), name)
            XCTAssertFalse(text.contains("草案"), name)
            for scheme in ["http://", "https://", "mailto:"] {
                XCTAssertFalse(text.localizedCaseInsensitiveContains(scheme), name)
            }
            XCTAssertTrue(text.contains(logs), name)
            for term in ["FrameVault", "Skills", "CLI", "MCP", "JSON", "macOS 27", "macOS 26", "20 MB"] {
                XCTAssertTrue(text.contains(term), "\(name): \(term)")
            }
            XCTAssertNotNil(text.range(of: "1(?:[–～~]| to )1024 MB", options: .regularExpression), name)
            for section in 1...7 {
                XCTAssertNotNil(text.range(of: "(?m)^\(section)\\. ", options: .regularExpression), "\(name): section \(section)")
            }
        }
    }
}
