import Allocators

/// 32 bytes, trivial: the size of a small syntax node.
struct Node {
    var kind: Int
    var start: Int
    var end: Int
    var next: Int
}

let nodeCount = 200_000

/// Allocates every node, keeps all of them alive, then clears them.
@inline(never)
func allocateNodes<A: Allocator & ~Escapable>(
    allocator: A
) -> Int {
    withUnsafeTemporaryAllocation(
        of: UnsafeMutablePointer<Node>.self,
        capacity: nodeCount
    ) { nodes in
        for index in 0..<nodeCount {
            let node = allocator.allocate(Node.self, capacity: 1)
            node.initialize(to: Node(kind: index & 7, start: index, end: index + 1, next: 0))
            nodes[index] = node
        }

        var total = 0
        for index in 0..<nodeCount {
            total &+= nodes[index].pointee.end
            allocator.clear(nodes[index], count: 1)
        }
        return total
    }
}

@inline(never)
func allocateNodesDirectly() -> Int {
    withUnsafeTemporaryAllocation(
        of: UnsafeMutablePointer<Node>.self,
        capacity: nodeCount
    ) { nodes in
        for index in 0..<nodeCount {
            let node = UnsafeMutablePointer<Node>.allocate(capacity: 1)
            node.initialize(to: Node(kind: index & 7, start: index, end: index + 1, next: 0))
            nodes[index] = node
        }

        var total = 0
        for index in 0..<nodeCount {
            total &+= nodes[index].pointee.end
            nodes[index].deallocate()
        }
        return total
    }
}

/// The same nodes as elements of one array: no separate allocations at all.
@inline(never)
func appendNodes() -> Int {
    var nodes: [Node] = []
    for index in 0..<nodeCount {
        nodes.append(Node(kind: index & 7, start: index, end: index + 1, next: 0))
    }

    var total = 0
    for node in nodes {
        total &+= node.end
    }
    return total
}

func measureSmallAllocations() {
    var reused = BumpAllocator(initialBytes: 4096)

    report(
        "\(nodeCount) nodes of 32 bytes (median, fastest, against the first row)",
        [
            Measurement("UnsafeMutablePointer.allocate") {
                allocateNodesDirectly()
            },
            Measurement("GenericAllocator") {
                allocateNodes(allocator: GenericAllocator())
            },
            Measurement("BumpAllocator, new arena per run") {
                let arena = BumpAllocator(initialBytes: nodeCount * MemoryLayout<Node>.stride)
                return allocateNodes(allocator: arena.allocator)
            },
            Measurement("BumpAllocator, reset per run") {
                reused.reset()
                return allocateNodes(allocator: reused.allocator)
            },
            Measurement("BumpAllocator, grown from 4 KB per run") {
                let arena = BumpAllocator(initialBytes: 4096)
                return allocateNodes(allocator: arena.allocator)
            },
            Measurement("one [Node], append") {
                appendNodes()
            },
        ]
    )
}
