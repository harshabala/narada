import Testing
@testable import Narada

@Suite struct SmokeTests {
    @Test func height() { #expect(NaradaTheme.buttonHeight == 28) }
}
