import Testing

/// These suites redirect GladePaths.supportOverride for the whole process.
/// Serialising individual suites still lets two suites replace it at once.
@Suite(.serialized)
struct DiskFixtureTests {}
