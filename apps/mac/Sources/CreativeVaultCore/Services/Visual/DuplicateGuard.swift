import Foundation

/// Spots a new save that is nearly the same as one already in its space: the same code or
/// picture (exact), or a picture Vision finds almost identical (near). Runs in the app when a
/// new save shows up, never in the messaging host, so capture stays instant.
public enum DuplicateGuard {
    public struct Match: Hashable, Sendable, Identifiable {
        /// The save that just arrived.
        public var newID: String
        /// The save it looks like, made earlier.
        public var existingID: String
        /// Same code or same picture bytes.
        public var exact: Bool
        /// Feature print distance, when it was compared by look.
        public var distance: Float?

        public var id: String { newID + ">" + existingID }
    }

    /// The earlier save in the same space that `item` duplicates, or nil. An exact copy wins
    /// (the most recent one); otherwise the closest near copy by feature print.
    public static func match(
        for item: SavedItem,
        among items: [SavedItem],
        records: [String: DerivedRecord]
    ) -> Match? {
        guard let record = records[item.id] else { return nil }
        var exact: SavedItem?
        var near: (item: SavedItem, distance: Float)?
        for other in items where other.id != item.id && other.spaceFolder == item.spaceFolder && other.createdAt <= item.createdAt {
            guard let otherRecord = records[other.id] else { continue }
            if let hash = record.contentHash, hash == otherRecord.contentHash {
                if exact.map({ other.createdAt > $0.createdAt }) ?? true { exact = other }
                continue
            }
            guard other.kind.lookFamily == item.kind.lookFamily,
                  let print = record.featurePrint, let otherPrint = otherRecord.featurePrint,
                  let distance = print.distance(to: otherPrint), distance <= print.nearDuplicateDistance,
                  distance < (near?.distance ?? .infinity) else { continue }
            near = (other, distance)
        }
        if let exact { return Match(newID: item.id, existingID: exact.id, exact: true, distance: 0) }
        if let near { return Match(newID: item.id, existingID: near.item.id, exact: false, distance: near.distance) }
        return nil
    }
}

extension SaveKind {
    /// Kinds whose pictures can be compared by look: a font specimen is never a duplicate of
    /// a photo, but a section and a page can be.
    var lookFamily: Int {
        switch self {
        case .section, .page, .motion: 0
        case .image, .icon, .post, .video, .link: 1
        case .font: 2
        case .colours: 3
        case .unknown: 4
        }
    }
}
