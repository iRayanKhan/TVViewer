import SwiftUI

struct DeviceAppearance: Codable, Equatable {
    var showFrame: Bool = false
    var backgroundColorName: String = "black"
    var backgroundImagePath: String = ""

    var backgroundColor: Color {
        PresetColor(rawValue: backgroundColorName)?.color ?? .black
    }

    var hasCustomImage: Bool {
        !backgroundImagePath.isEmpty && FileManager.default.fileExists(atPath: backgroundImagePath)
    }
}

enum PresetColor: String, CaseIterable, Identifiable {
    case black, darkGray, gray, white
    case red, orange, yellow, green, blue, indigo, purple

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .black: .black
        case .darkGray: Color(white: 0.15)
        case .gray: .gray
        case .white: .white
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .blue: .blue
        case .indigo: .indigo
        case .purple: .purple
        }
    }

    var label: String {
        switch self {
        case .black: "Black"
        case .darkGray: "Dark Gray"
        case .gray: "Gray"
        case .white: "White"
        case .red: "Red"
        case .orange: "Orange"
        case .yellow: "Yellow"
        case .green: "Green"
        case .blue: "Blue"
        case .indigo: "Indigo"
        case .purple: "Purple"
        }
    }
}
