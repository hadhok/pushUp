import XCTest
@testable import PushUpCore

final class StatsTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Paris")!
        c.firstWeekday = 2 // lundi
        return c
    }()

    /// Lundi 7 décembre 2026, 18 h (heure de Paris).
    private var today: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 18))!
    }

    private func day(_ offset: Int, hour: Int = 12) -> Date {
        let d = calendar.date(byAdding: .day, value: offset, to: today)!
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: d)!
    }

    /// `counts[i]` = total du jour (aujourd'hui − (counts.count − 1 − i)) ; le dernier élément est aujourd'hui.
    private func totals(_ counts: [Int]) -> [Date: Int] {
        var entries: [StatEntry] = []
        for (i, c) in counts.enumerated() where c > 0 {
            entries.append(StatEntry(date: day(i - (counts.count - 1)), count: c))
        }
        return PushUpStats.dailyTotals(entries, calendar: calendar)
    }

    func testDailyTotalsGroupByLocalDay() {
        let entries = [
            StatEntry(date: day(0, hour: 8), count: 10),
            StatEntry(date: day(0, hour: 23), count: 15),
            StatEntry(date: day(-1, hour: 0), count: 7),
        ]
        let t = PushUpStats.dailyTotals(entries, calendar: calendar)
        XCTAssertEqual(PushUpStats.total(on: today, t, calendar: calendar), 25)
        XCTAssertEqual(PushUpStats.total(on: day(-1), t, calendar: calendar), 7)
    }

    func testStreakCountsConsecutiveDays() {
        let s = PushUpStats.streak(totals: totals([50, 60, 55, 50]), goal: 50, today: today, calendar: calendar)
        XCTAssertEqual(s.current, 4)
        XCTAssertTrue(s.todayDone)
    }

    func testTodayNotDoneDoesNotBreakStreak() {
        let s = PushUpStats.streak(totals: totals([50, 50, 50, 10]), goal: 50, today: today, calendar: calendar)
        XCTAssertEqual(s.current, 3)
        XCTAssertFalse(s.todayDone)
    }

    func testMissedDayBreaksStreakWithoutJoker() {
        let s = PushUpStats.streak(totals: totals([50, 50, 0, 50, 50]), goal: 50, today: today, calendar: calendar)
        XCTAssertEqual(s.current, 2)
        XCTAssertEqual(s.best, 2)
    }

    func testJokerEarnedAfterSevenDaysCoversMissedDay() {
        let counts = Array(repeating: 50, count: 7) + [0] + [50, 50]
        let s = PushUpStats.streak(totals: totals(counts), goal: 50, today: today, calendar: calendar)
        XCTAssertEqual(s.current, 9)
        XCTAssertEqual(s.jokers, 0)
        XCTAssertEqual(s.jokerDays.count, 1)
    }

    func testJokersCappedAtTwo() {
        let s = PushUpStats.streak(totals: totals(Array(repeating: 50, count: 30)), goal: 50, today: today, calendar: calendar)
        XCTAssertEqual(s.current, 30)
        XCTAssertEqual(s.jokers, 2)
    }

    func testBestStreakKeptAfterBreak() {
        let counts = Array(repeating: 50, count: 5) + [0, 0, 50]
        let s = PushUpStats.streak(totals: totals(counts), goal: 50, today: today, calendar: calendar)
        XCTAssertEqual(s.current, 1)
        XCTAssertEqual(s.best, 5)
    }

    func testNoActivity() {
        let s = PushUpStats.streak(totals: [:], goal: 50, today: today, calendar: calendar)
        XCTAssertEqual(s, StreakInfo(current: 0, best: 0, jokers: 0, todayDone: false, jokerDays: []))
    }

    func testLastDaysIncludesEmptyDays() {
        let days = PushUpStats.lastDays(5, totals: totals([10, 0, 30]), today: today, calendar: calendar)
        XCTAssertEqual(days.map(\.total), [0, 0, 10, 0, 30])
        XCTAssertEqual(days.last?.day, calendar.startOfDay(for: today))
    }

    func testCurrentWeekStartsOnMonday() {
        let week = PushUpStats.currentWeek(totals: totals([20]), today: today, calendar: calendar)
        XCTAssertEqual(week.count, 7)
        XCTAssertEqual(calendar.component(.weekday, from: week[0].day), 2)
        XCTAssertEqual(week[0].total, 20) // aujourd'hui est lundi
    }

    func testLastWeeksSumsDays() {
        // 14 jours de 10 pompes : semaine en cours = lundi seul (10), semaine précédente = 70.
        let weeks = PushUpStats.lastWeeks(3, totals: totals(Array(repeating: 10, count: 14)), today: today, calendar: calendar)
        XCTAssertEqual(weeks.map(\.total), [60, 70, 10])
    }

    func testRecords() {
        let entries = [
            StatEntry(date: day(-2), count: 20),
            StatEntry(date: day(-2), count: 35),
            StatEntry(date: day(0), count: 40),
        ]
        let r = PushUpStats.records(entries, totals: PushUpStats.dailyTotals(entries, calendar: calendar))
        XCTAssertEqual(r.totalPushUps, 95)
        XCTAssertEqual(r.sessionCount, 3)
        XCTAssertEqual(r.bestSession, 40)
        XCTAssertEqual(r.bestDay?.total, 55)
        XCTAssertEqual(r.activeDays, 2)
    }

    func testMonthGridStartsOnFirstWeekday() {
        // Décembre 2026 : le 1er est un mardi, semaine commençant le lundi → 1 case vide, 31 jours.
        let grid = PushUpStats.monthGrid(containing: today, calendar: calendar)
        XCTAssertEqual(grid.count, 32)
        XCTAssertNil(grid[0])
        XCTAssertEqual(grid[1].map { calendar.component(.day, from: $0) }, 1)
        XCTAssertEqual(grid.last??.timeIntervalSince(calendar.startOfDay(for: day(24))), 0)
    }

    func testMonthSummaryCountsPastDaysOnly() {
        // 1er → 7 décembre : 0, 10, 50, 0, 60, 20, 55 ; objectif 50.
        let s = PushUpStats.monthSummary(totals: totals([0, 10, 50, 0, 60, 20, 55]), month: today, goal: 50, today: today, calendar: calendar)
        XCTAssertEqual(s.total, 195)
        XCTAssertEqual(s.activeDays, 5)
        XCTAssertEqual(s.goalDays, 3)
        XCTAssertEqual(s.elapsedDays, 7)
        XCTAssertEqual(s.bestDay?.total, 60)
        XCTAssertEqual(s.averagePerActiveDay, 39)
    }
}
