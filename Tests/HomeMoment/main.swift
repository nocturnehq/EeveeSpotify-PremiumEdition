import Foundation

func check(_ condition: @autoclosure () -> Bool, _ message: String) { precondition(condition(), message) }

check(HomeMoment(hour: 4).kind == .night, "4 am is still night")
check(HomeMoment(hour: 5).kind == .morning, "morning starts at 5")
check(HomeMoment(hour: 12).kind == .afternoon, "afternoon starts at noon")
check(HomeMoment(hour: 17).kind == .evening, "evening starts at 5 pm")
check(HomeMoment(hour: 22).kind == .night, "night starts at 10 pm")
check(HomeMoment(hour: 23).greeting == "Good night", "greeting follows the kind")
check(HomeMoment.duration(59) == nil, "under a minute shows nothing")
check(HomeMoment.duration(60) == "1 min", "one minute")
check(HomeMoment.duration(3600 + 12 * 60) == "1 h 12 min", "hours and minutes")
check(HomeMoment.subline(date: "Monday", listened: 0) == "Monday", "no listening, date only")
check(HomeMoment.subline(date: "Monday", listened: 600) == "Monday · 10 min today", "listening time is appended")
check(HomeMoment.subline(date: "Monday", listened: 600, streak: 4) == "Monday · 10 min today · 4-day streak", "streak is appended")
check(HomeMoment.subline(date: "Monday", listened: 0, streak: 2) == "Monday", "short streaks are not shown")
check(HomeMoment.streak([0, 0, 120, 300, 90, 61, 600]) == 5, "streak counts back from today")
check(HomeMoment.streak([0, 0, 120, 300, 90, 61, 0]) == 4, "today not played yet keeps yesterday's streak")
check(HomeMoment.streak([600, 600, 600, 30, 600, 600, 600]) == 3, "a short day breaks the streak")
check(HomeMoment.streak([]) == 0, "no data, no streak")
var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
let noon = Date(timeIntervalSince1970: 1_765_800_000 - 1_765_800_000 % 86_400 + 43_200)
check(HomeMoment.ago(noon.addingTimeInterval(-30), now: noon, calendar: utc) == "Just now", "just now")
check(HomeMoment.ago(noon.addingTimeInterval(-12 * 60), now: noon, calendar: utc) == "12 min ago", "minutes")
check(HomeMoment.ago(noon.addingTimeInterval(-3 * 3600), now: noon, calendar: utc) == "3 h ago", "hours, same day")
check(HomeMoment.ago(noon.addingTimeInterval(-20 * 3600), now: noon, calendar: utc) == "Yesterday", "yesterday")
check(HomeMoment.ago(noon.addingTimeInterval(-4 * 86_400), now: noon, calendar: utc) == "4 days ago", "days")
print("Home moment checks passed")
