import SwiftUI

/// Sizes of the open folder, in points. The grid is always 3×3 per page, as on iOS.
enum Metrics {
    static let columns = 3
    static let rows = 3
    static let cell = CGSize(width: 104, height: 104)
    static let icon: CGFloat = 74               // app icons carry ~10% margin, so the body reads as ~60pt
    static let glassPadding = EdgeInsets(top: 22, leading: 20, bottom: 22, trailing: 20)
    static let glassRadius: CGFloat = 50
    static let titleHeight: CGFloat = 44
    static let titleSpacing: CGFloat = 10
    static let dotsHeight: CGFloat = 16
    static let gapFromDock: CGFloat = 14
    static let screenMargin: CGFloat = 12

    static var pageWidth: CGFloat { CGFloat(columns) * cell.width }
    static var gridHeight: CGFloat { CGFloat(rows) * cell.height }
    static var cardWidth: CGFloat { pageWidth + glassPadding.leading + glassPadding.trailing }
    static var glassHeight: CGFloat { gridHeight + glassPadding.top + glassPadding.bottom + dotsHeight }
    static var cardHeight: CGFloat { titleHeight + titleSpacing + glassHeight }
    static var pageSize: Int { columns * rows }
}
