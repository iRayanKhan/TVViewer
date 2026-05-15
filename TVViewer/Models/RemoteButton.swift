import Foundation

enum RemoteButton: String, CaseIterable, Codable, Identifiable {
    case up
    case down
    case left
    case right
    case select
    case menu
    case tv
    case home
    case playPause = "playpause"
    case wake
    case sleep

    var id: String { rawValue }

    var title: String {
        switch self {
        case .up: "Up"
        case .down: "Down"
        case .left: "Left"
        case .right: "Right"
        case .select: "Select"
        case .menu: "Back"
        case .tv: "TV"
        case .home: "Home"
        case .playPause: "Play/Pause"
        case .wake: "Wake"
        case .sleep: "Sleep"
        }
    }

    var symbolName: String {
        switch self {
        case .up: "chevron.up"
        case .down: "chevron.down"
        case .left: "chevron.left"
        case .right: "chevron.right"
        case .select: "circle.fill"
        case .menu: "chevron.backward"
        case .tv: "tv"
        case .home: "house"
        case .playPause: "playpause"
        case .wake: "power.circle"
        case .sleep: "moon.fill"
        }
    }
}
