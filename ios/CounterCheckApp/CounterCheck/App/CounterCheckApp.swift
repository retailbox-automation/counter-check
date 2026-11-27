import SwiftUI

@main
struct CounterCheckApp: App {
    @State private var model: AppModel
    private let options: LaunchOptions

    init() {
        let options = LaunchOptions()
        self.options = options
        _model = State(initialValue: AppBoot.makeModel(options: options))
    }

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
                .preferredColorScheme(.dark)
                .onAppear { if options.showTouches { TouchIndicator.install() } }
        }
    }
}
