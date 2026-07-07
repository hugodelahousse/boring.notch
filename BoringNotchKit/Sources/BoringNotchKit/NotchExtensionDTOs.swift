//
//  NotchExtensionDTOs.swift
//  BoringNotchKit
//
//  Codable payloads exchanged between boring.notch and extensions over XPC.
//

import Foundation

/// Priority bands for closed-notch activities. Host clamps extension requests
/// to at most `.notification`.
public enum NotchActivityPriorityDTO: Int, Codable, Sendable {
    case fallback = -50
    case ambient = 0
    case notification = 50
}

/// Request to present (or update) a closed-notch activity.
public struct NotchActivityRequest: Codable, Sendable {
    /// Stable identifier, unique within the extension.
    public var id: String
    public var priority: NotchActivityPriorityDTO
    /// Auto-withdraw after this many milliseconds; nil = persistent.
    public var durationMs: Int?
    /// Width in points of the content left of the notch.
    public var leftWidth: Double
    /// Width in points of the content right of the notch.
    public var rightWidth: Double
    /// Fallback text rendered by the host when remote scenes are unavailable
    /// (also used by hosts that render activities declaratively).
    public var leftText: String?
    public var rightText: String?
    /// SF Symbol names rendered by the host as declarative fallback.
    public var leftSymbol: String?
    public var rightSymbol: String?
    /// Prefer host-rendered text/symbols over remote scenes even when remote
    /// rendering is available. Lighter-weight for simple status content.
    public var prefersDeclarativeRendering: Bool

    public init(
        id: String,
        priority: NotchActivityPriorityDTO = .ambient,
        durationMs: Int? = nil,
        leftWidth: Double = 30,
        rightWidth: Double = 30,
        leftText: String? = nil,
        rightText: String? = nil,
        leftSymbol: String? = nil,
        rightSymbol: String? = nil,
        prefersDeclarativeRendering: Bool = false
    ) {
        self.id = id
        self.priority = priority
        self.durationMs = durationMs
        self.leftWidth = leftWidth
        self.rightWidth = rightWidth
        self.leftText = leftText
        self.rightText = rightText
        self.leftSymbol = leftSymbol
        self.rightSymbol = rightSymbol
        self.prefersDeclarativeRendering = prefersDeclarativeRendering
    }
}

/// A tab the extension contributes to the open notch.
public struct NotchTabInfo: Codable, Sendable {
    /// Globally unique tab id; prefix with the extension bundle id.
    public var id: String
    public var label: String
    /// SF Symbol name for the tab strip.
    public var icon: String
    /// Requested open-notch panel height in points; host clamps.
    public var panelHeight: Double?

    public init(id: String, label: String, icon: String, panelHeight: Double? = nil) {
        self.id = id
        self.label = label
        self.icon = icon
        self.panelHeight = panelHeight
    }
}

/// Host state pushed to extensions whenever it changes.
public struct NotchHostContext: Codable, Sendable {
    public var notchState: String        // "open" | "closed"
    public var closedNotchWidth: Double
    public var closedNotchHeight: Double
    public var screenUUID: String
    public var hostVersion: String

    public init(
        notchState: String,
        closedNotchWidth: Double,
        closedNotchHeight: Double,
        screenUUID: String,
        hostVersion: String
    ) {
        self.notchState = notchState
        self.closedNotchWidth = closedNotchWidth
        self.closedNotchHeight = closedNotchHeight
        self.screenUUID = screenUUID
        self.hostVersion = hostVersion
    }
}
