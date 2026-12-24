import AgentUIKit
import CoreGraphics
import XCTest

/// Runs the "Following a live transcript" example from the README through the public API.
/// Keep `TranscriptFollower`, the samples, and the expected results in step with it.
final class FollowingLiveTranscriptExampleTests: XCTestCase {
    func testScrollingAwayWhileStreamingThenReturningDuringRestore() {
        var follower = TranscriptFollower()
        follower.scrollStart = sample(visibleMinY: 600, contentHeight: 1000)
        follower.isUserScrolling = true
        follower.update(sample(visibleMinY: 577, contentHeight: 1030))
        XCTAssertTrue(follower.isFollowing, "23 points is below the escape distance")
        follower.update(sample(visibleMinY: 576, contentHeight: 1060))
        XCTAssertFalse(follower.isFollowing, "24 points reaches the escape distance")

        let bottom = sample(visibleMinY: 700, contentHeight: 1100)
        follower.update(bottom)
        XCTAssertFalse(follower.isFollowing, "the host waits for the scroll to end")
        follower.isUserScrolling = false
        follower.isRestoringHistory = true
        follower.update(bottom)
        XCTAssertFalse(follower.isFollowing, "an active restore holds off the re-pin")
        follower.isRestoringHistory = false
        follower.update(bottom)
        XCTAssertTrue(follower.isFollowing, "the same geometry re-pins once the restore clears")
    }
}

private struct TranscriptFollower {
    private(set) var isFollowing = true
    var isUserScrolling = false
    var isRestoringHistory = false
    var scrollStart = AgentTranscriptScrollMetrics()

    mutating func update(_ now: AgentTranscriptScrollMetrics) {
        let bottomCutoff: CGFloat = 1
        let runtime = AgentTranscriptScrollRuntimeState(
            armingState: isFollowing ? .armed : .disarmedAfterManualDetach,
            isPinnedToLiveBottom: isFollowing, isDetachedFromLiveBottom: !isFollowing,
            isUserInteractingWithScroll: isUserScrolling, isInteractionBlocked: false,
            isRehydrateRestoreActive: isRestoringHistory, isProgrammaticScrollInFlight: false,
            canScrollTowardHistory: now.visibleMinY > 0,
            canScrollTowardLiveBottom: now.distanceToBottom > bottomCutoff,
            distanceToBottom: now.distanceToBottom)

        if isFollowing {
            let intent = AgentTranscriptUserScrollIntentResolver.resolveFromCumulativeViewportMovement(
                visibleMinYDelta: now.visibleMinY - scrollStart.visibleMinY,
                visibleMinYThreshold: 4)
            let progress = AgentTranscriptViewportProgress(
                baselineDistanceToBottom: scrollStart.distanceToBottom,
                currentDistanceToBottom: now.distanceToBottom,
                baselineVisibleMinY: scrollStart.visibleMinY,
                currentVisibleMinY: now.visibleMinY)
            isFollowing = !AgentTranscriptAutoFollowRearmPolicy.shouldDetachFromLiveBottom(
                runtime: runtime, latestManualIntent: intent, progress: progress,
                minimumViewportEscapeDistance: 24,
                suppressGeometryDetach: isRestoringHistory, suppressRepinGraceDetach: false)
        } else if !isUserScrolling {
            isFollowing = AgentTranscriptAutoFollowRearmPolicy.shouldForceRepinDetachedAtActualBottom(
                runtime: runtime, actualBottomDistanceThreshold: bottomCutoff)
        }
    }
}

private func sample(visibleMinY: CGFloat, contentHeight: CGFloat) -> AgentTranscriptScrollMetrics {
    AgentTranscriptScrollMetrics(
        distanceToBottom: contentHeight - visibleMinY - 400, visibleMinY: visibleMinY,
        contentHeight: contentHeight, viewportHeight: 400)
}
