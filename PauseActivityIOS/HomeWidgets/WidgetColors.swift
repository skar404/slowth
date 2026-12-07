import AppIntents
import SwiftUI

enum WidgetColor: String, AppEnum {
    case automatic, sage, ocean, plum, amber
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("Color", table: "HomeWidgets"))
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .automatic: .init(title: .init("Automatic", table: "HomeWidgets")),
        .sage: .init(title: .init("Sage", table: "HomeWidgets")),
        .ocean: .init(title: .init("Ocean", table: "HomeWidgets")),
        .plum: .init(title: .init("Plum", table: "HomeWidgets")),
        .amber: .init(title: .init("Amber", table: "HomeWidgets"))
    ]

    var ink: Color {
        switch self {
        case .automatic, .sage: Color(red: 0.17, green: 0.36, blue: 0.20)
        case .ocean: Color(red: 0.10, green: 0.31, blue: 0.46)
        case .plum: Color(red: 0.36, green: 0.20, blue: 0.40)
        case .amber: Color(red: 0.44, green: 0.28, blue: 0.10)
        }
    }

    var paper: Color {
        switch self {
        case .automatic, .sage: Color(red: 0.91, green: 0.93, blue: 0.86)
        case .ocean: Color(red: 0.86, green: 0.93, blue: 0.97)
        case .plum: Color(red: 0.95, green: 0.89, blue: 0.96)
        case .amber: Color(red: 0.98, green: 0.92, blue: 0.80)
        }
    }
}
