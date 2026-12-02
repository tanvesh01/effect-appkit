// This file was generated from JSON Schema using quicktype, do not modify it directly.
// To parse the JSON, add this file to your project and do:
//
//   let chromeWire = try? JSONDecoder().decode(ChromeWire.self, from: jsonData)

import Foundation

// MARK: - ChromeWire
struct ChromeWire: Codable {
    let menu: ChromeMenu
    let picker: ChromePicker
    let toolbar: ChromeToolbar

    enum CodingKeys: String, CodingKey {
        case menu = "menu"
        case picker = "picker"
        case toolbar = "toolbar"
    }
}

// MARK: - ChromeMenu
struct ChromeMenu: Codable {
    let items: [ChromeItem]
    let systemImage: String?
    let title: String

    enum CodingKeys: String, CodingKey {
        case items = "items"
        case systemImage = "systemImage"
        case title = "title"
    }
}

// MARK: - ChromeItem
struct ChromeItem: Codable {
    let checked: Bool?
    let disabled: Bool?
    let id: String
    let systemImage: String?
    let title: String

    enum CodingKeys: String, CodingKey {
        case checked = "checked"
        case disabled = "disabled"
        case id = "id"
        case systemImage = "systemImage"
        case title = "title"
    }
}

// MARK: - ChromePicker
struct ChromePicker: Codable {
    let adaptiveSegmented: Bool?
    let items: [ChromeItem]
    let selection: String
    let title: String

    enum CodingKeys: String, CodingKey {
        case adaptiveSegmented = "adaptiveSegmented"
        case items = "items"
        case selection = "selection"
        case title = "title"
    }
}

// MARK: - ChromeToolbar
struct ChromeToolbar: Codable {
    let hiddenBackground: Bool?
    let items: [ChromeItem]
    let navigation: Bool?

    enum CodingKeys: String, CodingKey {
        case hiddenBackground = "hiddenBackground"
        case items = "items"
        case navigation = "navigation"
    }
}
