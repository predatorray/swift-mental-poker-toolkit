/// A deck whose cards are numbers: plain, or under any number of layers of encryption.
public struct EncodedDeck: Hashable, Sendable {
    public var cards: [BigUInt]

    public init(cards: [BigUInt]) {
        self.cards = cards
    }

    /// The deck with every card encrypted with the same key.
    public func encrypted(with key: ShamirRivestAdleman) -> EncodedDeck {
        EncodedDeck(cards: cards.map(key.encrypt))
    }

    /// The deck with every card encrypted with the key at the card's own position.
    public func encrypted(individuallyWith keys: [ShamirRivestAdleman]) throws -> EncodedDeck {
        guard keys.count == cards.count else {
            throw MentalPokerError.keyCountMismatch(cards: cards.count, keys: keys.count)
        }
        return EncodedDeck(cards: zip(cards, keys).map { $1.encrypt($0) })
    }

    /// The deck with one layer of encryption taken off every card.
    public func decrypted(with key: ShamirRivestAdleman) -> EncodedDeck {
        EncodedDeck(cards: cards.map(key.decrypt))
    }

    /// Shuffles the deck. Every order is equally likely, and the randomness is cryptographically secure.
    public mutating func shuffle() {
        cards.shuffle()
    }
}
