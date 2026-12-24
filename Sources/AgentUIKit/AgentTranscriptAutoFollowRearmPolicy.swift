import Foundation
import CoreGraphics

/// Decides when a transcript stops following live output and when it resumes.
///
/// Each method is a synchronous function of its arguments, with no stored state, so it can
/// be called from any isolation. The host applies a `true` answer by updating its own state;
/// `false` means leave the current state unchanged, not do the opposite.
///
/// Distances and thresholds are in points, and thresholds are inclusive.
public enum AgentTranscriptAutoFollowRearmPolicy {
	/// Decides whether the current user scroll should stop following.
	///
	/// The reader must be pinned, scrolling, heading toward history, and at least
	/// `minimumViewportEscapeDistance` above where the scroll began. Growth in
	/// distance to bottom alone never detaches, so streaming output does not stop following.
	///
	/// This decision does not consult the blocked, restore, or programmatic-scroll flags in
	/// `runtime`. Pass a suppression argument when those should hold the current state.
	///
	/// - Parameters:
	///   - runtime: The host's state for this evaluation.
	///   - latestManualIntent: The latest direction from ``AgentTranscriptUserScrollIntentResolver``.
	///   - progress: Movement since this scroll began.
	///   - minimumViewportEscapeDistance: Upward movement needed to detach. Zero or a negative
	///     value disables detaching.
	///   - suppressGeometryDetach: Pass `true` while geometry is not trustworthy evidence of the
	///     reader's intent, such as during restoration or a programmatic scroll.
	///   - suppressRepinGraceDetach: Pass `true` during any grace period the host applies after
	///     re-pinning. The host does the timing.
	/// - Returns: `true` if the host should mark the transcript detached.
	public static func shouldDetachFromLiveBottom(
		runtime: AgentTranscriptScrollRuntimeState,
		latestManualIntent: DetachedManualScrollDirection,
		progress: AgentTranscriptViewportProgress,
		minimumViewportEscapeDistance: CGFloat,
		suppressGeometryDetach: Bool,
		suppressRepinGraceDetach: Bool
	) -> Bool {
		guard runtime.isPinnedToLiveBottom,
			runtime.isUserInteractingWithScroll,
			latestManualIntent == .towardHistory,
			!suppressGeometryDetach,
			!suppressRepinGraceDetach
		else {
			return false
		}
		return AgentTranscriptScrollProgressPolicy.hasTowardHistoryViewportEscape(
			progress: progress,
			visibleMinYThreshold: minimumViewportEscapeDistance
		)
	}

	/// Decides whether to detach when a run finishes, for a reader who had started to scroll
	/// away without yet detaching.
	///
	/// Unlike the decision made during a scroll, this one does not require the scroll to be in
	/// progress, and it returns `false` while interaction is blocked or history is being restored.
	///
	/// - Parameters:
	///   - runtime: The host's state for this evaluation.
	///   - idleTransitionArmed: Whether the host is handling a running-to-idle transition. The host
	///     sets this and clears it so that one transition is not handled twice.
	///   - hasTowardHistoryManualIntent: Whether the reader scrolled toward history.
	///   - progress: Movement since that scroll began.
	///   - minimumEscapeDistance: Upward movement needed to detach. Zero or a negative value
	///     disables detaching.
	/// - Returns: `true` if the host should mark the transcript detached.
	public static func shouldDetachFromLiveBottomAfterRunBecomesIdle(
		runtime: AgentTranscriptScrollRuntimeState,
		idleTransitionArmed: Bool,
		hasTowardHistoryManualIntent: Bool,
		progress: AgentTranscriptViewportProgress,
		minimumEscapeDistance: CGFloat
	) -> Bool {
		guard runtime.isPinnedToLiveBottom,
			!runtime.isDetachedFromLiveBottom,
			idleTransitionArmed,
			hasTowardHistoryManualIntent,
			minimumEscapeDistance > 0,
			!runtime.isInteractionBlocked,
			!runtime.isRehydrateRestoreActive
		else {
			return false
		}
		return AgentTranscriptScrollProgressPolicy.hasTowardHistoryViewportEscape(
			progress: progress,
			visibleMinYThreshold: minimumEscapeDistance
		)
	}

	/// Decides whether a detached reader has returned to the live bottom.
	///
	/// Returns `false` while interaction is blocked, history is being restored, or a programmatic
	/// scroll is in flight, even at the bottom. That answer is not queued: evaluate again with
	/// fresh geometry when the condition clears, or the transcript stays detached.
	///
	/// Call this only once the user's scroll gesture has ended, with
	/// ``AgentTranscriptScrollRuntimeState/isUserInteractingWithScroll`` `false`. Re-pinning during
	/// a gesture takes the scroll position away from the reader.
	///
	/// - Parameters:
	///   - runtime: The host's state for this evaluation.
	///   - actualBottomDistanceThreshold: The greatest distance to bottom that counts as arrived.
	///     Keep it small, enough to absorb rounding, so that a reader near the bottom is not
	///     pulled down.
	/// - Returns: `true` if the host should resume following: mark the transcript pinned and
	///   re-arm it.
	public static func shouldForceRepinDetachedAtActualBottom(
		runtime: AgentTranscriptScrollRuntimeState,
		actualBottomDistanceThreshold: CGFloat
	) -> Bool {
		guard runtime.isDetachedFromLiveBottom,
			!runtime.isPinnedToLiveBottom,
			runtime.distanceToBottom <= actualBottomDistanceThreshold,
			!runtime.canScrollTowardLiveBottom,
			!runtime.isUserInteractingWithScroll,
			!runtime.isInteractionBlocked,
			!runtime.isRehydrateRestoreActive,
			!runtime.isProgrammaticScrollInFlight
		else {
			return false
		}
		return true
	}
}
