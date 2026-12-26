import Allocators

private struct Incomplete: Allocator {
    func allocate<T>(
        _ type: T.Type,
        capacity: Int
    ) -> UnsafeMutablePointer<T> {
        .allocate(capacity: capacity)
    }
}
