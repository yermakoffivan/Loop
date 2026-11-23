//
//  BindingLink.swift
//  Loop
//
//  Created by Kai Azim on 2026-11-22.
//

import Defaults
import Foundation

/// A link from one keybind, gesture or radial menu action to another.
/// It runs whatever the other binding runs, and editing the action through the link edits that binding.
struct BindingLink: Codable, Hashable {
    typealias Kind = LoopBindingKind

    var kind: Kind
    /// The linked binding's config ID, or its UUID for links made before config IDs
    var id: String

    init(_ kind: Kind, id: String) {
        self.kind = kind
        self.id = id
    }
}

/// Which binding something is, however a link refers to it
struct BindingIdentity: Hashable {
    let kind: BindingLink.Kind
    let id: UUID

    init(_ kind: BindingLink.Kind, id: UUID) {
        self.kind = kind
        self.id = id
    }
}

/// What a binding runs: an action of its own, or the action of another binding it links to
enum BindingTarget: Hashable {
    case action(WindowAction)
    case link(BindingLink)

    var action: WindowAction? {
        if case let .action(action) = self { action } else { nil }
    }

    var link: BindingLink? {
        if case let .link(link) = self { link } else { nil }
    }

    /// The action it runs, following its link and the links in its cycle
    func resolvedAction(with resolver: BindingLinkResolver) -> WindowAction? {
        switch self {
        case let .action(action): resolver.resolvingCycle(of: action)
        case let .link(link): resolver.action(for: link)
        }
    }

    func sharingID(_ id: UUID) -> BindingTarget {
        if case let .action(action) = self, action.id != id {
            return .action(action.withID(id))
        }
        return self
    }

    /// The action to edit, which is the one at the end of its link, with the links in its cycle kept
    func editableAction(with resolver: BindingLinkResolver) -> WindowAction? {
        switch self {
        case let .action(action): action
        case let .link(link): resolver.editableAction(for: link)
        }
    }
}

// MARK: - Bindings

protocol ActionBinding: Identifiable, Hashable where ID == UUID {
    static var bindingKind: BindingLink.Kind { get }

    var id: UUID { get }
    /// How links and the CLI refer to the binding, so they keep finding it after it's renamed.
    /// `nil` until one of them does, which then sets it to the id the CLI shows for it.
    var configID: String? { get set }
    /// What it runs. `nil` for a gesture that opens the radial menu, which ignores being set.
    var bindingTarget: BindingTarget? { get set }
}

extension ActionBinding {
    var identity: BindingIdentity {
        BindingIdentity(Self.bindingKind, id: id)
    }

    /// The action it runs. A linked binding runs it under its own id, so its keys and cycle progress stay its own.
    func resolvedAction(with resolver: BindingLinkResolver) -> WindowAction? {
        switch bindingTarget {
        case let .link(link)?: resolver.action(for: link)?.withID(id)
        case let target?: target.resolvedAction(with: resolver)
        case nil: nil
        }
    }

    /// Whether `action` came from this binding, or from one it links to
    func runs(_ action: WindowAction, with resolver: BindingLinkResolver) -> Bool {
        if resolvedAction(with: resolver)?.id == action.id {
            return true
        }

        var visited: Set<BindingIdentity> = []
        var link = bindingTarget?.link
        while let current = link, let identity = resolver.identity(of: current), visited.insert(identity).inserted {
            let target = resolver.target(of: identity)
            if identity.id == action.id || target?.action?.id == action.id {
                return true
            }
            link = target?.link
        }

        return false
    }

    func isLinked(by link: BindingLink) -> Bool {
        guard link.kind == Self.bindingKind else {
            return false
        }

        return link.id == configID || UUID(uuidString: link.id) == id
    }
}

// MARK: - Resolver

/// Follows links between keybinds, gestures and radial menu actions to the action they run
struct BindingLinkResolver {
    let keybinds: [Keybind]
    let gestures: [GestureBinding]
    let radialMenuActions: [RadialMenuBinding]

    /// The bindings in settings, with the radial menu Loop shows
    static var current: BindingLinkResolver {
        BindingLinkResolver(keybinds: Defaults[.keybinds], gestures: Defaults[.gestures], radialMenuActions: RadialMenuBinding.userConfigured)
    }

    func identity(of link: BindingLink) -> BindingIdentity? {
        switch link.kind {
        case .keybind: keybinds.first { $0.isLinked(by: link) }?.identity
        case .gesture: gestures.first { $0.isLinked(by: link) }?.identity
        case .radialMenu: radialMenuActions.first { $0.isLinked(by: link) }?.identity
        }
    }

    /// The action `link` runs, with the links in its cycle resolved.
    /// `nil` when the binding was removed, opens the radial menu, or its links loop back on themselves.
    func action(for link: BindingLink) -> WindowAction? {
        editableAction(for: link).map(resolvingCycle)
    }

    func editableAction(for link: BindingLink) -> WindowAction? {
        terminal(of: link)?.action
    }

