import MapKit
import SwiftUI
import VelovCore

enum StationSheet: Identifiable {
    case bikes, favorite(Bool)

    var id: String { if case .bikes = self { "bikes" } else { "favorite" } }
}

struct StationCard: View {
    let station: Station
    let favorite: Bool
    let distance: Double?
    @Binding var sheet: StationSheet?
    let stillOpen: () -> Bool
    let close: () -> Void
    @Environment(\.floatingRadius) private var radius
    @Environment(AppModel.self) private var model

    private static let pill = Layout.control

    var body: some View {
        let padding = max(radius - Self.pill / 2, Space.cardCompact)
        let shown = favoriteSending ? favoriteNext : favorite
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text(station.name).typo(.title(.small)).foregroundStyle(Palette.ink).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, Space.label)
                    .alignmentGuide(VerticalAlignment.center) { ($0.height - Space.label) / 2 - ($0[.lastTextBaseline] - $0[.firstTextBaseline]) / 2 }
                if model.isGuest || model.dashboard != nil {
                    IconButton(icon: .star, weight: shown ? .fill : .light, color: shown ? Palette.red : Palette.inkSoft,
                               label: shown ? "Retirer des favoris" : "Ajouter aux favoris", action: toggleFavorite)
                        .accessibilityAddTraits(shown ? .isSelected : [])
                        .padding(.leading, Layout.bleed + Space.pair)
                }
                Spacer(minLength: Space.label)
                if !station.open { Text("Fermée").typo(.caps(.label)).foregroundStyle(Palette.inkSoft).fixedSize() }
                IconButton(icon: .x, label: "Fermer", action: close).bleed(.trailing)
            }
            HStack(spacing: Space.titleToContent) {
                StationNumbers(station: station, compact: true)
                if let distance { Text(formatDistance(distance)).typo(.body(.small)).foregroundStyle(Palette.inkSoft).lineLimit(1).fixedSize() }
                Spacer(minLength: 0)
            }
            PairedActions {
                PillButton(variant: .primary, fullWidth: true, action: { sheet = .bikes }) { Text("Voir les vélos") }
                PillButton("Itinéraire", variant: .secondary, fullWidth: true, action: directions)
                    .accessibilityHint("Ouvre Plans")
            }
            .padding(.top, Space.cards)
        }
        .padding(.horizontal, padding).padding(.top, max(padding + Layout.bleed, Space.pair)).padding(.bottom, padding)
        .floatingGlass(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .bikes: BikesSheet(station: station)
            case .favorite(let asked): favoriteDialog(favoriteHeld.flatMap { Intent.wanted($0.meta) } ?? asked)
            }
        }
        .task(id: station.id) {
            if model.snapshot?.opensBikes == true {
                try? await Task.sleep(nanoseconds: 500_000_000)
                sheet = .bikes
            }
        }
    }

    private var favoriteKey: String { OperationKey.favorite(station.number) }
    private var favoriteHeld: Operations.Entry? { model.operations.get(favoriteKey) }
    private var favoriteNext: Bool { favoriteHeld.flatMap { Intent.wanted($0.meta) } ?? !favorite }
    private var favoriteSending: Bool { favoriteHeld?.status == .sending }

    private func favoriteDialog(_ wanted: Bool) -> some View {
        WriteDialog(title: wanted ? "Ajouter cette station à vos favoris\u{a0}?" : "Retirer cette station de vos favoris\u{a0}?", key: favoriteKey, intent: Intent.wanted(wanted), run: {
            await sendFavorite(wanted)
        }, check: { intent in
            favoriteCheck(try await model.service.dashboard(), station: station.number, wanted: Intent.wanted(intent) ?? wanted)
        }, done: { intent in
            saved(Intent.wanted(intent) ?? wanted)
        })
    }

    private func sendFavorite(_ on: Bool) async -> Outcome {
        await attempt { try await model.service.setFavorite(station: station.number, on: on) }
    }

    private func saved(_ on: Bool) {
        model.setFavorite(station.number, on)
        model.confirmToast(favoriteSaved(station.name, on: on))
    }

    private func toggleFavorite() {
        guard !favoriteSending else { return }
        let next = favoriteNext
        guard !model.isGuest else {
            Haptics.selection()
            return model.setGuestFavorite(station.number, next)
        }
        guard favoriteHeld == nil else { return sheet = .favorite(next) }
        Haptics.selection()
        Task {
            switch await model.runOnce(favoriteKey, meta: Intent.wanted(next), { await sendFavorite(next) }) {
            case .superseded: break
            case .unsaved: model.showToast(Messages.unsaved)
            case .busy: if favoriteHeld == nil { model.showToast(Messages.busy) }
            case .finished(let outcome):
                Haptics.result(outcome)
                if outcome.ok {
                    saved(next)
                } else if outcome.isUncertain {
                    if stillOpen(), !model.sheetOpen { sheet = .favorite(next) } else { model.showToast(favoriteUnsure(station.name, on: next)) }
                } else {
                    model.showToast(outcome.message ?? "Votre favori n’a pas pu être enregistré. Réessayez.")
                }
            }
        }
    }

    private func directions() {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: station.lat, longitude: station.lon)))
        item.name = station.name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
    }
}
