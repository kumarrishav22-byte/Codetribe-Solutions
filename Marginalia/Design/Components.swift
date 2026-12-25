import SwiftUI

/// A titled run of content. The optional action sits on the title's baseline.
struct Block<Content: View>: View {
    let title: String
    var detail: String?
    var action: (title: String, run: () -> Void)?
    @ViewBuilder var content: Content

    init(_ title: String, detail: String? = nil, action: (title: String, run: () -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.title = title; self.detail = detail; self.action = action; self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(.literary(.title2, .semibold)).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: Space.s)
                    if let action {
                        Button(action.title, action: action.run)
                            .font(.subheadline.weight(.medium))
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                    }
                }
                if let detail { Text(detail).font(.subheadline).foregroundStyle(Palette.inkSoft) }
            }
            .padding(.horizontal, Space.margin)
            content
        }
    }
}

struct Paper: ViewModifier {
    func body(content: Content) -> some View {
        content.background(Palette.paper.ignoresSafeArea()).tint(Palette.accent).foregroundStyle(Palette.ink)
    }
}

extension View {
    func paper() -> some View { modifier(Paper()) }

    /// A leaf lying on the page.
    func leaf(padding: CGFloat = Space.m) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.raised, in: .rect(cornerRadius: 14, style: .continuous))
    }

    /// The app's signature: a rule in the margin, as a reader's pencil would leave it.
    func marginRule(_ colour: Color = Palette.accent, width: CGFloat = 2) -> some View {
        self.padding(.leading, Space.m)
            .overlay(alignment: .leading) { Capsule().fill(colour).frame(width: width) }
    }

    /// Tilts a cover as it crosses the screen, like books being thumbed through.
    func shelfScroll() -> some View {
        scrollTransition(.interactive, axis: .horizontal) { view, phase in
            view.rotation3DEffect(.degrees(phase.value * -14), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                .scaleEffect(1 - abs(phase.value) * 0.06)
        }
    }

    func keyboardDone() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
            }
        }
    }
}

struct FilledButtonStyle: ButtonStyle {
    var prominent = true
    var expands = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, Space.l)
            .frame(minHeight: 50)
            .frame(maxWidth: expands ? .infinity : nil)
            .foregroundStyle(prominent ? Palette.onAccent : Palette.accent)
            .background(prominent ? Palette.accent : Palette.accent.opacity(0.12), in: .capsule)
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
    }
}

/// A book settles slightly under the finger.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.rect)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
    }
}

struct ChoiceChip: View {
    let title: String
    var symbol: String?
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            withAnimation(Motion.quick) { action() }
        } label: {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).imageScale(.small) }
                Text(title).lineLimit(1)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .foregroundStyle(isOn ? Palette.onAccent : Palette.ink)
            .background(isOn ? Palette.accent : Palette.raised, in: .capsule)
            .overlay { Capsule().strokeBorder(isOn ? .clear : Palette.rule) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct ChipRow<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Space.s) {
                ForEach(options, id: \.value) { option in
                    ChoiceChip(title: option.title, isOn: selection == option.value) { selection = option.value }
                }
            }
            .padding(.horizontal, Space.margin)
        }
        .scrollIndicators(.hidden)
    }
}

struct ProgressRing: View {
    let fraction: Double
    var lineWidth: CGFloat = 9
    var colour: Color = Palette.accent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = 0.0

    var body: some View {
        ZStack {
            Circle().stroke(Palette.rule.opacity(0.7), lineWidth: lineWidth)
            Circle().trim(from: 0, to: shown)
                .stroke(colour, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .onAppear { update() }
        .onChange(of: fraction) { update() }
        .accessibilityHidden(true)
    }

    private func update() {
        withAnimation(reduceMotion ? nil : Motion.slow) { shown = min(max(fraction, 0), 1) }
    }
}

struct ProgressLine: View {
    let fraction: Double
    var colour: Color = Palette.accent

    var body: some View {
        GeometryReader { geo in
            Capsule().fill(Palette.rule)
            Capsule().fill(colour).frame(width: max(4, geo.size.width * min(max(fraction, 0), 1)))
        }
        .frame(height: 4)
        .animation(Motion.settle, value: fraction)
        .accessibilityElement()
        .accessibilityLabel("Progress")
        .accessibilityValue(Text(fraction, format: .percent.precision(.fractionLength(0))))
    }
}

/// Empty shelves say what belongs on them and how to fill them.
struct EmptyNote: View {
    let title: String
    let message: String
    var symbol: String = "text.book.closed"
    var action: (title: String, run: () -> Void)?

    var body: some View {
        VStack(spacing: Space.m) {
            Image(systemName: symbol).font(.system(size: 34, weight: .light)).foregroundStyle(Palette.accent).accessibilityHidden(true)
            Text(title).font(.literary(.title3, .semibold)).multilineTextAlignment(.center)
            Text(message).font(.subheadline).foregroundStyle(Palette.inkSoft).multilineTextAlignment(.center)
            if let action { Button(action.title, action: action.run).buttonStyle(FilledButtonStyle(prominent: false)) }
        }
        .frame(maxWidth: 340)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Space.margin)
        .padding(.vertical, Space.xl)
    }
}

struct FailureNote: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        EmptyNote(title: "That didn’t work", message: message, symbol: "wifi.exclamationmark", action: ("Try again", retry))
    }
}

/// Wraps chips onto as many lines as they need.
struct FlowLayout: Layout {
    var spacing: CGFloat = Space.s

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.map { $0.height }.reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: min(width, proposal.width ?? width), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = fit(subviews[index], bounds.width)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func fit(_ view: LayoutSubview, _ width: CGFloat) -> CGSize {
        let ideal = view.sizeThatFits(.unspecified)
        return ideal.width <= width ? ideal : view.sizeThatFits(ProposedViewSize(width: width, height: nil))
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = fit(subviews[index], width)
            let needed = rows[rows.count - 1].indices.isEmpty ? size.width : rows[rows.count - 1].width + spacing + size.width
            if needed > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row(indices: [index], width: size.width, height: size.height))
            } else {
                rows[rows.count - 1].indices.append(index)
                rows[rows.count - 1].width = needed
                rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
            }
        }
        return rows
    }
}