    /// `action` with each cycle step that links to another binding swapped for that binding's action, under the step's id
    /// so cycle progress follows the step. Steps that lead nowhere, or to a cycle, are left out, as cycles don't nest.
    func resolvingCycle(of action: WindowAction) -> WindowAction {
        guard let cycle = action.cycle, cycle.contains(where: { $0.target.link != nil }) else {
            return action
        }

        var resolved = action
        resolved.cycle = cycle.compactMap { step in
            guard let link = step.target.link else {
                return step
            }

            guard let linked = editableAction(for: link), linked.direction != .cycle else {
                return nil
            }

            return CycleBinding(id: step.id, target: .action(linked))
        }
        return resolved
    }

    /// Whether a cycle step can link to a binding: one running a single action that doesn't repeat while held
    func canBeLinked(fromCycle identity: BindingIdentity) -> Bool {
        guard let target = target(of: identity), let action = target.editableAction(with: self) else {
            return false
        }

        return action.direction != .cycle && !action.allowsRapidRepeat
    }

    /// The binding at the end of the links, which holds the action, so edits made through a link change it
    func terminal(of link: BindingLink) -> (identity: BindingIdentity, action: WindowAction)? {
        var visited: Set<BindingIdentity> = []
        var current = link

        while let identity = identity(of: current), visited.insert(identity).inserted {
            switch target(of: identity) {
            case let .action(action)?:
                return (identity, action)
            case let .link(next)?:
                current = next
            case nil:
                return nil
            }
        }

        return nil
    }

    /// Whether linking `owner` to `target` would make links that never reach an action, such as a binding linking to itself
    func wouldLoop(linking owner: BindingIdentity, to target: BindingIdentity) -> Bool {
        var visited: Set<BindingIdentity> = []
        var current: BindingIdentity? = target

        while let identity = current, visited.insert(identity).inserted {
            if identity == owner {
                return true
            }

            if case let .link(next)? = self.target(of: identity) {
                current = self.identity(of: next)
            } else {
                current = nil
            }
        }

        return current != nil
    }

    func canBeLinked(_ identity: BindingIdentity) -> Bool {
        target(of: identity) != nil
    }

    func target(of identity: BindingIdentity) -> BindingTarget? {
        switch identity.kind {
        case .keybind: keybinds.first { $0.id == identity.id }?.bindingTarget
        case .gesture: gestures.first { $0.id == identity.id }?.bindingTarget
        case .radialMenu: radialMenuActions.first { $0.id == identity.id }?.bindingTarget
        }
    }

    func configID(of identity: BindingIdentity) -> String? {
        switch identity.kind {
        case .keybind: keybinds.first { $0.id == identity.id }?.configID
        case .gesture: gestures.first { $0.id == identity.id }?.configID
        case .radialMenu: radialMenuActions.first { $0.id == identity.id }?.configID
        }
    }
}

// MARK: - Coding

/// Written as `RadialMenuAction.ActionType` was, so older versions of Loop still read radial menu actions and gestures.
/// Links to keybinds by UUID keep their own case, which older versions run. Other links are a `noAction` action carrying
/// the link, so older versions read them as doing nothing rather than dropping them.
extension BindingTarget: Codable {
    private enum CodingKeys: String, CodingKey {
        case custom, keybindReference
    }

    private enum PayloadKeys: String, CodingKey {
        case value = "_0"
    }

    private enum LinkKeys: String, CodingKey {
        case link
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        if container.contains(.keybindReference) {
            let payload = try container.nestedContainer(keyedBy: PayloadKeys.self, forKey: .keybindReference)
            self = try .link(BindingLink(.keybind, id: payload.decode(UUID.self, forKey: .value).uuidString))
            return
        }

        let payload = try container.nestedContainer(keyedBy: PayloadKeys.self, forKey: .custom)
        let actionDecoder = try payload.superDecoder(forKey: .value)
        if let link = try actionDecoder.container(keyedBy: LinkKeys.self).decodeIfPresent(BindingLink.self, forKey: .link) {
            self = .link(link)
        } else {
            self = try .action(WindowAction(from: actionDecoder))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)

        switch self {
        case let .link(link) where link.kind == .keybind && UUID(uuidString: link.id) != nil:
            var payload = container.nestedContainer(keyedBy: PayloadKeys.self, forKey: .keybindReference)
            try payload.encode(UUID(uuidString: link.id), forKey: .value)
        case let .link(link):
            var payload = container.nestedContainer(keyedBy: PayloadKeys.self, forKey: .custom)
            let actionEncoder = payload.superEncoder(forKey: .value)
            try WindowAction(.noAction).encode(to: actionEncoder)
            var linkContainer = actionEncoder.container(keyedBy: LinkKeys.self)
            try linkContainer.encode(link, forKey: .link)
        case let .action(action):
            var payload = container.nestedContainer(keyedBy: PayloadKeys.self, forKey: .custom)
            try action.encode(to: payload.superEncoder(forKey: .value))
        }
    }
}
