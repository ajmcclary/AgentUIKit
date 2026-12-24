import Foundation
import CoreGraphics

/// Classifies a user's scroll direction from geometry or velocity.
///
/// Use ``resolvePinnedLiveBottomFollowIntent(distanceDelta:visibleMinYDelta:distanceThreshold:visibleMinYThreshold:)``
/// while following, the `distanceDelta` form of `resolve` while detached, and
/// ``resolveFromCumulativeViewportMovement(visibleMinYDelta:visibleMinYThreshold:)`` for scrolls too
/// slow to register between samples. Deltas are new minus old, in points.
///
/// Pass positive thresholds; they are inclusive, so zero classifies a stationary sample as
/// movement. The functions are stateless and can be called from any isolation.
public enum AgentTranscriptUserScrollIntentResolver {
	/// Resolves manual scroll direction from viewport movement plus an already-sanitized
	/// distance-to-bottom delta. Callers must zero `distanceDelta` when content or
	/// viewport size changed, because raw distance-to-bottom also includes relayout.
	public static func resolve(
		distanceDelta: CGFloat,
		visibleMinYDelta: CGFloat,
		distanceThreshold: CGFloat,
		visibleMinYThreshold: CGFloat
	) -> DetachedManualScrollDirection {
		if distanceDelta >= distanceThreshold || visibleMinYDelta <= -visibleMinYThreshold {
			return .towardHistory
		}
		if distanceDelta <= -distanceThreshold || visibleMinYDelta >= visibleMinYThreshold {
			return .towardLiveBottom
		}
		return .unknown
	}

	/// Variant used while logically pinned to live bottom. Distance-only growth is
	/// never accepted as upward escape, but sanitized distance shrink can still
	/// indicate motion back toward the live bottom.
	public static func resolvePinnedLiveBottomFollowIntent(
		distanceDelta: CGFloat,
		visibleMinYDelta: CGFloat,
		distanceThreshold: CGFloat,
		visibleMinYThreshold: CGFloat
	) -> DetachedManualScrollDirection {
		if visibleMinYDelta <= -visibleMinYThreshold {
			return .towardHistory
		}
		if distanceDelta <= -distanceThreshold || visibleMinYDelta >= visibleMinYThreshold {
			return .towardLiveBottom
		}
		return .unknown
	}

	/// Classifies direction from scroll velocity, for use before geometry has moved enough.
	///
	/// - Parameters:
	///   - verticalVelocity: Positive toward history, negative toward the live bottom. Negate the
	///     value if the event source uses the opposite sign.
	///   - minimumMagnitude: The smallest speed to classify, in the same unit as
	///     `verticalVelocity`. Defaults to `1`; choose a value suited to that unit.
	/// - Returns: The direction, or ``DetachedManualScrollDirection/unknown`` below the minimum.
	public static func resolve(
		verticalVelocity: CGFloat,
		minimumMagnitude: CGFloat = 1
	) -> DetachedManualScrollDirection {
		guard abs(verticalVelocity) >= minimumMagnitude else {
			return .unknown
		}
		return verticalVelocity > 0 ? .towardHistory : .towardLiveBottom
	}

	/// Fallback for short/slow gestures where no single geometry callback crosses
	/// the frame-delta threshold, but cumulative viewport movement from the scroll
	/// session baseline clearly indicates user intent. Uses only viewport origin so
	/// content-height relayout cannot masquerade as intent.
	public static func resolveFromCumulativeViewportMovement(
		visibleMinYDelta: CGFloat,
		visibleMinYThreshold: CGFloat
	) -> DetachedManualScrollDirection {
		if visibleMinYDelta <= -visibleMinYThreshold {
			return .towardHistory
		}
		if visibleMinYDelta >= visibleMinYThreshold {
			return .towardLiveBottom
		}
		return .unknown
	}
}

/// Separates movement of the viewport from changes in the content around it.
///
/// Distances and thresholds are in points. The functions are stateless and can be called from
/// any isolation.
public enum AgentTranscriptScrollProgressPolicy {
	/// Returns the change in distance to bottom that can be attributed to scrolling.
	///
	/// Use the result as the `distanceDelta` for ``AgentTranscriptUserScrollIntentResolver``. While
	/// output streams, most samples include a height change and yield `0`; the visible origin is
	/// then the evidence of movement.
	///
	/// - Parameters:
	///   - oldMetrics: The previous sample.
	///   - newMetrics: The current sample.
	///   - layoutMutationThreshold: The content or viewport height change, in either direction, at
	///     which the distance is discarded. Must be positive; otherwise every delta is discarded.
	/// - Returns: New minus old distance (positive away from the bottom), or `0` if either height
	///   changed by at least the threshold.
	public static func effectiveDistanceDeltaForManualScroll(
		oldMetrics: AgentTranscriptScrollMetrics,
		newMetrics: AgentTranscriptScrollMetrics,
		layoutMutationThreshold: CGFloat
	) -> CGFloat {
		let contentHeightDelta = abs(newMetrics.contentHeight - oldMetrics.contentHeight)
		let viewportHeightDelta = abs(newMetrics.viewportHeight - oldMetrics.viewportHeight)
		guard contentHeightDelta < layoutMutationThreshold,
			viewportHeightDelta < layoutMutationThreshold
		else {
			return 0
		}
		return newMetrics.distanceToBottom - oldMetrics.distanceToBottom
	}

	/// Returns whether the visible origin has moved far enough toward history to leave the live
	/// bottom, regardless of how much output was appended.
	///
	/// - Parameters:
	///   - progress: Movement since the scroll began.
	///   - visibleMinYThreshold: Upward movement needed, inclusive. Zero or a negative value never
	///     counts as an escape.
	public static func hasTowardHistoryViewportEscape(
		progress: AgentTranscriptViewportProgress,
		visibleMinYThreshold: CGFloat
	) -> Bool {
		guard visibleMinYThreshold > 0 else { return false }
		let visibleMinYDecrease = progress.baselineVisibleMinY - progress.currentVisibleMinY
		return visibleMinYDecrease >= visibleMinYThreshold
	}

	/// Returns whether the visible origin has moved far enough in the given direction to be more
	/// than noise.
	///
	/// - Parameters:
	///   - direction: The direction to test. ``DetachedManualScrollDirection/unknown`` accepts
	///     movement either way.
	///   - progress: Movement since the scroll began.
	///   - distanceThreshold: Ignored. Distance to bottom also changes when content is laid out
	///     again, so only the visible origin is measured.
	///   - visibleMinYThreshold: Movement needed, inclusive. Pass a positive value; zero accepts a
	///     stationary viewport.
	public static func hasMeaningfulManualProgress(
		direction: DetachedManualScrollDirection,
		progress: AgentTranscriptViewportProgress,
		distanceThreshold _: CGFloat,
		visibleMinYThreshold: CGFloat
	) -> Bool {
		let visibleMinYDelta = progress.currentVisibleMinY - progress.baselineVisibleMinY

		switch direction {
		case .towardHistory:
			return visibleMinYDelta <= -visibleMinYThreshold
		case .towardLiveBottom:
			return visibleMinYDelta >= visibleMinYThreshold
		case .unknown:
			return abs(visibleMinYDelta) >= visibleMinYThreshold
		}
	}
}
