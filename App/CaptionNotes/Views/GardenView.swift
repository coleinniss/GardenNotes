//  GardenView.swift
//  The knowledge garden, seen from above (see Model/Garden.swift for the layout rules).
//  Plants are rosettes: one outer leaf per passage (up to 16), spreading wider as the tag grows.
//  They sway in the wind unless Reduce Motion is on. Tap a plant to see its passages beside the garden.

import SwiftUI
import CaptionNotesUI

struct GardenView: View {
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router
    @State private var selectedTag: String?

    var body: some View {
        let scope = router.gardenScope
        let garden = Garden(notes: store.notes, within: scope)
        ScrollView {
            VStack(alignment: .leading, spacing: CNSpace.s4) {
                // Back to where you came from (the tag page, or the list you were in).
                BackLink(title: router.filter == .today ? "Today" : router.filter.shortTitle) { router.showsGarden = false }
                    .padding(.bottom, -CNSpace.s3)
                VStack(alignment: .leading, spacing: CNSpace.s1) {
                    HStack(alignment: .center) {
                        Text("Knowledge garden").cnTextStyle(.h1).foregroundStyle(CNColor.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        scopeMenu
                    }
                    Text(garden.isEmpty
                         ? (scope.map { "Nothing tagged under \($0) yet." } ?? "Type a #tag in a note and the part it's in is planted here.")
                         : "\(parts(garden.totalPassages)) in \(garden.beds.count) bed\(garden.beds.count == 1 ? "" : "s")\(scope.map { " under \($0)" } ?? ""). Plants grow with each part you tag. Deeper tags grow further from the center.")
                        .cnTextStyle(.callout).foregroundStyle(CNColor.textSecondary)
                }
                if garden.isEmpty, scope == nil {
                    EmptyGarden()
                } else if garden.isEmpty {
                    EmptyView()
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: CNSpace.s6) {
                            RoundGarden(garden: garden, selected: selection(in: garden)) { selectedTag = $0 }
                                .frame(minWidth: 420, maxWidth: 680)
                            panel(garden).frame(width: 320)
                        }
                        VStack(alignment: .leading, spacing: CNSpace.s5) {
                            RoundGarden(garden: garden, selected: selection(in: garden)) { selectedTag = $0 }
                                .frame(maxWidth: 680).frame(maxWidth: .infinity)
                            panel(garden)
                        }
                    }
                }
            }
            .padding(.horizontal, Layout.gutter)
            .padding(.top, Layout.columnTop)
            .padding(.bottom, CNSpace.s12)
        }
    }

    private func parts(_ n: Int) -> String { "\(n) tagged part\(n == 1 ? "" : "s")" }

    /// Which tags the garden shows: all of them, or one tag group (a top-level tag, or any tag with tags under it).
    private var scopeMenu: some View {
        let tags = store.allTags
        let groups = tags.filter { t in !t.contains("/") || tags.contains { $0.lowercased().hasPrefix(t.lowercased() + "/") } }
        return Menu {
            Button { router.gardenScope = nil } label: {
                if router.gardenScope == nil { Label("All tags", systemImage: "checkmark") } else { Text("All tags") }
            }
            Divider()
            ForEach(groups, id: \.self) { tag in
                let indent = String(repeating: "    ", count: tag.filter { $0 == "/" }.count)
                Button { router.gardenScope = tag; selectedTag = nil } label: {
                    if router.gardenScope?.lowercased() == tag.lowercased() { Label(indent + tag, systemImage: "checkmark") }
                    else { Text(indent + tag) }
                }
            }
        } label: {
            Label(router.gardenScope ?? "All tags", systemImage: "line.3.horizontal.decrease")
                .cnTextStyle(.labelSmall)
        }
        .menuStyle(.button)
        .fixedSize()
        .help("Show the whole garden, or only one tag and the tags under it")
    }

    /// The tapped plant, or the biggest one to start with.
    private func selection(in garden: Garden) -> String? {
        if let selectedTag, garden.plants.contains(where: { $0.id == selectedTag.lowercased() }) { return selectedTag }
        return garden.plants.max { $0.passages < $1.passages }?.tag
    }

    @ViewBuilder private func panel(_ garden: Garden) -> some View {
        if let tag = selection(in: garden), let plant = garden.plants.first(where: { $0.id == tag.lowercased() }) {
            PassagePanel(plant: plant)
        }
    }
}

