# swift-mental-poker-toolkit

Shuffles and deals cards between players who do not trust each other, without a dealer or a server
([mental poker](https://en.wikipedia.org/wiki/Mental_poker)). Nobody knows the order of the deck, and
nobody can look at the cards of others. For iOS 17, Mac Catalyst 17 and macOS 14.

This is the Swift version of [mental-poker-toolkit](https://github.com/predatorray/mental-poker-toolkit).
It only does the cryptography. How the players exchange their messages is up to you;
[swift-dandelion-mesh](https://github.com/predatorray/swift-dandelion-mesh) can do that over Game
Center.

## Installation

In Xcode, choose **File → Add Package Dependencies…** and enter
`https://github.com/predatorray/swift-mental-poker-toolkit`. In a package, add it to `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/predatorray/swift-mental-poker-toolkit.git", .upToNextMinor(from: "0.1.0")),
],
```

## Dealing cards

```swift
import MentalPokerToolkit

// One player generates the primes and sends them to the others
let publicKey = PublicKey.generate(bits: 256)

// Every player makes keys for one deal
let alice = try MentalPokerPlayer.generate(cardCount: 52, publicKey: publicKey)
let bob = try MentalPokerPlayer.generate(cardCount: 52, publicKey: publicKey)

// Cards are numbers from 2, because encryption leaves 0 and 1 as they are
var deck = EncodedDeck(cards: StandardCard.deck.map { BigUInt($0.code + 1) })

// Each player encrypts and shuffles the deck, then each locks every card with a key of its own
deck = alice.encryptAndShuffle(deck)
deck = bob.encryptAndShuffle(deck)
deck = try alice.decryptAndEncryptIndividually(deck)
deck = try bob.decryptAndEncryptIndividually(deck)

// Bob draws the first card: Alice sends him her key for it, and nobody else sees the card
let half = alice.individualKey(at: 0).decrypt(deck.cards[0])
let card = StandardCard(code: Int(bob.individualKey(at: 0).decrypt(half)) - 1)
```

Only ever send the `decryptionKey` of an individual key, and only for a card that the other player may
see.

### How big the primes should be

Whoever can compute discrete logarithms modulo the primes can read the cards. 64 bits, the default of
some games, is within reach of a normal computer. Use 256 bits or more. These are the times of
`decryptAndEncryptIndividually`, the slowest step, for a deck of 136 cards on one core of a cloud
server:

| Bits | Time |
| --- | --- |
| 64 | 0.02 s |
| 128 | 0.08 s |
| 256 | 0.4 s |
| 512 | 2.6 s |

Every player does it once per deal, one after the other. A debug build is much slower. Keep this work
off the main actor.

The cipher also does not hide whether a number is a square modulo the primes. If that matters, use
only squares as the numbers of the cards.

### What it does not check

A player with a modified app can swap or duplicate cards while shuffling, because the players do not
prove that they shuffled honestly. To notice that, let everybody publish all keys when the deal is over,
and check that the deck had every card once.

## Development

```sh
swift test
```

This also works on Linux.
