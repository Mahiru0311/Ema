import Foundation
import Testing
@testable import CodaCore

@Suite("Platform membership identities")
struct MusicMembershipTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func kugouUsesItsOwnUnionVipTypeAndExpiry() {
        #expect(MusicMembership.kugou(["status": 1, "data": ["vip_type": 6]], now: now) == .kugouSuper)
        #expect(MusicMembership.kugou(["status": 1, "data": ["vip_type": 11]], now: now) == .kugouDeluxe)
        #expect(MusicMembership.kugou(["status": 1, "data": ["vip_type": 6, "expire_time": 1]], now: now) == .none)
        #expect(MusicMembership.kugou(["status": 1, "data": ["vip_type": 0]], now: now) == .none)
    }

    @Test func errorsMissingFieldsAndUnrelatedMembershipsStayUnknown() {
        #expect(MusicMembership.kugou(["status": 0, "data": ["vip_type": 6]]) == .unknown)
    }

    @Test func oldSavedAccountsDecodeWithoutMembership() throws {
        let json = #"{"id":"kugou:42","provider":"kugou","userID":"42","nickname":"Fixture","credentials":{}}"#
        let item = try JSONDecoder().decode(MusicAccount.self, from: Data(json.utf8))
        #expect(item.membership == nil)
    }
}
