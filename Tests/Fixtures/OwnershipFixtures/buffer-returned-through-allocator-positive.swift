import Allocators

// The buffer depends on the arena, not on the parameter it was made through.
@_lifetime(copy allocator)
private func squares<A: Allocator & ~Escapable>(
    allocator: A
) -> BorrowedBuffer<Int, A> {
    makeBuffer(
        count: 4,
        allocator: allocator
    ) { index in
        index * index
    }
}

private func probe(
    _ owner: borrowing BumpAllocator
) {
    _ = squares(allocator: owner.allocator)[2]
}
