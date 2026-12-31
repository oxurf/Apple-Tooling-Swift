import XCTest

@testable import AnalysisKit

final class PhoneRedactionTests: XCTestCase {
    private func redacted(_ text: String) -> String? {
        let context = ConversationContext(
            sourceName: "Test", conversationName: "Test",
            entries: [ConversationEntry(timestamp: nil, conversation: "zzz", sender: "Me", text: text)])
        return ConversationAnonymizer.anonymize(context).context.entries.first?.text
    }

    func testKeepsDatesYearRangesAndAmounts() {
        let kept = [
            "Due on 2026-03-31.",
            "Due on 31.03.2026",
            "Signed 31-03-2026",
            "From 2026-01-01 - 2026-03-31",
            "Meet 2026-03-31 14:30",
            "Term 2024 - 2027",
            "Years 2023 2024 2025",
            "Total: EUR 1.250.000",
            "Fee 125.000 due",
            "Total: EUR 125.000.000",
            "Total: €1.250.000,50",
            "Total: EUR 1250000",
            "Total: 1 250 000 EUR",
            "Total: $1250000.00",
            "Total: 1 250 000,00",
            "31.03.2026 1.250.000",
        ]
        for text in kept {
            XCTAssertEqual(redacted(text), text)
        }
    }

    func testStillRedactsPhoneNumbers() {
        let phones = [
            "+44 20 7946 0958",
            "+44 20 1999 2000",
            "+39 333 123 4567",
            "020 7946 0958",
            "333 123 4567",
            "3331234567",
            "600 111 222",
            "415-555-0123",
            "800.555.0199",
            "01.23.45.67.89",
            "600.111.222",
        ]
        for phone in phones {
            XCTAssertEqual(redacted("Call \(phone) today"), "Call <PHONE> today", phone)
        }
    }

    func testRedactsAPhoneNumberNextToADate() {
        XCTAssertEqual(
            redacted("On 2026-03-31 call 333 123 4567."), "On 2026-03-31 call <PHONE>.")
    }
}
