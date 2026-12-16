import Foundation
import CoreGraphics

enum GlassTabBarGeometry {
    static func needsCompactRenderer(height: CGFloat, homeInset: CGFloat) -> Bool {
        height > 0 && height < 49 + homeInset - 0.5
    }

    static func compactItemFrames(in bounds: CGRect, count: Int) -> [CGRect] {
        guard count > 0 else { return [] }
        let available = bounds.insetBy(dx: 10, dy: 2)
        let width = max(0, available.width) / CGFloat(count)
        return (0..<count).map {
            CGRect(x: available.minX + CGFloat($0) * width, y: available.minY,
                   width: width, height: max(0, available.height))
        }
    }

    // How far below Spotify's strip the window goes (the offline banner sits there).
    static func gapBelow(stockBottom: CGFloat, windowBottom: CGFloat) -> CGFloat {
        max(0, windowBottom - stockBottom)
    }

    // The bar always reaches the window's bottom edge, so the system tab bar keeps its normal
    // layout (49-point glass capsule, transparent safe area under it) and its full Liquid Glass
    // interaction, even offline where Spotify's strip ends above the banner. The inset is the
    // area under the capsule: the home indicator online, the banner (and indicator) offline.
    static func bottomInset(stockBottom: CGFloat, windowBottom: CGFloat, homeInset: CGFloat) -> CGFloat {
        let gap = gapBelow(stockBottom: stockBottom, windowBottom: windowBottom)
        return max(0, homeInset - gap) + gap + lift(gap: gap, homeInset: homeInset)
    }

    // The system capsule is ~60 pt tall and normally dips into the home-indicator area. Offline
    // that area is Spotify's banner, which draws over it, so the bar is raised to clear it.
    static func lift(gap: CGFloat, homeInset: CGFloat) -> CGFloat {
        gap > homeInset ? 30 : 0
    }

    static func phoneFrame(in bounds: CGRect, bottomInset: CGFloat, gapBelow: CGFloat = 0) -> CGRect {
        let height: CGFloat = 49 + bottomInset
        return CGRect(x: bounds.minX, y: bounds.maxY + gapBelow - height, width: bounds.width, height: height)
    }
}
