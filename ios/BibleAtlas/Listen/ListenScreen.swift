// Listen, full size: what is playing above, every control along the bottom
// where the thumb is. Before a folder is chosen, the key to choose one.

import SwiftUI
import UniformTypeIdentifiers

struct ListenScreen: View {
    var listen = Listen.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var height
    @State private var picking = false
    @State private var sure = false

    var body: some View {
        ZStack {
            Color("Page").ignoresSafeArea()
            if height == .compact {
                HStack(spacing: 24) {
                    above.frame(maxWidth: .infinity)
                    VStack(spacing: 8) {
                        done
                        Spacer(minLength: 0)
                        below
                    }
                    .frame(maxWidth: 380)
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
            } else {
                VStack(spacing: 0) {
                    done
                    above
                    below.padding(.top, 10)
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { got in
            if case .success(let url) = got { listen.choose(url) }
        }
        .confirmationDialog("Remove the copies from this iPhone?", isPresented: $sure, titleVisibility: .visible) {
            Button("Remove", role: .destructive) { listen.removeAll() }
        } message: {
            Text("Your folder is not touched.")
        }
    }

    private var done: some View {
        Button("Done") { dismiss() }
            .font(.body.weight(.semibold))
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private var isGettingReady: Bool { listen.isLooking || listen.copying != nil }

    // MARK: Above

    @ViewBuilder private var above: some View {
        if let now = listen.now {
            VStack(spacing: 20) {
                Spacer(minLength: 0)
                if height != .compact { BookCover(url: nil, name: "Listen", corner: 14).frame(maxWidth: 280) }
                VStack(spacing: 6) {
                    heading(now.title)
                        .lineLimit(3)
                        .minimumScaleFactor(0.7)
                    if let by = now.by {
                        Text(by)
                            .font(.subheadline)
                            .foregroundStyle(Color("Muted"))
                            .lineLimit(2)
                    }
                }
                .multilineTextAlignment(.center)
                .layoutPriority(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        } else {
            // Very large words may need the whole screen, and more.
            ViewThatFits(in: .vertical) {
                VStack(spacing: 24) {
                    Spacer(minLength: 0)
                    if height != .compact { BookCover(url: nil, name: "Listen", corner: 14).frame(width: 240).accessibilityElement().accessibilityLabel("Listen").accessibilityAddTraits(.isHeader) }
                    words(named: height == .compact)
                    Spacer(minLength: 0)
                }
                ScrollView { words(named: true).padding(.vertical, 8) }
            }
            .padding(.horizontal, 12)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        }
    }

    /// `named` where the picture, which says it, is not above.
    private func words(named: Bool) -> some View {
        VStack(spacing: 12) {
            if named { heading("Listen") }
            Text("Choose a folder of recordings, such as talks or sermons. They play one at a time, and each goes on where you stopped.")
                .foregroundStyle(Color("Ink"))
            Text("Your files stay on this iPhone.")
                .font(.subheadline)
                .foregroundStyle(Color("Muted"))
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
    }

    private func heading(_ s: String) -> some View {
        Text(s)
            .font(.title.weight(.semibold))
            .fontDesign(.serif)
            .foregroundStyle(Color("Ink"))
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: Below

    @ViewBuilder private var below: some View {
        if listen.now != nil {
            controls
        } else {
            VStack(spacing: 12) {
                if isGettingReady {
                    Text("Getting your recordings ready").font(.headline).foregroundStyle(Color("Ink"))
                    if let c = listen.copying { ProgressView(value: Double(c.done), total: Double(max(1, c.total))) } else { ProgressView().progressViewStyle(.linear) }
                } else {
                    if let line { quiet(line) }
                    Button { picking = true } label: {
                        Label("Choose a folder", systemImage: "folder")
                            .font(.headline)
                            .foregroundStyle(Color("Page"))
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 14))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(minHeight: 54)
            .padding(.vertical, 12)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        }
    }

    private var controls: some View {
        VStack(spacing: 6) {
            Scrubber(time: listen.time, piece: listen.kept.now, name: "Place in the recording") { listen.seek(to: $0) }
            HStack(spacing: 0) {
                key("backward.end.fill", "Start over") { listen.startOver() }
                key("gobackward.15", "Back 15 seconds") { listen.skip(-Player.skip) }
                Button { listen.toggle() } label: {
                    Image(systemName: listen.playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(Color("Page"))
                        .frame(width: 76, height: 76)
                        .background(Color.accentColor, in: Circle())
                        .contentShape(Circle())
                }
                .accessibilityLabel(listen.playing ? "Pause" : "Play")
                .padding(.horizontal, 4)
                key("goforward.15", "Forward 15 seconds") { listen.skip(Player.skip) }
                key("forward.end.fill", "Another recording") { listen.next() }
                    .disabled(!listen.kept.hasAnother)
                    .opacity(listen.kept.hasAnother ? 1 : 0.35)
            }
            HStack(spacing: 0) {
                speed
                Spacer(minLength: 8)
                more
            }
            VStack(spacing: 2) {
                if let line { quiet(line) }
                if height != .compact { quiet("“Play Listen” is also an action in Shortcuts.") }
            }
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...(height == .compact ? DynamicTypeSize.xxxLarge : .accessibility2))
        .padding(.bottom, 8)
    }

    private func key(_ icon: String, _ label: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(Color("Ink"))
                .frame(maxWidth: .infinity, minHeight: 60)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }

    private var speed: some View {
        Menu {
            Picker("Speed", selection: Binding(get: { listen.kept.speed }, set: { listen.setSpeed($0) })) {
                ForEach(Player.speeds.reversed(), id: \.self) { Text("\($0.formatted())×").tag($0) }
            }
        } label: {
            Text("\(listen.kept.speed.formatted())×")
                .font(.headline.monospacedDigit())
                .foregroundStyle(Color("Ink"))
                .frame(minWidth: 60, minHeight: 48)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Speed")
        .accessibilityValue("\(listen.kept.speed.formatted()) times")
    }

    private var more: some View {
        Menu {
            if listen.kept[listen.kept.before] != nil {
                Button("Back to the one before", systemImage: "arrow.uturn.backward") { listen.goBack() }
            }
            Button("Choose another folder", systemImage: "folder") { picking = true }
            Button("Remove these recordings", systemImage: "trash", role: .destructive) { sure = true }
        } label: {
            Image(systemName: "ellipsis")
                .font(.title3.weight(.medium))
                .foregroundStyle(Color("Ink"))
                .frame(width: 60, height: 48)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("More")
    }

    // MARK: The one quiet line

    private func quiet(_ s: String) -> some View {
        Text(s)
            .font(.footnote)
            .foregroundStyle(Color("Muted"))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
    }

    private var line: String? {
        if let trouble = listen.trouble { return trouble }
        if let c = listen.copying { return "Adding \(min(c.done + 1, c.total)) of \(c.total)" }
        switch listen.folder {
        case .closed: return "The folder could not be opened. Choose it again."
        case .noRecordings: return "There are no recordings in that folder."
        case .noRoom: return listen.kept.pieces.isEmpty ? "This iPhone does not have enough room." : "This iPhone has no room for more."
        case .fine: break
        }
        let all = listen.kept.pieces
        guard !all.isEmpty else { return nil }
        return "\(AudioText.count(all.count, "recording")), \(AudioText.size(all.reduce(0) { $0 + $1.bytes })) on this iPhone."
    }
}
