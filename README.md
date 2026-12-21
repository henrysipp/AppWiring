# AppWiring

Five Swift modules for iOS apps that share navigation and route intents between features.
The current branch requires Swift 6.2 or later and iOS 26. Apps using the previous
`AppWiring`, `AppWiringCore` or `AppWiringTesting` products can stay on the 1.1.0 tag.

| Product | Purpose |
| --- | --- |
| Intents | Send typed requests without importing their handlers. |
| Router | Register handlers and dispatch intents. |
| Toolkit | Pass a logger, dispatcher and typed dependencies into a feature. |
| Navigation | Present screens, collect results and dismiss them through a `Navigator`. |
| NavigationUIKit | Host SwiftUI screens in UIKit stacks, sheets, covers and tabs. |

Add `https://github.com/henrysipp/AppWiring.git` as a Swift package on branch `main`.
Link `Navigation` to the feature and `NavigationUIKit` to the app that owns the stack.

```swift
import Navigation
import NavigationUIKit
import SwiftUI

struct RootView: View {
    private static let home = StackID("home")
    @State private var engine = NavigationEngine(selectedStack: home)

    var body: some View {
        StackView(Self.home, engine: engine) {
            Button("Open details") {
                engine.present(.push) { Text("Details") }
            }
        }
    }
}
```

## Build and test

Use Xcode with an iPhone 17 simulator on Apple silicon. From a fresh clone run

```sh
xcodebuild test -scheme AppWiring-Package -destination 'platform=iOS Simulator,name=iPhone 17'
```

For Buck2, run `mise install` to install the pinned release, then run

```sh
buck2 build //:AppWiring
buck2 test //Modules/Wiring/NavigationUIKit:tests
```

Use `-c ios.device="iPhone 17e"` to select a different installed simulator.
The Buck build produces static libraries for the arm64 iOS simulator.
This repository receives one-way exports. Submit changes in the source monorepo.
