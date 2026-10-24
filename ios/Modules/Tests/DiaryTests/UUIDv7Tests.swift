import Foundation
import Testing
import Diary

struct UUIDv7Tests {
    @Test func carriesTheVersionAndVariant() {
        let id = UUID.v7()
        #expect(id.uuid.6 >> 4 == 7)
        #expect(id.uuid.8 >> 6 == 0b10)
    }

    @Test func startsWithTheMomentItWasMade() {
        let moment = Date(timeIntervalSince1970: 1_780_000_000.123)
        let id = UUID.v7(at: moment)
        let milliseconds = (0 ..< 6).reduce(UInt64(0)) { total, index in
            let byte = withUnsafeBytes(of: id.uuid) { UInt64($0[index]) }
            return total << 8 | byte
        }
        #expect(milliseconds == 1_780_000_000_123)
    }

    @Test func laterIdsSortAfterEarlierOnes() {
        let earlier = UUID.v7(at: Date(timeIntervalSince1970: 1_780_000_000))
        let later = UUID.v7(at: Date(timeIntervalSince1970: 1_780_000_000.001))
        #expect(earlier.uuidString < later.uuidString)
    }

    @Test func idsMadeTogetherDiffer() {
        let ids = Set((0 ..< 1000).map { _ in UUID.v7() })
        #expect(ids.count == 1000)
    }

    @Test func datesBeforeTheEpochDontBreakIt() {
        #expect(UUID.v7(at: Date(timeIntervalSince1970: -1)).uuid.6 >> 4 == 7)
    }
}
