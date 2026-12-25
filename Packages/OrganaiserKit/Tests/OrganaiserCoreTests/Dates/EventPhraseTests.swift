import Foundation
import Testing
@testable import OrganaiserCore

/// What an Event written in one line means on Wednesday 16 December 2026 at 10:00 in Moscow.
struct EventPhraseTests {
    /// A phrase and what it means: the title, the day of December, the time (nil: all day) and the length in minutes.
    struct Example: CustomTestStringConvertible, Sendable {
        let text: String
        let title: String
        let day: Int
        let time: String?
        let length: Int

        init(_ text: String, _ title: String, _ day: Int, _ time: String?, _ length: Int) {
            self.text = text
            self.title = title
            self.day = day
            self.time = time
            self.length = length
        }

        var testDescription: String { text }
    }

    static let allDay = 24 * 60

    private func phrase(_ text: String, now: Date = day(2, hour: 10)) -> EventPhrase {
        EventPhrase(text, now: now, timeZone: testTimeZone)
    }

    private func check(_ example: Example) {
        let phrase = phrase(example.text)
        let time = phrase.startMinute.map { "\($0 / 60):" + ($0 % 60 < 10 ? "0" : "") + "\($0 % 60)" }
        #expect(phrase.title == example.title)
        #expect(phrase.day == Day(year: 2026, month: 12, day: example.day))
        #expect(time == example.time)
        #expect(phrase.length == example.length)
    }

    @Test(arguments: [
        Example("call tomorrow 15:00", "Call", 17, "15:00", 60),
        Example("Call with Anna tomorrow at 3pm", "Call with Anna", 17, "15:00", 60),
        Example("call tomorrow at 3 pm for 30 min", "Call", 17, "15:00", 30),
        Example("tomorrow 15:00 call", "Call", 17, "15:00", 60),
        Example("dentist on Friday at 9", "Dentist", 18, "9:00", 60),
        Example("dentist Friday at 3", "Dentist", 18, "15:00", 60),
        Example("dentist next Friday 9:30 for an hour and a half", "Dentist", 25, "9:30", 90),
        Example("lunch at noon", "Lunch", 16, "12:00", 60),
        Example("lunch with Max Dec 24 at 13:00 for 1.5 hours", "Lunch with Max", 24, "13:00", 90),
        Example("gym from 7 to 8 pm", "Gym", 16, "19:00", 60),
        Example("workshop from 11 to 1 pm", "Workshop", 16, "11:00", 120),
        Example("planning 10:00-11:30", "Planning", 16, "10:00", 90),
        Example("planning 10:00 – 11:30 tomorrow", "Planning", 17, "10:00", 90),
        Example("stand-up tomorrow 9-9:30", "Stand-up", 17, "9:00", 30),
        Example("review in 3 days at 16:00", "Review", 19, "16:00", 60),
        Example("run tomorrow morning at 7", "Run", 17, "7:00", 60),
        Example("run tomorrow at 7 in the evening", "Run", 17, "19:00", 60),
        Example("movie tonight at 8", "Movie", 16, "20:00", 60),
        Example("deploy 1h 14:00", "Deploy", 16, "14:00", 60),
        Example("deploy 14:00 1h30m", "Deploy", 16, "14:00", 90),
        Example("train at 23:30 for 2 hours", "Train", 16, "23:30", 120)
    ])
    func english(_ example: Example) { check(example) }

    @Test(arguments: [
        Example("созвон завтра в 15:00 на час", "Созвон", 17, "15:00", 60),
        Example("созвон завтра в 15:00", "Созвон", 17, "15:00", 60),
        Example("созвон завтра в 15.30 на полчаса", "Созвон", 17, "15:30", 30),
        Example("завтра созвон с Машей в 3", "Созвон с Машей", 17, "15:00", 60),
        Example("созвон в пятницу в 11 утра на полтора часа", "Созвон", 18, "11:00", 90),
        Example("врач послезавтра в 9 утра", "Врач", 18, "9:00", 60),
        Example("обед с Максом 24 декабря с 13 до 14:30", "Обед с Максом", 24, "13:00", 90),
        Example("тренировка сегодня в 7 вечера", "Тренировка", 16, "19:00", 60),
        Example("тренировка в семь вечера на 2 часа", "Тренировка", 16, "19:00", 120),
        Example("вечером в 8 кино", "Кино", 16, "20:00", 60),
        Example("ужин в субботу вечером в 7", "Ужин", 19, "19:00", 60),
        Example("обед в полдень", "Обед", 16, "12:00", 60),
        Example("встреча в полтретьего", "Встреча", 16, "14:30", 60),
        Example("встреча через 3 дня в 12:00 на 1 час 20 минут", "Встреча", 19, "12:00", 80),
        Example("планёрка в понедельник 10:00—11:00", "Планёрка", 21, "10:00", 60),
        Example("поезд в 23:30 на 2 часа", "Поезд", 16, "23:30", 120),
        Example("смена с 9 до 7", "Смена", 16, "9:00", 600),
        Example("созвон к 3", "Созвон к 3", 16, nil, allDay),
        Example("встреча в час", "Встреча", 16, "13:00", 60),
        Example("встреча 25.12 в 16", "Встреча", 25, "16:00", 60)
    ])
    func russian(_ example: Example) { check(example) }

