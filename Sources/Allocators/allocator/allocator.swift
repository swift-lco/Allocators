/// A lightweight allocation capability.
///
/// Allocators may be ordinary escapable values or lifetime-bound nonescapable
/// views. Resource ownership belongs to the type that vends the capability.
///
/// `allocate` and `deallocate` have no default: storage has to go back to the
/// allocator it came from, so every allocator states both. A capacity of zero is
/// valid and gives a pointer that must not be read, but may be deallocated.
public protocol Allocator: ~Escapable {
    func allocate<T>(
        _ type: T.Type,
        capacity: Int
    ) -> UnsafeMutablePointer<T>

    func deconstruct<T>(
        _ pointer: UnsafeMutablePointer<T>,
        count: Int
    )

    func deallocate<T>(
        _ pointer: UnsafeMutablePointer<T>
    )

    func clear<T>(
        _ pointer: UnsafeMutablePointer<T>,
        count: Int
    )
}

/// An allocator capability that is explicitly safe to pass across concurrency
/// domains.
public protocol ConcurrentAllocator: Allocator, Sendable {}

public extension Allocator where Self: ~Escapable {
    func deconstruct<T>(
        _ pointer: UnsafeMutablePointer<T>,
        count: Int
    ) {
        precondition(count >= 0, "count must be non-negative")
        pointer.deinitialize(count: count)
    }

    func clear<T>(
        _ pointer: UnsafeMutablePointer<T>,
        count: Int
    ) {
        deconstruct(pointer, count: count)
        deallocate(pointer)
    }
}
