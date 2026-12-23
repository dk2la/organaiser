/// The words dates are written with, in English and Russian, in every form they take in a date.
enum DateWords {
    /// Words before a day that do not change it.
    static let leading: Set = [
        "on", "at", "by", "в", "во", "на", "к", "ко", "до",
        "this", "этот", "эту", "это", "эта", "этой", "этого", "этому",
        "ближайший", "ближайшую", "ближайшее", "ближайшая"
    ]
    static let next: Set = [
        "next", "след", "следующий", "следующую", "следующее", "следующая", "следующей", "следующего",
        "следующему", "следующем", "следующие", "следующих"
    ]

    /// Monday first.
    static let weekdays: [Set<String>] = [
        ["monday", "mon", "понедельник", "понедельника", "понедельнику", "пн", "пон"],
        ["tuesday", "tue", "tues", "вторник", "вторника", "вторнику", "вт"],
        ["wednesday", "wed", "среда", "среду", "среды", "среде", "ср"],
        ["thursday", "thu", "thur", "thurs", "четверг", "четверга", "четвергу", "чт"],
        ["friday", "fri", "пятница", "пятницу", "пятницы", "пятнице", "пт"],
        ["saturday", "sat", "суббота", "субботу", "субботы", "субботе", "сб"],
        ["sunday", "sun", "воскресенье", "воскресенья", "воскресенью", "вс"]
    ]

    static let after: Set = ["in", "через"]
    static let end: Set = ["end", "конец", "конце", "концу", "конца"]
    static let weekend: Set = ["weekend", "выходные", "выходных", "выходным"]

    static let day: Set = ["day", "days", "день", "дня", "дней"]
    static let week: Set = ["week", "weeks", "неделя", "неделю", "недели", "неделе", "недель"]
    static let month: Set = ["month", "months", "месяц", "месяца", "месяце", "месяцев"]
    static let year: Set = ["year", "years", "год", "года", "году", "лет"]

    static let numbers: [String: Int] = [
        "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7,
        "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12,
        "один": 1, "одну": 1, "пару": 2, "два": 2, "две": 2, "три": 3, "четыре": 4, "пять": 5, "шесть": 6,
        "семь": 7, "восемь": 8, "девять": 9, "десять": 10, "одиннадцать": 11, "двенадцать": 12
    ]

    /// Endings of a day written as an ordinal: "25th", "25-го".
    static let ordinalEndings: Set = ["st", "nd", "rd", "th", "го", "е", "ое"]
    /// "25 числа": the 25th of the month.
    static let dayOfMonth: Set = ["числа", "число"]
    /// After a year in Russian: "2028 г."
    static let yearSuffix: Set = ["г", "год", "года"]

    /// January first.
    static let months: [Set<String>] = [
        ["january", "jan", "январь", "января", "янв"],
        ["february", "feb", "февраль", "февраля", "фев", "февр"],
        ["march", "mar", "март", "марта", "мар"],
        ["april", "apr", "апрель", "апреля", "апр"],
        ["may", "май", "мая"],
        ["june", "jun", "июнь", "июня", "июн"],
        ["july", "jul", "июль", "июля", "июл"],
        ["august", "aug", "август", "августа", "авг"],
        ["september", "sep", "sept", "сентябрь", "сентября", "сен", "сент"],
        ["october", "oct", "октябрь", "октября", "окт"],
        ["november", "nov", "ноябрь", "ноября", "ноя", "нояб"],
        ["december", "dec", "декабрь", "декабря", "дек"]
    ]
}
