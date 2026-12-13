import AppKit
import SwiftUI

enum BrutalistTheme {
    /// Deep matte charcoal/ink background (#141414)
    static let background = Color(hex: "#141414")
    static let backgroundNS = NSColor(red: 0x14 / 255.0, green: 0x14 / 255.0, blue: 0x14 / 255.0, alpha: 1.0)

    /// Off-white paper foreground text & crisp 1px borders (#F4F4F0)
    static let foreground = Color(hex: "#F4F4F0")

    /// Muted gray for placeholders & completed text (#8E8E8E)
    static let muted = Color(hex: "#8E8E8E")

    static let borderWidth: CGFloat = 1

    /// Returns ink (#141414) or paper (#F4F4F0) for maximum contrast against a tag hex color.
    static func contrastForeground(forHex hex: String) -> Color {
        let nsColor = NSColor(Color(hex: hex)).usingColorSpace(.sRGB) ?? NSColor.white
        let luminance = 0.2126 * nsColor.redComponent
            + 0.7152 * nsColor.greenComponent
            + 0.0722 * nsColor.blueComponent
        return luminance > 0.52 ? background : foreground
    }
}

enum BrutalistLayout {
    static let outerPadding: CGFloat = 12
    static let headerHeight: CGFloat = 34
    static let inputBarHeight: CGFloat = 38
    static let progressTrackHeight: CGFloat = 12
    static let progressContainerHeight: CGFloat = 32
    static let frogSpriteSize: CGFloat = 32
    static let sectionSpacing: CGFloat = 8
    static let checkboxColumnWidth: CGFloat = 40
    static let taskRowHeight: CGFloat = 36
    static let rowDividerHeight: CGFloat = 1
    static let rowStep: CGFloat = taskRowHeight + rowDividerHeight

    /// Total fixed chrome height excluding the inner height of the task list:
    /// 2*12 (outerPadding) + 34 (header) + 38 (input) + 32 (progress) + 3*8 (spacing) + 2*1 (task list top/bottom borders) = 154
    static let chromeHeight: CGFloat =
        (outerPadding * 2)
        + headerHeight
        + inputBarHeight
        + progressContainerHeight
        + (sectionSpacing * 3)
        + (BrutalistTheme.borderWidth * 2)

    /// Exact quantized window height candidates given the current variable-height task row snap heights.
    static func quantizedHeight(
        for proposedHeight: CGFloat,
        taskRowBottomOffsets: [CGFloat],
        minRows: Int = 4,
        maxAvailableHeight: CGFloat
    ) -> CGFloat {
        let minHeight = chromeHeight - rowDividerHeight + CGFloat(minRows) * rowStep
        let clampedProposed = max(minHeight, min(maxAvailableHeight, proposedHeight))

        var candidates: [CGFloat] = []

        if taskRowBottomOffsets.isEmpty {
            let maxEmptyRows = max(minRows, Int(floor((maxAvailableHeight - (chromeHeight - rowDividerHeight)) / rowStep)))
            for rows in minRows...maxEmptyRows {
                let candidate = (chromeHeight - rowDividerHeight) + CGFloat(rows) * rowStep
                if candidate >= minHeight && candidate <= maxAvailableHeight {
                    candidates.append(candidate)
                }
            }
        } else {
            // Snap candidate at the exact bottom of each variable-height real task row
            for offset in taskRowBottomOffsets {
                let candidate = chromeHeight + offset
                if candidate >= minHeight && candidate <= maxAvailableHeight {
                    candidates.append(candidate)
                }
            }

            // Snap candidates for full-height empty filler slots below all real tasks
            let tasksTotalHeight = taskRowBottomOffsets.last ?? 0
            var fillerHeight = tasksTotalHeight + rowStep
            while chromeHeight + fillerHeight <= maxAvailableHeight + 0.5 {
                let candidate = chromeHeight + fillerHeight
                if candidate >= minHeight && candidate <= maxAvailableHeight {
                    candidates.append(candidate)
                }
                fillerHeight += rowStep
            }
        }

        if candidates.isEmpty {
            // Fallback quantization if tasks exceed maxAvailableHeight without matching above
            let base = chromeHeight - rowDividerHeight
            let rows = max(minRows, Int(round((clampedProposed - base) / rowStep)))
            return min(maxAvailableHeight, base + CGFloat(rows) * rowStep)
        }

        return candidates.min(by: { abs($0 - clampedProposed) < abs($1 - clampedProposed) }) ?? clampedProposed
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        case 3:
            (r, g, b) = (((int >> 8) & 0xF) * 17, ((int >> 4) & 0xF) * 17, (int & 0xF) * 17)
        default:
            (r, g, b) = (0x14, 0x14, 0x14)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }

    func toHexString() -> String {
        NSColor(self).toHexString()
    }
}

extension NSColor {
    func toHexString() -> String {
        let converted = usingColorSpace(.sRGB) ?? self
        let r = Int(round(converted.redComponent * 255.0))
        let g = Int(round(converted.greenComponent * 255.0))
        let b = Int(round(converted.blueComponent * 255.0))
        return String(format: "#%02X%02X%02X", max(0, min(255, r)), max(0, min(255, g)), max(0, min(255, b)))
    }
}
