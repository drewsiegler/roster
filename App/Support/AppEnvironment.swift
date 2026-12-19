import Foundation

enum AppEnvironment {
    /// The app tests run inside the Debug app. It stays blank then, so no test run ever prompts for Touch ID.
    static let isRunningTests: Bool = {
        #if DEBUG
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        #else
        false
        #endif
    }()
}
