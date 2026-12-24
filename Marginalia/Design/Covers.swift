import SwiftUI

/// What a cover needs to know, whichever side of the library the book is on.
struct CoverInfo: Hashable {
    var id: String
    var title: String
    var author: String
    var subject: Subject
    /// Artwork embedded in an imported file.
    var imageData: Data?
    var artworkURL: URL?

    static func == (a: CoverInfo, b: CoverInfo) -> Bool { a.id == b.id && a.artworkURL == b.artworkURL && a.title == b.title && a.imageData?.count == b.imageData?.count }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

extension CatalogBook {
    var cover: CoverInfo { CoverInfo(id: id, title: title, author: author, subject: subject, imageData: nil, artworkURL: artworkURL) }
}

/// A book cover at a given width, always 2:3.
struct CoverView: View {
    let info: CoverInfo
    var width: CGFloat
    @Environment(Preferences.self) private var preferences
    @Environment(CoverImages.self) private var images
    @State private var image: UIImage?

    private var wantsImage: Bool {
        info.imageData != nil || (preferences.coverStyle == .original && info.artworkURL != nil)
    }

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill().transition(.opacity)
            } else {
                ClothCover(info: info, width: width)
            }
        }
        .frame(width: width, height: width * 1.5)
        .overlay(alignment: .leading) { hinge }
        .clipShape(shape)
        .overlay { shape.strokeBorder(.white.opacity(0.10), lineWidth: 0.5) }
        .shadow(color: .black.opacity(0.22), radius: width * 0.05, x: width * 0.02, y: width * 0.04)
        .task(id: wantsImage ? info.id : "") {
            guard wantsImage else { image = nil; return }
            let loaded = await images.image(for: info)
            withAnimation(Motion.quick) { image = loaded }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(info.title) by \(info.author)")
    }

    private var shape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: width * 0.015, bottomLeadingRadius: width * 0.015, bottomTrailingRadius: width * 0.035, topTrailingRadius: width * 0.035)
    }

    /// The groove where a hardback's board meets its spine, and the light that falls into it.
    private var hinge: some View {
        LinearGradient(stops: [
            .init(color: .white.opacity(0.10), location: 0),
            .init(color: .black.opacity(0.22), location: 0.35),
            .init(color: .white.opacity(0.14), location: 0.5),
            .init(color: .clear, location: 1),
        ], startPoint: .leading, endPoint: .trailing)
        .frame(width: width * 0.11)
        .allowsHitTesting(false)
    }
}

/// The house binding: cloth, foil and a stamped figure drawn from the book's own identity.
struct ClothCover: View {
    let info: CoverInfo
    let width: CGFloat

    var body: some View {
        let foil = info.subject.foil
        ZStack {
            info.subject.cloth
            LinearGradient(colors: [.white.opacity(0.10), .clear, .black.opacity(0.18)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Canvas { context, size in
                StampedFigure(subject: info.subject, seed: StampedFigure.seed(info.id)).draw(in: &context, size: size, colour: foil)
            }
            VStack(alignment: .leading, spacing: width * 0.03) {
                Text(info.title)
                    .font(.system(size: titleSize, weight: .semibold, design: .serif))
                    .lineSpacing(titleSize * 0.02)
                    .lineLimit(5)
                    .minimumScaleFactor(0.6)
                Rectangle().frame(width: width * 0.14, height: max(0.75, width * 0.007))
                Text(info.author)
                    .font(.system(size: max(7, width * 0.068), weight: .regular, design: .serif))
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
            }
            .foregroundStyle(foil)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, width * 0.17)
            .padding(.trailing, width * 0.09)
            .padding(.top, width * 0.13)
        }
        .environment(\.dynamicTypeSize, .large) // Lettering on an object does not reflow.
    }

    private var titleSize: CGFloat {
        let longest = info.title.split(separator: " ").map(\.count).max() ?? 0
        let base: CGFloat = info.title.count > 44 ? 0.092 : info.title.count > 22 ? 0.112 : 0.135
        // Keep the longest word on one line.
        return width * min(base, 1.35 / CGFloat(max(longest, 9)))
    }
}

/// Twelve line figures, one per shelf, varied by a stable seed so that no two covers match.
struct StampedFigure {
    let subject: Subject
    let seed: UInt64

