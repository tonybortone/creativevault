import Foundation

/// What went wrong when the person clicked Activate, Try again or Deactivate.
public enum LicenceActionError: Error, Equatable, Sendable {
    /// Refused before sending: too short, too long or empty once cleaned (`LicenceKey.clean`).
    case invalidKey
    /// The record could not be written, even after a retry, or the store refused it.
    case storeUnavailable
    /// Deactivate asked for an activation another Mac made.
    case notThisMac
    case polar(PolarError)
}

public enum LicenceCheckOutcome: Equatable, Sendable {
    /// The next check is later.
    case notDue
    /// Nothing to check (owner build, no Polar settings, no activation, another organization), or
    /// the answer was dropped because the record changed while the request ran.
    case skipped
    /// Polar confirmed the activation.
    case confirmed
    /// No definite answer (offline, busy, a server error, an odd answer). Nothing changes.
    case unreachable
    /// A definite "gone" answer, counted. Still licensed.
    case strike(count: Int)
    /// A record copied from another Mac was added to the licence as this Mac.
    case movedHere
    /// A record copied from another Mac could not join: all 3 Macs are in use. Still licensed.
    case macsInUse
    /// The licence on this Mac was turned off.
    case turnedOff(ActivationRecord.Rejection.Reason)
}

/// `Date()`, moved by `CREATIVEVAULT_NOW_OFFSET` seconds in debug builds started with
/// `CREATIVEVAULT_SUPPORT_DIR`, so the daily check can be tried without touching the system clock.
public enum LicenceClock {
    public static let live: @Sendable () -> Date = { Date().addingTimeInterval(offset) }

    static let offset: TimeInterval = {
        guard DevEnvironment.value("CREATIVEVAULT_SUPPORT_DIR") != nil else { return 0 }
        return DevEnvironment.value("CREATIVEVAULT_NOW_OFFSET").flatMap(TimeInterval.init) ?? 0
    }()
}

public enum LicenceCheckTrigger: Sendable { case launch, becameActive, wake }

/// When the app may ask `LicenceChecker.checkIfDue()`: once after launch, then when the app
/// becomes active or the Mac wakes, never within 10 minutes of the previous pass. The
/// didBecomeActive that fires at launch is refused, so Polar is never called before the delay.
public struct LicenceCheckGate: Sendable {
    public static let spacing: TimeInterval = 10 * 60

    private var launched = false
    private var lastPass: Date?

    public init() {}

    /// .launch passes once. .becameActive and .wake pass only after the launch check has run,
    /// and never within 10 minutes of the previous pass.
    public mutating func allows(_ trigger: LicenceCheckTrigger, now: Date) -> Bool {
        switch trigger {
        case .launch:
            guard !launched else { return false }
            launched = true
        case .becameActive, .wake:
            guard launched else { return false }
            if let lastPass, abs(now.timeIntervalSince(lastPass)) < Self.spacing { return false }
        }
        lastPass = now
        return true
    }
}

/// Activates, checks and deactivates this Mac's licence with Polar (docs/spec.md, section 7).
///
/// - Offline the record is trusted, for ever: there is no time limit anywhere.
/// - About once a day online, validate asks whether the activation still stands. Only definite
///   answers (the key is no longer active, expired, or the activation is gone) count, and only 3 of
///   them over at least 72 hours with no 200 between turn the licence off.
/// - A record copied from another Mac (Migration Assistant) is added to the licence as this Mac at
///   the next check; when all 3 Macs are in use it keeps working, and turns off only after 3 such
///   answers over 7 days.
///
/// Network calls run outside the licence lock; each answer is applied under it, and only when the
/// stored activation is still the one checked.
public struct LicenceChecker: Sendable {
    public static let daily: TimeInterval = 24 * 3600
    public static let whilePending: TimeInterval = 12 * 3600
    public static let whileMoved: TimeInterval = 6 * 3600
    public static let clockSkew: TimeInterval = 5 * 60
    public static let strikesToTurnOff = 3

    public let store: LicenceStore
    public let service: any LicenceService
    public let config: PolarConfig?
    public let machine: MachineIdentity
    public let appVersion: String
    let now: @Sendable () -> Date
    let sleep: @Sendable (Duration) async -> Void

