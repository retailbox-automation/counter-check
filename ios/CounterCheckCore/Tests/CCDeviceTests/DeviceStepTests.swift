import CCCore
import CCDevice
import Foundation
import Testing

@Suite("on-device step (no model run)")
struct DeviceStepTests {
    static let card = ScheduleCard(make: "Lexus", model: "RX 350", year: 2024, mileage: 20000,
                                   items: [CardItem(name: "Rotate Tires", aliases: ["Tire rotation"], page: 50)])

    @Test func instructionsAreTheMeasuredText() {
        #expect(DeviceStep.instructions(Self.card) == Cloud.cardText(Self.card) + "\n\n" + Cloud.rulesV2)
        #expect(DeviceStep.prompt(Line(id: "a", text: "PKG B")) == "Line: PKG B")
    }

    @Test func unknownLabelBecomesUnclear() {
        #expect(LineLabelAnswer(label: "MAYBE", matched_item: "").deviceAnswer.label == .unclear)
        #expect(LineLabelAnswer(label: "ADD_ON", matched_item: "Rotate Tires").deviceAnswer == DeviceAnswer(label: .addOn, matchedItem: "Rotate Tires"))
    }

    @Test func sessionLabelerFeedsTheRoute() async {
        let device = SessionDeviceLabeler(name: "scripted") { instructions, prompt in
            #expect(instructions.hasPrefix("FACTORY SCHEDULE CARD: 2024 Lexus RX 350, 20,000-mile service."))
            return prompt == "Line: Engine flush" ? LineLabelAnswer(label: "ADD_ON", matched_item: "") : LineLabelAnswer(label: "ON_SCHEDULE", matched_item: "Rotate Tires")
        }
        let r = await Route.onDevice(card: Self.card, lines: [Line(id: "a", text: "Engine flush"), Line(id: "b", text: "Wheel service special")], device: device)
        // the device's ON_SCHEDULE without the strict match waits for the cloud
        #expect(r.verdicts.map(\.label) == [.addOn, .unknown])
        #expect(r.pending.map(\.id) == ["b"])
    }
}
