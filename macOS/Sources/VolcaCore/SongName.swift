/// Names for new songs: a dry modifier and a plain noun, such as "Overdue Voltage".
public enum SongName {
    static let modifiers = [
        "Adequate", "Borrowed", "Casual", "Civil", "Damp", "Deferred", "Distant", "Domestic", "Former", "Heavy",
        "Idle", "Implied", "Indoor", "Late", "Lesser", "Loose", "Mild", "Minor", "Municipal", "Nominal",
        "Northern", "Overdue", "Partial", "Polite", "Portable", "Previous", "Quiet", "Reluctant", "Rented", "Second",
        "Slight", "Spare", "Standard", "Static", "Sudden", "Tepid", "Unmarked", "Unpaid", "Vague", "Wrong",
    ]
    static let nouns = [
        "Alibi", "Annex", "Apology", "Audit", "Ballast", "Basement", "Bureau", "Carpet", "Ceiling", "Clerk",
        "Concrete", "Corridor", "Cutlery", "Detour", "Elevator", "Exit", "Ferry", "Forecast", "Furniture", "Gravel",
        "Invoice", "Ladder", "Lobby", "Magnet", "Motorway", "Notice", "Orbit", "Pigeon", "Plumbing", "Protocol",
        "Quarry", "Receipt", "Rehearsal", "Signal", "Suburb", "Tariff", "Thunder", "Turbine", "Voltage", "Weather",
    ]

    /// A random name that shares no word with the current one.
    public static func random(replacing current: String = "") -> String {
        let used = Set(current.split(separator: " ").map(String.init))
        let first = modifiers.filter { !used.contains($0) }.randomElement()!
        let second = nouns.filter { !used.contains($0) }.randomElement()!
        return "\(first) \(second)"
    }
}
