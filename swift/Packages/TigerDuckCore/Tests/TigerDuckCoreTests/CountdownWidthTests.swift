import Testing
import TigerDuckCore

struct CountdownWidthTests {
    @Test(arguments: [(59, "0:00"), (3_540, "00:00"), (3_600, "0:00:00"), (36_000, "00:00:00")])
    func theWidestValueHasTheDigitsOfTheFirst(seconds: Int, widest: String) {
        #expect(CountdownWidth.widest(seconds: seconds) == widest)
    }
}
