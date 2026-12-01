import Foundation
import Testing
@testable import CodaCore

@Suite("Shared music interface contract")
@MainActor
struct MusicServiceCatalogTests {
    @Test func everyOperationHasAnExplicitMapping() {
        #expect(Set(MusicServiceCatalog.mappings.keys) == Set(MusicServiceFeature.allCases))
    }

    @Test func qishuiDoesNotAdvertiseUnavailableFeatures() {
        #expect(MusicProvider.qishui.supports(.recommendedPlaylists))
        #expect(MusicProvider.qishui.supports(.toplists))
        #expect(MusicProvider.qishui.supports(.playlistChanges))
        for feature: MusicServiceFeature in [.dailySongs, .personalizedSuggestions, .personalFM, .cloud,
                                             .radarPlaylists, .regionalSongs, .highQualityPlaylists,
                                             .intelligenceList, .profileStatistics, .cloudChanges, .downloads, .accountSync] {
            #expect(!MusicProvider.qishui.supports(feature))
        }
        #expect(MusicProvider.qishui.dailySongsTitle == "每日推荐")
        #expect(MusicProvider.qishui.exploreCategories == ["全部", "推荐歌单"])
        #expect(MusicProvider.kugou.exploreCategories == ["推荐", "最热", "最新", "热藏", "飙升", "排行榜"])
    }

    @Test func externalHomeShelvesDoNotRequestUnavailableRegionalAPIs() async throws {
        var requestedSlots: [HomeDiscoverySlot] = []
        let track = try PlatformMusicAPI.decode(Track.self, ["id": -123, "name": "External fixture"])
        let model = HomeDiscoveryModel(fetchHome: { _ in [.playlists: .playlists([])] },
                                       fetchPlaylists: { _ in Issue.record("Existing playlist shelf should be reused"); return [] },
                                       fetchSlot: { slot in requestedSlots.append(slot); return .songs([track]) },
                                       availableSlots: { [.playlists, .trending] },
                                       snapshotStore: HomeDiscoverySnapshotStore(directory: nil))
        await model.load(loggedIn: false, force: true)
        #expect(requestedSlots == [.trending])
        #expect(model.failedSlots.isEmpty)
        #expect(model.contents[.regional] == nil)
        guard case .songs(let tracks) = model.contents[.trending] else {
            Issue.record("External songs did not populate the existing song shelf"); return
        }
        #expect(tracks.map(\.id) == [-123])
    }

    @Test func kugouRetainsItsSupportedRadioAndWritableFavorites() {
        #expect(MusicProvider.kugou.supports(.personalFM))
        #expect(MusicProvider.kugou.supports(.likedSongs))
        #expect(MusicProvider.kugou.supports(.favoriteChanges))
        #expect(MusicProvider.kugou.homeDiscoverySlots == [.playlists, .trending, .forYou, .newSongs, .hiddenGems])
    }
}
