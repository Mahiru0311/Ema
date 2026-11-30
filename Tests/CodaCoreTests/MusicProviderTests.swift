import Foundation
import Testing
@testable import CodaCore

@Suite("Music provider isolation")
struct MusicProviderTests {
    @Test func accountSwitchInvalidatesInFlightResponsesEvenWhenReturningToSameProvider() throws {
        let name = "MusicProviderTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let context = MusicProviderContext(provider: .kugou, defaults: defaults)
        let initial = context.ticket
        context.activate(.qishui)
        #expect(throws: CancellationError.self) { try context.check(initial) }
        let qishui = context.ticket
        context.activate(.kugou)
        #expect(throws: CancellationError.self) { try context.check(qishui) }
        #expect(throws: CancellationError.self) { try context.check(initial) }
        try context.check(context.ticket)
        #expect(defaults.string(forKey: "music.provider") == "kugou")
    }

    @MainActor @Test func platformIdentifiersSeparateServicesAndEntityKinds() {
        let qishui = PlatformMusicAPI.identifier(provider: .qishui, kind: "song", value: "123")
        let kugou = PlatformMusicAPI.identifier(provider: .kugou, kind: "song", value: "123")
        let playlist = PlatformMusicAPI.identifier(provider: .qishui, kind: "playlist", value: "123")
        #expect(qishui < 0 && kugou < 0 && playlist < 0)
        #expect(Set([qishui, kugou, playlist, 123]).count == 4)
        #expect(qishui == PlatformMusicAPI.identifier(provider: .qishui, kind: "song", value: "123"))
    }

    @Test func capabilitiesPreventUnsupportedMutations() {
        #expect(MusicProvider.qishui.supportsFavoriteChanges)
        #expect(MusicProvider.kugou.supportsFavoriteChanges)
        #expect(!MusicProvider.qishui.supportsDownloads)
        #expect(MusicProvider.kugou.supportsDownloads)
    }
}

private final class PlatformSearchFixture: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        #expect(request.url?.host == "gateway.kugou.com")
        #expect(request.value(forHTTPHeaderField: "x-router") == "complexsearch.kugou.com")
        #expect(request.url?.path == "/v2/search/song")
        let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(query.contains { $0.name == "signature" && $0.value?.count == 32 })
        let body = #"{"status":1,"data":{"lists":[{"Hash":"00112233445566778899AABBCCDDEEFF","SongName":"Kugou fixture","SingerName":"Singer","AlbumName":"Album","Duration":200,"AlbumAudioID":1234,"AlbumID":5678}]}}"#
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

extension MusicProviderTests {
    @Test func kugouSearchUsesSignedGatewayAndKeepsPlaybackHandles() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlatformSearchFixture.self]
        let songs = try await KugouMusicAPI(configuration: configuration).searchSongs(keyword: "Fixture", limit: 1)
        let song = try #require(songs.first)
        #expect(song.source == .kugou)
        #expect(song.kugouHash?.lowercased() == "00112233445566778899aabbccddeeff")
        #expect(song.kugouAlbumAudioId == "1234")
    }
}
