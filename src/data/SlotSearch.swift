import Foundation

/// Finds the menu bar slot just left of Duck's line by trying one and looking where it lands.
///
/// macOS orders icons by a number it keeps to itself. Once an icon has been dragged, the
/// number Duck asked for no longer says where it stands, and there is no way to read the
/// real one. So: ask for a slot, see which side of the gap it fell on, halve the range.
public struct SlotSearch {
    public enum Landing { case rightOfLine, beyondIcons }

    public private(set) var low: Double
    public private(set) var high: Double
    public private(set) var slot: Double
    public private(set) var tries = 1

    /// A dozen halvings of the whole range come down to a tenth of a slot.
    public static let maxTries = 14

    public init(low: Double = 0, high: Double = 400, firstGuess: Double) {
        self.low = low
        self.high = high
        slot = min(max(firstGuess, low), high)
    }

    /// Takes in where the last try landed. False when there is nothing left worth trying.
    public mutating func next(after landing: Landing) -> Bool {
        switch landing {
        case .rightOfLine: low = max(low, slot)
        case .beyondIcons: high = min(high, slot)
        }
        guard tries < Self.maxTries, high - low > 0.01 else { return false }
        slot = (low + high) / 2
        tries += 1
        return true
    }
}
