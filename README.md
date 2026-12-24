# swift-mental-poker-toolkit

Fair card games between players who do not trust each other, without a server. For iOS 17, Mac
Catalyst 17 and macOS 14.

The package has two libraries:

* **MentalPokerToolkit** shuffles and deals cards with commutative encryption, so that nobody knows
  the order of the deck and nobody can look at the cards of others
  ([mental poker](https://en.wikipedia.org/wiki/Mental_poker)). It is the Swift version of
  [mental-poker-toolkit](https://github.com/predatorray/mental-poker-toolkit).
* **MentalPokerNetwork** lets the devices of a match agree on one order of all moves. It connects them
  with Game Center, and elects one of them to put the messages in order. If that device leaves,
  another one takes over. This is the [Raft](https://raft.github.io) algorithm, as in
  [dandelion-mesh](https://github.com/predatorray/dandelion-mesh).

You can use either one without the other.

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

## Playing over Game Center

```swift
import MentalPokerNetwork

enum Move: Codable, Sendable {
    case discard(tile: Int)
    case key(position: Int, exponent: String)
}

// As soon as GameKit gives you the match
let transport = GameKitTransport(match: match)
let mesh = Mesh<Move>(transport: transport, playerCount: transport.playerCount)
await mesh.start()

for await event in mesh.events {
    switch event {
    case .ready(let players): game.seat(players)  // the same order on every device
    case .message(let message): game.apply(message.content, by: message.sender)
    default: break
    }
}
```

Elsewhere, for example when the player taps a tile:

```swift
try await mesh.send(.discard(tile: 12))                             // to everybody
try await mesh.send(.key(position: 3, exponent: "2f…"), to: player) // encrypted, for one player
```

Every device gets the same messages in the same order, each exactly once, including its own. So change
the state of the game only when a message arrives, and all devices have the same state.

Players have a `PeerID`, which is the same on every device. The `gamePlayerID` of GameKit is not: it
can differ from device to device. To get the Game Center player for a name or a picture:

```swift
if let name = await mesh.transportName(of: peer), let player = transport.player(named: name) { … }
```

### When players leave

`MeshConfiguration.quorum` decides what happens:

* `.allPlayers` (default): the match goes on while more than half of all players are connected, and
  waits otherwise. Two devices never disagree.
* `.remainingPlayers`: the match goes on without whoever loses the connection, down to the last player.
  Those who left cannot come back. If the network breaks so that the devices do not agree on who has
  left, groups of players can go on separately.

GameKit reconnects lost players only in matches of two.

### What it protects against

Messages are signed, so nobody can write or change them in the name of someone else, not even the
leader. Private messages are encrypted for their recipient. The keys are made for one match.

Raft expects the devices to run the real app, though. With a modified one, a player can stop the match,
and as the leader hold back messages or show different players a different order. Games can notice the
last by comparing a hash of their state now and then.

## Other networks

`Mesh` works with everything that implements the `Transport` protocol. `InMemoryTransport` connects
players inside one process, for tests, previews and games against bots:

```swift
let transports = InMemoryTransport.connected(count: 4)
```

## Development

```sh
swift test
```

This also works on Linux, except for `GameKitTransport`.
