import Allocators

private func probe(
    _ owner: inout BumpAllocator
) {
    _ = owner.allocator.allocate(
        UInt64.self,
        capacity: 1
    )
    owner.reset()
    _ = owner.allocator.allocate(
        UInt64.self,
        capacity: 1
    )
}
