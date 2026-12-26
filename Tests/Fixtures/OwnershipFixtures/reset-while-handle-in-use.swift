import Allocators

private func probe(
    _ owner: inout BumpAllocator
) {
    let allocator = owner.allocator
    owner.reset()
    _ = allocator.allocate(
        UInt64.self,
        capacity: 1
    )
}
