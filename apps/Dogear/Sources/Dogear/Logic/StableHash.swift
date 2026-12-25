import Foundation

/// A hash that is the same on every Mac and every launch (Swift's own `Hasher` is randomly seeded).
enum StableHash {
    static func fnv1a(_ s: String, seed: UInt64 = 0xcbf2_9ce4_8422_2325) -> UInt64 {
        var h = seed
        for b in s.utf8 {
            h ^= UInt64(b)
            h = h &* 0x0000_0100_0000_01b3
        }
        // Final mixing: FNV alone leaves similar strings with similar high bits.
        h ^= h >> 33
        h = h &* 0xff51_afd7_ed55_8ccd
        h ^= h >> 33
        return h
    }

    /// The same text always gives the same UUID, so importing one file on two Macs doesn't create two copies.
    static func uuid(_ s: String) -> UUID {
        let a = fnv1a(s)
        let b = fnv1a(s, seed: 0x9e37_79b9_7f4a_7c15)
        var bytes: [UInt8] = []
        for v in [a, b] {
            for shift in stride(from: 56, through: 0, by: -8) { bytes.append(UInt8((v >> UInt64(shift)) & 0xff)) }
        }
        bytes[6] = (bytes[6] & 0x0f) | 0x80 // version 8: custom
        bytes[8] = (bytes[8] & 0x3f) | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}
