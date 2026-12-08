import SwiftUI

// The trend's data point. Full analysis's cash flow part and the Trends page
// draw from it. The cards that used to live here (spending
// trend, net balance summary, Smart Insights, trend breakdown) stopped being
// drawn with the overview (ADR-020) and Full analysis's redraw (ADR-025), and
// were removed.

// MARK: - Trend point

/// One bar of the trend, carrying the numbers behind it.
///
/// The chart used to hold only a label and a net figure, which meant the only
/// way to check it was to trust it. Keeping income, expense, the window and the
/// transaction count alongside lets the card open and show its own working.
struct CycleTrendPoint: Identifiable {
    let id = UUID()
    let label: String
    let start: Date
    let end: Date
    let income: Double
    /// Spending & bills, as the headline counts them: debt paid down and money
    /// put away are left out. With them in, a period with Rp 6,6 jt of card
    /// bills read as Rp 17,5 jt of spending, and "Usually" said Rp 16,8 jt
    /// against a Rp 10 jt salary.
    let expense: Double
    /// The rows behind `income` and `expense`.
    let txCount: Int
    var net: Double { income - expense }
    /// A period that has not finished yet holds an incomplete total.
    var isRunning: Bool { end > Date() }
}
