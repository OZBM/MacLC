/*****************************************************************************
 * MacLCGlass.swift: Liquid Glass on macOS, iOS, iPadOS and visionOS
 *****************************************************************************
 * Copyright (C) 2026 Hazen Studio
 *
 * This program is free software; you can redistribute it and/or modify it
 * under the terms of the GNU Lesser General Public License as published by
 * the Free Software Foundation; either version 2.1 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU Lesser General Public License for more details.
 *
 * You should have received a copy of the GNU Lesser General Public License
 * along with this program; if not, write to the Free Software Foundation,
 * Inc., 51 Franklin Street, Fifth Floor, Boston MA 02110-1301, USA.
 *****************************************************************************/

/* The SDK 27.2 facts (typechecked 2026-12-04): glassEffect,
 * GlassEffectContainer and .buttonStyle(.glass / .glassProminent) exist on
 * macOS and iOS, not on visionOS, where windows are glass already and
 * glassBackgroundEffect is the native material. tabViewBottomAccessory and
 * .onScrollDown are iOS only. Screens use only the wrappers below, never
 * those APIs directly, so every screen compiles on all three platforms.
 * Rules: glass only on what floats (bars, controls, sheets), content stays
 * solid, never tint the glass. */

import SwiftUI

public enum MacLCMetrics {
    /// Minimum hit target on touch platforms (44 pt); the Mac keeps its own sizes.
    #if os(macOS)
    public static let hitTarget: CGFloat = 28
    #else
    public static let hitTarget: CGFloat = 44
    #endif
    public static let corner: CGFloat = 12
    public static let posterAspect: CGFloat = 2.0 / 3.0
    public static let sideInset: CGFloat = 20
}

extension View {
    /// A floating glass surface in `shape`.
    @ViewBuilder
    public func maclcGlass<S: InsettableShape>(in shape: S, interactive: Bool = false) -> some View {
        #if os(visionOS)
        glassBackgroundEffect(in: shape)
        #else
        glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        #endif
    }

    /// A floating glass capsule.
    public func maclcGlassCapsule(interactive: Bool = false) -> some View {
        maclcGlass(in: Capsule(), interactive: interactive)
    }

    /// The glass button style; `prominent` for the one primary action of a view.
    @ViewBuilder
    public func maclcGlassButton(prominent: Bool = false) -> some View {
        #if os(visionOS)
        if prominent { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
        #else
        if prominent { buttonStyle(.glassProminent) } else { buttonStyle(.glass) }
        #endif
    }

    /// Hover on the Mac and iPad pointer, gaze on visionOS, nothing on iPhone.
    public func maclcHover() -> some View {
        #if os(visionOS) || os(iOS)
        hoverEffect()
        #else
        self
        #endif
    }

    /// A card's drop shadow drawn from its rounded rectangle, not from its
    /// pixels: no offscreen pass for each card of a scrolling shelf.
    public func maclcCardShadow(cornerRadius: CGFloat = MacLCMetrics.corner, opacity: Double = 0.18,
                                radius: CGFloat = 6, y: CGFloat = 3) -> some View {
        background {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(.background)
                .shadow(color: .black.opacity(opacity), radius: radius, y: y)
        }
    }

    /// Minimum touch size without changing the drawn size.
    public func maclcHitTarget() -> some View {
        frame(minWidth: MacLCMetrics.hitTarget, minHeight: MacLCMetrics.hitTarget).contentShape(Rectangle())
    }
}

/// Groups glass shapes so they blend into each other (macOS, iOS); a plain
/// stack container on visionOS.
public struct MacLCGlassGroup<Content: View>: View {
    var spacing: CGFloat?
    @ViewBuilder var content: Content
    public init(spacing: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }
    public var body: some View {
        #if os(visionOS)
        content
        #else
        GlassEffectContainer(spacing: spacing) { content }
        #endif
    }
}

/// Artwork from a URL, solid placeholder with the kind's symbol meanwhile.
public struct MacLCArtwork: View {
    var url: URL?
    var symbol: String
    var cornerRadius: CGFloat
    public init(url: URL?, symbol: String = "film", cornerRadius: CGFloat = MacLCMetrics.corner) {
        self.url = url; self.symbol = symbol; self.cornerRadius = cornerRadius
    }
    public var body: some View {
        MacLCAsyncImage(url: url) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                ZStack {
                    Rectangle().fill(.quaternary)
                    Image(systemName: symbol).font(.title).foregroundStyle(.secondary)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .accessibilityHidden(true)
    }
}
