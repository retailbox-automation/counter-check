import CCCore
@testable import CCFirebase
import FirebaseAILogic
import Foundation
import Testing

@Suite("Firebase glue without network")
struct CCFirebaseTests {
    @Test func responseSchemaIsTheMeasuredOne() throws {
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(FirebaseCloudModel.responseSchema)) as! [String: Any]
        #expect((json["type"] as! String).uppercased() == "ARRAY")
        let items = json["items"] as! [String: Any]
        #expect((items["type"] as! String).uppercased() == "OBJECT")
        let props = items["properties"] as! [String: [String: Any]]
        #expect(Set(props.keys) == ["n", "label", "matched_item"])
        #expect((props["n"]!["type"] as! String).uppercased() == "INTEGER")
        #expect(props["label"]!["enum"] as! [String] == ["ON_SCHEDULE", "ADD_ON", "REPAIR_OR_FEE", "UNCLEAR"])
        #expect(Set(items["required"] as! [String]) == ["n", "label", "matched_item"])
    }

    @Test func onDeviceModelVersionName() {
        #expect(appleOnDeviceModelVersion == "apple-foundation-models-system-language-model")
    }

    @Test func remoteDefaultsCoverEveryKey() {
        #expect(Set(CCConfig.default.remoteDefaults.keys) == Set(CCConfig.Key.all))
    }
}
