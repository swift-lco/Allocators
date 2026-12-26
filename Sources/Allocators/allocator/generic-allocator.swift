/// Stateless system allocator backed by `UnsafeMutablePointer.allocate` and
/// `deallocate`.
///
/// This value is deliberately cheap and copyable. It carries allocation
/// capability, not allocation ownership.
public struct GenericAllocator: ConcurrentAllocator {
    public static let shared = GenericAllocator()

    public init() {}

    public func allocate<T>(
        _ type: T.Type,
        capacity: Int
    ) -> UnsafeMutablePointer<T> {
        precondition(capacity >= 0, "capacity must be non-negative")
        return UnsafeMutablePointer<T>.allocate(capacity: capacity)
    }

    public func deallocate<T>(
        _ pointer: UnsafeMutablePointer<T>
    ) {
        pointer.deallocate()
    }
}
