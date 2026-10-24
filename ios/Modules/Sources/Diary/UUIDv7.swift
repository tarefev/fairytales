import Foundation

extension UUID {
    /// A time-ordered identifier (UUID version 7): the first 48 bits are the moment it was made,
    /// so rows sort by age, indexes stay tidy, and two devices never collide.
    /// Synchronisation needs this, so every record gets one.
    public static func v7(at date: Date = Date()) -> UUID {
        var bytes = [UInt8](repeating: 0, count: 16)
        let milliseconds = UInt64(max(0, (date.timeIntervalSince1970 * 1000).rounded(.down)))
        for index in 0 ..< 6 {
            bytes[index] = UInt8(truncatingIfNeeded: milliseconds >> (8 * (5 - index)))
        }
        for index in 6 ..< 16 {
            bytes[index] = UInt8.random(in: .min ... .max)
        }
        bytes[6] = bytes[6] & 0x0F | 0x70 // version 7
        bytes[8] = bytes[8] & 0x3F | 0x80 // variant
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }
}
