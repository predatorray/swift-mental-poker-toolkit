import BigInt
import Foundation
import Testing
@testable import MentalPokerToolkit

@Suite struct ShamirRivestAdlemanTests {
    /// Made with the TypeScript library, mental-poker-toolkit 1.0.2.
    struct Vector: Sendable {
        let p, q, e, d, message, cipher: String
    }

    static let vectors = [
        Vector(
            p: "bcb9",
            q: "9215",
            e: "8dbf",
            d: "2365d93f",
            message: "1234",
            cipher: "4fef2e1a"
        ),
        Vector(
            p: "9258869ff8c391cb",
            q: "ed32fbdbf7cfc267",
            e: "e790dbf31b248f5d",
            d: "6b842c903a582e65bdfb746c5eefbc95",
            message: "1234",
            cipher: "12cbb1fd295130a939926ab487fccde"
        ),
        Vector(
            p: "9b160cd9bdccc83c2eb7c56f4c42ee2ebfa24052190039fa9d96afedc642f1e3",
            q: "d094bb47ccfadd976387601b626c0590866a5c98c8e71a8faa91b0f32179561b",
            e: "fdbab14829eb5e009941be27f2789c205b9d09cf32c7fee39e4fb6a5db5bc27d",
            d: "3705dd5eb193319389c24d14651c66c502823f86132c9724d2a33c2eb61d2c96766b09404b8cd5c22ff2a18de570f35ffe5709d934377f5a58e94b365446a715",
            message: "1234",
            cipher: "337f22b8af603ed3d96391315732a222c023c9fa0407ffffdd1f8aa7f986fe6dabcea25c068a9952e1870917ce95048074de4f8741ffb879d3742d9adf9a50ca"
        ),
    ]

    private func hex(_ string: String) -> BigUInt { BigUInt(string, radix: 16)! }

    @Test(arguments: vectors) func agreesWithTheTypeScriptLibrary(vector: Vector) throws {
        let key = try ShamirRivestAdleman(
            publicKey: PublicKey(p: hex(vector.p), q: hex(vector.q)), e: hex(vector.e))
        #expect(key.decryptionKey.d == hex(vector.d))
        #expect(key.encrypt(hex(vector.message)) == hex(vector.cipher))
        #expect(key.decrypt(hex(vector.cipher)) == hex(vector.message))
    }

    @Test(arguments: [8, 16, 64, 256]) func layersComeOffInAnyOrder(bits: Int) throws {
        let publicKey = PublicKey.generate(bits: bits)
        #expect(publicKey.p.bitWidth == bits && publicKey.q.bitWidth == bits)
        let alice = try ShamirRivestAdleman.generate(for: publicKey)
        let bob = try ShamirRivestAdleman.generate(for: publicKey)
        let locked = bob.encrypt(alice.encrypt(4))
        #expect(bob.decrypt(alice.decrypt(locked)) == 4)
        #expect(alice.decrypt(bob.decrypt(locked)) == 4)
    }

    @Test func exponentsAreOddCoprimeAndOfTheRequestedSize() throws {
        let publicKey = try PublicKey(p: 1_000_003, q: 1_000_033)
        for _ in 0..<50 {
            let e = try publicKey.randomExponent(bits: 16)
            #expect(e.bitWidth == 16)
            #expect(e % 2 == 1)
            #expect(e.greatestCommonDivisor(with: publicKey.phi) == 1)
        }
    }

    @Test func exponentsNeverLeaveACardAsItIs() throws {
        // phi is 72, so exponents such as 73 and 145 would
        let publicKey = try PublicKey(p: 7, q: 13)
        for _ in 0..<200 {
            #expect(try publicKey.randomExponent(bits: 8) % 72 != 1)
        }
    }

    @Test func givesUpWhenNoExponentFits() throws {
        // phi is 2, and every odd number is 1 modulo 2
        let publicKey = try PublicKey(p: 2, q: 3)
        #expect(throws: MentalPokerError.noExponentFound) { try publicKey.randomExponent(bits: 8) }
    }

    @Test(arguments: [(15, 13), (7, 9), (7, 7), (0, 7), (1, 7)] as [(BigUInt, BigUInt)])
    func rejectsWhatIsNotTwoPrimes(p: BigUInt, q: BigUInt) {
        #expect(throws: MentalPokerError.invalidPrimes) { try PublicKey(p: p, q: q) }
    }

    @Test func rejectsAnExponentWithoutAnInverse() throws {
        let publicKey = try PublicKey(p: 7, q: 13)
        #expect(throws: MentalPokerError.invalidExponent) { try ShamirRivestAdleman(publicKey: publicKey, e: 3) }
    }

    @Test func publicKeysAreCheckedWhenDecoded() throws {
        let publicKey = PublicKey.generate(bits: 128)
        let data = try JSONEncoder().encode(publicKey)
        #expect(try JSONDecoder().decode(PublicKey.self, from: data) == publicKey)
        for bad in [#"{"p":"f","q":"d"}"#, #"{"p":"xyz","q":"d"}"#] {
            #expect(throws: MentalPokerError.invalidPrimes) {
                try JSONDecoder().decode(PublicKey.self, from: Data(bad.utf8))
            }
        }
    }
}
