// The one shape every screen on a verse has: a picture above, and a card with
// large keys where the thumb is.

import SwiftUI

extension View {
    /// The card at the foot of a verse's screen, just above the bar.
    func bottomCard() -> some View {
        padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 16)
            .frame(maxWidth: 560, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 24).fill(Color("Surface")).shadow(color: .black.opacity(0.1), radius: 12, y: 6))
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
    }

    /// Words that scroll in a card fade where more of them follow, never cut short.
    func fadesWhenLonger() -> some View { modifier(FadesWhenLonger()) }
}

private struct FadesWhenLonger: ViewModifier {
    @State private var longer = false

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) { $0.contentSize.height - $0.containerSize.height - $0.contentOffset.y > 6 } action: { longer = $1 }
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .black.opacity(longer ? 0.1 : 1)], startPoint: .top, endPoint: .bottom).frame(height: 26)
                }
            }
    }
}

/// A large key: filled for the one main step, quiet for the rest.
struct BigKey: ButtonStyle {
    var main = false
    @Environment(\.isEnabled) private var on
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(main ? (scheme == .dark ? Color(red: 0.11, green: 0.12, blue: 0.19) : .white) : Color.accentColor)
            .padding(.horizontal, 14)
            .frame(minWidth: 56, minHeight: 50)
            .background(Capsule().fill(main ? Color.accentColor : Color("SurfaceRaised")))
            .opacity(on ? (configuration.isPressed ? 0.7 : 1) : 0.35)
            .contentShape(Capsule())
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}
