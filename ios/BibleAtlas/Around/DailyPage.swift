// The verse of the day in the app, and how to put it on the phone's own screens.
// Reached from Explore only: nothing on the page asks for it.

import SwiftUI

struct DailyPage: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var phase
    @State private var wide: CGFloat?
    @State private var today = DailyVerse.on(.now)

    static let steps = [
        "Touch and hold an empty place on your Home Screen.",
        "Tap Edit, then Add Widget.",
        "Search for Bible Atlas, choose a size, and tap Add Widget.",
        "For the Lock Screen: touch and hold it, tap Customize, then Lock Screen, then the space under the clock.",
    ]

    var body: some View {
        AroundPage(back: "Back") { if !app.around.path.isEmpty { app.around.path.removeLast() } } content: {
            WordTitle("Verse of the day")
            DailyCard(verse: today, shape: .medium, gap: 14, width: wide)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { wide = $0 }
                .padding(18)
                .background(RoundedRectangle(cornerRadius: 18).fill(Color("Surface")))
            Button { open() } label: { Text("Read it in its chapter").frame(maxWidth: .infinity) }
                .buttonStyle(BigKey(main: true))
            Heading("Add it to your phone").padding(.leading, 4).padding(.top, 12)
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(Self.steps.enumerated()), id: \.offset) { i, step in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\(i + 1)").font(.body.weight(.semibold)).monospacedDigit().foregroundStyle(Color.accentColor)
                        Text(step).font(.body).foregroundStyle(Color("Ink")).fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 18).fill(Color("Surface")))
            Text("A new verse each morning, worked out on your phone. It needs no connection.")
                .font(.footnote).foregroundStyle(Color("Muted")).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
        // Left open overnight, it has the new day's verse in the morning.
        .onChange(of: phase) { today = DailyVerse.on(.now) }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in today = DailyVerse.on(.now) }
    }

    private func open() {
        if let v = DailyVerse.verse(in: today.verse.address, of: app.atlas) { app.arrive(at: v) }
    }
}
