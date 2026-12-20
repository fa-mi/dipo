import Foundation

// MARK: - Investment input
//
// What the investment forms do with the text a person types, kept pure so it
// can be pinned by tests (InvestmentInputTests). Reading and writing numbers
// is NumberInput's job; this adds turning a TOTAL into a per-unit price, and
// noticing when a per-gram gold price can't be one.
//
// That last one exists because gold apps (BRImo/Tring, Pegadaian, Pluang) show
// the balance as a rupiah total and quote prices per 0,01 gram. Typing that
// total into "price per gram" gave a holding worth a seventh of the real one,
// with nothing on screen to say so.

nonisolated enum InvestmentInput {

    /// Parse a typed number — `NumberInput.amount`, shared with every other
    /// amount field in the app.
    static func number(_ raw: String) -> Double { NumberInput.amount(raw) }

    /// A number written back into a field so `number` reads it back unchanged.
    static func text(_ v: Double) -> String { NumberInput.text(v) }

    /// Whether a price field holds the price of ONE unit, of a hundredth of
    /// one (gold apps quote "Rp23.580 /0,01 gram"), or the total paid for (or
    /// worth of) the whole quantity.
    enum PriceMode: String, CaseIterable {
        case perUnit, perHundredth, total

        /// What most forms offer; the hundredth only makes sense for gold.
        static let standard: [PriceMode] = [.perUnit, .total]
        static let gold: [PriceMode] = [.perHundredth, .perUnit, .total]
    }

    /// The per-unit price a field means. A total is spread over the units; with
    /// no units yet there is nothing to spread it over.
    static func perUnitPrice(_ entered: Double, units: Double, mode: PriceMode) -> Double {
        switch mode {
        case .perUnit:      return entered
        case .perHundredth: return entered * 100
        case .total:        return units > 0 ? entered / units : 0
        }
    }

    /// What goes back into a field in `mode` for a per-unit price.
    static func entered(forUnitPrice p: Double, units: Double, mode: PriceMode) -> Double {
        switch mode {
        case .perUnit:      return p
        case .perHundredth: return p / 100
        case .total:        return p * units
        }
    }

    /// The units a rupiah total is worth at `price`, for a buy or sale whose
    /// units were left empty. Fahmi, 2026-12-19: he sold part of his gold
    /// savings knowing the rupiah, not the grams, and the form had no way to
    /// work them out. Kept to 0,0001, as a Pegadaian balance is, and
    /// rounded the way that never overstates what is left: a buy down, a sale
    /// up. A total paid includes the fee and a total received is net of it,
    /// as in `lotUnitPrice`. 0 without a total or a price.
    static func units(fromTotal total: Double, fee: Double, price: Double, isSell: Bool) -> Double {
        guard total > 0, price > 0 else { return 0 }
        let gross = isSell ? total + fee : max(total - fee, 0)
        let tenThousandths = gross / price * 10_000
        let kept = isSell ? (tenThousandths - 1e-6).rounded(.up) : (tenThousandths + 1e-6).rounded(.down)
        return kept / 10_000
    }

    /// A sale of more than is held. That sale went in as 1 g against a
    /// fraction of a gram held and was saved; the holding then read 0 g, Rp 0
    /// invested and a loss of nearly a whole gram's price (2026-12-19).
    static func sellsMoreThanHeld(_ units: Double, held: Double) -> Bool {
        units > held + 1e-9
    }

    /// A plausible rupiah price for one gram of gold. Antam and Tring have
    /// traded between roughly Rp1 and 2,5 juta a gram in recent years; the
    /// band is wide on purpose, so only a figure off by a whole order of
    /// magnitude — a total, a price per 0,01 gram, a missing zero — trips it.
    static let plausibleGoldIDRPerGram: ClosedRange<Double> = 500_000...20_000_000

    /// True when `perGram` can't be a gold price. Only judged in rupiah: other
    /// currencies aren't what these apps quote in, and a wrong warning is worse
    /// than none.
    static func goldPriceLooksWrong(perGram: Double, currency: String) -> Bool {
        guard perGram > 0, currency.uppercased() == "IDR" else { return false }
        return !plausibleGoldIDRPerGram.contains(perGram)
    }

    /// The price `price` most likely meant, when it sits a whole power of ten
    /// away from `reference` — a decimal point lost or added while typing:
    /// "22306" for $223.06, "33369" for $333.69, "1.917" for 191,7. Nil when
    /// it is within 8× either way (real prices do move that far, a slip
    /// doesn't stop there), or when shifting the decimal still doesn't land
    /// within 3× of the reference — then it is some other mistake, and a
    /// suggestion would only be a guess.
    static func priceSlip(_ price: Double, reference: Double) -> Double? {
        guard price > 0, reference > 0, price.isFinite, reference.isFinite else { return nil }
        let ratio = price / reference
        guard ratio >= 8 || ratio <= 1.0 / 8 else { return nil }
        let shift = log10(ratio).rounded()
        guard shift != 0 else { return nil }
        let meant = price / pow(10, shift)
        let off = meant / reference
        return (off < 3 && off > 1.0 / 3) ? meant : nil
    }

    /// The per-gram price a figure becomes when it was really a TOTAL for
    /// `grams` — the mistake every gold holding saved before the forms caught
    /// it carries (BRImo's "Rp308.426 (0,1308 gram)" typed as a price per
    /// gram). Nil when the figure is already plausible, or when dividing it
    /// doesn't make it plausible either: then it is some other mistake, and
    /// guessing would only replace one wrong number with another.
    static func repairedGoldPrice(_ figure: Double, grams: Double, currency: String) -> Double? {
        guard grams > 0, goldPriceLooksWrong(perGram: figure, currency: currency) else { return nil }
        let perGram = figure / grams
        return goldPriceLooksWrong(perGram: perGram, currency: currency) ? nil : perGram
    }
}

// MARK: - Stock markets

/// Where a stock trades. It decides the currency the holding is kept in and
/// the ticker the price is looked up under; the market itself is not stored —
/// a holding's currency already says it (IDR → IDX, anything else → abroad).
nonisolated enum StockMarket: String, CaseIterable {
    case idx, us

    var currency: String {
        switch self {
        case .idx: return "IDR"
        case .us:  return "USD"
        }
    }

    static func of(currency: String) -> StockMarket {
        currency.uppercased() == "IDR" ? .idx : .us
    }

    /// The Yahoo Finance ticker for a symbol held in `currency`. IDX tickers
    /// need ".JK"; US tickers have no suffix ("AAPL", "BRK-B"). A symbol that
    /// already names its market ("BBCA.JK", "7203.T") is left alone. The
    /// Worker builds the same ticker (dipo-backend src/prices.js).
    static func yahooTicker(symbol: String, currency: String) -> String {
        let s = symbol.trimmingCharacters(in: .whitespaces).uppercased()
        if s.contains(".") { return s }
        return of(currency: currency) == .idx ? "\(s).JK" : s
    }
}
