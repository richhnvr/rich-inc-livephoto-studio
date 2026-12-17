import SwiftUI

@main
struct LivePhotoStudioiOSApp: App {
    @StateObject private var vm = iOSMediaViewModel()

    var body: some Scene {
        WindowGroup {
            iOSContentView(vm: vm)
        }
    }
}
