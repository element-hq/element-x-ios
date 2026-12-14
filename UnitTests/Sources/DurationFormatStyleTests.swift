//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import Foundation
import Testing

struct DurationFormatStyleTests {
    private let locale = Locale(identifier: "en_GB")
    
    @Test("Durations use the biggest exact unit",
          arguments: [(Duration.seconds(60), "1 minute"),
                      (.seconds(3600), "1 hour"),
                      (.seconds(28800), "8 hours"),
                      (.seconds(86400), "1 day"),
                      (.seconds(604_800), "1 week"),
                      (.seconds(1_209_600), "2 weeks"),
                      (.seconds(2_592_000), "30 days"),
                      (.seconds(7_776_000), "90 days"),
                      (.seconds(31_536_000), "1 year"),
                      (.seconds(94_608_000), "3 years"),
                      (.seconds(90), "2 minutes"),
                      (.seconds(30), "1 minute"),
                      (.seconds(5400), "90 minutes"),
                      (.seconds(2_851_200), "33 days")])
    func biggestUnit(duration: Duration, expected: String) {
        #expect(duration.formatted(.duration.locale(locale)) == expected)
    }
    
    @Test("Only the given units are used, rounding up in the smallest one",
          arguments: [(Duration.seconds(31_536_000), [DurationFormatStyle.Unit.day], "365 days"),
                      (.seconds(604_800), [.day], "7 days"),
                      (.seconds(129_600), [.day], "2 days"),
                      (.seconds(900), [.hour, .minute], "15 minutes"),
                      (.seconds(3600), [.hour, .minute], "1 hour"),
                      (.seconds(129_600), [.hour, .minute], "36 hours"),
                      (.seconds(90), [.hour, .minute], "2 minutes"),
                      (.seconds(60.5), [.hour, .minute], "2 minutes")])
    func givenUnits(duration: Duration, units: [DurationFormatStyle.Unit], expected: String) {
        #expect(duration.formatted(.duration(units: units).locale(locale)) == expected)
    }
    
    @Test("Odd values are kept between 1 second and 1000 years",
          arguments: [(Duration.seconds(-60), "1 minute", "1 day"),
                      (.zero, "1 minute", "1 day"),
                      (.seconds(1e18), "1,000 years", "365,000 days")])
    func oddValues(duration: Duration, expected: String, expectedInDays: String) {
        #expect(duration.formatted(.duration.locale(locale)) == expected)
        #expect(duration.formatted(.duration(units: [.day]).locale(locale)) == expectedInDays)
    }
    
    @Test("Whole years stay exact across leap years",
          arguments: [(4, "4 years"),
                      (100, "100 years"),
                      (400, "400 years"),
                      (1000, "1,000 years")])
    func leapYears(years: Int, expected: String) {
        let duration = Duration.seconds(years * 365 * 24 * 60 * 60)
        #expect(duration.formatted(.duration.locale(locale)) == expected)
    }
}
