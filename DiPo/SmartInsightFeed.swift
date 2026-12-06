import SwiftUI

// MARK: - The Smart Insights, shared
//
// Home works out the Smart Insights (SmartBudgetManager.evaluateAll and
// spendingAnomalies, over the pay cycle) whenever their inputs change. Royal's
// Statistics shows the top one and opens Ask DiPo with the same list (ADR-020).
// Rather than run the engine a second time over the whole ledger, Home puts
// what it found here and Statistics reads it.
//
// Home is the first tab and stays mounted once visited, so the feed is filled
// at launch. If Statistics is somehow reached first, the feed is empty and
// Statistics says there is nothing new, which is true until Home has looked.

@MainActor
@Observable
final class SmartInsightFeed {
    static let shared = SmartInsightFeed()
    private init() {}

    /// Smart Budget's insights for the running pay cycle, most urgent first.
    private(set) var insights: [SmartInsight] = []
    /// Spending that stands out against the person's own history.
    private(set) var anomalies: [SmartInsight] = []

    /// Both, in the order Ask DiPo reads them out.
    var all: [SmartInsight] { insights + anomalies }

    func publish(insights: [SmartInsight], anomalies: [SmartInsight]) {
        self.insights = insights
        self.anomalies = anomalies
    }
}
