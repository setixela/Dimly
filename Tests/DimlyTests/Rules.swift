import XCTest
@testable import Dimly
final class Rules: XCTestCase {
    func testStages() {
        var p = Profile()
        XCTAssertEqual(p.target(2000,baseline:90,paused:false),90)
        p.enabled = true
        XCTAssertEqual([0,299,300,899,900,1800,0].map{ p.target(Double($0),baseline:90,paused:false) },[90,90,55,55,35,20,90])
        XCTAssertEqual(p.target(1800,baseline:90,paused:true),90)
        XCTAssertEqual(p.target(1800,baseline:15,paused:false),15)
    }
    func testSeparate() throws {
        var a = Profile()
        var b = a
        a.enabled = true
        b.minutes[0] = 1
        let copy = try JSONDecoder().decode(Profile.self,from:JSONEncoder().encode(a))
        XCTAssertEqual(copy.target(301,baseline:80,paused:false),55)
        XCTAssertEqual(b.target(301,baseline:80,paused:false),80)
    }
}
