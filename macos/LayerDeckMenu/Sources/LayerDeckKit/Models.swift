import Foundation

// What LayerDeck's API sends. Every field except the ones that identify a printer is optional, so a newer or older
// LayerDeck never stops the app from showing what it can.

/// What a Qidi printer is doing besides printing (homing, heating, levelling, flushing, loading filament...).
/// Other printers don't report it, so everything about it is optional.
public struct PrinterPhase: Codable, Equatable {
    public var main: String?
    public var sub: String?
    public var step: Int?
    public var mainLabel: String?
    public var subLabel: String?
    public var busy: Bool?
    public var preparing: Bool?
    public var text: String?

    public var isBusy: Bool { busy ?? false }
    public var isPreparing: Bool { preparing ?? false }
    /// One short line for a pill: the step, or the stage while it is busy.
    public var line: String { (text ?? "").isEmpty ? (isBusy ? (mainLabel ?? "") : "") : (text ?? "") }
}

/// The steps a stage went through, for the checklist.
public struct Steps: Codable, Equatable {
    public struct Item: Codable, Equatable, Hashable {
        public var label: String
        public var step: Int?
        public var state: String
        public var isDone: Bool { state == "done" }
    }
    public var title: String?
    public var finished: Bool?
    public var steps: [Item]
}

/// Health and extras the printer's screen shows.
public struct Extras: Codable, Equatable {
    public struct Klippy: Codable, Equatable { public var state: String?; public var message: String? }
    public struct Sensor: Codable, Equatable { public var name: String; public var detected: Bool?; public var enabled: Bool? }
    public struct Detector: Codable, Equatable { public var enabled: Bool; public var sensitivity: String? }
    public struct AI: Codable, Equatable {
        public var foreignObject: Detector?
        public var spaghetti: Detector?
        public var error: String?
        public var count: Int?
    }
    public struct Leveling: Codable, Equatable { public var zTiltApplied: Bool?; public var meshProfile: String? }
    public struct Fan: Codable, Equatable { public var name: String; public var speed: Double? }
    public struct Light: Codable, Equatable { public var name: String; public var on: Bool }

    public var klippy: Klippy?
    public var filament: [Sensor]?
    public var ai: AI?
    public var leveling: Leveling?
    public var fans: [Fan]?
    public var lights: [Light]?
}

public struct Message: Codable, Equatable, Hashable {
    public var time: Double?
    public var text: String
    public var level: String?
}
struct MessagesReply: Codable { var messages: [Message] }

public struct Heater: Codable, Equatable {
    public var temp: Double?
    public var target: Double?
    public var power: Double?
}

public struct Job: Codable, Equatable {
    public var id: String?
    public var thumb: String?
    public var material: String?
    public var layerHeight: Double?
    public var estGrams: Double?
    public var extrudedGrams: Double?
    public var estTime: Double?
    public var remaining: Double?
    public var eta: Double?
    public var started: Double?
}

public struct SpoolBrief: Codable, Equatable {
    public var id: Int?
    public var name: String?
    public var material: String?
    public var colorName: String?
    public var colorHex: String?
    public var netG: Double?
    public var leftG: Double?
    public var pct: Double?
    public var tone: String?
    public var needG: Double?
    public var shortG: Double?

    /// "Polymaker PETG, Orange" style title.
    public var title: String {
        [name, material, colorName].compactMap { $0 }.filter { !$0.isEmpty && !$0.hasPrefix("#") }.joined(separator: " ")
    }
}

public struct LastPrint: Codable, Equatable {
    public var id: String?
    public var name: String?
    public var start: Double?
    public var group: String?
    public var grams: Double?
    public var duration: Double?
    public var thumb: String?
    public var material: String?
}

public struct Printer: Codable, Equatable, Identifiable {
    public var id: Int
    public var name: String
    public var color: String?
    public var status: String
    public var connected: Bool?
    public var error: String?
    public var progress: Double?
    public var filename: String?
    public var job: Job?
    public var layer: Double?
    public var totalLayers: Double?
    public var nozzle: Heater?
    public var bed: Heater?
    public var lastPrint: LastPrint?
    public var spool: SpoolBrief?
    public var phase: PrinterPhase?

    public var isPrinting: Bool { status == "printing" || status == "paused" }
}

struct PrintersReply: Codable { var printers: [Printer] }

/// /api/live for one printer: the same as the card, plus the chamber and the speed.
public struct Live: Codable, Equatable {
    public var state: String?
    public var printerId: Int?
    public var chamber: Heater?
    public var speedMms: Double?
    public var spool: SpoolBrief?
    public var phase: PrinterPhase?
    public var sequence: Steps?
    public var status: Extras?
}

struct AuthStatus: Codable { var enabled: Bool; var authenticated: Bool }
struct Health: Codable { var ok: Bool; var version: String? }
