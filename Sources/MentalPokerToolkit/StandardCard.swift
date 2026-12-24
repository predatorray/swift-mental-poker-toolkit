/// A card of the standard deck of 52.
public struct StandardCard: Hashable, Codable, Sendable {
    public enum Suit: Int, CaseIterable, Codable, Sendable {
        case heart = 1, diamond, club, spade
    }

    public enum Rank: Int, CaseIterable, Codable, Sendable {
        case ace = 1, two, three, four, five, six, seven, eight, nine, ten, jack, queen, king
    }

    public var suit: Suit
    public var rank: Rank

    public init(suit: Suit, rank: Rank) {
        self.suit = suit
        self.rank = rank
    }

    /// The card with a ``code``, or `nil` if the code is not between 1 and 52.
    public init?(code: Int) {
        guard (1...52).contains(code) else { return nil }
        let (suit, rank) = (code - 1).quotientAndRemainder(dividingBy: 13)
        self.init(suit: Suit(rawValue: suit + 1)!, rank: Rank(rawValue: rank + 1)!)
    }

    /// A number between 1 and 52.
    public var code: Int { (suit.rawValue - 1) * 13 + rank.rawValue }

    /// All 52 cards, in the order of their codes.
    public static let deck: [StandardCard] = Suit.allCases.flatMap { suit in
        Rank.allCases.map { StandardCard(suit: suit, rank: $0) }
    }
}
