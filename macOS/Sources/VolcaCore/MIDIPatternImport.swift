import Foundation

/// Convert a MIDI clip into Volca-sized sections. Pitch, velocity, pan and
/// sub-step delay are written using the documented part motion fields.
public struct MIDIPatternImport: Sendable {
    public enum Mapping: String, CaseIterable, Identifiable, Sendable {
        case samplerTracks = "Sampler tracks"
        case drumNotes = "Drum notes"
        public var id: Self { self }
    }

    public enum Timing: String, CaseIterable, Identifiable, Sendable {
        case preserve = "Preserve timing"
        case quantize = "Quantize to 1/16"
        public var id: Self { self }
    }

    public struct LaneID: Hashable, Sendable {
        public let track: Int
        public let channel: UInt8
        public let note: UInt8?
    }

    public struct Lane: Identifiable, Sendable {
        public let id: LaneID
        public let name: String
        public let count: Int
        var preferredPart: Int?
        var preferredSample: Int?

        public var label: String {
            let channel = Int(id.channel) + 1
            let note = id.note.map { " · Note \($0)" } ?? ""
            return "T\(id.track + 1) · Ch \(channel)\(note) · \(name)"
        }
    }

    public struct Assignment: Equatable, Sendable {
        public var lane: LaneID?
        public var sampleSlot: Int?
        public var rootNote: Int

        public init(lane: LaneID? = nil, sampleSlot: Int? = nil, rootNote: Int = 60) {
            self.lane = lane
            self.sampleSlot = sampleSlot
            self.rootNote = rootNote
        }
    }

    public struct Summary: Equatable, Sendable {
        public var hits = 0
        public var merged = 0
        public var unmapped = 0
        public var outsideSections = 0
        public var timingAdjusted = 0
        public var delayed = 0
        public var pitchClamped = 0
    }

    public struct Conversion: Sendable {
        public let patterns: [VolcaPattern]
        public let summary: Summary
    }

    private struct Hit: Sendable {
        let step: Int
        let delay: Int
        let note: MIDIImportSequence.Note
        let adjusted: Bool
    }

    public let sequence: MIDIImportSequence
    public let mapping: Mapping
    public let timing: Timing
    public let lanes: [Lane]
    public let stepCount: Int
    private let sections: [Int: [LaneID: [Hit]]]

    public var sectionCount: Int { (stepCount + 15) / 16 }

    public static func suggestedMapping(for sequence: MIDIImportSequence) -> Mapping {
        // A GM or exported drum-rack file uses channel 10. Other single-channel
        // drum files can be switched to drum-note lanes in the review sheet.
        guard !sequence.notes.isEmpty, sequence.notes.allSatisfy({ $0.channel == 9 }) else { return .samplerTracks }
        // A standalone pitched part 10 also uses channel 10. Its exported
        // track name lets us distinguish it from VolcaSample's drum-rack pads.
        let mismatchedExportedPad = sequence.notes.contains { note in
            let words = sequence.trackNames[note.track].split(separator: " ")
            guard words.count >= 4, words[0].lowercased() == "part", let part = Int(words[1]),
                  (1...10).contains(part), words[2] == "-" else { return false }
            return Int(note.pitch) != 35 + part
        }
        return mismatchedExportedPad ? .samplerTracks : .drumNotes
    }

