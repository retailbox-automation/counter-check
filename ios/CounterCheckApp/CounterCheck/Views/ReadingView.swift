import SwiftUI

struct ReadingView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 18) {
            NetworkBadge(bytesSent: 0, cloudCalls: 0)
            if let img = model.sheetImage {
                Image(uiImage: img).resizable().scaledToFit()
                    .frame(maxHeight: 260)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.rule, lineWidth: 1))
            }
            VStack(alignment: .leading, spacing: 12) {
                step(1, "Reading the text on this iPhone", detail: "Apple Vision")
                step(2, "Lines and prices", detail: model.readStep >= 2 ? "\(model.lines.count) lines, prices in cents by code" : "by code")
                step(3, "Checking each line", detail: model.readStep >= 3
                     ? "strict schedule code, then Apple's on-device model · \(model.checkedLines) of \(model.linesToCheck)"
                     : "strict schedule code, then Apple's on-device model")
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.04)))
            Spacer()
        }
        .padding(16)
        .accessibilityIdentifier("reading.screen")
    }

    private func step(_ n: Int, _ title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Group {
                if model.readStep > n { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.tint(.onSchedule).swatch) }
                else if model.readStep == n { ProgressView().controlSize(.small) }
                else { Image(systemName: "circle").foregroundStyle(Theme.inkSubSub) }
            }
            .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 16, weight: .semibold))
                Text(detail).font(.system(size: 13)).foregroundStyle(Theme.inkSubSub)
            }
        }
    }
}
