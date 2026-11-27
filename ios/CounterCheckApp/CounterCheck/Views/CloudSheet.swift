import CCCore
import SwiftUI

/// "Ask the cloud": shows exactly what will leave the phone (the same request object the call sends), then sends it.
struct CloudSheet: View {
    @Bindable var model: AppModel
    @State private var showFull = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if let req = model.cloudPreview {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("One request to \(model.engine.cloudModel ?? "the cloud") through Firebase AI Logic")
                            .font(.system(size: 15, weight: .semibold))
                        facts(req)
                        Text("Lines that will be sent").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.inkSubSub)
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(sentTexts(req).enumerated()), id: \.offset) { i, t in
                                Text("\(i + 1). \(t)").font(.system(size: 15, design: .monospaced))
                            }
                        }
                        .accessibilityIdentifier("cloud.lines")
                        DisclosureGroup(isExpanded: $showFull) {
                            Text(req.prompt).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.inkSub)
                                .textSelection(.enabled)
                                .accessibilityIdentifier("cloud.prompt")
                        } label: {
                            Text("The whole request, byte for byte").font(.system(size: 14, weight: .semibold))
                        }
                        .accessibilityIdentifier("cloud.showPrompt")
                        Button {
                            Task {
                                await model.askCloud()
                                model.showCloudSheet = false
                            }
                        } label: {
                            HStack {
                                if model.cloudBusy { ProgressView().controlSize(.small) }
                                Text(model.cloudBusy ? "Asking…" : "Send \(req.sent.count) line\(req.sent.count == 1 ? "" : "s")")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(model.cloudBusy)
                        .accessibilityIdentifier("cloud.send")
                    }
                    .padding(16)
                } else {
                    Text("Nothing to send.").padding()
                }
            }
            .background(Theme.background)
            .navigationTitle("Ask the cloud")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { model.showCloudSheet = false }.accessibilityIdentifier("cloud.cancel") }
            }
        }
        .presentationDetents([.large])
        .preferredColorScheme(.dark)
    }

    private func facts(_ req: Cloud.Request) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            fact("Sent", "\(req.sent.count) unknown line\(req.sent.count == 1 ? "" : "s"), the schedule card (\(model.card.map { "\($0.card.year) \($0.card.make) \($0.card.model), \(SheetScreen.miles($0.card.mileage)) miles" } ?? "")) and the labelling rules")
            fact("Size", "\(req.bytesTotal.formatted(.number.locale(Locale(identifier: "en_US")))) bytes (line texts: \(req.bytesLines) bytes)")
            fact("Never sent", "the photo, name, VIN, repair order, phone, address — header lines are dropped on the phone\(req.dropped.isEmpty ? "" : " (\(req.dropped.count) left out here)")")
            fact("Stays on the phone", "lines already decided by code or by the on-device model")
        }
        .accessibilityIdentifier("cloud.facts")
    }

    private func fact(_ k: String, _ v: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(k).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.inkSubSub).frame(width: 110, alignment: .leading)
            Text(v).font(.system(size: 14))
        }
    }

    /// The line texts exactly as they appear in the request (after masking).
    private func sentTexts(_ req: Cloud.Request) -> [String] {
        guard let r = req.prompt.range(of: "\nLINES:\n") else { return [] }
        let tail = req.prompt[r.upperBound...]
        let body = tail.components(separatedBy: "\n\nReturn one entry per line number.").first ?? ""
        return body.split(separator: "\n").map { s in
            let t = String(s)
            if let dot = t.firstIndex(of: "."), t[..<dot].allSatisfy(\.isNumber) { return String(t[t.index(after: dot)...]).trimmingCharacters(in: .whitespaces) }
            return t
        }
    }
}

struct QuestionsView: View {
    @Bindable var model: AppModel

    var body: some View {
        NavigationStack {
            List {
                if let s = model.screen, let c = model.card {
                    let qs = s.advisorQuestions(mileage: c.card.mileage)
                    Section {
                        ForEach(Array(qs.enumerated()), id: \.offset) { i, q in
                            Text(q).font(.system(size: 16)).accessibilityIdentifier("question.\(i)")
                        }
                    } footer: {
                        Text("Written by code from the labels above. The factory schedule is a minimum: ask why each extra line is recommended before you sign.")
                    }
                    Section {
                        ShareLink(item: qs.joined(separator: "\n\n")) { SwiftUI.Label("Share the questions", systemImage: "square.and.arrow.up") }
                    }
                }
            }
            .navigationTitle("Ask the service advisor")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { model.showQuestions = false }.accessibilityIdentifier("questions.done") }
            }
        }
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("questions.screen")
    }
}
