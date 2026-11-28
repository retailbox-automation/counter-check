import CCCore
import SwiftUI

/// Screen B: totals per group, the price tower (block heights from prices), the lines by group, "Ask the cloud".
struct ResultView: View {
    @Bindable var model: AppModel
    @State private var listHeight: CGFloat = 400

    var body: some View {
        ScrollView {
            if let s = model.screen, let card = model.card {
                VStack(alignment: .leading, spacing: 10) {
                    HStack { Spacer(); NetworkBadge(bytesSent: model.bytesSent, cloudCalls: model.cloudCalls); Spacer() }
                    header(s, card)
                    Rule()
                    totals(s)
                    Rule()
                    if s.unpricedSheet {
                        Text("This sheet shows no per-line prices")
                            .font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.tint(.unknown).ink)
                            .accessibilityIdentifier("result.unpriced")
                        Text("Each line is still checked against the schedule. Ask the service advisor to price each line before you decide.")
                            .font(.system(size: 13)).foregroundStyle(Theme.inkSub)
                    }
                    HStack(alignment: .top, spacing: 12) {
                        if !s.unpricedSheet {
                            Tower(blocks: s.blocks, height: max(120, listHeight))
                                .frame(width: 66)
                        }
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(s.groups) { g in group(g) }
                        }
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
                    }
                    if let e = model.error {
                        Text(e).font(.system(size: 14)).foregroundStyle(Theme.tint(.unknown).ink)
                    }
                    Rule().padding(.top, 6)
                    bottom(s)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 20)
            }
        }
        .sheet(isPresented: $model.showCloudSheet) { CloudSheet(model: model) }
        .sheet(isPresented: $model.showQuestions) { QuestionsView(model: model) }
        .accessibilityIdentifier("result.screen")
    }

    private func header(_ s: SheetScreen, _ card: StoredCard) -> some View {
        VStack(spacing: 3) {
            Text("Counter Check").font(.system(size: 32, weight: .bold))
            Text(verbatim: "\(model.sheetName) · \(s.lineCount) lines · \(SheetScreen.miles(card.card.mileage))-mile service")
                .font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.inkSub)
            Text(verbatim: "\(String(card.card.year)) \(card.card.make) \(card.card.model) · factory schedule card \(model.cardOrigin == .savedOnPhone ? "saved offline" : "checked against the guide")")
                .font(.system(size: 13)).foregroundStyle(Theme.inkSubSub)
        }
        .frame(maxWidth: .infinity)
    }

    private func totals(_ s: SheetScreen) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(s.unpricedSheet ? "Printed total" : "Sheet total").font(.system(size: 22, weight: .bold))
                Text(s.unpricedSheet ? (s.printedTotalCents.map(Price.format) ?? "not readable") : Price.format(s.totalCents))
                    .font(.system(size: 22, weight: .bold)).accessibilityIdentifier("total.sheet")
            }
            Text(s.unpricedSheet ? "The lines on this sheet have no prices, so there are no sums per group."
                 : s.shiftSuspected ? "A price may have moved to the next line on this photo. Check each price against the sheet."
                 : totalCheckText(s.totals))
                .font(.system(size: 13))
                .foregroundStyle(s.totals.check == .mismatch || s.shiftSuspected ? Theme.tint(.unknown).ink : Theme.inkSubSub)
                .accessibilityIdentifier("total.check")
            ForEach(s.groups) { g in
                let t = Theme.tint(g.label)
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 2).fill(t.swatch).frame(width: 14, height: 14)
                    Text(GroupText.title(g.label)).font(.system(size: 16, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                    Text(g.countText(short: true)).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.inkSub)
                        .lineLimit(1).minimumScaleFactor(0.7).frame(width: 56, alignment: .leading)
                    Text(g.rows.contains { $0.cents != nil } ? Price.format(g.cents) : "—")
                        .font(.system(size: 17, weight: .bold)).foregroundStyle(t.ink)
                        .lineLimit(1).minimumScaleFactor(0.8).frame(width: 90, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("legend.\(g.label.rawValue)")
            }
        }
    }

    private func totalCheckText(_ t: Totals.Result) -> String {
        switch t.check {
        case .match: return "Totals added up by code · match the printed total"
        case .repaired, .filled: return "Totals added up by code · a misread price was fixed from the printed total — check it on the sheet"
        case .mismatch: return UIText.totalMismatch
        case .incomplete: return "Totals added up by code · some prices could not be read"
        case .absent: return "Totals added up by code"
        }
    }

    private func group(_ g: SheetScreen.Group) -> some View {
        let t = Theme.tint(g.label)
        return VStack(alignment: .leading, spacing: 0) {
            Text("\(GroupText.title(g.label)) · \(g.countText())" + (g.rows.contains { $0.cents != nil } ? " · \(Price.format(g.cents))" : ""))
                .font(.system(size: 16, weight: .semibold)).foregroundStyle(t.head)
                .fixedSize(horizontal: false, vertical: true)   // wrap, never cut the group sum ("… + 1 charge · $1,112.93")
                .padding(.bottom, 6)
                .accessibilityIdentifier("group.\(g.label.rawValue)")
            ForEach(Array(g.rows.enumerated()), id: \.element.id) { i, r in
                if i > 0 { Rule(color: Theme.rowRule) }
                row(r)
            }
            if g.label == .unknown { askCloud }
            if g.label == .addOn {
                Text(UIText.notNeededNote).font(.system(size: 12)).foregroundStyle(Theme.inkSubSub).padding(.top, 4)
            }
        }
    }

    private func row(_ r: SheetScreen.Row) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: r.text).font(.system(size: 16, weight: .semibold)).lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: r.priceText).font(.system(size: 16))
                    .foregroundStyle(r.priceNeedsCheck ? Theme.tint(.unknown).ink : Theme.ink)
                Spacer(minLength: 4)
                Pill(label: r.label, text: r.isCharge ? "Printed charge" : nil)
            }
            Text(verbatim: ([r.isCharge ? "printed charge" : SheetScreen.sourceText(r.source)] + (r.note.map { [$0] } ?? [])).joined(separator: " · "))
                .font(.system(size: 12)).foregroundStyle(Theme.inkSubSub)
                .fixedSize(horizontal: false, vertical: true)
            if r.priceNeedsCheck && !(r.priceText == "No price" && model.screen?.unpricedSheet == true) { Text(UIText.priceCheck).font(.system(size: 12)).foregroundStyle(Theme.tint(.unknown).ink) }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("line.\(r.id)")
    }

    @ViewBuilder private var askCloud: some View {
        if model.engine.cloudModel != nil, let req = model.cloudPreview, !req.sent.isEmpty {
            HStack(alignment: .top, spacing: 12) {
                Button("Ask the cloud") { model.showCloudSheet = true }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(model.cloudBusy)
                    .accessibilityIdentifier("result.askCloud")
                Text("Sends only unknown lines, the model and the mileage — no VIN, no name")
                    .font(.system(size: 12)).foregroundStyle(Theme.hex(0xf7f7f7))
            }
            .padding(.top, 8)
        } else if model.engine.cloudModel == nil && model.pendingCount > 0 {
            Text("This build has no cloud step: these lines stay unknown.").font(.system(size: 12)).foregroundStyle(Theme.inkSubSub)
        } else if model.pendingCount > 0 {
            Text("Lines without a price stay on this iPhone — they are never sent. Ask the service advisor about them.")
                .font(.system(size: 12)).foregroundStyle(Theme.inkSubSub)
                .accessibilityIdentifier("result.unpricedStay")
        }
    }

    private func bottom(_ s: SheetScreen) -> some View {
        VStack(spacing: 12) {
            Button {
                model.showQuestions = true
            } label: {
                SwiftUI.Label("Questions for the service advisor", systemImage: "questionmark.bubble").frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle(tint: Theme.tint(.onSchedule).ink))
            .accessibilityIdentifier("result.questions")
            Button("Check another sheet") { model.startOver() }
                .font(.system(size: 15)).foregroundStyle(Theme.inkSub)
                .accessibilityIdentifier("result.startOver")
        }
    }
}

/// One block per priced line, height = its share of the priced total (computed from prices in cents).
struct Tower: View {
    let blocks: [SheetScreen.Block]
    let height: CGFloat

    var body: some View {
        let gap: CGFloat = 2
        let usable = max(0, height - gap * CGFloat(max(0, blocks.count - 1)))
        VStack(spacing: gap) {
            ForEach(blocks) { b in
                Rectangle().fill(Theme.tint(b.label).swatch)
                    .frame(height: max(2, usable * b.share))
            }
        }
        .frame(height: height, alignment: .top)
        .background(Theme.towerGap)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .accessibilityIdentifier("tower")
    }
}