    public init(sequence: MIDIImportSequence, mapping: Mapping, timing: Timing) {
        self.sequence = sequence
        self.mapping = mapping
        self.timing = timing
        let ppq = sequence.ticksPerQuarter
        var grouped: [LaneID: [Hit]] = [:]
        var pages: [Int: [LaneID: [Hit]]] = [:]
        var length = max(1, (sequence.endTick * 4 + ppq - 1) / ppq)
        for note in sequence.notes {
            let numerator = note.tick * 4
            var step = numerator / ppq
            var delay = 0
            if timing == .preserve {
                delay = ((numerator % ppq) * 127 + ppq / 2) / ppq
                // A full-step delay belongs to the next step instead of a
                // trigger that could be cut off at the sequence boundary.
                if delay == 127 { step += 1; delay = 0 }
            } else {
                step = (numerator + ppq / 2) / ppq
            }
            length = max(length, step + 1)
            let id = LaneID(track: note.track, channel: note.channel, note: mapping == .drumNotes ? note.pitch : nil)
            let hit = Hit(step: step % 16, delay: delay, note: note,
                          adjusted: numerator * 127 != (step * 127 + delay) * ppq)
            grouped[id, default: []].append(hit)
            pages[step / 16, default: [:]][id, default: []].append(hit)
        }
        let ids = grouped.keys.sorted {
            if $0.track != $1.track { return $0.track < $1.track }
            if $0.channel != $1.channel { return $0.channel < $1.channel }
            return ($0.note ?? 0) < ($1.note ?? 0)
        }
        lanes = ids.map { id in
            let trackName = sequence.trackNames[id.track]
            let words = trackName.split(separator: " ")
            let exportedPart = words.count >= 4 && words[0].lowercased() == "part" ? Int(words[1]) : nil
            let exportedSample = exportedPart != nil && words[2] == "-" ? Int(words[3]) : nil
            let preferredPart: Int?
            if let exportedPart, (1...10).contains(exportedPart) {
                preferredPart = exportedPart - 1
            } else if mapping == .drumNotes, let note = id.note, (36...45).contains(note) {
                preferredPart = Int(note) - 36
            } else if mapping == .samplerTracks, id.channel < 10 {
                preferredPart = Int(id.channel)
            } else {
                preferredPart = nil
            }
            return Lane(id: id, name: trackName.isEmpty ? "Track \(id.track + 1)" : trackName,
                        count: grouped[id]?.count ?? 0, preferredPart: preferredPart, preferredSample: exportedSample)
        }
        sections = pages
        stepCount = length
    }

    public func steps(in section: Int) -> Int {
        max(0, min(16, stepCount - section * 16))
    }

    public func noteCount(in section: Int, lane: LaneID) -> Int {
        sections[section]?[lane]?.count ?? 0
    }

    public func stepMask(in section: Int, lane: LaneID) -> UInt16 {
        (sections[section]?[lane] ?? []).reduce(0) { $0 | (UInt16(1) << $1.step) }
    }

    public func defaultAssignments(template: VolcaPattern, samples: [VolcaSample], sections selected: Range<Int>) -> [Assignment] {
        let available = Set(samples.filter { !$0.isEmpty }.map(\.id))
        var assignments = template.tracks.map { track in
            Assignment(sampleSlot: available.contains(track.sampleIndex) ? track.sampleIndex : nil)
        }
        let relevant = lanes.filter { lane in selected.contains { noteCount(in: $0, lane: lane.id) > 0 } }
        var deferred: [Lane] = []
        func assign(_ lane: Lane, to part: Int) {
            assignments[part].lane = lane.id
            if let slot = lane.preferredSample, available.contains(slot) { assignments[part].sampleSlot = slot }
        }
        for lane in relevant {
            if let part = lane.preferredPart, assignments[part].lane == nil { assign(lane, to: part) }
            else { deferred.append(lane) }
        }
        for lane in deferred {
            guard let part = assignments.firstIndex(where: { $0.lane == nil }) else { break }
            assign(lane, to: part)
        }
        return assignments
    }

