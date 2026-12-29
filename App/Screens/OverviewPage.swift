import MapKit
import SwiftUI
import VelovCore

struct OverviewPage: View {
    let data: Dashboard
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var camera = StationMapView.lyon

    private var trips: [Trip]? { data.trips.map(countedTrips) }
    private var minutes: Int { Int((trips?.reduce(0) { $0 + ($1.duration ?? 0) } ?? 0).rounded()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            section("Stations", padding: 0) { mapCard }
            summary.padding(.top, Space.actions - Concentric.gap)
            section("Derniers trajets", padding: Space.section, link: .trips) {
                if let trips = data.trips { TripsList(trips: Array(trips.prefix(4))) } else { StateView("Vos trajets sont indisponibles pour le moment.", pending: model.refreshing) { Task { await model.manualRefresh() } } }
            }
        }
    }

    private var summary: some View {
        let subscription = data.subscription.subscription
        let missing = data.subscription == .unavailable
        return VStack(spacing: Space.cards) {
            HStack(spacing: Space.cards) {
                SummaryCard(tag: (.starFour, "Points"), detail: data.rewards.total.map { "\(formatNumber($0)) gagnés" } ?? Messages.missing, action: { model.page = .points }) {
                    Text(data.rewards.balance.map { formatNumber($0).glyphic } ?? "—").typo(.title(.figure))
                }
                SummaryCard(tag: (.personSimpleBike, "Trajets"), detail: trips == nil ? Messages.missing : formatMinutes(Double(minutes)), action: { model.page = .trips }) {
                    Text(trips.map { formatNumber($0.count).glyphic } ?? "—").typo(.title(.figure))
                }
            }
            SummaryCard(tag: (.ticket, "Abonnement"),
                        detail: missing ? Messages.missing : subscription == nil ? "Voir les formules"
                            : subscription?.validUntil.map { "Jusqu’au \(formatDate($0, .dayMonthYear))" } ?? "Voir mon abonnement",
                        minHeight: 150, reservesTwoLines: false, action: {
                            if missing || subscription != nil { model.page = .account } else if let url = URL(string: "https://velov.grandlyon.com/") { openURL(url) }
                        }) {
                Text(missing ? "—" : shortPlan(subscription?.title)).typo(.title(.card)).lineLimit(2)
            }
            .accessibilityHint(missing || subscription != nil ? "" : "Ouvre le site Vélo’v")
        }
    }

    private func section<Content: View>(_ title: String, padding: CGFloat, link: Page = .stations, @ViewBuilder content: @escaping () -> Content) -> some View {
        OverviewSection(title: title, padding: padding, link: { model.page = link }, content: content)
    }

    private var mapCard: some View {
        ZStack {
            StationMapView(stations: model.stations.value?.stations ?? [], camera: $camera, interactive: false, attributionInset: Space.cardCompact)
            if case .failed(let failure) = model.stations {
                VStack {
                    ErrorNotice(failure: failure, pending: model.stationsPending) { Task { await model.loadStations() } }
                        .card(.ringed, compact: true)
                        .padding(Space.cardCompact)
                    Spacer()
                }
            } else {
                Button { model.page = .stations } label: {
                    Color.clear.contentShape(MapTapArea())
                }
                .buttonStyle(.press)
                .accessibilityLabel("Explorer les stations")
            }
        }
        .frame(height: overviewMapHeight)
        .clipShape(RoundedRectangle(cornerRadius: Palette.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Palette.radius, style: .continuous).strokeBorder(Palette.inkLine, lineWidth: 1))
        .padding(.bottom, Concentric.gap)
        .id("stations-map")
    }
}

private let overviewMapHeight: CGFloat = 310

private struct MapTapArea: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        path.addRect(CGRect(x: rect.minX, y: rect.maxY - 40, width: rect.width / 2, height: 40))
        return path.normalized(eoFill: true)
    }
}

struct OverviewSection<Content: View>: View {
    let title: String
    let padding: CGFloat
    var ghost = false
    let link: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeading(title: title) { TextLink(title: "Tout voir", action: link).ghost(ghost) }
            content()
        }
        .padding(.top, padding)
    }
}

struct OverviewSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            OverviewSection(title: "Stations", padding: 0, ghost: true, link: {}) {
                Skeleton(height: overviewMapHeight).padding(.bottom, Concentric.gap)
            }
            VStack(spacing: Space.cards) {
                HStack(spacing: Space.cards) {
                    SummaryCard(tag: (.starFour, "Points"), detail: "1 380 gagnés", action: {}) { Text(verbatim: "0").typo(.title(.figure)) }.skeleton()
                    SummaryCard(tag: (.personSimpleBike, "Trajets"), detail: "12 h 40 min", action: {}) { Text(verbatim: "0").typo(.title(.figure)) }.skeleton()
                }
                SummaryCard(tag: (.ticket, "Abonnement"), detail: "Jusqu’au 1 mars 2027", minHeight: 150, reservesTwoLines: false, action: {}) { Text(verbatim: "Plus 1 an").typo(.title(.card)).lineLimit(2) }.skeleton()
            }
            .padding(.top, Space.actions - Concentric.gap)
            OverviewSection(title: "Derniers trajets", padding: Space.section, ghost: true, link: {}) { GhostTrips(rows: 4) }
        }
        .accessibilityLabel("Chargement du compte")
    }
}
