import RaceCore
import Testing

@Suite struct AppIdentityTests {
    @Test func slugIsSafeInFileNames() {
        #expect(!AppIdentity.slug.isEmpty)
        #expect(AppIdentity.slug.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "-") })
    }
}
