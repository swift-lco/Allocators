import Allocators

private struct TestFailure: Error, CustomStringConvertible {
    let message: String

    var description: String {
        message
    }
}

private struct TestCase {
    let name: String
    let body: () throws -> Void
}

package enum TestAllocators {
    package static func runAll(arguments: [String]) throws {
        try runTests(
            allocatorTests + bufferTests,
            suite: "talloc",
            arguments: arguments
        )
    }

    package static func runAllocator(arguments: [String]) throws {
        try runTests(
            allocatorTests,
            suite: "talloc_allocator",
            arguments: arguments
        )
    }

    package static func runBuffer(arguments: [String]) throws {
        try runTests(
            bufferTests,
            suite: "talloc_buffer",
            arguments: arguments
        )
    }

    private static var allocatorTests: [TestCase] {
        [
            .init(
                name: "generic-allocator-copyable-capability",
                body: testGenericAllocatorCopyableCapability
            ),
            .init(
                name: "debug-owner-copyable-handle",
                body: testDebugOwnerCopyableHandle
            ),
            .init(
                name: "debug-deconstruct-deallocate",
                body: testDebugDeconstructDeallocate
            ),
            .init(
                name: "debug-report",
                body: testDebugReport
            ),
            .init(
                name: "bump-owner-copyable-handle",
                body: testBumpOwnerCopyableHandle
            ),
            .init(
                name: "bump-grows-and-keeps-pointers",
                body: testBumpGrowsAndKeepsPointers
            ),
            .init(
                name: "bump-aligns-every-allocation",
                body: testBumpAlignsEveryAllocation
            ),
            .init(
                name: "bump-reset-reuses-largest-chunk",
                body: testBumpResetReusesLargestChunk
            ),
            .init(
                name: "zero-capacity",
                body: testZeroCapacity
            ),
        ]
    }

    private static var bufferTests: [TestCase] {
        [
            .init(
                name: "buffer-handle-views",
                body: testBufferHandleViews
            ),
            .init(
                name: "borrowed-buffer-tracked-cleanup",
                body: testBorrowedBufferTrackedCleanup
            ),
            .init(
                name: "owned-buffer-tracked-cleanup",
                body: testOwnedBufferTrackedCleanup
            ),
            .init(
                name: "unsafe-buffer-handle-helpers",
                body: testUnsafeBufferHandleHelpers
            ),
            .init(
                name: "empty-buffers",
                body: testEmptyBuffers
            ),
            .init(
                name: "spans-read-and-write",
                body: testSpansReadAndWrite
            ),
            .init(
                name: "elements-are-released-once",
                body: testElementsAreReleasedOnce
            ),
            .init(
                name: "slice-helpers",
                body: testSliceHelpers
            ),
        ]
    }

    private static func runTests(
        _ tests: [TestCase],
        suite: String,
        arguments: [String]
    ) throws {
        let unsupported = arguments.filter { $0 != "--verbose" }
        guard unsupported.isEmpty else {
            throw TestFailure(
                message: "unsupported arguments: \(unsupported.joined(separator: " "))"
            )
        }

        let verbose = arguments.contains("--verbose")
        var failures: [String] = []

        for test in tests {
            do {
                try test.body()
                if verbose {
                    print("PASS \(suite) :: \(test.name)")
                }
            } catch {
                failures.append("\(test.name): \(error)")
                print("FAIL \(suite) :: \(test.name) :: \(error)")
            }
        }

        guard failures.isEmpty else {
            throw TestFailure(
                message: "\(suite) failed \(failures.count)/\(tests.count) tests"
            )
        }

        print("PASS \(suite) :: \(tests.count)/\(tests.count)")
    }

    private static func expect(
        _ condition: @autoclosure () -> Bool,
        _ message: String
    ) throws {
        guard condition() else {
            throw TestFailure(message: message)
        }
    }

    private static func testGenericAllocatorCopyableCapability() throws {
        let allocator = GenericAllocator()
        let copied = allocator

        let pointer = allocator.allocate(
            Int.self,
            capacity: 4
        )
        pointer.initialize(
            repeating: 7,
            count: 4
        )

        try expect(pointer[0] == 7, "first element should be initialized")
        try expect(pointer[3] == 7, "last element should be initialized")

        copied.clear(
            pointer,
            count: 4
        )
    }

    private static func testDebugOwnerCopyableHandle() throws {
        let owner = DebugAllocator(
            alloc: GenericAllocator(),
            options: .init(
                reportLeaksOnDeinit: false
            )
        )
        let allocator = owner.allocator
        let copied = allocator

        let pointer = copied.allocate(
            Int.self,
            capacity: 2
        )
        pointer.initialize(
            repeating: 11,
            count: 2
        )

        try expect(
            owner.inspector.leaks(),
            "allocation through copied handle should be visible to owner"
        )

        allocator.clear(
            pointer,
            count: 2
        )

        try expect(
            !owner.inspector.leaks(),
            "clearing through another handle copy should clear the same domain"
        )
    }

    private static func testDebugDeconstructDeallocate() throws {
        let owner = DebugAllocator(
            alloc: GenericAllocator(),
            options: .init(
                reportLeaksOnDeinit: false
            )
        )
        let allocator = owner.allocator

        let pointer = allocator.allocate(
            Int.self,
            capacity: 3
        )
        pointer.initialize(
            repeating: 5,
            count: 3
        )

        allocator.deconstruct(
            pointer,
            count: 3
        )

        try expect(
            owner.inspector.leaks(),
            "deconstructed storage should remain tracked until deallocation"
        )

        allocator.deallocate(pointer)

        try expect(
            !owner.inspector.leaks(),
            "deallocation should finish the tracked allocation lifecycle"
        )
    }

    private static func testDebugReport() throws {
        let owner = DebugAllocator(
            alloc: GenericAllocator(),
            options: .init(
                reportLeaksOnDeinit: false
            )
        )
        let allocator = owner.allocator

        let pointer = allocator.allocate(
            UInt8.self,
            capacity: 3
        )
        pointer.initialize(
            repeating: 0x2A,
            count: 3
        )

        let report = owner.inspector.report()

        try expect(
            report?.contains("capacity: 3") == true,
            "leak report should include allocation capacity"
        )
        try expect(
            report?.contains("bytes: 3") == true,
            "leak report should include byte count"
        )

        allocator.clear(
            pointer,
            count: 3
        )

        try expect(
            owner.inspector.report() == nil,
            "report should disappear after clear"
        )
    }

    private static func testBumpOwnerCopyableHandle() throws {
        let owner = BumpAllocator(
            initialBytes: 512,
            alignment: 64
        )
        let allocator = owner.allocator
        let copied = allocator

        let first = allocator.allocate(
            Int.self,
            capacity: 4
        )
        first.initialize(
            repeating: 13,
            count: 4
        )

        let usedAfterFirst = owner.usedBytes

        let second = copied.allocate(
            UInt64.self,
            capacity: 2
        )
        second.initialize(
            repeating: 21,
            count: 2
        )

        try expect(
            owner.usedBytes > usedAfterFirst,
            "copied bump handle should advance the same allocation domain"
        )
        try expect(
            first[0] == 13,
            "first bump allocation should remain valid"
        )
        try expect(
            second[1] == 21,
            "second bump allocation should remain valid"
        )

        allocator.clear(
            first,
            count: 4
        )
        copied.clear(
            second,
            count: 2
        )
    }

    private static func testBumpGrowsAndKeepsPointers() throws {
        let owner = BumpAllocator(initialBytes: 64)
        let allocator = owner.allocator
        var pointers: [UnsafeMutablePointer<Int>] = []

        for index in 0..<1_000 {
            let pointer = allocator.allocate(Int.self, capacity: 3)
            pointer.initialize(repeating: index, count: 3)
            pointers.append(pointer)
        }

        // larger than twice the current chunk
        let large = allocator.allocate(Int.self, capacity: 100_000)
        large.initialize(repeating: -1, count: 100_000)

        try expect(
            pointers.enumerated().allSatisfy { $1[0] == $0 && $1[2] == $0 },
            "earlier allocations should survive growth"
        )
        try expect(
            owner.usedBytes == 1_000 * 24 + 800_000,
            "used bytes should cover every chunk, was \(owner.usedBytes)"
        )
        try expect(
            owner.reservedBytes >= owner.usedBytes,
            "reserved bytes should cover the used bytes"
        )
    }

    private static func testBumpAlignsEveryAllocation() throws {
        let owner = BumpAllocator(initialBytes: 32, alignment: 1)
        let allocator = owner.allocator

        for _ in 0..<50 {
            _ = allocator.allocate(UInt8.self, capacity: 1)
            let wide = allocator.allocate(SIMD8<Double>.self, capacity: 1)
            try expect(
                Int(bitPattern: wide) % MemoryLayout<SIMD8<Double>>.alignment == 0,
                "alignment above the arena's own should be honoured"
            )
        }
    }

    private static func testBumpResetReusesLargestChunk() throws {
        var owner = BumpAllocator(initialBytes: 64)

        func fill(_ allocator: BumpAllocator.Handle) {
            for _ in 0..<100 {
                allocator.allocate(Int.self, capacity: 8).initialize(repeating: 1, count: 8)
            }
        }

        fill(owner.allocator)
        owner.reset()
        try expect(owner.usedBytes == 0, "reset should make all bytes available")

        fill(owner.allocator)
        owner.reset()
        let settled = owner.reservedBytes

        for _ in 0..<10 {
            fill(owner.allocator)
            owner.reset()
        }

        try expect(
            owner.reservedBytes == settled,
            "repeated equal work should stop growing the arena"
        )
    }

    private static func testZeroCapacity() throws {
        let owner = BumpAllocator(initialBytes: 8)
        let bump = owner.allocator
        _ = bump.allocate(UInt8.self, capacity: 8)
        let used = owner.usedBytes
        bump.clear(bump.allocate(Int.self, capacity: 0), count: 0)
        try expect(owner.usedBytes == used, "zero capacity should use no bytes")

        let generic = GenericAllocator()
        generic.clear(generic.allocate(Int.self, capacity: 0), count: 0)
    }

    private static func testEmptyBuffers() throws {
        let arena = BumpAllocator(initialBytes: 64)
        let borrowed = makeBuffer(count: 0, allocator: arena.allocator) { $0 }
        try expect(borrowed.isEmpty && borrowed.span.isEmpty, "borrowed buffer should be empty")

        let owned = makeOwnedBuffer(count: 0, allocator: GenericAllocator()) { $0 }
        try expect(owned.isEmpty && owned.span.isEmpty, "owned buffer should be empty")

        let handle = makeUnsafeBufferHandle(count: 0, allocator: GenericAllocator()) { $0 }
        try expect(handle.slice.isEmpty, "unsafe handle should be empty")
        destroyUnsafeBufferHandle(handle, allocator: GenericAllocator())
    }

    private static func testSpansReadAndWrite() throws {
        let arena = BumpAllocator(initialBytes: 64)
        var borrowed = makeBuffer(count: 4, allocator: arena.allocator) { $0 }
        var owned = makeOwnedBuffer(count: 4, allocator: GenericAllocator()) { $0 }

        func double(_ values: inout MutableSpan<Int>) {
            for index in values.indices {
                values[index] *= 2
            }
        }

        var borrowedSpan = borrowed.mutableSpan
        double(&borrowedSpan)
        var ownedSpan = owned.mutableSpan
        double(&ownedSpan)

        borrowed[0] = 7
        owned[0] = 7

        try expect(
            borrowed.span[0] == 7 && borrowed.span[3] == 6 && borrowed.span.count == 4,
            "borrowed buffer should show writes through its span"
        )
        try expect(
            owned.span[0] == 7 && owned.span[3] == 6 && owned.span.count == 4,
            "owned buffer should show writes through its span"
        )
    }

    private static func testElementsAreReleasedOnce() throws {
        final class Element {}
        weak var last: Element?

        do {
            let arena = BumpAllocator(initialBytes: 16)
            let buffer = makeBuffer(count: 100, allocator: arena.allocator) { _ in
                let element = Element()
                last = element
                return element
            }
            try expect(buffer.count == 100 && last != nil, "buffer should hold its elements")
        }

        try expect(last == nil, "buffer in an arena should release its elements")
    }

    private static func testBufferHandleViews() throws {
        let allocator = GenericAllocator()
        let pointer = allocator.allocate(
            Int.self,
            capacity: 3
        )
        pointer.initialize(
            repeating: 0,
            count: 3
        )
        defer {
            allocator.clear(
                pointer,
                count: 3
            )
        }

        let handle = BufferHandle(
            ptr: pointer,
            count: 3
        )
        let mutable = handle.mutableSlice
        mutable[0] = 4
        mutable[1] = 8
        mutable[2] = 15

        try expect(handle.count == 3, "buffer handle should retain count")
        try expect(handle.slice[0] == 4, "read-only view should see first write")
        try expect(handle.slice[1] == 8, "read-only view should see second write")
        try expect(handle.slice[2] == 15, "read-only view should see third write")
    }

    private static func testBorrowedBufferTrackedCleanup() throws {
        let owner = DebugAllocator(
            alloc: GenericAllocator(),
            options: .init(
                reportLeaksOnDeinit: false
            )
        )
        let allocator = owner.allocator

        do {
            let buffer = makeBuffer(
                count: 4,
                allocator: allocator,
                initial: { index in
                    index * 3
                }
            )

            try expect(
                buffer[0] == 0,
                "borrowed buffer should initialize first value"
            )
            try expect(
                buffer[3] == 9,
                "borrowed buffer should initialize final value"
            )
            try expect(
                owner.inspector.leaks(),
                "borrowed buffer allocation should be tracked while live"
            )
        }

        try expect(
            !owner.inspector.leaks(),
            "borrowed buffer deinit should clear through its captured allocator"
        )
    }

    private static func testOwnedBufferTrackedCleanup() throws {
        let owner = DebugAllocator(
            alloc: GenericAllocator(),
            options: .init(
                reportLeaksOnDeinit: false
            )
        )

        do {
            let buffer = makeOwnedBuffer(
                count: 3,
                allocator: owner.allocator,
                initial: { index in
                    index + 10
                }
            )

            try expect(
                buffer[0] == 10,
                "owned buffer should initialize first value"
            )
            try expect(
                buffer[2] == 12,
                "owned buffer should initialize final value"
            )
            try expect(
                owner.inspector.leaks(),
                "owned buffer allocation should be tracked while live"
            )
        }

        try expect(
            !owner.inspector.leaks(),
            "owned buffer deinit should clear through its stored allocator"
        )
    }

    private static func testUnsafeBufferHandleHelpers() throws {
        let allocator = GenericAllocator()

        let handle = makeUnsafeBufferHandle(
            count: 3,
            allocator: allocator,
            initial: { index in
                index * 4
            }
        )

        try expect(
            handle.slice[0] == 0,
            "unsafe handle helper should initialize first value"
        )
        try expect(
            handle.slice[2] == 8,
            "unsafe handle helper should initialize final value"
        )

        destroyUnsafeBufferHandle(
            handle,
            allocator: allocator
        )
    }

    private static func testSliceHelpers() throws {
        let allocator = GenericAllocator()
        let pointer = allocator.allocate(
            Int.self,
            capacity: 4
        )

        pointer.advanced(by: 0).initialize(to: 1)
        pointer.advanced(by: 1).initialize(to: 2)
        pointer.advanced(by: 2).initialize(to: 3)
        pointer.advanced(by: 3).initialize(to: 4)

        defer {
            allocator.clear(
                pointer,
                count: 4
            )
        }

        let mutable = UnsafeMutableBufferPointer(
            start: pointer,
            count: 4
        )

        try expect(
            _exampleSumSlice(
                UnsafeBufferPointer(
                    start: mutable.baseAddress,
                    count: mutable.count
                )
            ) == 10,
            "sum helper should total the slice"
        )

        _exampleDoubleInPlace(mutable)

        try expect(mutable[0] == 2, "first value should double")
        try expect(mutable[1] == 4, "second value should double")
        try expect(mutable[2] == 6, "third value should double")
        try expect(mutable[3] == 8, "fourth value should double")
    }
}

