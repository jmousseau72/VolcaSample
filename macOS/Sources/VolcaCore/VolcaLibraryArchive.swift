import CryptoKit
import Foundation

public enum VolcaLibraryArchiveError: LocalizedError, Equatable {
    case incomplete
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .incomplete: "A complete library requires all 200 sample slots, their audio, and all 16 patterns. Finish downloading any missing audio before saving."
        case .invalid(let reason): "Invalid Volca Sample 2 library. \(reason)"
        }
    }
}

/// Native reader/writer for the .vlcspllib format shared by the official KORG librarian
/// and VolcaDesk's existing Windows and web applications.
public enum VolcaLibraryArchive {
    public static let fileExtension = "vlcspllib"
    static let maximumLocalAudioBytes = 256 * 1024 * 1024

    public static func read(from url: URL) throws -> VolcaLibrary {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard (22...LibraryZIP.maximumArchiveBytes).contains(size) else { throw VolcaLibraryArchiveError.invalid("Invalid file size.") }
        return try decode(Data(contentsOf: url))
    }

    public static func write(_ library: VolcaLibrary, to url: URL) throws {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let data = try encode(library)
        // Verify the entire serialized library before committing it atomically to disk.
        let roundTrip = try decode(data)
        guard library.sameContents(as: roundTrip), library.libraryID == roundTrip.libraryID else { throw VolcaLibraryArchiveError.invalid("Saved library verification failed.") }
        try data.write(to: url, options: .atomic)
    }

    public static func encode(_ library: VolcaLibrary) throws -> Data {
        guard library.isComplete, library.audioBytes <= maximumLocalAudioBytes else { throw VolcaLibraryArchiveError.incomplete }
        var entries: [LibraryZIP.Entry] = []
        let contents = XMLElement(name: "Contents")
        for (name, value) in [("NumProgramData", "16"), ("NumSampleData", "200"), ("NumPresetInformation", "0")] {
            contents.addAttribute(XMLNode.attribute(withName: name, stringValue: value) as! XMLNode)
        }
        for pattern in library.patterns {
            let binary = Data(pattern.raw)
            let key = programKey(pattern.id)
            let metadata = XMLElement(name: "ProgramInformation")
            addFields([("Name", pattern.name), ("Comment", comment(library, pattern.id)), ("MD5", checksum(binary))], to: metadata)
            entries.append(.init(name: key + "_bin", data: binary))
            entries.append(.init(name: key + "_info", data: xml(metadata)))
            addManifestItem(type: "Program", key: key, to: contents)
        }
        for sample in library.samples {
            let binary = Data(sample.pcm)
            let key = sampleKey(sample.id)
            let metadata = XMLElement(name: "SampleInformation")
            let notes = library.sampleNotes[sample.id]
            addFields([("Name", sample.isEmpty ? "" : sample.header.name), ("Author", notes?.author ?? ""),
                       ("Comment", notes?.comment ?? ""), ("MD5", checksum(binary)),
                       ("Length", String(sample.header.frameCount)), ("Level", String(sample.isEmpty ? 0 : sample.header.level)),
                       ("Speed", String(sample.isEmpty ? 0 : sample.header.speed))], to: metadata)
            if !sample.isEmpty { entries.append(.init(name: key + "_bin", data: binary)) }
            entries.append(.init(name: key + "_info", data: xml(metadata)))
            addManifestItem(type: "Sample", key: key, to: contents)
        }
        let root = XMLElement(name: "KorgMSLibrarian_Data")
        addFields([("Product", "volca sample 2")], to: root)
        root.addChild(contents)
        entries.append(.init(name: "FileInformation.xml", data: xml(root)))
        return try LibraryZIP.encode(entries)
    }

