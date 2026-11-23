//
//  ActionPickerView.swift
//  Loop
//
//  Created by Kai Azim on 2026-11-22.
//

import Defaults
import Luminare
import SwiftUI

/// Picks an action for a keybind, gesture or radial menu action, or a link to another one of those.
/// Leaves out links that would loop back to `owner`, the binding being edited, if it isn't a cycle step.
struct ActionPickerView: View {
    enum Item: Hashable, Identifiable {
        case direction(WindowDirection)
        case binding(BindingIdentity)

        var id: Self { self }
    }

    // Redraws when what it links to changes
    @Default(.keybinds) private var keybinds
    @Default(.gestures) private var gestures
    @Default(.radialMenuActions) private var radialMenuActions
    @Default(.enableRadialMenuCustomization) private var enableRadialMenuCustomization

    @State private var searchText = ""
    @State private var searchResults: [Item] = []
    @FocusState private var isSearchFocused: Bool

    @Binding private var selection: Item
    private let owner: BindingIdentity?
    private let isInCycle: Bool

    /// - Parameter owner: `nil` for a cycle step, which can't link to a cycle, so can't loop back to its own
    init(selection: Binding<Item>, owner: BindingIdentity?, isInCycle: Bool = false) {
        self._selection = selection
        self.owner = owner
        self.isInCycle = isInCycle
    }

    private var resolver: BindingLinkResolver {
        .current
    }

    private var directionSections: [PickerSection<Item>] {
        PickerSection.windowDirections.compactMap { section in
            // A cycle already repeats its steps
            let items = isInCycle ? section.items.filter { !WindowAction($0).allowsRapidRepeat } : section.items
            return items.isEmpty ? nil : PickerSection(section.title, items.map(Item.direction))
        }
    }

    private var moreSection: PickerSection<Item> {
        PickerSection(
            String(localized: "More", comment: "Section header in the action picker of the Keybinds tab"),
            isInCycle ? [Item.direction(.custom)] : [Item.direction(.custom), .direction(.cycle)]
        )
    }

    private var linkSections: [PickerSection<Item>] {
        let resolver = resolver

        func section(_ title: String, _ bindings: [BindingIdentity]) -> PickerSection<Item>? {
            let items = bindings
                .filter { identity in resolver.canBeLinked(identity) && !(owner.map { resolver.wouldLoop(linking: $0, to: identity) } ?? false) }
                .filter { !isInCycle || resolver.canBeLinked(fromCycle: $0) }
                .map(Item.binding)
            return items.isEmpty ? nil : PickerSection(title, items)
        }

        return [
            section(
                String(localized: "Your Keybinds", comment: "Section header in the action picker, listing the user’s keybinds to link to"),
                resolver.keybinds.map(\.identity)
            ),
            section(
                String(localized: "Your Gestures", comment: "Section header in the action picker, listing the user’s gestures to link to"),
                resolver.gestures.map(\.identity)
            ),
            section(
                String(localized: "Your Radial Menu", comment: "Section header in the action picker, listing the user’s radial menu actions to link to"),
                resolver.radialMenuActions.map(\.identity)
            )
        ].compactMap(\.self)
    }

    private var allSections: [PickerSection<Item>] {
        directionSections + [moreSection] + linkSections
    }

