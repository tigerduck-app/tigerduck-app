import Foundation
import os
import TigerDuckCore

nonisolated final class WidgetSnapshotStore {
    private let defaults: UserDefaults
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let logger = Logger(subsystem: "org.ntust.app.TigerDuck", category: "Widget")

    init(appGroupIdentifier: String = AppUserDefaults.appGroupIdentifier) {
        defaults = AppUserDefaults.sharedSuite(appGroupIdentifier)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .secondsSince1970
        self.encoder = enc
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .secondsSince1970
        self.decoder = dec
    }

    var language: AppLanguageStore { AppLanguageStore(defaults: defaults) }

    func readSnapshot() -> WidgetSnapshot? {
        guard let data = defaults.data(forKey: WidgetSnapshot.storeKey) else { return nil }
        do {
            let snapshot = try decoder.decode(WidgetSnapshot.self, from: data)
            guard snapshot.version == WidgetSnapshot.currentVersion else {
                logger.notice("widget snapshot version \(snapshot.version) does not match expected \(WidgetSnapshot.currentVersion); treating as missing")
                return nil
            }
            return snapshot
        } catch {
            logger.error("widget snapshot decode failed: \(error.localizedDescription, privacy: .private)")
            return nil
        }
    }

    func readSnapshot(of personID: String?) -> WidgetSnapshot? {
        personID.flatMap(readPerson)?.snapshot ?? readSnapshot()
    }

    func readPerson(_ id: String) -> WidgetPersonSnapshot? {
        readPeople().first { $0.id == id || $0.importID == id }
    }

    func readPeople() -> [WidgetPersonSnapshot] {
        guard let data = defaults.data(forKey: WidgetSnapshot.peopleStoreKey) else { return [] }
        do {
            let stored = try decoder.decode([Lenient<WidgetPersonSnapshot>].self, from: data)
            let people = stored.compactMap(\.value)
            if people.count != stored.count {
                logger.warning("widget people: dropped \(stored.count - people.count, privacy: .public) undecodable entries")
            }
            return people.filter { $0.snapshot.version == WidgetSnapshot.currentVersion }
        } catch {
            logger.error("widget people decode failed: \(error.localizedDescription, privacy: .private)")
            return []
        }
    }

    func writePeople(_ people: [WidgetPersonSnapshot]) {
        guard !people.isEmpty else {
            defaults.removeObject(forKey: WidgetSnapshot.peopleStoreKey)
            return
        }
        do {
            defaults.set(try encoder.encode(people), forKey: WidgetSnapshot.peopleStoreKey)
        } catch {
            logger.error("widget people encode failed: \(error.localizedDescription, privacy: .private)")
        }
    }

    func writeSnapshot(_ snapshot: WidgetSnapshot?) {
        guard let snapshot else {
            defaults.removeObject(forKey: WidgetSnapshot.storeKey)
            return
        }
        do {
            let data = try encoder.encode(snapshot)
            defaults.set(data, forKey: WidgetSnapshot.storeKey)
        } catch {
            logger.error("widget snapshot encode failed: \(error.localizedDescription, privacy: .private)")
        }
    }
}
