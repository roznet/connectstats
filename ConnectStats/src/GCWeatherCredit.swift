//  MIT License
//
//  Created on 24/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to deal
//  in the Software without restriction, including without limitation the rights
//  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//  copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in all
//  copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
//  SOFTWARE.
//

import Foundation

/// Who an activity's weather came from, as it must be credited wherever it is shown: Apple
/// asks for its trademark and a link to its data sources, Open-Meteo (CC BY 4.0) and Visual
/// Crossing for their name and a link.
@objc(GCWeatherCredit)
final class WeatherCredit: NSObject {
    /// Apple's trademark: the logo and "Weather", never translated.
    static let appleMark = "\u{F8FF} Weather"

    @objc let source: String
    @objc let text: String
    @objc let url: URL

    private init(source: String, text: String, url: String) {
        self.source = source
        self.text = text
        self.url = URL(string: url)!
        super.init()
    }

    /// `nil` when the source isn't known: weather saved before the app recorded it.
    @objc static func credit(forSource source: String?) -> WeatherCredit? {
        switch source {
        case kGCWeatherSourceVisualCrossing:
            return WeatherCredit(source: kGCWeatherSourceVisualCrossing, text: byline("Visual Crossing"),
                                 url: "https://www.visualcrossing.com/")
        case kGCWeatherSourceOpenMeteo:
            return WeatherCredit(source: kGCWeatherSourceOpenMeteo, text: byline("Open-Meteo.com"),
                                 url: "https://open-meteo.com/")
        case kGCWeatherSourceApple:
            // The page `WeatherAttribution.legalPageURL` points to, without a request for it.
            return WeatherCredit(source: kGCWeatherSourceApple,
                                 text: appleMark + " · " + NSLocalizedString("ui.weather.sources", comment: "Weather credit"),
                                 url: "https://weatherkit.apple.com/legal-attribution.html")
        default:
            return nil
        }
    }

    /// Every source the app can show, for the settings.
    static var all: [WeatherCredit] {
        [kGCWeatherSourceVisualCrossing, kGCWeatherSourceOpenMeteo, kGCWeatherSourceApple].compactMap { credit(forSource: $0) }
    }

    /// One line for the settings.
    @objc static var summary: String {
        byline("Visual Crossing, Open-Meteo.com, " + appleMark)
    }

    private static func byline(_ name: String) -> String {
        String(format: NSLocalizedString("ui.weather.credit", comment: "Weather credit"), name)
    }
}
