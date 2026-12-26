import SwiftUI

/// Bars that move while something plays. They are drawn in a frame of their own, so that a step of theirs
/// lays out nothing else: a change of their heights would lay out the whole row, many times a second.
struct PlayingBarsCanvas: View {
    let isMoving: Bool
    let size: CGSize
    /// Draws the bars into the area for a time in seconds.
    let draw: (inout GraphicsContext, CGSize, TimeInterval) -> Void

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isMoving)) { timeline in
            Canvas { context, area in
                draw(&context, area, timeline.date.timeIntervalSinceReferenceDate)
            }
        }
        .frame(width: size.width, height: size.height)
        // A canvas does not turn around by itself in Arabic, as a row of bars does.
        .flipsForRightToLeftLayoutDirection(true)
    }
}