// MARK: - The round garden

private struct RoundGarden: View {
    let garden: Garden
    let selected: String?
    let select: (String) -> Void
    @Environment(NoteStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let g = Geometry(size: geo.size.width, ringCount: garden.ringCount,
                             maxPassages: garden.plants.map(\.passages).max() ?? 1)
            ZStack(alignment: .topLeading) {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
                    let t = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
                    Canvas { ctx, _ in draw(in: &ctx, g, time: t) }
                }
                .accessibilityHidden(true)
                // Plants are buttons, so they can be tapped and reached with VoiceOver and the keyboard.
                ForEach(garden.plants) { plant in
                    let c = g.position(of: plant)
                    let r = g.radius(of: plant) + 6
                    Button { select(plant.tag) } label: {
                        Circle().fill(Color.clear).frame(width: r * 2, height: r * 2).contentShape(Circle())
                            .overlay {
                                if plant.id == selected?.lowercased() {
                                    Circle().strokeBorder(CNColor.textSecondary, style: StrokeStyle(lineWidth: 1.5, dash: [3, 4]))
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .position(c)
                    .accessibilityLabel("\(plant.tag), \(plant.passages) tagged part\(plant.passages == 1 ? "" : "s")")
                    .accessibilityAddTraits(plant.id == selected?.lowercased() ? .isSelected : [])
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    /// Sizes for a garden drawn `size` points across, with room around it for the bed names.
    struct Geometry {
        let size: CGFloat
        let ringCount: Int
        /// The biggest plant fills most of its ring; the rest scale from there.
        let maxPassages: Int
        var center: CGPoint { CGPoint(x: size / 2, y: size / 2) }
        var outer: CGFloat { size * 0.40 }
        var inner: CGFloat { size * 0.085 }
        /// Points per unit of the 1000-wide design.
        var unit: CGFloat { size / 1000 }
        func ringRadius(_ ring: Int) -> CGFloat {
            let n = max(ringCount, 1)
            let band = (outer - inner) / CGFloat(n)
            return inner + band * (CGFloat(ring) + 0.5)
        }
        func point(_ angle: Double, _ r: CGFloat) -> CGPoint {
            CGPoint(x: center.x + cos(angle) * r, y: center.y + sin(angle) * r)
        }
        func position(of plant: GardenPlant) -> CGPoint { point(plant.angle, ringRadius(plant.ring)) }
        func radius(of plant: GardenPlant) -> CGFloat {
            let band = (outer - inner) / CGFloat(max(ringCount, 1))
            let share = sqrt(Double(plant.passages) / Double(max(maxPassages, 1)))
            return min(band * 0.42, 70 * unit) * (0.35 + 0.65 * share)
        }
    }

    private func draw(in ctx: inout GraphicsContext, _ g: Geometry, time: Double) {
        let c = g.center
        // Soil, alternate beds a shade darker, speckles.
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - g.outer - 5, y: c.y - g.outer - 5, width: (g.outer + 5) * 2, height: (g.outer + 5) * 2)), with: .color(GardenColor.soilEdge))
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - g.outer, y: c.y - g.outer, width: g.outer * 2, height: g.outer * 2)), with: .color(GardenColor.soil))
        for (i, bed) in garden.beds.enumerated() where i % 2 == 1 {
            ctx.fill(wedge(g, from: bed.startAngle, to: bed.endAngle), with: .color(GardenColor.soilAlt))
        }
        var rng = SeededRandom(seed: 11)
        let dots = Int(g.outer * g.outer / 260)
        for _ in 0..<dots {
            let a = rng.next() * 2 * .pi, d = g.inner + sqrt(rng.next()) * (g.outer - g.inner - 4)
            let p = g.point(a, d), r = (0.8 + rng.next() * 1.3) * max(g.unit, 0.5)
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(GardenColor.soilDot))
        }
        // Paths: rings between depths, spokes between beds, the round lawn in the middle.
        for ring in 1..<max(g.ringCount, 1) {
            let r = (g.ringRadius(ring - 1) + g.ringRadius(ring)) / 2
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(GardenColor.path), lineWidth: 7 * g.unit)
        }
        if garden.beds.count > 1 {
            for bed in garden.beds {
                var p = Path(); p.move(to: g.point(bed.startAngle, g.inner)); p.addLine(to: g.point(bed.startAngle, g.outer))
                ctx.stroke(p, with: .color(GardenColor.path), style: StrokeStyle(lineWidth: 9 * g.unit, lineCap: .round))
            }
        }
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - g.inner, y: c.y - g.inner, width: g.inner * 2, height: g.inner * 2)), with: .color(GardenColor.path))
        ctx.draw(Text("\(garden.totalPassages)").font(.system(size: max(14, 26 * g.unit), weight: .bold, design: .rounded)).foregroundStyle(CNColor.textPrimary),
                 at: CGPoint(x: c.x, y: c.y - 6 * g.unit), anchor: .center)
        ctx.draw(Text(garden.scope.map { TagParser.leafName($0) } ?? "tagged parts").font(.system(size: max(9, 12 * g.unit), design: .rounded)).foregroundStyle(CNColor.textTertiary),
                 at: CGPoint(x: c.x, y: c.y + 16 * g.unit), anchor: .center)

        // Bed names outside the circle.
        for bed in garden.beds {
            let a = bed.midAngle, p = g.point(a, g.outer + 18 * g.unit)
            let anchor: UnitPoint = abs(cos(a)) < 0.3 ? (sin(a) < 0 ? .bottom : .top) : (cos(a) > 0 ? .leading : .trailing)
            let label = Text(bed.tag).font(.system(size: max(12, 17 * g.unit), weight: .bold, design: .rounded)).foregroundStyle(CNColor.textPrimary)
                + Text("\n\(bed.passages) part\(bed.passages == 1 ? "" : "s")").font(.system(size: max(10, 13 * g.unit), design: .rounded)).foregroundStyle(CNColor.textTertiary)
            ctx.draw(label, at: p, anchor: anchor)
        }

        // Plants, back to front so shadows fall on the ones behind.
        for plant in garden.plants.sorted(by: { g.position(of: $0).y < g.position(of: $1).y }) {
            let p = g.position(of: plant), r = g.radius(of: plant)
            let seed = UInt64(truncatingIfNeeded: plant.id.hashValueStable)
            let sway = sin(time * (2 * .pi) / (6 + Double(seed % 40) / 10) + Double(seed % 628) / 100) * 4 * .pi / 180
            // Flowers take the tag's color; untinted tags get a soft pink so the flower stands out from the leaves.
            let tint = store.color(for: plant.tag)?.color ?? GardenColor.blossom
            drawRosette(in: ctx, at: p, radius: r, seed: seed, passages: plant.passages,
                        faded: plant.isFaded(), petals: plant.hasSynthesis ? tint : nil, rotation: sway)
            ctx.draw(Text(plant.name).font(.system(size: max(9, 11 * g.unit), weight: plant.id == selected?.lowercased() ? .bold : .regular, design: .rounded))
                        .foregroundStyle(plant.id == selected?.lowercased() ? CNColor.textPrimary : CNColor.textTertiary),
                     at: CGPoint(x: p.x, y: p.y + r + 9), anchor: .top)
        }
    }

    private func wedge(_ g: Geometry, from s: Double, to e: Double) -> Path {
        var p = Path()
        p.addArc(center: g.center, radius: g.outer, startAngle: .radians(s), endAngle: .radians(e), clockwise: false)
        p.addArc(center: g.center, radius: g.inner, startAngle: .radians(e), endAngle: .radians(s), clockwise: true)
        p.closeSubpath()
        return p
    }

    /// A rosette seen from above: a shadow, an outer whorl with a leaf per passage, an inner whorl, then a bud or a flower.
    private func drawRosette(in ctx: GraphicsContext, at p: CGPoint, radius R: CGFloat, seed: UInt64, passages n: Int,
                             faded: Bool, petals: Color?, rotation: Double) {
        var ctx = ctx
        ctx.translateBy(x: p.x, y: p.y)
        ctx.fill(Path(ellipseIn: CGRect(x: R * 0.12 - R * 0.92, y: R * 0.16 - R * 0.92, width: R * 1.84, height: R * 1.84)), with: .color(GardenColor.shadow))
        ctx.rotate(by: .radians(rotation))
        if faded { ctx.opacity = 0.6 }
        let c1 = faded ? GardenColor.leafDry : GardenColor.leaf
        let c2 = faded ? GardenColor.leafDry : GardenColor.leaf2
        let c3 = faded ? GardenColor.leafDry : GardenColor.leaf3
        var rng = SeededRandom(seed: seed)
        let turn = rng.next() * .pi
        let outer = max(4, min(16, n + 2))
        for i in 0..<outer { leaf(ctx, angle: turn + Double(i) / Double(outer) * 2 * .pi, distance: R * 0.5, length: R * 0.5, width: R * (0.12 + 0.8 / CGFloat(outer)), color: c1) }
        let inner = max(3, Int((Double(outer) * 0.6).rounded()))
        for i in 0..<inner { leaf(ctx, angle: turn + (Double(i) + 0.5) / Double(inner) * 2 * .pi, distance: R * 0.3, length: R * 0.32, width: R * (0.1 + 0.6 / CGFloat(inner)), color: c2) }
        if n >= 6 { for i in 0..<5 { leaf(ctx, angle: turn + Double(i) / 5 * 2 * .pi, distance: R * 0.15, length: R * 0.17, width: R * 0.09, color: c3) } }
        if let petals {
            let s = R * 0.34
            for i in 0..<8 { leaf(ctx, angle: Double(i) / 8 * 2 * .pi + .pi / 8, distance: s * 0.72, length: s * 0.58, width: s * 0.32, color: petals) }
            let r = s * 0.38
            ctx.fill(Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)), with: .color(GardenColor.pollen))
        } else {
            let r = R * 0.1
            ctx.fill(Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)), with: .color(GardenColor.bud))
        }
    }

    /// An ellipse pointing out from the middle at `angle`, centered `distance` away.
    private func leaf(_ ctx: GraphicsContext, angle: Double, distance: CGFloat, length: CGFloat, width: CGFloat, color: Color) {
        let path = Path(ellipseIn: CGRect(x: distance - length, y: -width, width: length * 2, height: width * 2))
            .applying(CGAffineTransform(rotationAngle: angle))
        ctx.fill(path, with: .color(color))
    }
}

