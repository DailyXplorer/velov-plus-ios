import MapKit
import SwiftUI
import VelovCore

struct StationMapView: View {
    let stations: [Station]
    var selected: String?
    @Binding var camera: MapCameraPosition
    var interactive = true
    var showsUser = false
    var attributionInset = Concentric.inset
    var onSelect: (String) -> Void = { _ in }
    var onBackground: () -> Void = {}

    static let lyon = MapCameraPosition.region(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 45.7576, longitude: 4.832),
                                                                  span: MKCoordinateSpan(latitudeDelta: 0.022, longitudeDelta: 0.022)))

    @State private var zone: CGRect = .zero
    @State private var pins = PinStates()

    private var pinned: [Station] {
        let shown = stations.filter { $0.open || $0.id == selected }
        // Une carte figée ne montrera jamais les autres stations : inutile de fabriquer leurs épingles.
        // La région demandée tient dans la carte, qui montre donc plus large qu’elle : à Lyon, un degré de longitude est
        // un tiers plus court qu’un degré de latitude, et la carte de l’accueil est plus large que haute.
        guard !interactive, let region = camera.region else { return shown }
        let center = region.center, span = region.span
        return shown.filter { abs($0.lat - center.latitude) < span.latitudeDelta * 0.75 && abs($0.lon - center.longitude) < span.longitudeDelta * 1.25 }
    }

    var body: some View {
        // Rangée hors des épingles : une closure neuve à chaque passage les ferait toutes reconstruire.
        let _ = { pins.onSelect = onSelect }()
        MapReader { proxy in
            Map(position: $camera, interactionModes: interactive ? [.pan, .zoom] : []) {
                StationPins(stations: pinned, interactive: interactive, states: pins)
                if showsUser {
                    UserAnnotation { UserDot() }
                }
            }
            .onGeometryChange(for: CGRect.self, of: { MapAttribution.zone($0) }) { zone = $0 }
            .onMapCameraChange(frequency: .onEnd) { cover(proxy) }
            .onChange(of: zone) { cover(proxy) }
            .onChange(of: stations.map(\.id)) { cover(proxy) }
            .onChange(of: selected, initial: true) { pins.select(selected) }
            .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll, showsTraffic: false))
            .mapControls {}
            .safeAreaPadding(.horizontal, attributionInset - Layout.mapKitMargin)
            .onTapGesture { onBackground() }
            .background(Palette.mist)
        }
    }

    private func cover(_ proxy: MapProxy) {
        pins.cover(Set(stations.filter { station in
            proxy.convert(CLLocationCoordinate2D(latitude: station.lat, longitude: station.lon), to: .local).map(zone.contains) ?? false
        }.map(\.id)))
    }
}

/// Ce qui change souvent sans changer la liste des stations : l’épingle choisie et celles posées sur « Plans ».
/// MapKit refait toutes les épingles dès que le contenu de la carte change, soit un gel d’environ 150 ms à la fin de
/// chaque geste avec 450 stations. Chaque épingle observe donc son propre état, et seules celles qui changent se redessinent.
@MainActor
private final class PinStates {
    @Observable
    final class Pin {
        fileprivate(set) var selected = false
        fileprivate(set) var covered = false
    }

    var onSelect: (String) -> Void = { _ in }
    private var pins: [String: Pin] = [:]
    private var selected: String?
    private var covered: Set<String> = []

    subscript(id: String) -> Pin {
        if let pin = pins[id] { return pin }
        let pin = Pin()
        pin.selected = id == selected
        pin.covered = covered.contains(id)
        pins[id] = pin
        return pin
    }

    func select(_ id: String?) {
        guard id != selected else { return }
        if let selected { pins[selected]?.selected = false }
        if let id { pins[id]?.selected = true }
        selected = id
    }

    func cover(_ ids: Set<String>) {
        for id in covered.symmetricDifference(ids) { pins[id]?.covered = ids.contains(id) }
        covered = ids
    }
}

/// Contenu à part, sans closure parmi ses propriétés : SwiftUI peut les comparer et garder les épingles telles quelles
/// quand seul le reste de la page a changé.
private struct StationPins: MapContent {
    let stations: [Station]
    let interactive: Bool
    let states: PinStates

