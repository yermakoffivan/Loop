//
//  BindingRow.swift
//  Loop
//
//  Created by Kai Azim on 2026-11-23.
//

import SwiftUI

/// A keybind, gesture, radial menu action or cycle step row: the action on the leading side, and what runs it on the trailing side.
/// Views marked `fadesWhenCrowded()` give way to a long name, fading out where they're cut off.
struct BindingRow<Leading: View, Trailing: View>: View {
    private let spacing: CGFloat
    private let trailingSpacing: CGFloat
    private let leading: Leading
    private let trailing: Trailing

    init(
        spacing: CGFloat = 8,
        trailingSpacing: CGFloat = 8,
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.spacing = spacing
        self.trailingSpacing = trailingSpacing
        self.leading = leading()
        self.trailing = trailing()
    }

    var body: some View {
        BindingRowLayout(spacing: spacing, trailingSpacing: trailingSpacing) {
            leading
            trailing
        }
    }
}

extension View {
    /// Lets a long action name in a `BindingRow` cut this off from its leading side, where it fades out.
    func fadesWhenCrowded() -> some View {
        LeadingFadeClip { self }
            .layoutValue(key: FadesWhenCrowded.self, value: true)
    }
}

private struct FadesWhenCrowded: LayoutValueKey {
    static let defaultValue = false
}

private struct BindingRowLayout: Layout {
    let spacing: CGFloat
    let trailingSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        guard let leading = subviews.first else {
            return .zero
        }

        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let idealWidth = leading.sizeThatFits(.unspecified).width + trailingWidth(of: sizes.dropFirst().map(\.width))
        return CGSize(width: proposal.width ?? idealWidth, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        guard let leading = subviews.first else {
            return
        }

        let trailing = Array(subviews.dropFirst())
        let idealWidths = trailing.map { $0.sizeThatFits(.unspecified).width }
        let fades = trailing.map { $0[FadesWhenCrowded.self] }

        let fixedWidth = trailingWidth(of: zip(idealWidths, fades).filter { !$0.1 }.map(\.0))
        let leadingWidth = max(0, min(leading.sizeThatFits(.unspecified).width, bounds.width - fixedWidth))

        var spare = bounds.width - leadingWidth - fixedWidth
        var widths = idealWidths
        for index in trailing.indices.reversed() where fades[index] {
            let width = max(0, min(idealWidths[index], spare - trailingSpacing))
            widths[index] = width
            spare -= width > 0 ? width + trailingSpacing : 0
        }

        leading.place(
            at: CGPoint(x: bounds.minX, y: bounds.midY),
            anchor: .leading,
            proposal: ProposedViewSize(width: leadingWidth, height: bounds.height)
        )

        var x = bounds.maxX
        for index in trailing.indices.reversed() {
            trailing[index].place(
                at: CGPoint(x: x, y: bounds.midY),
                anchor: .trailing,
                proposal: ProposedViewSize(width: widths[index], height: bounds.height)
            )
            // A view that's cut off entirely takes no spacing either
            if widths[index] > 0 || !fades[index] {
                x -= widths[index] + trailingSpacing
            }
        }
    }

    private func trailingWidth(of widths: [CGFloat]) -> CGFloat {
        guard !widths.isEmpty else {
            return 0
        }

        return widths.reduce(0, +) + CGFloat(widths.count - 1) * trailingSpacing + spacing
    }
}

/// When there isn't room, the leading side is cut off and fades out, rather than the content being squeezed.
private struct LeadingFadeClip<Content: View>: View {
    @ViewBuilder let content: Content

    @State private var contentWidth: CGFloat = 0
    @State private var visibleWidth: CGFloat = 0

    private let fadeWidth: CGFloat = 24

    private var isCutOff: Bool {
        contentWidth > visibleWidth + 0.5
    }

    var body: some View {
        content
            .fixedSize(horizontal: true, vertical: false)
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { contentWidth = $0 }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing)
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { visibleWidth = $0 }
            .clipped()
            .mask {
                if isCutOff {
                    HStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                            .frame(width: min(fadeWidth, visibleWidth))
                        Color.black
                    }
                } else {
                    Color.black
                }
            }
    }
}
