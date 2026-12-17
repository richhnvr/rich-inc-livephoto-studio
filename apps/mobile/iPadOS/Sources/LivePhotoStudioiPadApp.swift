import SwiftUI

@main
struct LivePhotoStudioiPadApp: App {
    @StateObject private var vm = iOSMediaViewModel()

    var body: some Scene {
        WindowGroup {
            iPadContentView(vm: vm)
        }
    }
}
