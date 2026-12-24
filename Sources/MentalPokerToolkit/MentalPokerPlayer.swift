/// The secret keys of one player for one deal, and the player's two steps in it.
///
/// 1. Each player in turn does ``encryptAndShuffle(_:)`` on the deck of the player before. Nobody
///    knows the order of the cards then.
/// 2. Each player in turn does ``decryptAndEncryptIndividually(_:)``. Every card is locked with its
///    own key of each player then.
///
/// To deal a card, the other players give their ``individualKey(at:)`` for its position to the player
/// who draws it. To reveal it, everybody publishes theirs.
///
/// Make new keys for every deal. With big primes the work takes a while, so do it off the main actor.
public struct MentalPokerPlayer: Hashable, Sendable {
    private let mainKey: ShamirRivestAdleman
    private let individualKeys: [ShamirRivestAdleman]

    public init(mainKey: ShamirRivestAdleman, individualKeys: [ShamirRivestAdleman]) {
        self.mainKey = mainKey
        self.individualKeys = individualKeys
    }

    /// Generates the keys of a player for a deck of `cardCount` cards.
    ///
    /// One player calls ``PublicKey/generate(bits:)`` and sends the result to the others.
    public static func generate(cardCount: Int, publicKey: PublicKey) throws -> MentalPokerPlayer {
        try MentalPokerPlayer(
            mainKey: .generate(for: publicKey),
            individualKeys: (0..<cardCount).map { _ in try .generate(for: publicKey) }
        )
    }

    public var publicKey: PublicKey { mainKey.publicKey }

    public func encryptAndShuffle(_ deck: EncodedDeck) -> EncodedDeck {
        var result = deck.encrypted(with: mainKey)
        result.shuffle()
        return result
    }

    /// Throws if the deck does not have the number of cards that the player has keys for.
    public func decryptAndEncryptIndividually(_ deck: EncodedDeck) throws -> EncodedDeck {
        guard deck.cards.count == individualKeys.count else {
            throw MentalPokerError.keyCountMismatch(cards: deck.cards.count, keys: individualKeys.count)
        }
        return try deck.decrypted(with: mainKey).encrypted(individuallyWith: individualKeys)
    }

    /// The key that locks the card at a position of the deck.
    public func individualKey(at position: Int) -> ShamirRivestAdleman {
        individualKeys[position]
    }
}
