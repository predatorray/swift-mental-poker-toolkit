// Big integers appear all over this module's API, so importing the module is enough to use them.
@_exported import BigInt

public enum MentalPokerError: Error, Equatable {
    /// `p` and `q` are not two different primes.
    case invalidPrimes
    /// The exponent has no inverse, so what it encrypts could not be decrypted.
    case invalidExponent
    /// No usable exponent of the requested size exists for these primes.
    case noExponentFound
    /// The number of keys is not the number of cards.
    case keyCountMismatch(cards: Int, keys: Int)
}

/// The two primes that all players of a game share.
///
/// Keys commute only if they were made for the same primes.
public struct PublicKey: Hashable, Sendable {
    public let p: BigUInt
    public let q: BigUInt
    /// `p * q`
    public let n: BigUInt
    /// `(p - 1) * (q - 1)`
    public let phi: BigUInt

    /// Checks that both numbers are prime, because they usually come from another player.
    public init(p: BigUInt, q: BigUInt) throws {
        guard p != q, p.isPrime(rounds: 16), q.isPrime(rounds: 16) else { throw MentalPokerError.invalidPrimes }
        self.init(uncheckedP: p, q: q)
    }

    private init(uncheckedP p: BigUInt, q: BigUInt) {
        self.p = p
        self.q = q
        n = p * q
        phi = (p - 1) * (q - 1)
    }

    /// Generates two random primes of `bits` bits each.
    public static func generate(bits: Int) -> PublicKey {
        precondition(bits >= 8, "primes need at least 8 bits")
        let p = randomPrime(bits: bits)
        var q = p
        while q == p { q = randomPrime(bits: bits) }
        return PublicKey(uncheckedP: p, q: q)
    }

    /// A random odd number of `bits` bits that is coprime to `phi`.
    ///
    /// It does not have to be prime, so making many keys for the same primes is fast.
    func randomExponent(bits: Int) throws -> BigUInt {
        // The primes may have been chosen by another player so that no exponent fits: do not try forever
        for _ in 0..<10_000 {
            let candidate = BigUInt.randomInteger(withExactWidth: max(bits, 2)) | 1
            // An exponent congruent to 1 would leave every card as it is
            if candidate % phi != 1, candidate.greatestCommonDivisor(with: phi) == 1 { return candidate }
        }
        throw MentalPokerError.noExponentFound
    }

    private static func randomPrime(bits: Int) -> BigUInt {
        while true {
            let candidate = BigUInt.randomInteger(withExactWidth: bits) | 1
            if candidate.isPrime(rounds: 16) { return candidate }
        }
    }
}

extension PublicKey: Codable {
    private enum CodingKeys: CodingKey { case p, q }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func prime(_ key: CodingKeys) throws -> BigUInt {
            guard let value = BigUInt(try container.decode(String.self, forKey: key), radix: 16) else {
                throw MentalPokerError.invalidPrimes
            }
            return value
        }
        try self.init(p: prime(.p), q: prime(.q))
    }

    /// Writes the primes as hexadecimal strings.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(String(p, radix: 16), forKey: .p)
        try container.encode(String(q, radix: 16), forKey: .q)
    }
}