    public static func decode(_ data: Data) throws -> VolcaLibrary {
        let keys = (0..<200).map(sampleKey) + (0..<16).map(programKey)
        let allowed = Set(["FileInformation.xml"] + keys.flatMap { [$0 + "_info", $0 + "_bin"] })
        let files = try LibraryZIP.decode(data, allowed: allowed)
        let manifest = try metadata(files["FileInformation.xml"], root: "KorgMSLibrarian_Data", label: "FileInformation.xml")
        let contents = try field(manifest, "Contents")
        guard try text(manifest, "Product") == "volca sample 2",
              contents.attribute(forName: "NumProgramData")?.stringValue == "16",
              contents.attribute(forName: "NumSampleData")?.stringValue == "200" else {
            throw VolcaLibraryArchiveError.invalid("The file is not a complete Volca Sample 2 library.")
        }
        let sampleItems = contents.elements(forName: "SampleData")
        let programItems = contents.elements(forName: "ProgramData")
        guard sampleItems.count == 200, programItems.count == 16 else { throw VolcaLibraryArchiveError.incomplete }
        var samples: [VolcaSample] = []
        var patterns: [VolcaPattern] = []
        var notes: [Int: VolcaLibrary.SampleNotes] = [:]
        var comments: [Int: String] = [:]
        var libraryID: String?
        var totalBytes = 0
        for (index, item) in sampleItems.enumerated() {
            try Task.checkCancellation()
            let key = sampleKey(index)
            let meta = try entryMetadata(files, manifestItem: item, key: key, type: "Sample")
            let frameCount = try number(meta, "Length", max: VolcaLibrary.maximumAudioBytes / 2)
            let binary = files[key + "_bin"]
            guard frameCount == 0 ? binary == nil : binary?.count == frameCount * 2 else {
                throw VolcaLibraryArchiveError.invalid("Incorrect sample length in slot \(index).")
            }
            let pcm = binary ?? Data()
            totalBytes += pcm.count
            guard totalBytes <= maximumLocalAudioBytes, try checksumMatches(meta, pcm) else {
                throw VolcaLibraryArchiveError.invalid("Invalid sample checksum or capacity in slot \(index).")
            }
            if frameCount == 0 {
                samples.append(try .empty(slot: index))
            } else {
                let name = try text(meta, "Name")
                let header = try VolcaSampleHeader(name: name, frameCount: frameCount,
                                                   level: UInt16(number(meta, "Level", max: 65535)),
                                                   speed: UInt16(number(meta, "Speed", max: 65535)))
                samples.append(try VolcaSample(id: index, header: header, pcm: Array(pcm)))
            }
            let author = meta.elements(forName: "Author").first?.stringValue ?? ""
            let comment = meta.elements(forName: "Comment").first?.stringValue ?? ""
            if !author.isEmpty || !comment.isEmpty { notes[index] = .init(author: author, comment: comment) }
        }
        for (index, item) in programItems.enumerated() {
            let key = programKey(index)
            let meta = try entryMetadata(files, manifestItem: item, key: key, type: "Program")
            guard let binary = files[key + "_bin"], try checksumMatches(meta, binary) else {
                throw VolcaLibraryArchiveError.invalid("Invalid pattern checksum in slot \(index + 1).")
            }
            patterns.append(try VolcaPattern(id: index, raw: Array(binary)))
            var comment = meta.elements(forName: "Comment").first?.stringValue ?? ""
            if index == 0, let tag = comment.range(of: idTag + "[0-9A-F]{12}$", options: .regularExpression) {
                libraryID = String(comment[tag].suffix(12))
                comment = String(comment[..<tag.lowerBound])
                if comment.hasSuffix(" ") { comment.removeLast() }
            }
            if !comment.isEmpty { comments[index] = comment }
        }
        guard files.count == 233 + samples.filter({ !$0.isEmpty }).count else { throw VolcaLibraryArchiveError.invalid("Unexpected library contents.") }
        return VolcaLibrary(samples: samples, patterns: patterns, sampleNotes: notes, patternComments: comments, libraryID: libraryID)
    }

    /// The library's ID ends the first pattern's comment. KORG's format has no field for one,
    /// and a comment is free text that its librarian and VolcaDesk accept.
    private static let idTag = "VolcaSample ID "

    private static func comment(_ library: VolcaLibrary, _ index: Int) -> String {
        let comment = library.patternComments[index] ?? ""
        guard index == 0 else { return comment }
        return comment + (comment.isEmpty ? "" : " ") + idTag + library.libraryID
    }

    private static func sampleKey(_ index: Int) -> String { String(format: "Smpl_%03d.smpl", index) }
    private static func programKey(_ index: Int) -> String { String(format: "Prog_%03d.prog", index) }

    private static func checksum(_ bytes: Data) -> String {
        bytes.isEmpty ? "" : Insecure.MD5.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    private static func checksumMatches(_ info: XMLElement, _ bytes: Data) throws -> Bool {
        try text(info, "MD5").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == checksum(bytes)
    }

    private static func metadata(_ data: Data?, root: String, label: String) throws -> XMLElement {
        guard let data, let source = String(data: data, encoding: .utf8),
              !source.localizedCaseInsensitiveContains("<!DOCTYPE"), !source.localizedCaseInsensitiveContains("<!ENTITY") else {
            throw VolcaLibraryArchiveError.invalid("Missing or invalid metadata for \(label).")
        }
        let document = try XMLDocument(data: data, options: .nodeLoadExternalEntitiesNever)
        guard let element = document.rootElement(), element.name == root else { throw VolcaLibraryArchiveError.invalid("Invalid metadata for \(label).") }
        return element
    }

    private static func field(_ root: XMLElement, _ name: String) throws -> XMLElement {
        let matches = root.elements(forName: name)
        guard matches.count == 1 else { throw VolcaLibraryArchiveError.invalid("Missing or duplicate \(name) field.") }
        return matches[0]
    }

    private static func text(_ root: XMLElement, _ name: String) throws -> String { try field(root, name).stringValue ?? "" }

    private static func number(_ root: XMLElement, _ name: String, max: Int) throws -> Int {
        let value = try text(root, name).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.utf8.allSatisfy({ (48...57).contains($0) }), let result = Int(value), (0...max).contains(result) else {
            throw VolcaLibraryArchiveError.invalid("Invalid \(name) value.")
        }
        return result
    }

    private static func entryMetadata(_ files: [String: Data], manifestItem: XMLElement, key: String, type: String) throws -> XMLElement {
        guard try text(manifestItem, "Information") == key + "_info",
              try text(manifestItem, type + "Binary") == key + "_bin" else { throw VolcaLibraryArchiveError.invalid("Invalid manifest reference for \(key).") }
        return try metadata(files[key + "_info"], root: type + "Information", label: key)
    }

    private static func addFields(_ fields: [(String, String)], to root: XMLElement) {
        for (name, value) in fields { root.addChild(XMLElement(name: name, stringValue: value)) }
    }

    private static func addManifestItem(type: String, key: String, to contents: XMLElement) {
        let item = XMLElement(name: type + "Data")
        addFields([("Information", key + "_info"), (type + "Binary", key + "_bin")], to: item)
        contents.addChild(item)
    }

    private static func xml(_ root: XMLElement) -> Data {
        let document = XMLDocument(rootElement: root)
        document.version = "1.0"
        document.characterEncoding = "UTF-8"
        return document.xmlData(options: .nodePrettyPrint)
    }
}