// MARK: - Notes for the tapped plant

private struct PassagePanel: View {
    let plant: GardenPlant
    @Environment(NoteStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        // Notes filed under this exact tag; nested tags have their own plants.
        let notes = store.passages(taggedWithin: plant.tag)
            .filter { $0.passages.contains { $0.tags.contains { $0.lowercased() == plant.id } } }
            .map(\.note)
        VStack(alignment: .leading, spacing: CNSpace.s3) {
            HStack(spacing: CNSpace.s2) {
                Circle().fill(store.color(for: plant.tag)?.color ?? GardenColor.leaf).frame(width: 9, height: 9)
                Text(plant.tag).cnTextStyle(.h3).foregroundStyle(CNColor.textPrimary)
            }
            HStack(spacing: CNSpace.s1) {
                chip("\(notes.count) note\(notes.count == 1 ? "" : "s")")
                if let last = plant.lastAdded { chip(addedText(last), dim: plant.isFaded()) }
            }
            NoteList(notes: notes)
            Button("Open \(plant.tag)") { router.showsGarden = false; router.filter = .tag(plant.tag) }
                .cnTextStyle(.labelSmall).foregroundStyle(CNColor.accentDefault).buttonStyle(.plain)
                .frame(minHeight: CNSpace.minTarget)
        }
        .padding(CNSpace.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: CNRadius.lg, style: .continuous).fill(CNColor.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: CNRadius.lg, style: .continuous).strokeBorder(CNColor.borderDefault))
    }

    private func chip(_ text: String, dim: Bool = false) -> some View {
        Text(text).cnTextStyle(.footnote).foregroundStyle(dim ? GardenColor.leafDry : CNColor.textSecondary)
            .padding(.horizontal, CNSpace.s2).padding(.vertical, 3)
            .background(Capsule().fill(CNColor.bgSubtle))
    }

    private func addedText(_ date: Date) -> String {
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: date), to: Calendar.current.startOfDay(for: .now)).day ?? 0
        return switch days { case ...0: "Added to today"; case 1: "Added to yesterday"; default: "Added to \(days) days ago" }
    }
}