    /// Preflight every target before returning anything. Nothing here mutates
    /// the library or communicates with the instrument.
    public func convert(sections selected: Range<Int>, targets: [VolcaPattern], assignments: [Assignment],
                        samples: [VolcaSample]) throws -> Conversion {
        guard !selected.isEmpty, selected.lowerBound >= 0, selected.upperBound <= sectionCount,
              targets.count == selected.count, let template = targets.first, assignments.count == 10,
              Set(targets.map(\.id)).count == targets.count else { throw MIDIImportError.invalidSelection }
        let mapped = assignments.compactMap(\.lane)
        guard Set(mapped).count == mapped.count else { throw MIDIImportError.duplicateLane }
        let available = Set(samples.filter { !$0.isEmpty }.map(\.id))
        let selectedNoteCount = selected.reduce(0) { sum, page in sum + (sections[page]?.values.reduce(0) { $0 + $1.count } ?? 0) }
        var mappedCount = 0
        for (part, assignment) in assignments.enumerated() {
            guard let lane = assignment.lane else { continue }
            guard lanes.contains(where: { $0.id == lane }), (0...127).contains(assignment.rootNote) else { throw MIDIImportError.invalidSelection }
            let count = selected.reduce(0) { $0 + noteCount(in: $1, lane: lane) }
            mappedCount += count
            if count > 0 {
                guard let slot = assignment.sampleSlot, available.contains(slot) else { throw MIDIImportError.missingSample(part) }
            }
        }
        var summary = Summary()
        summary.outsideSections = sequence.notes.count - selectedNoteCount
        summary.unmapped = selectedNoteCount - mappedCount
        var output: [VolcaPattern] = []
        for (page, target) in zip(selected, targets) {
            var edit = PatternEdit(target)
            edit.clearHits()
            for step in 0..<16 { try edit.setActiveStep(step, enabled: step < steps(in: page)) }
            try edit.rename(patternName(page: page))
            for part in 0..<10 {
                try edit.clearMotion(part: part)
                let assignment = assignments[part]
                guard let lane = assignment.lane, let slot = assignment.sampleSlot, available.contains(slot) else { continue }
                // Use the first destination as the common sound template for
                // every imported section, so adjacent patterns change rhythm
                // rather than unexpectedly changing the kit or effects.
                try edit.copySoundSettings(from: template, part: part)
                try edit.setSample(part: part, slot: slot)
                try edit.setFlag(.enabled, part: part, enabled: true)
                try edit.setFlag(.motion, part: part, enabled: false)
                try edit.setParameter(.triggerDelay, part: part, value: 0)
                if mapping == .samplerTracks {
                    try edit.setSpeedMode(.chromatic, part: part)
                    try edit.setParameter(.speed, part: part, value: 0)
                }
                let hits = sections[page]?[lane] ?? []
                let byStep = Dictionary(grouping: hits, by: \.step)
                for (step, collisions) in byStep.sorted(by: { $0.key < $1.key }) {
                    // A Volca part can trigger once per step. Keep the
                    // highest-velocity hit, preferring the earlier onset on ties.
                    let hit = collisions.max {
                        if $0.note.velocity != $1.note.velocity { return $0.note.velocity < $1.note.velocity }
                        return $0.note.tick > $1.note.tick
                    }!
                    summary.merged += collisions.count - 1
                    summary.hits += 1
                    if hit.adjusted { summary.timingAdjusted += 1 }
                    if hit.delay != 0 { summary.delayed += 1 }
                    try edit.setHit(part: part, step: step, enabled: true)
                    try edit.setStepMotion(.level, part: part, step: step, value: Int(hit.note.velocity))
                    try edit.setStepMotion(.triggerDelay, part: part, step: step, value: hit.delay)
                    if let pan = hit.note.pan {
                        try edit.setStepMotion(.pan, part: part, step: step, value: Int(pan) - 64)
                    }
                    if mapping == .samplerTracks {
                        let pitch = Int(hit.note.pitch) - assignment.rootNote
                        let bounded = max(-24, min(24, pitch))
                        if bounded != pitch { summary.pitchClamped += 1 }
                        try edit.setStepMotion(.speed, part: part, step: step, value: bounded)
                    }
                }
            }
            output.append(try edit.pattern())
        }
        return Conversion(patterns: output, summary: summary)
    }

    private func patternName(page: Int) -> String {
        let clean = String(String.UnicodeScalarView(sequence.name.unicodeScalars.filter { (32...126).contains($0.value) }))
            .trimmingCharacters(in: .whitespaces)
        let name = clean.isEmpty ? "MIDI Import" : clean
        let suffix = sectionCount > 1 ? " \(page + 1)" : ""
        return String(name.prefix(32 - suffix.count)) + suffix
    }
}
