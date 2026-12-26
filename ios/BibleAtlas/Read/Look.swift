// How the reader's text is set, and the few shapes the reading screens share.

import SwiftUI

/// The reader's own text size, on top of the phone's (Dynamic Type).
enum TextSize {
    static let key = "textSize"
    static let steps: [CGFloat] = [0.82, 0.9, 1, 1.12, 1.26, 1.42, 1.6]
    static let normal = 2
    static func factor(_ step: Int) -> CGFloat { steps[min(max(step, 0), steps.count - 1)] }
}

enum Appearance: String, CaseIterable {
    case system, light, dark
    static let key = "appearance"
    var name: String {
        switch self {
        case .system: "Automatic"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// Set on the window rather than with preferredColorScheme, so that open
    /// sheets change with the page and "Automatic" can be gone back to.
    @MainActor func apply() {
        let style: UIUserInterfaceStyle = switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { window.overrideUserInterfaceStyle = style }
        }
    }
}

/// Scripture: the system serif at the reader's size, with room between lines.
private struct Scripture: ViewModifier {
    @ScaledMetric(relativeTo: .body) private var base: CGFloat = 20
    @AppStorage(TextSize.key) private var step = TextSize.normal
    let scale: CGFloat

    func body(content: Content) -> some View {
        // The largest settings of both kinds together would leave a word or two on a line.
        let size = min(base * TextSize.factor(step), 60) * scale
        content
            .font(.system(size: size, design: .serif))
            .lineSpacing(size * 0.3)
    }
}

extension View {
    func scripture(scale: CGFloat = 1) -> some View { modifier(Scripture(scale: scale)) }
}

/// A whole row that answers to a touch, lit softly while it is pressed.
struct RowStyle: ButtonStyle {
    var inset: CGFloat = 10
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
            .background {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color("AccentSoft"))
                    .padding(.horizontal, -inset)
                    .opacity(configuration.isPressed ? 1 : 0)
            }
    }
}

/// Things set side by side that run on to the next line when a line is full.
/// In a right-to-left setting the system mirrors it.
struct Flow: Layout {
    var spacing: CGFloat = 8

    private func lines(_ width: CGFloat, _ subviews: Subviews) -> [(items: [(Int, CGSize)], height: CGFloat)] {
        var out: [(items: [(Int, CGSize)], height: CGFloat)] = []
        var x: CGFloat = 0
        for (i, s) in subviews.enumerated() {
            let size = s.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if out.isEmpty || x + size.width > width {
                out.append(([], 0))
                x = 0
            }
            out[out.count - 1].items.append((i, size))
            out[out.count - 1].height = max(out[out.count - 1].height, size.height)
            x += size.width + spacing
        }
        return out
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let all = lines(width, subviews)
        let used = all.map { $0.items.reduce(-spacing) { $0 + $1.1.width + spacing } }.max() ?? 0
        return CGSize(width: width.isFinite ? width : max(0, used), height: all.reduce(-spacing) { $0 + $1.height + spacing })
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in lines(bounds.width, subviews) {
            var x = bounds.minX
            for (i, size) in line.items {
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += line.height + spacing
        }
    }
}
