public struct EncryptionKey: Hashable, Sendable {
    public let e: BigUInt
    public let n: BigUInt

    public init(e: BigUInt, n: BigUInt) {
        self.e = e
        self.n = n
    }

    public func encrypt(_ message: BigUInt) -> BigUInt {
        message.power(e, modulus: n)
    }
}

public struct DecryptionKey: Hashable, Sendable {
    public let d: BigUInt
    public let n: BigUInt

    public init(d: BigUInt, n: BigUInt) {
        self.d = d
        self.n = n
    }

    public func decrypt(_ cipher: BigUInt) -> BigUInt {
        cipher.power(d, modulus: n)
    }
}

/// A key pair of the Shamir-Rivest-Adleman (SRA) cipher.
///
/// The cipher is commutative: layers of encryption that several players put on a card with keys for
/// the same ``PublicKey`` can be taken off in any order.
///
/// Unlike in RSA, both exponents are secret.
public struct ShamirRivestAdleman: Hashable, Sendable {
    public let publicKey: PublicKey
    public let encryptionKey: EncryptionKey
    public let decryptionKey: DecryptionKey

    /// Makes the key pair that has the encryption exponent `e`.
    public init(publicKey: PublicKey, e: BigUInt) throws {
        guard let d = e.inverse(publicKey.phi) else { throw MentalPokerError.invalidExponent }
        self.publicKey = publicKey
        encryptionKey = EncryptionKey(e: e, n: publicKey.n)
        decryptionKey = DecryptionKey(d: d, n: publicKey.n)
    }

    /// Generates a key pair for primes that the players already share.
    public static func generate(for publicKey: PublicKey) throws -> ShamirRivestAdleman {
        let bits = max(publicKey.p.bitWidth, publicKey.q.bitWidth, 8)
        return try ShamirRivestAdleman(publicKey: publicKey, e: publicKey.randomExponent(bits: bits))
    }

    /// Encrypts a number, which has to be smaller than `publicKey.n`.
    public func encrypt(_ message: BigUInt) -> BigUInt {
        encryptionKey.encrypt(message)
    }

    public func decrypt(_ cipher: BigUInt) -> BigUInt {
        decryptionKey.decrypt(cipher)
    }
}
