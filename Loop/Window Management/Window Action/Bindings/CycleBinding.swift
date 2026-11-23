//
//  CycleBinding.swift
//  Loop
//
//  Created by Kai Azim on 2026-11-23.
//

import Foundation

/// A step of a cycle, running an action of its own or the action of a binding it links to.
/// Links are resolved before the cycle runs, and a linked step keeps its own id, so cycle progress follows the step.
struct CycleBinding: Identifiable, Hashable {
    let id: UUID
    /// An action of its own shares the step's id, as steps were only actions before they could link
    var target: BindingTarget {
        didSet { target = target.sharingID(id) }
    }

    init(id: UUID = UUID(), target: BindingTarget) {
        self.id = id
        self.target = target.sharingID(id)
    }

    init(_ action: WindowAction) {
        self.init(id: action.id, target: .action(action))
    }

    /// A copy as a step of its own, for a cycle copied from a binding that stops linking to it
    func detached() -> CycleBinding {
        switch target {
        case let .action(action): CycleBinding(action.detached())
        case .link: CycleBinding(target: target)
        }
    }
}

// MARK: - Coding

/// Each step is an action on disk, as before steps could link, so older versions of Loop still read every cycle.
/// A linked step is a `noAction` action carrying the link, which older versions read as doing nothing.
extension CycleBinding: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, link
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let target: BindingTarget = if let link = try container.decodeIfPresent(BindingLink.self, forKey: .link) {
            .link(link)
        } else {
            try .action(WindowAction(from: decoder))
        }

        try self.init(id: container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(), target: target)
    }

    func encode(to encoder: Encoder) throws {
        switch target {
        case let .action(action):
            try action.encode(to: encoder)
        case let .link(link):
            try WindowAction(.noAction).withID(id).encode(to: encoder)
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(link, forKey: .link)
        }
    }
}
