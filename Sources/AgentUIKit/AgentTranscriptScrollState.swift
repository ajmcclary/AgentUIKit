import Foundation
import CoreGraphics

/// A snapshot of the host's scroll state, passed to ``AgentTranscriptAutoFollowRearmPolicy``.
///
/// The host owns the live state and builds a new snapshot for each evaluation. Policies
/// only return answers: after a detach or re-pin answer, the host updates its own flags
/// and performs any scrolling. Nothing here observes changes, so evaluate again when a
/// flag clears as well as when geometry changes.
///
/// Following has two states. *Pinned* means the host keeps the newest output visible;
/// *detached* means the reader's position is left alone while output grows. Keep
/// ``isPinnedToLiveBottom`` and ``isDetachedFromLiveBottom`` opposite; the initializer
/// does not validate them.
public struct AgentTranscriptScrollRuntimeState: Sendable {
	/// The host's record of whether a manual detach has disarmed following.
	///
	/// Informational: the policies in this package decide from the other properties, so
	/// setting this alone neither stops nor resumes following.
	public let armingState: AgentTranscriptAutoFollowArmingState
	/// Whether the host is following new output. Required by both detach decisions.
	public let isPinnedToLiveBottom: Bool
	/// Whether the reader has left the live bottom. Required by the re-pin decision.
	public let isDetachedFromLiveBottom: Bool
	/// Whether a user scroll is in progress, as defined by the host (for example, whether
	/// momentum counts). Required to detach during a scroll. Clear it when the scroll ends,
	/// before evaluating the re-pin decision.
	public let isUserInteractingWithScroll: Bool
	/// Whether the host is temporarily refusing scroll-state changes from interaction.
	///
	/// Holds off the idle-boundary detach and the re-pin, but not
	/// ``AgentTranscriptAutoFollowRearmPolicy/shouldDetachFromLiveBottom(runtime:latestManualIntent:progress:minimumViewportEscapeDistance:suppressGeometryDetach:suppressRepinGraceDetach:)``;
	/// use that method's suppression arguments.
	public let isInteractionBlocked: Bool
	/// Whether the host is restoring saved history or its scroll position.
	///
	/// Set this until restored geometry has settled, so that a transient bottom position is
	/// not taken for the reader returning. It holds off the same decisions as
	/// ``isInteractionBlocked``.
	public let isRehydrateRestoreActive: Bool
	/// Whether a scroll started by the host is still moving the viewport.
	///
	/// Holds off the re-pin only. To keep the host's own movement from detaching, use the
	/// suppression arguments of the detach decision.
	public let isProgrammaticScrollInFlight: Bool
	/// Whether older content lies above the viewport. Informational: no policy in this
	/// package decides from it.
	public let canScrollTowardHistory: Bool
	/// Whether the scroll view can still move toward newer content.
	///
	/// Must be `false` to re-pin, in addition to ``distanceToBottom`` being within the
	/// cutoff. Derive it with a tolerance that agrees with that cutoff.
	public let canScrollTowardLiveBottom: Bool
	/// Points from the viewport's bottom edge to the end of the content; `0` at the live
	/// bottom. Grows when output is appended even if the reader does not move.
	public let distanceToBottom: CGFloat

	public init(
		armingState: AgentTranscriptAutoFollowArmingState,
		isPinnedToLiveBottom: Bool,
		isDetachedFromLiveBottom: Bool,
		isUserInteractingWithScroll: Bool,
		isInteractionBlocked: Bool,
		isRehydrateRestoreActive: Bool,
		isProgrammaticScrollInFlight: Bool,
		canScrollTowardHistory: Bool,
		canScrollTowardLiveBottom: Bool,
		distanceToBottom: CGFloat
	) {
		self.armingState = armingState
		self.isPinnedToLiveBottom = isPinnedToLiveBottom
		self.isDetachedFromLiveBottom = isDetachedFromLiveBottom
		self.isUserInteractingWithScroll = isUserInteractingWithScroll
		self.isInteractionBlocked = isInteractionBlocked
		self.isRehydrateRestoreActive = isRehydrateRestoreActive
		self.isProgrammaticScrollInFlight = isProgrammaticScrollInFlight
		self.canScrollTowardHistory = canScrollTowardHistory
		self.canScrollTowardLiveBottom = canScrollTowardLiveBottom
		self.distanceToBottom = distanceToBottom
	}

}

