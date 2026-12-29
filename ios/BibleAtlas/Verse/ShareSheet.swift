// The Share key of a tapped verse, and what it opens: the picture as it will be
// sent, its shapes, and the two ways to share by the thumb (web/src/ui/ShareDialog.tsx).

import SwiftUI

struct ShareKey: View {
    let verse: Int
    @Environment(AppModel.self) private var app
    @State private var isOpen = false

    var body: some View {
        Button {
            isOpen = true
            app.used("share")
        } label: {
            Image(systemName: "square.and.arrow.up").font(.title3).frame(width: 48, height: 48).contentShape(Rectangle())
        }
        .accessibilityLabel("Share")
        .sheet(isPresented: $isOpen) { ShareSheet(verse: verse) }
    }
}

struct ShareSheet: View {
    let verse: Int
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var height
    /// The shape last looked at is the one it opens with.
    @AppStorage("shareShape") private var shape = ShareShape.story
    @State private var pictures: [ShareShape: SharePicture] = [:]
    @State private var failed = false

    private var label: String { app.atlas.label(verse) }

    var body: some View {
        Group {
            if height == .compact {
                HStack(spacing: 24) {
                    preview
                    VStack(spacing: 10) {
                        title
                        Spacer(minLength: 0)
                        shapes
                        keys
                    }
                    .frame(maxWidth: 380)
                }
                .padding(.vertical, 14)
            } else {
                VStack(spacing: 14) {
                    title
                    preview
                    shapes
                    keys
                }
                .frame(maxWidth: 560)
                .padding(.top, 24)
                .padding(.bottom, 8)
            }
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color("Surface").ignoresSafeArea())
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .task { await draw() }
        .presentationDetents([.fraction(0.88)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color("Surface"))
    }

    private var title: some View {
        Text("Share \(label)")
            .font(.headline)
            .foregroundStyle(Color("Ink"))
            .lineLimit(1).minimumScaleFactor(0.7)
            .accessibilityAddTraits(.isHeader)
    }

    /// It has all the room the keys leave, so that they never move when the shape changes.
    private var preview: some View {
        ZStack {
            if let picture = pictures[shape] {
                Image(uiImage: picture.image)
                    .resizable()
                    .interpolation(.high)
                    .accessibilityLabel(app.atlas.links(of: verse).isEmpty ? "\(label) on the map" : "\(label) with its links on the map")
            } else {
                MapColor.top
                Text(failed ? "The picture could not be made. The words can still be shared." : "Drawing the picture")
                    .font(.footnote)
                    .foregroundStyle(MapColor.quiet)
                    .multilineTextAlignment(.center)
                    .padding(12)
            }
        }
        .aspectRatio(shape.size.width / shape.size.height, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.14)) }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var shapes: some View {
        HStack(spacing: 6) {
            ForEach(ShareShape.allCases, id: \.self) { s in
                let on = s == shape
                Button { shape = s } label: {
                    VStack(spacing: 5) {
                        // Its own outline, small.
                        RoundedRectangle(cornerRadius: 2.5)
                            .strokeBorder(lineWidth: 1.8)
                            .aspectRatio(s.size.width / s.size.height, contentMode: .fit)
                            .frame(width: 30, height: 24)
                        Text(s.name).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(on ? Color.accentColor : Color("Muted"))
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .background { if on { RoundedRectangle(cornerRadius: 16).fill(Color("AccentSoft")) } }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(s.name). \(s.about)")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color("SurfaceRaised")))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Picture size")
    }

    private var keys: some View {
        VStack(spacing: 10) {
            if let picture = pictures[shape] {
                ShareLink(item: picture.file, preview: SharePreview(label, image: Image(uiImage: picture.image))) { face("Share picture") }
                    .buttonStyle(BigKey(main: true))
            } else {
                Button {} label: { face("Share picture") }.buttonStyle(BigKey(main: true)).disabled(true)
            }
            HStack(spacing: 10) {
                ShareLink(item: app.atlas.quotation(verse)) { face("Share words") }
                Button { dismiss() } label: { face("Done") }
            }
            .buttonStyle(BigKey())
        }
    }

    private func face(_ words: String) -> some View { Text(words).frame(maxWidth: .infinity) }

    /// The shape on the screen first, then the others, so that they are there when asked for.
    private func draw() async {
        let verse = verse, atlas = app.atlas
        let glow = await Task.detached(priority: .userInitiated) {
            // Those of the last time have been sent.
            try? FileManager.default.removeItem(at: SharePicture.folder)
            return LinksGlow.load()
        }.value
        for s in [shape] + ShareShape.allCases.filter({ $0 != shape }) {
            let picture = await Task.detached(priority: .userInitiated) { try? SharePicture.make(verse, s, glow: glow, in: atlas) }.value
            guard !Task.isCancelled else { return }
            if let picture { pictures[s] = picture } else { failed = true }
        }
    }
}
