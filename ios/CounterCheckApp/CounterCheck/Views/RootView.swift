import SwiftUI

struct RootView: View {
    @Bindable var model: AppModel

    var body: some View {
        ZStack {
            Theme.background
            switch model.stage {
            case .vehicle: VehicleView(model: model).transition(.opacity)
            case .reading: ReadingView(model: model).transition(.opacity)
            case .result: ResultView(model: model).transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: model.stage)
        .foregroundStyle(Theme.ink)
    }
}

/// The badge at the top of every screen: where the work happened and how many bytes left the phone.
struct NetworkBadge: View {
    let bytesSent: Int
    let cloudCalls: Int

    var text: String {
        bytesSent == 0 ? "On this iPhone · 0 bytes sent"
            : "Cloud asked \(cloudCalls == 1 ? "once" : "\(cloudCalls) times") · \(bytesSent.formatted(.number.locale(Locale(identifier: "en_US")))) bytes sent"
    }

    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Theme.inkSub)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(Capsule().fill(LinearGradient(colors: [Theme.hex(0x505153), Theme.hex(0x292b2f)], startPoint: .top, endPoint: .bottom)))
            .overlay(Capsule().stroke(Theme.hex(0x6a6b6e), lineWidth: 0.5))
            .accessibilityIdentifier("badge.network")
    }
}
