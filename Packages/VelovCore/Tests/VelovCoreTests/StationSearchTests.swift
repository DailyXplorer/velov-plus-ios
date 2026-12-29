import XCTest
@testable import VelovCore

final class StationSearchTests: XCTestCase {
    func station(_ number: Int, _ name: String, address: String = "", lat: Double = 45.76, lon: Double = 4.83, bikes: Int = 3, electrical: Int = 0, stands: Int = 5, open: Bool = true) -> Station {
        Station(id: "\(number)", number: number, name: name, address: address, lat: lat, lon: lon, mechanical: bikes, electrical: electrical, stands: stands, open: open)
    }

    func ranked(_ stations: [Station], filter: StationFilter = .all, favorites: Set<Int> = [], here: GeoPoint? = nil) -> [Int] {
        StationRanking(stations: stations, query: "", filter: filter, favorites: favorites, here: here).ranked().visible.map(\.number)
    }

    func testTheStationsFailureReadsLikeTheSite() {
        XCTAssertEqual(Messages.stationsUnavailable, "Les stations sont momentanément indisponibles.")
    }

    func testFavoritesComeFirstThenOpenStationsThenFrenchAlphabeticalOrder() {
        let stations = [station(1, "Zola"), station(2, "Écully"), station(3, "Ampère", open: false), station(4, "Opéra"), station(5, "Bellecour")]
        XCTAssertEqual(ranked(stations, favorites: [4]), [4, 5, 2, 1, 3])
    }

    func testAPositionOrdersByDistanceInsteadOfName() {
        let here = GeoPoint(lat: 45.76, lon: 4.83)
        let stations = [station(1, "Loin", lat: 45.80), station(2, "Proche", lat: 45.761), station(3, "Moyen", lat: 45.77)]
        XCTAssertEqual(ranked(stations, here: here), [2, 3, 1])
    }

    private var named: [Station] {
        [station(3001, "Part-Dieu / Villette", address: "12 rue de la Villette"), station(5001, "Saint-Jean", address: "Place Saint-Jean"),
         station(1002, "Hôtel de Ville", address: "Place de la Comédie"), station(4002, "Croix-Rousse", address: "Boulevard de la Croix-Rousse"),
         station(7003, "Jean Macé", address: "Avenue Jean Jaurès")]
    }

    func found(_ query: String) -> [Int] { searchStations(named, query).map(\.number) }

    func testHyphensAccentsCaseAndWordOrderNeverHideAStation() {
        XCTAssertEqual(found("part dieu"), [3001])
        XCTAssertEqual(found("Villette part"), [3001])
        XCTAssertEqual(found("hotel de ville"), [1002])
        XCTAssertEqual(found("  CROIX ROUSSE "), [4002])
    }

    func testStFindsSaintAndAWordBeingTypedAlreadyMatches() {
        XCTAssertEqual(found("st jean"), [5001])
        XCTAssertEqual(found("croi"), [4002])
        XCTAssertEqual(found("7003"), [7003])
    }

    func testALigatureOrAWordStartingWithStNeverHidesAStation() {
        let stations = [station(3002, "Sacré-Cœur"), station(7001, "Stade de Gerland"), station(5001, "St Jean"), station(5002, "Ste Foy")]
        let found = { (query: String) in searchStations(stations, query).map(\.number) }
        XCTAssertEqual(found("sacre coeur"), [3002])
        XCTAssertEqual(found("Sacré-Cœur"), [3002])
        XCTAssertEqual(found("st"), [7001, 5001, 5002])
        XCTAssertEqual(found("sta"), [7001])
        XCTAssertEqual(found("saint jean"), [5001])
        XCTAssertEqual(found("sainte foy"), [5002])
    }

    func testAWordNoStationHoldsIsDroppedOnlyWhenItIsGeneric() {
        XCTAssertEqual(found("gare part dieu"), [3001])
        XCTAssertEqual(found("gare"), [])
        XCTAssertEqual(found("bellecour part dieu"), [])
    }

    func testAnEmptyQueryKeepsTheWholeList() {
        XCTAssertEqual(found("  "), named.map(\.number))
    }

    func testStationsNamedAfterTheQueryComeBeforeThoseThatOnlyHaveItInTheirAddress() {
        let stations = [station(7004, "Garibaldi", address: "Rue Saint-Jean"), station(5001, "Saint-Jean", address: "Place Saint-Jean"), station(6001, "Vitton", address: "Rue Saint-Jean")]
        let search = { (favorites: Set<Int>) in
            StationRanking(stations: stations, query: "saint jean", filter: .all, favorites: favorites, here: nil).ranked().found.map(\.number)
        }
        XCTAssertEqual(search([]), [5001, 7004, 6001])
        XCTAssertEqual(search([6001]), [6001, 5001, 7004])
    }

    func testAPinShowsTheNumberItsFilterIsAboutAndSaysSo() {
        let shown = station(1, "Perrache", bikes: 6, electrical: 1, stands: 12)
        XCTAssertEqual([StationFilter.all, .favorites, .available, .electrical, .stands].map { PinMetric($0).count(shown) }, [7, 7, 7, 1, 12])
        XCTAssertEqual(PinMetric.bikes.label(shown), "Perrache, 7\u{a0}vélos")
        XCTAssertEqual(PinMetric.electrical.label(shown), "Perrache, 1\u{a0}vélo électrique")
        XCTAssertEqual(PinMetric.stands.label(shown), "Perrache, 12\u{a0}places libres")
        XCTAssertEqual(PinMetric.bikes.label(station(2, "Opéra", bikes: 0)), "Opéra, 0\u{a0}vélo")
    }

    func testTypingNeverRemovesStationsFromTheMap() {
        let ranking = StationRanking(stations: named, query: "part dieu", filter: .all, favorites: [], here: nil).ranked()
        XCTAssertEqual(ranking.visible.count, named.count)
        XCTAssertEqual(ranking.found.map(\.number), [3001])
    }

    func testFiltersKeepOnlyMatchingStations() {
        let stations = [station(1, "Vide", bikes: 0, stands: 0), station(2, "Électrique", bikes: 0, electrical: 2), station(3, "Mécanique")]
        XCTAssertEqual(ranked(stations, filter: .available), [2, 3])
        XCTAssertEqual(ranked(stations, filter: .electrical), [2])
        XCTAssertEqual(ranked(stations, filter: .stands), [2, 3])
        XCTAssertEqual(ranked(stations, filter: .favorites, favorites: [1]), [1])
    }

    func testAroundMeExplainsAFailedLoadBeforeAnEmptyFilter() {
        XCTAssertEqual(locateMessage(failure: Messages.stationsUnavailable, supplied: false), Messages.stationsUnavailable)
        XCTAssertEqual(locateMessage(failure: nil, supplied: false), "Aucune station ouverte ne correspond à ce filtre.")
        XCTAssertNil(locateMessage(failure: nil, supplied: true))
    }

    func testRankingALyonSizedNetwork() {
        let stations = (0..<430).map { station(20000 + $0, "Station \($0) Rue Émile Zola", lat: 45.70 + Double($0 / 21) * 0.006, lon: 4.78 + Double($0 % 21) * 0.006, open: $0 % 11 != 0) }
        let ranking = StationRanking(stations: stations, query: "", filter: .all, favorites: [20003, 20100], here: nil)
        measure { XCTAssertEqual(ranking.ranked().visible.count, 430) }
    }
}