    var body: some MapContent {
        ForEach(stations) { station in
            Annotation(station.name, coordinate: CLLocationCoordinate2D(latitude: station.lat, longitude: station.lon), anchor: .center) {
                StationMarker(station: station, pin: states[station.id], onSelect: interactive ? { states.onSelect($0) } : nil)
            }
            .annotationTitles(.hidden)
        }
    }
}

private struct StationMarker: View {
    let station: Station
    let pin: PinStates.Pin
    /// `nil` sur une carte figée : l’épingle se lit mais n’est pas un bouton.
    let onSelect: ((String) -> Void)?

    private var label: String { "\(station.name), \(station.bikes) vélo\(station.bikes > 1 ? "s" : "")" }

    var body: some View {
        let hidden = pin.covered && !pin.selected
        if let onSelect {
            Button { onSelect(station.id) } label: { StationPin(total: station.bikes, selected: pin.selected) }
                .buttonStyle(.plain)
                .accessibilityLabel(label)
                .accessibilityAddTraits(pin.selected ? .isSelected : [])
                .modifier(Uncovered(hidden: hidden))
        } else {
            StationPin(total: station.bikes, selected: pin.selected)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label)
                .modifier(Uncovered(hidden: hidden))
        }
    }
}

/// Retire une épingle posée sur « Plans » ou « Mentions légales » : ni vue, ni touchée, ni lue par VoiceOver.
private struct Uncovered: ViewModifier {
    let hidden: Bool
    func body(content: Content) -> some View {
        content.opacity(hidden ? 0 : 1).allowsHitTesting(!hidden).accessibilityHidden(hidden)
    }
}

private enum MapAttribution {
    static let size = CGSize(width: 145, height: 24)

    static func zone(_ proxy: GeometryProxy) -> CGRect {
        let width = Layout.mapKitMargin + size.width, height = Layout.mapKitMargin + size.height
        return CGRect(x: 0, y: proxy.size.height - height, width: width, height: height)
            .insetBy(dx: -StationPin.size / 2, dy: -StationPin.size / 2)
    }
}

struct StationPin: View {
    static let size: CGFloat = 28
    let total: Int
    let selected: Bool
    var body: some View {
        let size: CGFloat = selected ? 38 : Self.size
        Text(verbatim: "\(total)")
            .typo(.label(selected ? .small : .micro))
            .foregroundStyle(total == 0 && !selected ? Palette.inkSoft : Palette.white)
            .frame(width: size, height: size)
            .background(Circle().fill(total == 0 && !selected ? Palette.white : Palette.red))
            .overlay(Circle().strokeBorder(Palette.white, lineWidth: 2))
            .frame(width: 44, height: 44)
            .contentShape(Circle())
            .animation(Motion.standard, value: selected)
    }
}

struct UserDot: View {
    var body: some View {
        Circle().fill(Palette.white).frame(width: 18, height: 18)
            .overlay(Circle().strokeBorder(Palette.red, lineWidth: 3))
            .background(Circle().fill(Palette.inkLine).frame(width: 32, height: 32))
            .accessibilityElement()
            .accessibilityLabel("Votre position")
    }
}

struct StationNumbers: View {
    let station: Station
    var compact = false
    var body: some View {
        HStack(alignment: .top, spacing: compact ? Space.titleToContent : Space.actions) {
            count(.personSimpleBike, station.mechanical, "Mécaniques", size: 18)
            count(.lightning, station.electrical, "Électriques", size: 18)
            count(.letterCircleP, station.stands, "Places", size: 18)
        }
        .fixedSize()
    }

    private func count(_ icon: IconName, _ value: Int, _ label: String, size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: Space.pair) {
            HStack(spacing: Space.pair) {
                Icon(icon, .light, size: compact ? 16 : size).foregroundStyle(Palette.inkSoft)
                Text(verbatim: "\(value)").typo(.body(compact ? .small : .lead, medium: !compact)).foregroundStyle(Palette.ink)
            }
            if !compact { Text(label).typo(.caps(.label)).foregroundStyle(Palette.inkSoft).lineLimit(1) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(value) \(label == "Places" ? "places libres" : label.lowercased())")
    }
}
