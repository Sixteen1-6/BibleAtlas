// A book's cover: the reader's own picture, or one drawn from its name.

import SwiftUI

struct BookCover: View {
    let url: URL?
    let name: String
    var corner: CGFloat = 6
    @State private var picture: UIImage?

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let picture {
                    Image(uiImage: picture).resizable().scaledToFill()
                } else if url == nil {
                    GeometryReader { g in
                        ZStack {
                            Color("Page")
                            Color("AccentSoft")
                            Text(name)
                                .font(.system(size: DrawnCover.size(name, side: g.size.width), weight: .semibold, design: .serif))
                                .foregroundStyle(Color("Ink"))
                                .multilineTextAlignment(.center)
                                .frame(width: g.size.width, height: g.size.height)
                        }
                    }
                } else {
                    Color("Surface")
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: corner))
            .overlay { RoundedRectangle(cornerRadius: corner).strokeBorder(Color("Hairline"), lineWidth: 0.5) }
            .task(id: url) { picture = await Self.load(url) }
            .accessibilityHidden(true)
    }

    private nonisolated static func load(_ url: URL?) async -> UIImage? {
        guard let url else { return nil }
        return await UIImage(contentsOfFile: url.path)?.byPreparingForDisplay()
    }
}

/// The drawn cover as a picture, for the lock screen.
enum DrawnCover {
    /// The longest single word decides the size, so none is broken in two.
    static func size(_ name: String, side: Double) -> Double {
        let longest = Double(name.split(separator: " ").map(\.count).max() ?? 1)
        return min(side * 0.27, side * 1.5 / longest)
    }

    static func image(_ name: String) -> UIImage {
        let side = 600.0
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { c in
            let light = UITraitCollection(userInterfaceStyle: .light)
            UIColor.white.setFill()
            c.fill(CGRect(x: 0, y: 0, width: side, height: side))
            UIColor(named: "AccentSoft")?.resolvedColor(with: light).setFill()
            c.fill(CGRect(x: 0, y: 0, width: side, height: side))
            let middle = NSMutableParagraphStyle()
            middle.alignment = .center
            let size = size(name, side: side)
            let serif = UIFont.systemFont(ofSize: size, weight: .semibold).fontDescriptor.withDesign(.serif)!
            let text = NSAttributedString(string: name, attributes: [
                .font: UIFont(descriptor: serif, size: size),
                .foregroundColor: UIColor(named: "Ink")?.resolvedColor(with: light) ?? .black,
                .paragraphStyle: middle,
            ])
            let box = text.boundingRect(with: CGSize(width: side - 60, height: side), options: .usesLineFragmentOrigin, context: nil)
            text.draw(with: CGRect(x: 30, y: (side - box.height) / 2, width: side - 60, height: box.height), options: .usesLineFragmentOrigin, context: nil)
        }
    }
}
