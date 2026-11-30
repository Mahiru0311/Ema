import Foundation
import Testing
@testable import CodaCore

@Suite("Coda product isolation")
struct CodaIdentityTests {
    @Test func releasesAndDevelopmentHaveSeparateNamespaces() {
        #expect(CodaIdentity.namespace(for: "com.ema.music") == "com.ema.music")
        #expect(CodaIdentity.namespace(for: "com.ema.music.dev") == "com.ema.music.dev")
        #expect(CodaIdentity.namespace(for: "sb.moe.kumone.dev") == "com.ema.music")
        #expect(CodaIdentity.namespace(for: nil) == "com.ema.music")
        #expect(CodaPaths.applicationSupport.lastPathComponent == CodaIdentity.namespace)
        #expect(CodaPaths.imageCache.path.contains(CodaIdentity.namespace + "/images"))
    }

    @Test func unreleasedRepositoryHasAnUnderstandableResponse() throws {
        let url = try #require(URL(string: "https://api.github.com/repos/Mahiru0311/Ema/releases/latest"))
        let response = try #require(HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil))
        #expect(throws: ReleaseChecker.UpdateError.self) {
            try ReleaseChecker.parseLatest(data: Data(), response: response)
        }
    }

    @Test func newReleaseUsesEmaAsset() throws {
        let url = try #require(URL(string: "https://api.github.com/repos/Mahiru0311/Ema/releases/latest"))
        let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
        let payload = Data(#"{"tag_name":"v0.1.1","html_url":"https://github.com/Mahiru0311/Ema/releases/tag/v0.1.1","assets":[{"name":"Ema-iOS-0.1.1.ipa","browser_download_url":"https://github.com/Mahiru0311/Ema/releases/download/v0.1.1/Ema-iOS-0.1.1.ipa"}]}"#.utf8)
        let release = try ReleaseChecker.parseLatest(data: payload, response: response)
        #expect(release.version == "0.1.1")
        #expect(release.ipaURL?.lastPathComponent == "Ema-iOS-0.1.1.ipa")
    }
    @MainActor @Test func loginTransferRejectsOtherProductBeforeCredentialAccess() throws {
        let account = MusicAccount(id: "kugou:42", provider: .kugou, userID: "42",
                                   nickname: "Fixture", credentials: ["token": "synthetic"])
        let encoder = JSONEncoder()
        let old = MusicAccountManager.LoginTransfer(format: "kumone-login", version: 1, accounts: [account])
        let text = String(decoding: try encoder.encode(old), as: UTF8.self)
        #expect(throws: (any Error).self) { try MusicAccountManager.decodeLoginTransfer(text) }
        let current = MusicAccountManager.LoginTransfer(format: "ema-login", version: 1, accounts: [account])
        let accepted = try MusicAccountManager.decodeLoginTransfer(String(decoding: try encoder.encode(current), as: UTF8.self))
        #expect(accepted.accounts.first?.id == "kugou:42")
        // The pre-rebrand format is no longer accepted either.
        let legacy = MusicAccountManager.LoginTransfer(format: "coda-login", version: 1, accounts: [account])
        #expect(throws: (any Error).self) { try MusicAccountManager.decodeLoginTransfer(String(decoding: try encoder.encode(legacy), as: UTF8.self)) }
    }
}