    @Test(arguments: [
        Example("Mom's birthday Dec 24", "Mom's birthday", 24, nil, allDay),
        Example("vacation tomorrow for 3 days", "Vacation", 17, nil, 3 * allDay),
        Example("отпуск с понедельника на неделю", "Отпуск", 21, nil, 7 * allDay),
        Example("отпуск завтра", "Отпуск", 17, nil, allDay),
        Example("buy milk", "Buy milk", 16, nil, allDay),
        Example("Friday, Dec 25 party", "Party", 25, nil, allDay),
        Example("ужин вечером", "Ужин вечером", 16, nil, allDay)
    ])
    func withoutATimeItTakesTheWholeDay(_ example: Example) { check(example) }

    @Test(arguments: [
        Example("buy 3 tickets", "Buy 3 tickets", 16, nil, allDay),
        Example("version 3.5 release tomorrow", "Version 3.5 release", 17, nil, allDay),
        Example("meet at the office", "Meet at the office", 16, nil, allDay),
        Example("зайти в два магазина", "Зайти в два магазина", 16, nil, allDay),
        Example("The book club at 18:00", "The book club", 16, "18:00", 60),
        Example("End of the road 18:00", "End of the road", 16, "18:00", 60),
        Example("room 25:70", "Room 25:70", 16, nil, allDay),
        Example("call tomorrow or Friday 12:00", "Call or Friday", 17, "12:00", 60)
    ])
    func whatIsNotUnderstoodStaysInTheTitle(_ example: Example) { check(example) }

    @Test func aTimeFromNowIsRoundedUpToFiveMinutes() {
        let now = day(2, hour: 10).addingTimeInterval(2 * 60)
        let read = phrase("call in 20 minutes", now: now)
        #expect(read.title == "Call")
        #expect(read.startMinute == 10 * 60 + 25)
        #expect(phrase("созвон через час", now: now).startMinute == 11 * 60 + 5)
    }

    @Test func aTimeFromNowCanBeTomorrow() {
        let read = phrase("call in 2 hours", now: day(2, hour: 23))
        #expect(read.day == Day(year: 2026, month: 12, day: 17))
        #expect(read.startMinute == 60)
    }

    @Test func theDayOfTheWeekIsTodayOnlyWhileItsTimeIsAhead() {
        #expect(phrase("call Wednesday 15:00").day == Day(year: 2026, month: 12, day: 16))
        #expect(phrase("call Wednesday 9:00").day == Day(year: 2026, month: 12, day: 23))
    }

    @Test func onlyADayAndATimeLeaveNoTitle() {
        #expect(phrase("tomorrow 15:00").title.isEmpty)
        #expect(phrase("").title.isEmpty)
    }

    @Test func theTimesFollowTheClock() {
        let times = phrase("train at 23:30 for 2 hours").times(in: testTimeZone)
        #expect(times.start == day(2, hour: 23).addingTimeInterval(30 * 60))
        #expect(times.end == day(3, hour: 1).addingTimeInterval(30 * 60))
        let days = phrase("vacation tomorrow for 3 days").times(in: testTimeZone)
        #expect(days.start == day(3))
        #expect(days.end == day(6))
    }

    @Test(arguments: [
        ("15:00", 900), ("9", 540), ("3", 900), ("3pm", 900), ("3 pm", 900), ("1530", 930), ("15.30", 930),
        ("0:15", 15), ("25", nil), ("abc", nil), ("", nil), ("15:00 x", nil), ("12 am", 0)
    ] as [(String, Int?)])
    func aTimeTypedAlone(_ text: String, _ minute: Int?) {
        #expect(ClockTime(typed: text)?.minutes() == minute)
    }
}
