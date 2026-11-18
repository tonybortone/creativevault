import Testing
@testable import CreativeVaultCore

@Suite("A click on a save")
struct SaveClickTests {
    @Test("one plain click opens the save, with no second click")
    func plainClickOpens() {
        #expect(SaveClick.action(command: false, shift: false) == .open)
    }

    @Test("Command click adds the save to the selection or takes it out, and never opens it")
    func commandClickToggles() {
        #expect(SaveClick.action(command: true, shift: false) == .toggle)
    }

    @Test("Shift click selects the range from the anchor, and never opens it")
    func shiftClickExtends() {
        #expect(SaveClick.action(command: false, shift: true) == .extend)
        #expect(SaveClick.action(command: true, shift: true) == .extend, "Shift wins over Command, as before")
    }
}
