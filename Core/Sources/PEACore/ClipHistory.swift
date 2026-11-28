import Foundation

/// Clipboard history plus the paste stack.
///
/// - `items` is the full history, newest first. It is what gets searched and
///   synced. `capacity` caps the unpinned items; pinned ones don't count
///   toward it and "forget after" skips them.
/// - `stack` is the local paste stack: ids of things copied on *this* Mac that
///   haven't been pasted with ⇧⌘V yet. Items synced in from other devices are
///   added to history but not to the stack. Copying after a pause of
///   `stackIdleTimeout` starts a fresh stack, so ⇧⌘V never digs up something
///   copied hours ago (which matters most in copy order).
///
/// Every mutation returns a `SyncDelta` describing what must be pushed to the
/// cloud. Sensitive items are never uploaded. A normal item that is later
/// recognized as a secret is deleted from the cloud instead.
public struct ClipHistory: Codable, Equatable, Sendable {
    public static let defaultCapacity = 1000
    public static let stackCapacity = 100
    public static let stackIdleTimeout: TimeInterval = 15 * 60

    public private(set) var items: [ClipItem] = []
    /// Bottom … top. The top (most recent push) is the last element.
    public private(set) var stack: [UUID] = []
    /// Last push to or pop from the stack.
    public private(set) var stackUpdatedAt: Date?
    public private(set) var capacity: Int

    public init(capacity: Int = ClipHistory.defaultCapacity) {
        self.capacity = max(1, capacity)
    }

    // MARK: Queries

    public func item(_ id: UUID) -> ClipItem? {
        items.first { $0.id == id }
    }

    public func isOnStack(_ id: UUID) -> Bool {
        stack.contains(id)
    }

    /// 1 is the item ⇧⌘V would paste next. Nil when `id` is not on the stack.
    public func stackPlace(_ id: UUID, order: PasteOrder) -> Int? {
        guard let index = stack.firstIndex(of: id) else { return nil }
        return order == .lastInFirstOut ? stack.count - index : index + 1
    }

    /// The item ⇧⌘V would paste, without removing it.
    public func peek(order: PasteOrder) -> ClipItem? {
        let id = order == .lastInFirstOut ? stack.last : stack.first
        return id.flatMap(item)
    }

    /// Pinned items in the order they were pinned, so each keeps its place.
    public var pinned: [ClipItem] {
        items.filter(\.isPinned).sorted { ($0.pinnedAt!, $0.id.uuidString) < ($1.pinnedAt!, $1.id.uuidString) }
    }

    /// All query terms must appear (case- and diacritic-insensitive).
    /// Sensitive items are never matched by a non-empty query. Pinned items
    /// come first, in pin order, then the rest newest first.
    public func search(_ query: String) -> [ClipItem] {
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        func matches(_ item: ClipItem) -> Bool {
            terms.isEmpty || (!item.isSensitive && terms.allSatisfy {
                item.text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            })
        }
        return pinned.filter(matches) + items.filter { !$0.isPinned && matches($0) }
    }

    // MARK: Local changes

    /// Something was copied on this Mac: add it to history (or bump the
    /// existing entry with the same text) and push it onto the paste stack.
    @discardableResult
    public mutating func record(
        _ text: String,
        html: String? = nil,
        rtf: Data? = nil,
        sensitive: Bool = false,
        expiresAt: Date? = nil,
        now: Date = Date()
    ) -> SyncDelta {
        var delta = SyncDelta()
        let richHTML = sensitive ? nil : html
        let richRTF = sensitive || richHTML != nil ? nil : rtf
        let id: UUID
        if let index = items.firstIndex(where: { $0.text == text }) {
            var existing = items.remove(at: index)
            existing.lastUsedAt = max(existing.lastUsedAt, now)
            if sensitive {
                // A later copy that looks like a secret wins, and the cloud
                // copy of the earlier normal item has to go.
                if !existing.isSensitive { delta.delete(existing.id) }
                if existing.isPinned {
                    existing.pinnedAt = nil
                    existing.pinChangedAt = now
                }
                existing.isSensitive = true
                existing.expiresAt = expiresAt
                existing.html = nil
                existing.rtf = nil
            } else if existing.isSensitive {
                // Copied again with secret handling off: it becomes a normal clip.
                existing.isSensitive = false
                existing.expiresAt = nil
                existing.html = richHTML
                existing.rtf = richRTF
            } else {
                // The new copy wins, including when it is plain and the old
                // one had a link. Stale formatting should not come back.
                existing.html = richHTML
                existing.rtf = richRTF
            }
            insertSorted(existing)
            id = existing.id
            if !existing.isSensitive { delta.save(id) }
        } else {
            let item = ClipItem(
                text: text,
                createdAt: now,
                isSensitive: sensitive,
                expiresAt: sensitive ? expiresAt : nil,
                html: richHTML,
                rtf: richRTF
            )
            insertSorted(item)
            id = item.id
            if !sensitive { delta.save(id) }
        }
        if let last = stackUpdatedAt, now.timeIntervalSince(last) > Self.stackIdleTimeout {
            stack.removeAll()
        }
        stack.removeAll { $0 == id }
        stack.append(id)
        stackUpdatedAt = now
        if stack.count > Self.stackCapacity {
            stack.removeFirst(stack.count - Self.stackCapacity)
        }
        delta.formUnion(evictOverflow())
        return delta
    }

