import XCTest
@testable import CrystalClean

final class ShopHoursTests: XCTestCase {
    func testBeforeOpeningIsClosedUntilToday() {
        let status = ShopHoursLogic.snapshot(sampleHours(), at: newYork(2026, 3, 2, 7, 0))
        XCTAssertFalse(status.isOpen)
        XCTAssertEqual(status.badge, "Closed · opens 7:30 AM")
    }

    func testDuringHoursIsOpenUntilClose() {
        let status = ShopHoursLogic.snapshot(sampleHours(), at: newYork(2026, 3, 2, 12, 0))
        XCTAssertTrue(status.isOpen)
        XCTAssertEqual(status.badge, "Open now · closes 7 PM")
        XCTAssertEqual(status.lines.first { $0.name == "Monday" }?.hours, "7:30 AM – 7:00 PM")
        XCTAssertEqual(status.lines.first { $0.name == "Sunday" }?.hours, "Closed")
    }

    func testAfterCloseOpensTheNextMorning() {
        let status = ShopHoursLogic.snapshot(sampleHours(), at: newYork(2026, 3, 2, 19, 0))
        XCTAssertFalse(status.isOpen)
        XCTAssertEqual(status.badge, "Closed · opens Tue 7:30 AM")
    }

    func testSundayIsClosedUntilMonday() {
        let status = ShopHoursLogic.snapshot(sampleHours(), at: newYork(2026, 3, 1, 12, 0))
        XCTAssertFalse(status.isOpen)
        XCTAssertEqual(status.badge, "Closed · opens Mon 7:30 AM")
        XCTAssertNil(status.closureNotice)
    }

    func testUpcomingClosureShowsWhileTheShopIsOpen() {
        let hours = sampleHours(closures: [ShopClosure(date: "2026-03-03", name: "Inventory")])
        let status = ShopHoursLogic.snapshot(hours, at: newYork(2026, 3, 2, 12, 0))
        XCTAssertTrue(status.isOpen)
        XCTAssertEqual(status.badge, "Open now · closes 7 PM")
        XCTAssertEqual(status.closureNotice, "Closed Tue, Mar 3 for Inventory")
    }

    func testClosureDateStaysClosedAndNamesTheHoliday() {
        let hours = sampleHours(closures: [ShopClosure(date: "2025-12-25", name: "Christmas")])
        let status = ShopHoursLogic.snapshot(hours, at: newYork(2025, 12, 25, 12, 0))
        XCTAssertFalse(status.isOpen)
        XCTAssertEqual(status.badge, "Closed · opens Fri 7:30 AM")
        XCTAssertEqual(status.closureNotice, "Closed Thu, Dec 25 for Christmas")
    }

    func testHoursJSONDecodesWeeklyScheduleAndEmptyClosures() throws {
        let json = """
        {"timezone":"America/New_York","weekly":[{"day":"mon","open":"07:30","close":"19:00"},{"day":"sun","closed":true}],"closures":[]}
        """
        let hours = try JSONDecoder().decode(ShopHours.self, from: Data(json.utf8))
        XCTAssertEqual(hours.timezone, "America/New_York")
        XCTAssertEqual(hours.weekly.count, 2)
        XCTAssertEqual(hours.closures.count, 0)
        XCTAssertEqual(hours.weekly.first?.open, "07:30")
        XCTAssertEqual(hours.weekly.last?.closed, true)

        let bundled = try bundledShop()
        XCTAssertEqual(bundled.hours, "Mon–Sat · 7:30 AM – 7:00 PM")
        XCTAssertEqual(bundled.schedule?.timezone, "America/New_York")
        XCTAssertEqual(bundled.schedule?.closures.count, 0)
        XCTAssertEqual(bundled.schedule?.weekly.count, 7)
        XCTAssertEqual(bundled.schedule?.weekly.first { $0.day == "sat" }?.close, "19:00")
        XCTAssertEqual(bundled.schedule?.weekly.first { $0.day == "sun" }?.closed, true)
    }

    private func bundledShop() throws -> ShopInfo {
        let bundle = Bundle(for: ShopHoursTests.self)
        let url = try XCTUnwrap(bundle.url(forResource: "services", withExtension: "json"))
        let catalog = try JSONDecoder().decode(ServiceCatalog.self, from: Data(contentsOf: url))
        return try XCTUnwrap(catalog.shop)
    }

    private func sampleHours(closures: [ShopClosure] = []) -> ShopHours {
        ShopHours(
            timezone: "America/New_York",
            weekly: ["mon", "tue", "wed", "thu", "fri", "sat"].map {
                ShopDayHours(day: $0, open: "07:30", close: "19:00", closed: nil)
            } + [ShopDayHours(day: "sun", open: nil, close: nil, closed: true)],
            closures: closures
        )
    }

    private func newYork(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }
}
