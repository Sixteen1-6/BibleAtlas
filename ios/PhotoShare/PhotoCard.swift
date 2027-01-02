// What the photo widget draws: one photo over all of it, or a line that says what to do.

import SwiftUI
import WidgetKit

struct PhotoCard: View {
    nonisolated static let kind = "photo"
    /// Opens the page where a folder is chosen.
    nonisolated static let page = URL(string: "bibleatlas://photos")!

    let shows: PhotoTurn.Shows
    @Environment(\.displayScale) private var scale

    var body: some View {
        switch shows {
        case .photo(let url):
            GeometryReader { box in
                // Opened only now, one at a time, and no larger than it is shown.
                if let image = PhotoPicture.fill(url, width: Int((box.size.width * scale).rounded()), height: Int((box.size.height * scale).rounded())) {
                    Image(decorative: image, scale: scale)
                        .resizable()
                        .interpolation(.high)
                        // Its own colors, on a tinted Home Screen too.
                        .widgetAccentedRenderingMode(.fullColor)
                        .frame(width: box.size.width, height: box.size.height)
                        .accessibilityElement()
                        .accessibilityLabel("A photo from your folder")
                        .accessibilityAddTraits(.isImage)
                }
            }
        case .choose: words("Open Bible Atlas to choose a folder of photos.").widgetURL(Self.page)
        case .coming: words("Open Bible Atlas to bring in your photos.").widgetURL(Self.page)
        case .locked: words("Your photos show once this iPhone is unlocked.")
        }
    }

    private func words(_ s: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.title2)
                .foregroundStyle(Color("AccentColor"))
                .widgetAccentable()
                .accessibilityHidden(true)
            Text(s)
                .font(.subheadline)
                .foregroundStyle(Color("Ink"))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.6)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}
