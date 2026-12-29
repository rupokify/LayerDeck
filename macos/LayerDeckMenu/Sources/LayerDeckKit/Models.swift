import Foundation

// What LayerDeck's API sends. Every field except the ones that identify a printer is optional, so a newer or older
// LayerDeck never stops the app from showing what it can.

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
}

struct AuthStatus: Codable { var enabled: Bool; var authenticated: Bool }
struct Health: Codable { var ok: Bool; var version: String? }
