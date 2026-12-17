import SwiftUI
import UIKit

@main
struct LivePhotoStudioMobileApp: App {
    @StateObject private var vm = iOSMediaViewModel()

    var body: some Scene {
        WindowGroup {
            if UIDevice.current.userInterfaceIdiom == .pad {
                iPadContentView(vm: vm)
            } else {
                iOSContentView(vm: vm)
            }
        }
    }
}
