#if DEBUG
import Foundation

/// Debug-only launch arguments for driving the app from the simulator.
///
/// `simctl openurl` with the snaproute scheme raises an "Open in …?" prompt the
/// shell can't answer, and the iPhone Duo simulator can't be folded from the
/// command line, so screenshots and UI tests set state through these instead:
///
///     -EmberleapOpenURL https://example.com   open a page as if a link was tapped
///     -EmberleapMinimized YES                 start with the panel minimized
///     -EmberleapSimulateFold YES              pretend a vertical fold runs down the middle
///     -EmberleapResetBubble YES               forget where the bubble was dragged to
///     -EmberleapShow history|settings         open History or Settings on launch
enum DebugLaunch {
    private static var arguments: UserDefaults { .standard }

    static var openURL: URL? {
        arguments.string(forKey: "EmberleapOpenURL").flatMap(URL.init(string:))
    }

    static var startsMinimized: Bool {
        arguments.bool(forKey: "EmberleapMinimized")
    }

    static var simulatesFold: Bool {
        arguments.bool(forKey: "EmberleapSimulateFold")
    }

    static var resetsBubble: Bool {
        arguments.bool(forKey: "EmberleapResetBubble")
    }

    static var showsOnLaunch: String? {
        arguments.string(forKey: "EmberleapShow")
    }
}
#endif
