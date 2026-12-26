import Allocators

// `allocator` depends on `owner`, so consuming the owner before the handle's
// final use is rejected. The check runs on SIL; -typecheck does not report it.
private func probe() {
    let owner = BumpAllocator(
        initialBytes: 128,
        alignment: 64
    )
    let allocator = owner.allocator

    owner.shutdown()

    let pointer = allocator.allocate(
        UInt64.self,
        capacity: 1
    )
    pointer.initialize(to: 1)
    allocator.clear(
        pointer,
        count: 1
    )
}
