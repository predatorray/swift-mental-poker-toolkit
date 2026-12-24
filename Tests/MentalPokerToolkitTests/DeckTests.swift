import MentalPokerToolkit
import Testing

@Suite struct DeckTests {
    @Test func dealsAWholeDeck() throws {
        let publicKey = PublicKey.generate(bits: 64)
        let players = try (0..<4).map { _ in try MentalPokerPlayer.generate(cardCount: 52, publicKey: publicKey) }
        // 0 and 1 stay as they are under encryption, so cards start at 2
        var deck = EncodedDeck(cards: StandardCard.deck.map { BigUInt($0.code + 1) })
        for player in players { deck = player.encryptAndShuffle(deck) }
        for player in players { deck = try player.decryptAndEncryptIndividually(deck) }

        let dealt = deck.cards.enumerated().map { position, card in
            players.reduce(card) { $1.individualKey(at: position).decrypt($0) }
        }
        let cards = dealt.compactMap { StandardCard(code: Int($0) - 1) }
        #expect(cards.count == 52)
        #expect(Set(cards) == Set(StandardCard.deck))
        #expect(cards != StandardCard.deck)

        // Without the key of one of the players the card stays secret
        let withoutLast = players.dropLast().reduce(deck.cards[0]) { $1.individualKey(at: 0).decrypt($0) }
        #expect(withoutLast != dealt[0])
    }

    @Test func rejectsADeckOfTheWrongSize() throws {
        let player = try MentalPokerPlayer.generate(cardCount: 3, publicKey: .generate(bits: 16))
        #expect(throws: MentalPokerError.keyCountMismatch(cards: 2, keys: 3)) {
            try player.decryptAndEncryptIndividually(EncodedDeck(cards: [2, 3]))
        }
        #expect(throws: MentalPokerError.keyCountMismatch(cards: 1, keys: 0)) {
            try EncodedDeck(cards: [2]).encrypted(individuallyWith: [])
        }
    }

    @Test func everyOrderIsEquallyLikely() {
        var counts: [[BigUInt]: Int] = [:]
        for _ in 0..<12_000 {
            var deck = EncodedDeck(cards: [0, 1, 2, 3])
            deck.shuffle()
            counts[deck.cards, default: 0] += 1
        }
        #expect(counts.count == 24)
        #expect(counts.values.allSatisfy { (350...650).contains($0) })
    }

    @Test func cardCodes() {
        #expect(StandardCard.deck.map(\.code) == Array(1...52))
        #expect(StandardCard.deck.map(\.code).map(StandardCard.init(code:)) == StandardCard.deck)
        #expect(StandardCard(suit: .spade, rank: .queen).code == 51)
        #expect(StandardCard(code: 0) == nil)
        #expect(StandardCard(code: 53) == nil)
    }
}
