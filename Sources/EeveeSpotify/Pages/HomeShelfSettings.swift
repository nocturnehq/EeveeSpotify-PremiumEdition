import Foundation

// Settings for hiding Home shelves by heading (roadmap: "choose which shelves appear").
// Off by default; the list starts with upstream's generic editorial shelves.
extension UserDefaults {
    @UserDefault(key: "eeveeHomeRecommendationsHidden", defaultValue: false)
    static var homeUnwantedShelvesHidden

    @UserDefault(key: "eeveeHomeHiddenShelfTitles", defaultValue: HomeShelfPolicy.defaultHiddenTitles)
    static var homeHiddenShelfTitles
}

enum HomeShelfSettings {
    // What this launch filters with (the editor says to restart Spotify after changes).
    static let enabled = UserDefaults.homeUnwantedShelvesHidden
    static let hiddenTitles = HomeShelfPolicy.sanitizedTitles(UserDefaults.homeHiddenShelfTitles)
}