/// Viewport movement since the start of one user scroll.
///
/// Capture the baseline when the scroll begins and keep it until the scroll ends. Moving
/// the baseline on every sample hides slow scrolls that never cross a threshold in one step.
/// All values are in points.
public struct AgentTranscriptViewportProgress: Sendable {
	/// Distance to the live bottom when the scroll began. Carried for the host; the policies
	/// measure progress from the visible origin, which appended output does not change.
	public let baselineDistanceToBottom: CGFloat
	/// Distance to the live bottom now. Carried for the host, like ``baselineDistanceToBottom``.
	public let currentDistanceToBottom: CGFloat
	/// Top edge of the visible content when the scroll began.
	public let baselineVisibleMinY: CGFloat
	/// Top edge of the visible content now, in the same coordinate space as the baseline.
	/// Smaller than the baseline when the reader has moved toward history.
	public let currentVisibleMinY: CGFloat

	public init(
		baselineDistanceToBottom: CGFloat,
		currentDistanceToBottom: CGFloat,
		baselineVisibleMinY: CGFloat,
		currentVisibleMinY: CGFloat
	) {
		self.baselineDistanceToBottom = baselineDistanceToBottom
		self.currentDistanceToBottom = currentDistanceToBottom
		self.baselineVisibleMinY = baselineVisibleMinY
		self.currentVisibleMinY = currentVisibleMinY
	}

}

/// The host's record of whether following may resume. The host makes every transition;
/// see ``AgentTranscriptScrollRuntimeState/armingState``.
public enum AgentTranscriptAutoFollowArmingState: String, Codable, Sendable, Equatable {
    /// Following is active or may resume. Hosts return here when they re-pin.
    case armed
    /// The reader scrolled away. Hosts enter this state when they apply a detach answer.
    case disarmedAfterManualDetach
}

/// One sample of transcript geometry, in points.
///
/// Take all four values from the same layout pass. Vertical positions increase toward newer
/// content; convert first if the scroll view's document coordinates are not flipped.
public struct AgentTranscriptScrollMetrics: Equatable, Sendable {
    /// Distance from the viewport's bottom edge to the end of the content; `0` at the live bottom.
    public var distanceToBottom: CGFloat
    /// Top edge of the visible content. Decreases as the reader moves toward history.
    public var visibleMinY: CGFloat
    /// Total height of the transcript content. Used to recognize streaming growth and relayout.
    public var contentHeight: CGFloat
    /// Height of the visible area. Used to recognize resizing.
    public var viewportHeight: CGFloat
    /// Creates a sample. Omitted values are `0`, which describes an empty transcript rather than
    /// "unknown"; supply all four before comparing samples.
    public init(distanceToBottom: CGFloat = 0, visibleMinY: CGFloat = 0,
                contentHeight: CGFloat = 0, viewportHeight: CGFloat = 0) {
        self.distanceToBottom = distanceToBottom; self.visibleMinY = visibleMinY
        self.contentHeight = contentHeight; self.viewportHeight = viewportHeight
    }
}

/// The direction of a user's scroll, whether following is pinned or detached.
public enum DetachedManualScrollDirection: String, Equatable, Sendable {
    /// Toward older content.
    case towardHistory
    /// Toward the newest content. This is a direction, not proof of arrival, and does not re-pin.
    case towardLiveBottom
    /// No movement crossed the caller's threshold. Not a detach signal.
    case unknown
    /// An unlocalized label for logs and diagnostics.
    public var debugLabel: String { rawValue }
}