    var body: some View {
        VStack(spacing: 0) {
            TextField(
                String(localized: "Search for a window action", defaultValue: "Search"),
                text: $searchText
            )
            .textFieldStyle(.plain)
            .focused($isSearchFocused)
            .padding(12)

            Divider()

            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    PickerList(
                        selection: $selection,
                        searchResults: $searchResults,
                        proxy: proxy,
                        sections: allSections
                    ) { item in
                        HStack(spacing: 8) {
                            switch item {
                            case let .direction(direction):
                                IconView(direction: direction)
                                Text(direction.name)
                            case let .binding(identity):
                                if let action = resolver.target(of: identity)?.resolvedAction(with: resolver) {
                                    IconView(action: action)
                                    Text(action.getName())
                                        .lineLimit(1)
                                }

                                Spacer()

                                BindingLinkIndicator(kind: identity.kind)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 6)
                    }
                    .padding(8)
                    .luminareCornerRadius(12)
                }
            }
        }
        .onAppear {
            searchText = ""
            computeSearchResults()
            Task { @MainActor in
                isSearchFocused = true
            }
        }
        .onDisappear {
            searchText = ""
        }
        .onChange(of: searchText) { _ in
            computeSearchResults()
        }
    }

    private func computeSearchResults() {
        guard !searchText.isEmpty else {
            searchResults = []
            return
        }

        let key = searchText.lowercased()
        let resolver = resolver

        let matches = allSections
            .flatMap(\.items)
            .filter { !moreSection.items.contains($0) }
            .compactMap { item -> (Item, Int)? in
                let name = switch item {
                case let .direction(direction): direction.name
                case let .binding(identity): resolver.target(of: identity)?.resolvedAction(with: resolver)?.getName()
                }

                return name.flatMap { Self.fuzzyScore($0, key) }.map { (item, $0) }
            }
            .sorted { $0.1 < $1.1 }
            .map(\.0)

        searchResults = matches + moreSection.items
    }

    /// Scores how well a search pattern matches an action name. Lower scores rank higher.
    /// - Parameters:
    ///   - text: The action name to match against.
    ///   - pattern: The search text entered by the user.
    /// - Returns: `0` for a prefix match, `1` for a substring match, `2` if the pattern's
    ///   characters appear in order within the text, or `nil` if there is no match.
    static func fuzzyScore(_ text: String, _ pattern: String) -> Int? {
        let text = text.lowercased()
        let pattern = pattern.lowercased()

        // Strong prefix match
        if text.hasPrefix(pattern) { return 0 }

        // Contains substring
        if text.contains(pattern) { return 1 }

        // Subsequence fuzzy match (letters appear in order)
        var tIndex = text.startIndex
        var pIndex = pattern.startIndex
        while tIndex < text.endIndex, pIndex < pattern.endIndex {
            if text[tIndex] == pattern[pIndex] {
                pIndex = pattern.index(after: pIndex)
            }
            tIndex = text.index(after: tIndex)
        }

        if pIndex == pattern.endIndex { return 2 }

        return nil
    }
}

struct BindingLinkIndicator: View {
    let kind: BindingLink.Kind

    var body: some View {
        image
    }

    private var image: Image {
        switch kind {
        case .keybind: Image(systemName: "keyboard.fill")
        case .gesture: Image(systemName: "hand.draw.fill")
        case .radialMenu: Image(.loop)
        }
    }
}

/// Clicking it explains the link and offers to unlink, which is the only way to, as picking another action changes the binding it links to.
struct BindingLinkBadge: View {
    let kind: BindingLink.Kind
    let unlink: () -> ()

    var body: some View {
        LuminareToolTip(systemImage: "link", arrowEdge: .top, trigger: .click) {
            LuminareToolTipPrompt(Text(help), buttonTitle: unlinkTitle, action: unlink)
        }
        .accessibilityAction(named: unlinkTitle, unlink)
    }

    private var unlinkTitle: Text {
        Text("Unlink", comment: "Button in the popover of a keybind, gesture or radial menu action that links to another, which unlinks it and keeps its action as its own")
    }

    private var help: String {
        switch kind {
        case .keybind:
            String(localized: "Linked to a keybind. Changing this action also changes the keybind.", comment: "A tooltip on a gesture or radial menu action that links to a keybind, explaining that changes to its action also change the keybind.")
        case .gesture:
            String(localized: "Linked to a gesture. Changing this action also changes the gesture.", comment: "A tooltip on a keybind, gesture or radial menu action that links to a gesture, explaining that changes to its action also change the gesture.")
        case .radialMenu:
            String(localized: "Linked to a radial menu action. Changing this action also changes the radial menu action.", comment: "A tooltip on a keybind, gesture or radial menu action that links to a radial menu action, explaining that changes to its action also change the radial menu action.")
        }
    }
}

// MARK: - Selections

extension BindingTarget {
    /// A link that leads nowhere shows as no action
    func pickerItem(with resolver: BindingLinkResolver) -> ActionPickerView.Item {
        switch self {
        case let .action(action): .direction(action.direction)
        case let .link(link): resolver.identity(of: link).map(ActionPickerView.Item.binding) ?? .direction(.noAction)
        }
    }
}
