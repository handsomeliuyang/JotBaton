import AppKit
import SwiftUI

package extension NSColor {
    /// Brand indigo for AppKit drawing contexts (matches `Color.remarcBrandIndigo`).
    package static let remarcBrandIndigo = NSColor(red: 0.388, green: 0.400, blue: 0.945, alpha: 1.0)
}

package extension Color {

    // MARK: - Brand

    public static func remarcPrimary(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.647, green: 0.706, blue: 0.988)   // #A5B4FC
            : Color(red: 0.263, green: 0.220, blue: 0.792)   // #4338CA  indigo-700
    }

    public static func remarcSecondary(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.624, green: 0.627, blue: 0.753)   // #9FA0C0
            : Color(red: 0.459, green: 0.467, blue: 0.627)   // #7577A0
    }

    public static func remarcAccent(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.769, green: 0.710, blue: 0.992)   // #C4B5FD
            : Color(red: 0.545, green: 0.361, blue: 0.965)   // #8B5CF6
    }

    /// Confirmation fill with white-label contrast.
    public static let remarcConfirmationFill = Color(red: 0.133, green: 0.545, blue: 0.408)

    // MARK: - Status

    /// Muted rose-purple for work on hold, distinct from pending indigo and warning orange.
    public static func remarcDeferred(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.816, green: 0.627, blue: 0.729)   // #D0A0BA
            : Color(red: 0.588, green: 0.353, blue: 0.486)   // #965A7C
    }

    /// Muted green for completed tasks, so pending work keeps visual priority.
    public static func remarcResolved(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.549, green: 0.651, blue: 0.592)   // #8CA697
            : Color(red: 0.369, green: 0.459, blue: 0.420)   // #5E756B
    }

    public static func remarcSuccess(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.239, green: 0.859, blue: 0.651)   // #3DDBA6
            : Color(red: 0.051, green: 0.576, blue: 0.451)   // #0D9373
    }

    public static func remarcWarning(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.949, green: 0.663, blue: 0.294)   // #F2A94B
            : Color(red: 0.690, green: 0.424, blue: 0.094)   // #B06C18
    }

    public static func remarcError(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.973, green: 0.443, blue: 0.443)   // #F87171
            : Color(red: 0.863, green: 0.149, blue: 0.149)   // #DC2626
    }

    public static func remarcInfo(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.220, green: 0.741, blue: 0.973)   // #38BDF8
            : Color(red: 0.008, green: 0.518, blue: 0.780)   // #0284C7
    }

    // Opaque status button fills keep white labels readable in both appearances,
    // including the subtle white overlay used for selected-button hover feedback.
    public static func remarcInfoButtonFill(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.031, green: 0.455, blue: 0.678)   // #0874AD
            : Color(red: 0.012, green: 0.412, blue: 0.631)   // #0369A1
    }

    public static func remarcWarningButtonFill(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.616, green: 0.373, blue: 0.082)   // #9D5F15
            : Color(red: 0.600, green: 0.361, blue: 0.078)   // #995C14
    }

    /// Appearance-invariant so the on-hold button also supports white labels.
    public static func remarcDeferredButtonFill(for colorScheme: ColorScheme) -> Color {
        Color(red: 0.588, green: 0.353, blue: 0.486)           // #965A7C
    }

    // MARK: - Snippets

    public static func remarcSnippet(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.486, green: 0.769, blue: 0.949)   // #7CC4F2
            : Color(red: 0.114, green: 0.416, blue: 0.647)   // #1D6AA5
    }

    public static func remarcSnippetSoftFill(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.106, green: 0.204, blue: 0.278)   // #1B3447
            : Color(red: 0.886, green: 0.933, blue: 0.973)   // #E2EEF8
    }

    public static func remarcSnippetSoftFillHover(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.133, green: 0.251, blue: 0.349)   // #224059
            : Color(red: 0.827, green: 0.894, blue: 0.957)   // #D3E4F4
    }

    public static func remarcSnippetButtonFill(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.169, green: 0.498, blue: 0.749)   // #2B7FBF
            : Color(red: 0.114, green: 0.416, blue: 0.647)   // #1D6AA5
    }

    // MARK: - Raw Brand Tints (for animated effects, gradients, etc.)

    /// Raw brand indigo — use `remarcPrimary` for standard UI elements.
    public static let remarcBrandIndigo = Color(red: 0.388, green: 0.400, blue: 0.945)  // #6366F1
    /// Raw brand violet — use `remarcAccent` for standard UI elements.
    public static let remarcBrandViolet = Color(red: 0.545, green: 0.361, blue: 0.965)  // #8B5CF6

    // MARK: - Surfaces

    public static func remarcDropdownBackground(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.16, green: 0.16, blue: 0.18)
            : Color(red: 0.98, green: 0.98, blue: 0.98)
    }

    /// Translucent card fill: lifts content off the panel material without reading as a solid white slab.
    public static func remarcCardSurface(for colorScheme: ColorScheme, hovered: Bool = false) -> Color {
        colorScheme == .dark
            ? Color.white.opacity(hovered ? 0.11 : 0.08)
            : Color.white.opacity(hovered ? 0.75 : 0.6)
    }

    /// Comment card background: crisp near-white in light mode, translucent lift in dark mode.
    public static func remarcCommentCardSurface(for colorScheme: ColorScheme, hovered: Bool = false) -> Color {
        colorScheme == .dark
            ? Color.white.opacity(hovered ? 0.11 : 0.08)
            : Color.white.opacity(hovered ? 1.0 : 0.92)
    }

    /// Neutral panel base tinted over the visual effect material.
    public static func remarcPanelBase(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.118, green: 0.122, blue: 0.141).opacity(0.86)   // #1E1F24
            : Color(red: 0.953, green: 0.957, blue: 0.973).opacity(0.86)   // #F3F4F8
    }

    /// Solid-tinted session sidebar background, one step deeper than the comment pane.
    public static func remarcSidebarPanel(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.094, green: 0.098, blue: 0.114).opacity(0.92)   // #18191D
            : Color(red: 0.925, green: 0.929, blue: 0.945).opacity(0.92)   // #ECEDF1
    }

    /// Selected session row fill.
    public static func remarcSidebarSelection(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.180, green: 0.192, blue: 0.314)   // #2E3150
            : Color(red: 0.863, green: 0.875, blue: 0.969)   // #DCDFF7
    }

    /// Selected session row label and icon color.
    public static func remarcSidebarSelectionText(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.780, green: 0.816, blue: 0.996)   // #C7D0FE
            : Color(red: 0.212, green: 0.251, blue: 0.722)   // #3640B8
    }

    /// Unselected session row hover fill.
    public static func remarcSidebarHover(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color.white.opacity(0.06)
            : Color(red: 0.890, green: 0.898, blue: 0.922)   // #E3E5EB
    }

    /// Resting fill for sidebar search field, new-session button, and unselected count badges.
    public static func remarcSidebarControlFill(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.165, green: 0.173, blue: 0.200)   // #2A2C33
            : Color(red: 0.882, green: 0.890, blue: 0.914)   // #E1E3E9
    }

    /// Text color for unselected sidebar count badges.
    public static func remarcSidebarBadgeText(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.663, green: 0.678, blue: 0.729)   // #A9ADBA
            : Color(red: 0.353, green: 0.369, blue: 0.431)   // #5A5E6E
    }

    /// Tray background behind the header status filter chips and footer mode switch.
    public static func remarcFilterTray(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.165, green: 0.173, blue: 0.200)   // #2A2C33
            : Color(red: 0.894, green: 0.902, blue: 0.925)   // #E4E6EC
    }

    /// Raised selected segment surface inside `remarcFilterTray`.
    public static func remarcSegmentSelected(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color.white.opacity(0.14)
            : Color.white
    }

    /// Subtle column tray background for the two-column kanban board.
    public static func remarcBoardColumnSurface(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color.white.opacity(0.05)
            : Color.black.opacity(0.045)
    }

    /// Card group tray container fill, softly tinted by the column's status color.
    public static func remarcCardGroupTrayFill(for colorScheme: ColorScheme, tint: Color, hovered: Bool = false) -> Color {
        tint.opacity(colorScheme == .dark ? (hovered ? 0.18 : 0.13) : (hovered ? 0.10 : 0.07))
    }

    /// Card group tray container stroke, tinted by the column's status color.
    public static func remarcCardGroupTrayBorder(for colorScheme: ColorScheme, tint: Color, highlighted: Bool = false) -> Color {
        tint.opacity(colorScheme == .dark ? (highlighted ? 0.72 : 0.30) : (highlighted ? 0.65 : 0.22))
    }

    /// Opaque backdrop behind an expanded card group overlay so cards underneath do not bleed through.
    public static func remarcCardGroupTrayOverlayBackground(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.145, green: 0.149, blue: 0.173)   // #25262C
            : Color(red: 0.969, green: 0.973, blue: 0.988)   // #F7F8FC
    }

    /// Pill fill for the group status control in the tray header.
    public static func remarcCardGroupStatusPillFill(for colorScheme: ColorScheme, hovered: Bool = false) -> Color {
        colorScheme == .dark
            ? Color.white.opacity(hovered ? 0.16 : 0.11)
            : Color.white.opacity(hovered ? 1.0 : 0.92)
    }

    public static func remarcSyncBorder(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color.white.opacity(0.18) : Color.black.opacity(0.14)
    }

    public static func remarcSyncButtonSurface(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color(white: 0.22) : Color(white: 0.93)
    }

    /// Session sidebar wash: a quiet step away from the comment pane, not a grey slab.
    public static func remarcSidebarSurface(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color.white.opacity(0.03) : Color.black.opacity(0.018)
    }

    /// Ring around marks laid over sidebar icons, separating them from the glyph below.
    public static func remarcSidebarRowKnockout(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color(white: 0.17) : Color(white: 0.96)
    }

    /// Hairline separators and neutral control outlines.
    public static func remarcHairline(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.08)
    }

    /// Neutral resting fill for icon buttons and inactive badges.
    public static func remarcNeutralFill(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.05)
    }

    /// Toolbar secondary actions: neutral at rest/hover, tinted only while pressed.
    public static func remarcToolbarButtonSurface(for colorScheme: ColorScheme,
                                                 highlighted: Bool = false,
                                                 pressed: Bool = false) -> Color {
        if pressed {
            return remarcPrimary(for: colorScheme).opacity(colorScheme == .dark ? 0.22 : 0.18)
        }
        return colorScheme == .dark
            ? Color.white.opacity(highlighted ? 0.12 : 0.06)
            : Color.black.opacity(highlighted ? 0.09 : 0.045)
    }

    /// Resting icon color for toolbar buttons that only tint on hover.
    public static func remarcIconRest(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color.white.opacity(0.62) : Color.black.opacity(0.55)
    }

    // MARK: - Gradients

    public static func remarcBrandGradient(for colorScheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            colors: [
                remarcPrimary(for: colorScheme),
                remarcPrimary(for: colorScheme).opacity(0.8)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// Mid-tone indigo for high-contrast white-text buttons.
    /// Appearance-invariant: returns the same value for light and dark modes.
    public static func remarcButtonBase(for colorScheme: ColorScheme) -> Color {
        Color(red: 0.302, green: 0.275, blue: 0.835)              // #4D46D5  indigo-600
    }

    /// High-contrast gradient for buttons with white text.
    /// Appearance-invariant so white foreground text stays readable
    /// against tinted or dark backgrounds.
    public static func remarcButtonGradient(for colorScheme: ColorScheme) -> LinearGradient {
        let base = remarcButtonBase(for: colorScheme)
        return LinearGradient(
            colors: [
                base,
                base.opacity(0.85)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    public static func remarcBorderGradient(for colorScheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            colors: [
                Color.white.opacity(colorScheme == .dark ? 0.2 : 0.4),
                Color.white.opacity(0)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    // MARK: - Edge Refraction

    /// Simulates light from a colored element refracting along a rounded card edge.
    /// Renders a trimmed, blurred stroke clipped inside the card shape, masked with a
    /// radial gradient so intensity falls off naturally from the source point.
    ///
    /// Usage:
    ///     .modifier(EdgeRefractionModifier(
    ///         color: statusColor,
    ///         corner: .topTrailing,
    ///         cornerRadius: 10
    ///     ))
    ///
    /// Parameters:
    ///   - color: The tint color of the glow (typically the color of the nearby element).
    ///   - corner: Which corner the light source is near.
    ///   - cornerRadius: Must match the card's corner radius.
    ///   - intensity: Multiplier for opacity (default 1.0). Use < 1 for subtler effect.
    ///   - spread: How far the glow extends along the edges (default 65pt).

    /// Layered elliptical gradient wash for popover backgrounds
    /// Indigo from top-left, violet from bottom-right, with .plusLighter blend.
    /// Kept faint: the material stays neutral and the brand is only a tint.
    @ViewBuilder
    public static func remarcBackgroundGradient(for colorScheme: ColorScheme) -> some View {
        let base = remarcPanelBase(for: colorScheme)
        let op = colorScheme == .dark ? 0.07 : 0.05

        base
            .overlay(
                EllipticalGradient(
                    colors: [remarcBrandIndigo.opacity(op * 1.4), .clear],
                    center: .topLeading,
                    startRadiusFraction: 0.0,
                    endRadiusFraction: 1.0
                )
                .viewBlendMode(.plusLighter)
            )
            .overlay(
                EllipticalGradient(
                    colors: [remarcBrandViolet.opacity(op * 0.6), .clear],
                    center: .bottomTrailing,
                    startRadiusFraction: 0.0,
                    endRadiusFraction: 0.7
                )
                .viewBlendMode(.plusLighter)
            )
    }
}

// MARK: - Quote Border Modifier

/// 2pt indigo left border used on reference content (text quotes, screenshots, web elements, attachments).
/// Replaces the repeated `.overlay(alignment: .leading) { RoundedRectangle... }` pattern.
package struct QuoteBorderModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    package func body(content: Content) -> some View {
        content.overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 1)
                .fill(Color.remarcPrimary(for: colorScheme).opacity(0.6))
                .frame(width: 2)
        }
    }
}

package extension View {
    /// Adds a 2pt indigo left border. Use on reference content (quotes, screenshots, attachments).
    package func quoteBorder() -> some View {
        modifier(QuoteBorderModifier())
    }
}

// MARK: - Edge Refraction Modifier

/// Renders a subtle colored glow along a card's rounded corner edge,
/// as if a nearby colored element is casting light that refracts along the border.
///
/// The effect uses a trimmed, blurred stroke of the card shape, clipped inward
/// and masked with a radial gradient so intensity falls off naturally from the corner.
package struct EdgeRefractionModifier: ViewModifier {
    package let color: Color
    package let corner: UnitPoint
    package let cornerRadius: CGFloat
    package var intensity: CGFloat = 1.0
    package var spread: CGFloat = 65

    @Environment(\.colorScheme) private var colorScheme

    package func body(content: Content) -> some View {
        content.overlay {
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            let trim = trimRange(for: corner)
            let center = maskCenter(for: corner)
            let baseOpacity = colorScheme == .dark ? 0.5 : 0.55

            shape
                .trim(from: trim.from, to: trim.to)
                .stroke(color.opacity(baseOpacity * intensity), lineWidth: 1.5)
                .blur(radius: 2.5)
                .clipShape(shape)
                .mask(
                    RadialGradient(
                        colors: [.white, .white.opacity(0.3), .clear],
                        center: center,
                        startRadius: 0,
                        endRadius: spread
                    )
                )
                .allowsHitTesting(false)
        }
    }

    /// Trim ranges for each corner.
    /// RoundedRectangle path starts at mid-right, goes clockwise.
    private func trimRange(for corner: UnitPoint) -> (from: CGFloat, to: CGFloat) {
        switch corner {
        case .topTrailing:  return (from: 0.82, to: 1.0)
        case .bottomTrailing: return (from: 0.0, to: 0.18)
        case .bottomLeading: return (from: 0.25, to: 0.43)
        case .topLeading:   return (from: 0.57, to: 0.75)
        default:            return (from: 0.82, to: 1.0)
        }
    }

    /// Mask gradient center for each corner, slightly inset from the actual corner.
    private func maskCenter(for corner: UnitPoint) -> UnitPoint {
        switch corner {
        case .topTrailing:    return UnitPoint(x: 0.96, y: 0.08)
        case .bottomTrailing: return UnitPoint(x: 0.96, y: 0.92)
        case .bottomLeading:  return UnitPoint(x: 0.04, y: 0.92)
        case .topLeading:     return UnitPoint(x: 0.04, y: 0.08)
        default:              return UnitPoint(x: 0.96, y: 0.08)
        }
    }
}

private extension View {
    /// `EllipticalGradient` is both a View and a ShapeStyle, and the macOS 27 SDK
    /// gave ShapeStyle its own `blendMode(_:)`, so a bare `.blendMode` on a gradient
    /// no longer compiles. Inside a View extension only the View modifier is in
    /// scope, which keeps the original behavior on every SDK.
    func viewBlendMode(_ mode: BlendMode) -> some View { blendMode(mode) }
}