private struct EmptyGarden: View {
    var body: some View {
        VStack(alignment: .leading, spacing: CNSpace.s2) {
            Image(systemName: "leaf").font(.system(size: 28)).foregroundStyle(GardenColor.leaf)
            Text("Nothing planted yet").cnTextStyle(.h4).foregroundStyle(CNColor.textPrimary)
            Text("Add a tag like #bio inside a sentence, on a heading or on a list item. That part becomes a plant here, and nested tags like #bio/cells grow further out.")
                .cnTextStyle(.callout).foregroundStyle(CNColor.textSecondary)
        }
        .padding(CNSpace.s5)
        .frame(maxWidth: 520, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: CNRadius.lg, style: .continuous).fill(CNColor.bgSurface))
    }
}

// MARK: - Colors and helpers

enum GardenColor {
    static let soil = dynamic(0xE9E1D5, 0x2A2520)
    static let soilAlt = dynamic(0xE2D8C9, 0x312A23)
    static let soilEdge = dynamic(0xD6C9B6, 0x3D352C)
    static let soilDot = dynamic(0xCBBCA6, 0x4A4136)
    static let path = dynamic(0xF4F1EC, 0x1C1A18)
    static let leaf = dynamic(0x2F8A55, 0x4FA472)
    static let leaf2 = dynamic(0x4FA472, 0x6FBF8E)
    static let leaf3 = dynamic(0x7CBF95, 0x9AD3AF)
    static let leafDry = dynamic(0xB0A37A, 0x857B58)
    static let bud = dynamic(0x8CC4A1, 0x3F7A55)
    static let pollen = dynamic(0xE8B53A, 0xF2CB62)
    static let blossom = dynamic(0xE27FA6, 0xEE94C0)
    static let shadow = dynamic(0x46341E, 0x000000, lightAlpha: 0.14, darkAlpha: 0.4)

    private static func dynamic(_ light: UInt32, _ dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
        func rgb(_ hex: UInt32) -> (CGFloat, CGFloat, CGFloat) {
            (CGFloat((hex >> 16) & 0xFF) / 255, CGFloat((hex >> 8) & 0xFF) / 255, CGFloat(hex & 0xFF) / 255)
        }
        let l = rgb(light), d = rgb(dark)
        #if canImport(UIKit)
        return Color(UIColor { $0.userInterfaceStyle == .dark
            ? UIColor(red: d.0, green: d.1, blue: d.2, alpha: darkAlpha)
            : UIColor(red: l.0, green: l.1, blue: l.2, alpha: lightAlpha) })
        #else
        return Color(NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: d.0, green: d.1, blue: d.2, alpha: darkAlpha)
            : NSColor(red: l.0, green: l.1, blue: l.2, alpha: lightAlpha) })
        #endif
    }
}

/// Same numbers every launch, so each plant keeps its shape.
struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
    /// 0 ..< 1
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(1 << 53)
    }
}

private extension String {
    /// FNV-1a: stable across launches (unlike `hashValue`).
    var hashValueStable: UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        for b in utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }
        return h
    }
}