    public init(store: LicenceStore, service: any LicenceService, config: PolarConfig?, machine: MachineIdentity,
                appVersion: String,
                now: @escaping @Sendable () -> Date = LicenceClock.live,
                sleep: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }) {
        self.store = store
        self.service = service
        self.config = config
        self.machine = machine
        self.appVersion = appVersion
        self.now = now
        self.sleep = sleep
    }

    /// How long definite answers must spread before the licence turns off.
    static func span(_ reason: ActivationRecord.Rejection.Reason) -> TimeInterval {
        switch reason {
        case .notActive: 72 * 3600
        case .macsInUse: 7 * 24 * 3600
        }
    }

    // MARK: Restore purchase

    /// Activates this Mac with `key` (Restore purchase). Never called by the owner build.
    public func activate(key raw: String) async throws(LicenceActionError) -> ActivationRecord {
        guard let key = LicenceKey.clean(raw) else { throw .invalidKey }
        guard let config else { throw .polar(.unavailable) }
        let previous = store.load().activation.flatMap { record in
            record.environment == config.environment && record.organizationID == config.organizationID ? record : nil
        }
        var replacesOldHere = previous.map { $0.key != key && $0.machine == machine.fingerprint } ?? false

        // The same key already active on this Mac: validate it, so no second slot is used.
        if let previous, previous.key == key, previous.machine == machine.fingerprint {
            let checked = await withRateRetry {
                try await service.validate(key: key, activationID: previous.activationID, machine: previous.activationID == nil ? nil : previous.machine)
            }
            switch checked {
            case .success:
                let stamp = now()
                var record = previous
                record.lastValidatedAt = stamp
                record.lastAttemptAt = stamp
                record.pendingRejection = nil
                // The activation is the one this Mac already uses: never given back.
                try await keep(record, giveBack: nil)
                return record
            case .failure(.conditionsMismatch):
                // This Mac's fingerprint changed: activate anew, then free the old activation.
                replacesOldHere = true
            case .failure(.notFound), .failure(.keyNotActive), .failure(.keyExpired), .failure(.server(404)):
                break // The activation is gone: activate below, which words the reason.
            case .failure(let error):
                throw .polar(error)
            }
        }

        var activation: PolarActivation?
        switch await withRateRetry({ try await service.activate(key: key, label: machine.name, machine: machine.fingerprint, appVersion: appVersion) }) {
        case .success(let made):
            activation = made
        case .failure(.activationsNotSupported):
            // The benefit has no activation limit (a set up mistake): the key alone is enough.
            if case .failure(let error) = await withRateRetry({ try await service.validate(key: key, activationID: nil, machine: nil) }) {
                throw .polar(error)
            }
        case .failure(let error):
            throw .polar(error)
        }

        let stamp = now()
        let record = ActivationRecord(
            environment: config.environment,
            organizationID: config.organizationID,
            key: key,
            activationID: activation?.activationID,
            licenceKeyID: activation?.licenceKeyID,
            label: machine.name,
            machine: machine.fingerprint,
            activatedAt: stamp,
            lastValidatedAt: stamp,
            lastAttemptAt: stamp
        )
        try await keep(record, giveBack: activation?.activationID)

        // Free the activation this Mac made with the key it replaced. One copied from another Mac is
        // never touched: that would turn the other Mac off.
        if replacesOldHere, let previous, let oldID = previous.activationID, oldID != record.activationID {
            await sleep(.seconds(1))
            _ = await attempt { try await service.deactivate(key: previous.key, activationID: oldID) }
        }
        return record
    }

    /// Stores a new or refreshed record, retrying once after 0.2 s. When it still fails, `giveBack`
    /// (an activation made in this call, never one already in use) is deactivated at once, so the
    /// slot is not lost.
    private func keep(_ record: ActivationRecord, giveBack: String?) async throws(LicenceActionError) {
        do {
            try store.storeActivation(record)
            return
        } catch {}
        await sleep(.milliseconds(200))
        do {
            try store.storeActivation(record)
        } catch {
            if let giveBack {
                _ = await attempt { try await service.deactivate(key: record.key, activationID: giveBack) }
            }
            throw .storeUnavailable
        }
    }

    // MARK: The daily check

    /// When the next online check is due, or nil for never (such a record stays exactly as it is).
    public func nextCheck(for state: LicenceState) -> Date? {
        guard !store.ownerBuild, let config, let record = state.activation,
              record.organizationID == config.organizationID, record.environment == config.environment else { return nil }
        let current = now()
        let last = record.lastAttemptAt ?? .distantPast
        if last > current.addingTimeInterval(Self.clockSkew) { return current }
        if let pending = record.pendingRejection { return max(pending.lastSeenAt, last).addingTimeInterval(Self.whilePending) }
        if isMovedHere(record) { return last.addingTimeInterval(Self.whileMoved) }
        return last.addingTimeInterval(Self.daily)
    }

    /// Checks with Polar when `nextCheck` is due. Never from the Chrome host.
    public func checkIfDue() async -> LicenceCheckOutcome {
        let state = store.load()
        guard !state.readFailed, let due = nextCheck(for: state) else { return .skipped }
        guard due <= now() else { return .notDue }
        return await checkNow()
    }

    /// One check, due or not. `checkIfDue` is the only caller outside the tests.
    func checkNow() async -> LicenceCheckOutcome {
        let state = store.load()
        guard !state.readFailed, !store.ownerBuild, let config, let record = state.activation,
              record.organizationID == config.organizationID, record.environment == config.environment else { return .skipped }
        if isMovedHere(record) { return await activateHere(record, freeing: nil) }
        return await validateHere(record)
    }

    /// A record made on another Mac that this Mac should join the licence with. Never for an
    /// install id identity (an unreadable hardware UUID), so this Mac cannot activate again and
    /// again, and never for a record with no activation (a benefit with no limit).
    private func isMovedHere(_ record: ActivationRecord) -> Bool {
        record.machine != machine.fingerprint && machine.source != .installID && record.activationID != nil
    }

    private func validateHere(_ record: ActivationRecord) async -> LicenceCheckOutcome {
        let answer = await attempt {
            try await service.validate(key: record.key, activationID: record.activationID, machine: record.activationID == nil ? nil : record.machine)
        }
        let stamp = now()
        switch answer {
        case .success:
            return apply(to: record) { state in
                state.activation?.lastValidatedAt = stamp
                state.activation?.lastAttemptAt = stamp
                state.activation?.pendingRejection = nil
            } == .applied ? .confirmed : .skipped
        case .failure(.conditionsMismatch) where machine.source != .installID && record.activationID != nil:
            // Never a strike: this Mac's fingerprint changed. Activate anew and free the old one.
            return await activateHere(record, freeing: record.activationID)
        case .failure(let error) where Self.isDefinite(error):
            return strike(record, .notActive, detail: Self.detail(error), at: stamp)
        case .failure:
            return touch(record, at: stamp)
        }
    }

    /// Adds this Mac to the licence with the stored key, and moves the record here. `freeing` is
    /// this Mac's own old activation, deactivated once the new one is stored.
    private func activateHere(_ record: ActivationRecord, freeing old: String?) async -> LicenceCheckOutcome {
        let answer = await attempt {
            try await service.activate(key: record.key, label: machine.name, machine: machine.fingerprint, appVersion: appVersion)
        }
        let stamp = now()
        switch answer {
        case .success(let activation):
            let move: (inout LicenceState) -> Void = { state in
                state.activation?.activationID = activation.activationID
                state.activation?.licenceKeyID = activation.licenceKeyID ?? record.licenceKeyID
                state.activation?.machine = machine.fingerprint
                state.activation?.label = machine.name
                state.activation?.lastValidatedAt = stamp
                state.activation?.lastAttemptAt = stamp
                state.activation?.pendingRejection = nil
            }
            var result = apply(to: record, move)
            if result == .failed {
                await sleep(.milliseconds(200))
                result = apply(to: record, move)
            }
            guard result == .applied else {
                // Not kept (the record changed meanwhile, or cannot be written): give the slot back.
                _ = await attempt { try await service.deactivate(key: record.key, activationID: activation.activationID) }
                return result == .dropped ? .skipped : .unreachable
            }
            if let old, old != activation.activationID {
                await sleep(.seconds(1))
                _ = await attempt { try await service.deactivate(key: record.key, activationID: old) }
                return .confirmed
            }
            return .movedHere
        case .failure(.activationLimitReached):
            return strike(record, .macsInUse, detail: nil, at: stamp)
        case .failure(let error) where Self.isDefinite(error):
            return strike(record, .notActive, detail: Self.detail(error), at: stamp)
        case .failure:
            // A timed out activate may have made an activation the app never heard of, so this is
            // retried only at the next check due (6 hours for a moved record), never sooner.
            return touch(record, at: stamp)
        }
    }

    /// Counts one definite answer. The licence turns off at 3 answers in a row spread over the
    /// reason's span (72 hours, or 7 days for all 3 Macs in use), with the key kept in `turnedOff`.
    private func strike(_ record: ActivationRecord, _ reason: ActivationRecord.Rejection.Reason, detail: String?, at stamp: Date) -> LicenceCheckOutcome {
        var outcome = LicenceCheckOutcome.skipped
        let result = apply(to: record) { state in
            guard var current = state.activation else { return }
            var pending: ActivationRecord.Rejection
            if let earlier = current.pendingRejection, earlier.reason == reason {
                pending = earlier
                pending.count += 1
                pending.lastSeenAt = stamp
                pending.detail = detail
            } else {
                pending = ActivationRecord.Rejection(reason: reason, count: 1, firstSeenAt: stamp, lastSeenAt: stamp, detail: detail)
            }
            if pending.count >= Self.strikesToTurnOff, pending.lastSeenAt.timeIntervalSince(pending.firstSeenAt) >= Self.span(reason) {
                state.activation = nil
                state.turnedOff = TurnedOff(at: stamp, reason: reason, key: current.key)
                outcome = .turnedOff(reason)
            } else {
                current.pendingRejection = pending
                current.lastAttemptAt = stamp
                state.activation = current
                outcome = reason == .macsInUse ? .macsInUse : .strike(count: pending.count)
            }
        }
        return result == .applied ? outcome : .skipped
    }

    /// No definite answer: only `lastAttemptAt` moves.
    private func touch(_ record: ActivationRecord, at stamp: Date) -> LicenceCheckOutcome {
        apply(to: record) { $0.activation?.lastAttemptAt = stamp } == .applied ? .unreachable : .skipped
    }

    /// Only these answers can ever count against a licence.
    static func isDefinite(_ error: PolarError) -> Bool {
        switch error {
        case .keyNotActive, .keyExpired, .notFound: true
        default: false
        }
    }

    static func detail(_ error: PolarError) -> String? {
        switch error {
        case .keyNotActive: "License key is no longer active."
        case .keyExpired: "License key has expired."
        case .notFound(let detail): detail ?? "Not found"
        default: nil
        }
    }

    private enum Applied { case applied, dropped, failed }

    /// Applies `change` under the lock, only when the stored activation is still the one checked
    /// (the person may have restored or deactivated meanwhile).
    private func apply(to checked: ActivationRecord, _ change: (inout LicenceState) -> Void) -> Applied {
        var applied = false
        do {
            try store.mutate { state in
                guard let current = state.activation, current.key == checked.key, current.activationID == checked.activationID else { return }
                change(&state)
                applied = true
            }
        } catch {
            return .failed
        }
        return applied ? .applied : .dropped
    }

    // MARK: Deactivate this Mac

    /// True when Settings › Licence may offer Deactivate this Mac: not the owner build, an
    /// activation the verifier accepts, made on this Mac, for this build's organization and
    /// environment. A record of another organization (a build packaged with the wrong id) is never
    /// checked and never removed, so it cannot be deactivated from here either.
    public func canDeactivateThisMac(_ state: LicenceState) -> Bool {
        guard !store.ownerBuild, let config, let record = state.activation else { return false }
        return store.verifier.isValid(record)
            && record.machine == machine.fingerprint
            && record.organizationID == config.organizationID
            && record.environment == config.environment
    }

    /// True when the record came from another Mac and joins the licence as this Mac at the next
    /// check (Settings › Licence states 4 and 5). Never for another organization's record, an
    /// install id identity, or a record with no activation.
    public func isMovedHere(_ state: LicenceState) -> Bool {
        guard let config, let record = state.activation,
              record.organizationID == config.organizationID, record.environment == config.environment else { return false }
        return isMovedHere(record)
    }

    /// Frees this Mac's slot. The record is removed only when Polar agrees (204) or the activation
    /// is already gone (404); otherwise everything stays and the Mac stays active.
    public func deactivateThisMac() async throws(LicenceActionError) {
        let state = store.load()
        guard canDeactivateThisMac(state), let record = state.activation else { throw .notThisMac }
        if let id = record.activationID {
            switch await attempt({ try await service.deactivate(key: record.key, activationID: id) }) {
            case .success, .failure(.notFound): break
            case .failure(let error): throw .polar(error)
            }
        }
        do {
            try store.removeActivation(turnedOff: nil)
        } catch {
            throw .storeUnavailable
        }
    }

    // MARK: Calls

    /// One call. Closures are not inferred as typed throws in the Swift 5 language mode, so the
    /// error is cast back; nothing but a `PolarError` comes out of a `LicenceService`.
    private func attempt<T>(_ call: () async throws -> T) async -> Result<T, PolarError> {
        do {
            return .success(try await call())
        } catch let error as PolarError {
            return .failure(error)
        } catch {
            return .failure(.offline)
        }
    }

    /// For the person's own clicks: a 429 asking to wait 5 s or less (1 s when it says nothing)
    /// waits that long and repeats the request once. Any other 429, or a second one, is returned.
    private func withRateRetry<T>(_ call: () async throws -> T) async -> Result<T, PolarError> {
        let first = await attempt(call)
        if case .failure(.rateLimited(let after)) = first, (after ?? 1) <= 5 {
            await sleep(.seconds(max(0, after ?? 1)))
            return await attempt(call)
        }
        return first
    }
}