    /// ⇧⌘V: take the next item off the paste stack. History is untouched.
    public mutating func pop(order: PasteOrder, now: Date = Date()) -> ClipItem? {
        if !stack.isEmpty { stackUpdatedAt = now }
        while !stack.isEmpty {
            let id = order == .lastInFirstOut ? stack.removeLast() : stack.removeFirst()
            if let item = item(id) { return item }
        }
        return nil
    }

    /// Forget what's waiting on the paste stack. History is untouched.
    public mutating func clearStack() {
        stack.removeAll()
    }

    /// Take one item off the stack without deleting it from history.
    public mutating func removeFromStack(_ id: UUID, now: Date = Date()) {
        let before = stack.count
        stack.removeAll { $0 == id }
        if stack.count != before { stackUpdatedAt = now }
    }

    /// Move one stack item toward (`sooner`) or away from the next paste.
    public mutating func moveOnStack(_ id: UUID, sooner: Bool, order: PasteOrder, now: Date = Date()) {
        guard let index = stack.firstIndex(of: id) else { return }
        let step = (order == .firstInFirstOut) == sooner ? -1 : 1
        let target = index + step
        guard stack.indices.contains(target) else { return }
        stack.remove(at: index)
        stack.insert(id, at: target)
        stackUpdatedAt = now
    }

