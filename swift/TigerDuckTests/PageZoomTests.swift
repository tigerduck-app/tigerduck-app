import Testing
@testable import TigerDuck

struct PageZoomTests {
    @Test func mailTextSteps10PercentFrom50To200() {
        #expect(PageZoom.textSize.larger(than: 100) == 110)
        #expect(PageZoom.textSize.smaller(than: 100) == 90)
        #expect(PageZoom.textSize.larger(than: 190) == 200)
        #expect(PageZoom.textSize.larger(than: 200) == nil)
        #expect(PageZoom.textSize.smaller(than: 50) == nil)
        #expect(PageZoom.textSize.steps.count == 16)
    }

    @Test func courseNamesStep5PercentFrom50To200() {
        #expect(PageZoom.courseName.larger(than: 100) == 105)
        #expect(PageZoom.courseName.smaller(than: 100) == 95)
        #expect(PageZoom.courseName.larger(than: 200) == nil)
        #expect(PageZoom.courseName.smaller(than: 50) == nil)
    }

    @Test func aStoredTextSizeOffTheStepsIsHeldToTheEndsAndMovesToTheNextStep() {
        #expect(PageZoom.textSize.clamped(900) == 200)
        #expect(PageZoom.textSize.clamped(-5) == 50)
        #expect(PageZoom.textSize.clamped(125) == 125)
        #expect(PageZoom.textSize.larger(than: 125) == 130)
        #expect(PageZoom.textSize.smaller(than: 125) == 120)
    }
}