    static func seed(_ id: String) -> UInt64 {
        id.utf8.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
    }

    /// A stable value in 0..<1 for each index.
    private func vary(_ i: UInt64) -> CGFloat {
        var x = seed &+ i &* 0x9E37_79B9_7F4A_7C15
        x ^= x >> 30; x = x &* 0xBF58_476D_1CE4_E5B9
        x ^= x >> 27; x = x &* 0x94D0_49BB_1331_11EB
        x ^= x >> 31
        return CGFloat(x % 10_000) / 10_000
    }

    func draw(in context: inout GraphicsContext, size: CGSize, colour: Color) {
        let w = size.width, h = size.height
        let line = max(0.6, w * 0.0075)
        let centre = CGPoint(x: w * (0.5 + 0.12 * vary(1)), y: h * 0.74)
        func stroke(_ path: Path, _ opacity: Double = 0.75, _ width: CGFloat = 1) {
            context.stroke(path, with: .color(colour.opacity(opacity)), lineWidth: line * width)
        }
        func fill(_ path: Path, _ opacity: Double = 0.9) { context.fill(path, with: .color(colour.opacity(opacity))) }
        func circle(_ c: CGPoint, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)) }

        switch subject {
        case .psychology: // One mind inside another
            let count = 6 + Int(vary(2) * 4)
            for i in 0 ..< count {
                let t = CGFloat(i) / CGFloat(count)
                stroke(circle(CGPoint(x: centre.x + w * 0.10 * t, y: centre.y + w * 0.16 * t), w * 0.36 * (1 - t * 0.9)))
            }
        case .business: // Arcade
            let columns = 3 + Int(vary(2) * 3)
            let step = w * 0.74 / CGFloat(columns)
            for row in 0 ..< 3 {
                for col in 0 ..< columns {
                    let x = w * 0.17 + CGFloat(col) * step, y = h * 0.60 + CGFloat(row) * h * 0.12
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: y + h * 0.10))
                    p.addLine(to: CGPoint(x: x, y: y + step * 0.4))
                    p.addArc(center: CGPoint(x: x + step * 0.4, y: y + step * 0.4), radius: step * 0.4, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
                    p.addLine(to: CGPoint(x: x + step * 0.8, y: y + h * 0.10))
                    stroke(p)
                }
            }
        case .growth: // Ridges
            for i in 0 ..< 7 {
                let base = h * (0.75 + 0.033 * CGFloat(i)) // Low enough to clear the lettering.
                let peak = w * (0.35 + 0.4 * vary(UInt64(i) + 2)), rise = h * (0.15 - 0.016 * CGFloat(i)) * (0.7 + 0.5 * vary(UInt64(i) + 20))
                var p = Path()
                p.move(to: CGPoint(x: w * 0.12, y: base + h * 0.04))
                p.addLine(to: CGPoint(x: peak, y: base - rise))
                p.addLine(to: CGPoint(x: w, y: base + h * 0.05))
                stroke(p, 0.85 - Double(i) * 0.08)
            }
        case .finance: // Tally
            let bars = 14
            for i in 0 ..< bars {
                let t = CGFloat(i) / CGFloat(bars)
                let height = h * (0.05 + 0.28 * t) * (0.75 + 0.4 * vary(UInt64(i) + 2))
                let x = w * (0.18 + 0.72 * t)
                var p = Path()
                p.move(to: CGPoint(x: x, y: h * 0.92)); p.addLine(to: CGPoint(x: x, y: h * 0.92 - height))
                stroke(p, 0.8, 2.4)
            }
        case .communication: // A voice carrying
            let origin = CGPoint(x: w * 0.14, y: h * (0.86 + 0.06 * vary(2)))
            for i in 1 ... 9 {
                var p = Path()
                p.addArc(center: origin, radius: w * 0.09 * CGFloat(i), startAngle: .degrees(-88 + 30 * vary(3)), endAngle: .degrees(4), clockwise: false)
                stroke(p, 0.9 - Double(i) * 0.06)
            }
        case .philosophy: // The sun outside the cave
            let r = w * 0.13
            fill(circle(centre, r))
            let rays = 24 + Int(vary(2) * 5) * 4
            for i in 0 ..< rays {
                let a = CGFloat(i) / CGFloat(rays) * 2 * .pi, long = i % 2 == 0
                var p = Path()
                p.move(to: CGPoint(x: centre.x + cos(a) * r * 1.35, y: centre.y + sin(a) * r * 1.35))
                let e = r * (long ? 2.7 : 2.0)
                p.addLine(to: CGPoint(x: centre.x + cos(a) * e, y: centre.y + sin(a) * e))
                stroke(p, 0.8)
            }
        case .wisdom: // One brushed circle
            var p = Path()
            let start = Double(vary(2)) * 360
            p.addArc(center: centre, radius: w * 0.27, startAngle: .degrees(start), endAngle: .degrees(start + 318), clockwise: false)
            context.stroke(p, with: .color(colour.opacity(0.85)), style: StrokeStyle(lineWidth: w * 0.045, lineCap: .round))
            stroke(p, 0.5, 9)
        case .science: // Orbits
            for i in 0 ..< 4 {
                let r = w * (0.12 + 0.085 * CGFloat(i)), a = vary(UInt64(i) + 2) * 2 * .pi
                stroke(circle(centre, r), 0.6)
                fill(circle(CGPoint(x: centre.x + cos(a) * r, y: centre.y + sin(a) * r), w * (0.014 + 0.014 * vary(UInt64(i) + 9))))
            }
            fill(circle(centre, w * 0.045))
        case .history: // Strata
            for i in 0 ..< 11 {
                let y = h * (0.58 + 0.035 * CGFloat(i)), sway = h * 0.03 * (vary(UInt64(i / 3) + 2) - 0.5) * 2
                var p = Path()
                p.move(to: CGPoint(x: w * 0.12, y: y))
                p.addCurve(to: CGPoint(x: w, y: y + sway), control1: CGPoint(x: w * 0.4, y: y - sway * 1.6), control2: CGPoint(x: w * 0.7, y: y + sway * 2))
                stroke(p, 0.5 + 0.4 * Double(vary(UInt64(i) + 30)), 0.8 + 1.4 * vary(UInt64(i) + 40))
            }
        case .biography: // Cameo
            for i in 0 ..< 3 {
                let k = 1 - CGFloat(i) * (0.10 + 0.05 * vary(2))
                stroke(Path(ellipseIn: CGRect(x: w * 0.55 - w * 0.25 * k, y: h * 0.74 - h * 0.19 * k, width: w * 0.5 * k, height: h * 0.38 * k)), 0.8, i == 0 ? 2.2 : 1)
            }
            fill(circle(CGPoint(x: w * 0.55, y: h * 0.70), w * 0.075), 0.85)
            var bust = Path()
            bust.addArc(center: CGPoint(x: w * 0.55, y: h * 0.86), radius: w * 0.13, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            fill(bust, 0.85)
        case .strategy: // The board
            let n = 6, s = w * 0.72 / CGFloat(n)
            for r in 0 ..< n {
                for c in 0 ..< n {
                    let square = CGRect(x: w * 0.18 + CGFloat(c) * s, y: h * 0.55 + CGFloat(r) * s, width: s, height: s)
                    if (r + c) % 2 == 0 { fill(Path(square), vary(UInt64(r * n + c) + 2) > 0.72 ? 0.95 : 0.26) }
                }
            }
        case .literature: // Curtain
            let folds = 13
            for i in 0 ... folds {
                let t = CGFloat(i) / CGFloat(folds), x = w * (0.14 + 0.82 * t)
                let pull = (0.5 - t) * w * (0.16 + 0.22 * vary(2))
                var p = Path()
                p.move(to: CGPoint(x: x, y: h * 0.56))
                p.addCurve(to: CGPoint(x: x, y: h), control1: CGPoint(x: x + pull, y: h * 0.72), control2: CGPoint(x: x - pull, y: h * 0.84))
                stroke(p, 0.45 + 0.4 * Double(vary(UInt64(i) + 5)), 1.1)
            }
        }
    }
}