    /// An item was picked from the panel: move it to the top of history and
    /// take it off the paste stack (it has been used).
    @discardableResult
    public mutating func use(_ id: UUID, now: Date = Date()) -> SyncDelta {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return SyncDelta() }
        var item = items.remove(at: index)
        item.lastUsedAt = max(item.lastUsedAt, now)
        insertSorted(item)
        stack.removeAll { $0 == id }
        return item.isSensitive ? SyncDelta() : SyncDelta(saved: [id])
    }

    /// Pin or unpin one item. Sensitive items can't be pinned: they are
    /// memory-only and expire.
    @discardableResult
    public mutating func setPinned(_ id: UUID, _ pinned: Bool, now: Date = Date()) -> SyncDelta {
        guard let index = items.firstIndex(where: { $0.id == id }),
              !items[index].isSensitive,
              items[index].isPinned != pinned
        else { return SyncDelta() }
        items[index].pinnedAt = pinned ? now : nil
        items[index].pinChangedAt = now
        var delta = SyncDelta(saved: [id])
        // Unpinning can push the history over its limit again.
        if !pinned { delta.formUnion(evictOverflow()) }
        return delta
    }

    @discardableResult
    public mutating func delete(_ ids: Set<UUID>) -> SyncDelta {
        var delta = SyncDelta()
        items.removeAll { item in
            guard ids.contains(item.id) else { return false }
            if !item.isSensitive { delta.delete(item.id) }
            return true
        }
        stack.removeAll { ids.contains($0) }
        return delta
    }

    /// Clear History. Pinned items stay unless `keepingPinned` is false.
    @discardableResult
    public mutating func removeAll(keepingPinned: Bool = true) -> SyncDelta {
        delete(Set(items.lazy.filter { !keepingPinned || !$0.isPinned }.map(\.id)))
    }

    /// Drops sensitive items past their expiry and, if `olderThan` is set,
    /// anything not used since then that isn't pinned.
    @discardableResult
    public mutating func purgeExpired(now: Date = Date(), olderThan cutoff: Date? = nil) -> SyncDelta {
        let expired = items.filter { item in
            if let expiry = item.expiresAt, expiry <= now { return true }
            if let cutoff, !item.isPinned, item.lastUsedAt < cutoff { return true }
            return false
        }
        return expired.isEmpty ? SyncDelta() : delete(Set(expired.map(\.id)))
    }

    @discardableResult
    public mutating func setCapacity(_ newValue: Int) -> SyncDelta {
        capacity = max(1, newValue)
        return evictOverflow()
    }

    // MARK: Remote changes

    /// Applies a record fetched from iCloud. Returns what must be pushed back,
    /// e.g. when two devices independently created an entry for the same text:
    /// both keep the entry with the smaller id and delete the other, so all
    /// devices converge without coordination.
    @discardableResult
    public mutating func applyRemote(
        id: UUID,
        text: String,
        createdAt: Date,
        lastUsedAt: Date,
        pinnedAt: Date? = nil,
        pinChangedAt: Date? = nil
    ) -> SyncDelta {
        var delta = SyncDelta()
        var incoming = ClipItem(
            id: id, text: text, createdAt: createdAt, lastUsedAt: lastUsedAt,
            pinnedAt: pinnedAt, pinChangedAt: pinChangedAt
        )

        if let index = items.firstIndex(where: { $0.id == id }) {
            let local = items.remove(at: index)
            if local.isSensitive {
                // The server still has the plaintext (the upgrade's delete
                // lost the race, or a peer saved over it). Drop that record.
                insertSorted(local)
                return SyncDelta(deleted: [id])
            }
            incoming.createdAt = min(local.createdAt, createdAt)
            incoming.lastUsedAt = max(local.lastUsedAt, lastUsedAt)
            carryRichText(from: local, onto: &incoming)
            let localPinWon = mergePin(from: local, onto: &incoming)
            insertSorted(incoming)
            if incoming.lastUsedAt != lastUsedAt || incoming.createdAt != createdAt || localPinWon {
                delta.save(id) // we know something newer than the server
            }
        } else if let index = items.firstIndex(where: { $0.text == text }) {
            let local = items.remove(at: index)
            if local.isSensitive {
                // Another device stored this text in the clear. Keep the
                // memory-only copy and delete theirs.
                insertSorted(local)
                return SyncDelta(deleted: [id])
            }
            var merged = ClipItem(
                id: local.id.uuidString < id.uuidString ? local.id : id,
                text: text,
                createdAt: min(local.createdAt, createdAt),
                lastUsedAt: max(local.lastUsedAt, lastUsedAt),
                pinnedAt: pinnedAt,
                pinChangedAt: pinChangedAt
            )
            carryRichText(from: local, onto: &merged)
            let localPinWon = mergePin(from: local, onto: &merged)
            insertSorted(merged)
            if let stackIndex = stack.firstIndex(of: local.id) { stack[stackIndex] = merged.id }
            let loser = merged.id == id ? local.id : id
            delta.delete(loser)
            if merged.id != id || merged.lastUsedAt != lastUsedAt || merged.createdAt != createdAt || localPinWon {
                delta.save(merged.id)
            }
        } else {
            insertSorted(incoming)
        }
        delta.formUnion(evictOverflow())
        return delta
    }

    /// A record was deleted in iCloud (by another device).
    public mutating func applyRemoteDeletion(_ id: UUID) {
        // A peer may delete the cloud record of a clip we have since marked
        // sensitive. The memory-only item, and its place on the paste stack,
        // stay until it expires.
        if items.contains(where: { $0.id == id && $0.isSensitive }) { return }
        items.removeAll { $0.id == id }
        stack.removeAll { $0 == id }
    }

    /// The cloud zone was wiped: drop everything that came from / went to it.
    public mutating func removeAllSynced() {
        items.removeAll { !$0.isSensitive }
        stack.removeAll { id in !items.contains { $0.id == id } }
    }

    // MARK: Persistence

    /// A copy safe to write to disk: no sensitive items.
    public func persistable() -> ClipHistory {
        var copy = self
        copy.items.removeAll(where: \.isSensitive)
        copy.stack.removeAll { id in !copy.items.contains { $0.id == id } }
        return copy
    }

    // MARK: Private

    /// Rich text is local. A cloud record only has the plain text, so a sync
    /// must not wipe formatting we already stored for that text.
    private func carryRichText(from local: ClipItem, onto item: inout ClipItem) {
        guard item.text == local.text else { return }
        item.html = local.html
        item.rtf = local.rtf
    }

    /// `item` carries the cloud's pin state. The later pin change wins.
    /// Returns true when the local state won and differs from the cloud's,
    /// so it has to be pushed.
    private func mergePin(from local: ClipItem, onto item: inout ClipItem) -> Bool {
        let localChange = local.pinChangedAt ?? .distantPast
        let remoteChange = item.pinChangedAt ?? .distantPast
        guard localChange > remoteChange else { return false }
        let differs = local.pinnedAt != item.pinnedAt
        item.pinnedAt = local.pinnedAt
        item.pinChangedAt = local.pinChangedAt
        return differs
    }

    private mutating func insertSorted(_ item: ClipItem) {
        let index = items.firstIndex { $0.lastUsedAt < item.lastUsedAt } ?? items.endIndex
        items.insert(item, at: index)
    }

    /// Drops the oldest unpinned items past `capacity`. Pinned ones don't count.
    private mutating func evictOverflow() -> SyncDelta {
        guard items.count > capacity else { return SyncDelta() }
        let unpinned = items.lazy.filter { !$0.isPinned }
        guard unpinned.count > capacity else { return SyncDelta() }
        return delete(Set(unpinned.dropFirst(capacity).map(\.id)))
    }
}
