import GoalKit
import Testing

struct DisplayNameTests {
    @Test func firstDotLastShowsFirstName() {
        #expect(DisplayName.friendly("zane.bookbinder") == "Zane")
        #expect(DisplayName.friendly("Zane") == "Zane")
        #expect(DisplayName.friendly("a.b.c") == "a.b.c")
        #expect(DisplayName.friendly("zane@example.com") == "zane@example.com")
    }
}
