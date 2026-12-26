/// Uniquely owned monotonic allocation domain.
///
/// `BumpAllocator` owns both its allocation metadata and backing storage.
/// Its `allocator` property vends a copyable, nonescapable handle whose
/// lifetime is borrowed from this owner.
///
/// This keeps ordinary allocation calls cheap while allowing Swift's lifetime
/// checker to prevent the allocator capability from outliving the arena.
///
/// A full arena adds a chunk at least twice the size of the last one. Chunks
/// never move, so earlier pointers stay valid.
public struct BumpAllocator: ~Copyable {
    fileprivate struct Chunk {
        let base: UnsafeMutableRawPointer
        let byteCount: Int

        init(
            byteCount: Int,
            alignment: Int
        ) {
            self.base = UnsafeMutableRawPointer.allocate(
                byteCount: byteCount,
                alignment: alignment
            )
            self.byteCount = byteCount
        }
    }

    fileprivate struct State {
        /// The next free byte of `current`, and the end of it.
        var cursor: UnsafeMutableRawPointer
        var end: UnsafeMutableRawPointer
        let alignment: Int
        /// Chunks before `current`, kept because their allocations are in use.
        var full: [Chunk]
        var current: Chunk
        /// Bytes handed out in `full`.
        var usedInFull: Int

        init(
            first: Chunk,
            alignment: Int
        ) {
            self.cursor = first.base
            self.end = first.base + first.byteCount
            self.alignment = alignment
            self.full = []
            self.current = first
            self.usedInFull = 0
        }

        var usedInCurrent: Int {
            cursor - current.base
        }
    }

    private let state: UnsafeMutablePointer<State>

    /// - Parameters:
    ///   - initialBytes: size of the first chunk; the arena grows past it.
    ///   - alignment: minimum alignment of every chunk.
    public init(
        initialBytes: Int,
        alignment: Int = 64
    ) {
        precondition(
            initialBytes > 0,
            "initialBytes must be greater than zero"
        )
        precondition(
            alignment > 0 && alignment & (alignment - 1) == 0,
            "alignment must be a power of two"
        )

        let state = UnsafeMutablePointer<State>.allocate(
            capacity: 1
        )

        state.initialize(
            to: State(
                first: Chunk(
                    byteCount: initialBytes,
                    alignment: alignment
                ),
                alignment: alignment
            )
        )

        self.state = state
    }

    deinit {
        for chunk in state.pointee.full {
            chunk.base.deallocate()
        }
        state.pointee.current.base.deallocate()
        state.deinitialize(count: 1)
        state.deallocate()
    }

    /// A copyable allocator capability with a lifetime borrowed from this
    /// allocation domain.
    public var allocator: Handle {
        @_lifetime(borrow self)
        borrowing get {
            Handle(owner: self)
        }
    }

    /// Bytes handed out since creation or the last `reset`, alignment included.
    public var usedBytes: Int {
        state.pointee.usedInFull + state.pointee.usedInCurrent
    }

    /// Bytes held from the system, over all chunks.
    public var reservedBytes: Int {
        state.pointee.full.reduce(state.pointee.current.byteCount) {
            $0 + $1.byteCount
        }
    }

    /// Makes all storage available again and keeps the largest chunk, so an
    /// arena reused for similar work soon stops asking the system for memory.
    ///
    /// Every pointer from before the reset is invalid afterwards. Values are not
    /// deinitialized: clear those that hold references first. A handle or a
    /// `BorrowedBuffer` cannot stay in use across the call.
    public mutating func reset() {
        for chunk in state.pointee.full {
            chunk.base.deallocate()
        }

        // Each chunk is at least as large as the one before it.
        state.pointee.full.removeAll(keepingCapacity: true)
        state.pointee.cursor = state.pointee.current.base
        state.pointee.usedInFull = 0
    }

    /// Explicitly consumes this allocation domain.
    ///
    /// A dependent allocator handle cannot remain live across this operation.
    public consuming func shutdown() {}
}

public extension BumpAllocator {
    /// Copyable allocation capability that cannot escape the lifetime of its
    /// `BumpAllocator` owner.
    struct Handle: ~Escapable, Allocator {
        fileprivate let state: UnsafeMutablePointer<State>

        @_lifetime(borrow owner)
        fileprivate init(
            owner: borrowing BumpAllocator
        ) {
            self.state = owner.state
        }

        public func allocate<T>(
            _ type: T.Type,
            capacity: Int
        ) -> UnsafeMutablePointer<T> {
            precondition(
                capacity >= 0,
                "capacity must be non-negative"
            )

            let (byteCount, overflow) = capacity.multipliedReportingOverflow(
                by: MemoryLayout<T>.stride
            )
            precondition(
                !overflow,
                "requested allocation size overflowed Int"
            )

            let mask = MemoryLayout<T>.alignment - 1
            let cursor = state.pointee.cursor
            let padding = Int(
                bitPattern: 0 &- UInt(bitPattern: cursor)
            ) & mask
            let available = state.pointee.end - cursor
            let raw: UnsafeMutableRawPointer

            if padding <= available, byteCount <= available - padding {
                raw = cursor + padding
                state.pointee.cursor = raw + byteCount
            } else {
                raw = grow(
                    byteCount: byteCount,
                    alignment: mask + 1
                )
            }

            return raw.bindMemory(
                to: T.self,
                capacity: capacity
            )
        }

        /// Monotonic allocations are not individually released.
        public func deallocate<T>(
            _ pointer: UnsafeMutablePointer<T>
        ) {}

        /// Adds a chunk and takes `byteCount` bytes from its start.
        @inline(never)
        private func grow(
            byteCount: Int,
            alignment: Int
        ) -> UnsafeMutableRawPointer {
            let (doubled, overflow) = state.pointee.current.byteCount
                .multipliedReportingOverflow(by: 2)

            let chunk = Chunk(
                byteCount: max(byteCount, overflow ? state.pointee.current.byteCount : doubled),
                alignment: max(alignment, state.pointee.alignment)
            )

            state.pointee.full.append(state.pointee.current)
            state.pointee.usedInFull += state.pointee.usedInCurrent
            state.pointee.current = chunk
            state.pointee.cursor = chunk.base + byteCount
            state.pointee.end = chunk.base + chunk.byteCount
            return chunk.base
        }
    }
}
