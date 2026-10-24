/// The nearest kitchen-friendly fraction, in eighths or thirds: 1.37 becomes 1 ⅜.
struct KitchenFraction: Equatable {
    var whole: Int
    /// Reduced: 4/8 is stored as 1/2; a whole number has 0/1.
    var numerator: Int
    var denominator: Int

    /// `nil` when the value can't be shown this way: negative, not finite,
    /// or positive but smaller than half of the smallest fraction.
    init?(_ value: Double) {
        guard value.isFinite, value >= 0 else { return nil }
        var whole = Int(value.rounded(.down))
        let remainder = value - Double(whole)

        var best = (numerator: 0, denominator: 1, error: remainder)
        for denominator in [8, 3] {
            let numerator = Int((remainder * Double(denominator)).rounded())
            let error = abs(remainder - Double(numerator) / Double(denominator))
            if error < best.error {
                best = (numerator, denominator, error)
            }
        }

        var numerator = best.numerator
        var denominator = best.denominator
        if numerator == denominator {
            whole += 1
            numerator = 0
        }
        if numerator == 0 {
            denominator = 1
        }
        guard whole > 0 || numerator > 0 || value == 0 else { return nil }

        let divisor = greatestCommonDivisor(numerator, denominator)
        self.whole = whole
        self.numerator = numerator / divisor
        self.denominator = denominator / divisor
    }

    var value: Double {
        Double(whole) + Double(numerator) / Double(denominator)
    }

    /// "½", "⅜", "⅔"; `nil` for whole numbers.
    var glyph: String? {
        switch (numerator, denominator) {
        case (1, 2): "½"
        case (1, 3): "⅓"
        case (2, 3): "⅔"
        case (1, 4): "¼"
        case (3, 4): "¾"
        case (1, 8): "⅛"
        case (3, 8): "⅜"
        case (5, 8): "⅝"
        case (7, 8): "⅞"
        default: nil
        }
    }
}

private func greatestCommonDivisor(_ a: Int, _ b: Int) -> Int {
    b == 0 ? a : greatestCommonDivisor(b, a % b)
}
