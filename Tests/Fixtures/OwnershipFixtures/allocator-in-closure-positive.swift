import Allocators

private func copy<A: Allocator & ~Escapable>(
    _ source: [UInt8],
    allocator: A
) -> Int {
    source.withUnsafeBufferPointer { bytes in
        let pointer = allocator.allocate(
            UInt8.self,
            capacity: bytes.count
        )
        pointer.initialize(repeating: 0, count: bytes.count)
        allocator.clear(pointer, count: bytes.count)
        return bytes.count
    }
}

private func probe(
    _ owner: borrowing BumpAllocator
) {
    _ = copy([1, 2], allocator: owner.allocator)
}
