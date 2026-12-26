/// Common typealiases for byte-oriented slices.
/// These are non-owning, escapable views over contiguous memory.
///
/// Lifetime is the caller’s responsibility.
public typealias ByteSlice = UnsafeBufferPointer<UInt8>
public typealias MutableByteSlice = UnsafeMutableBufferPointer<UInt8>
