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

    func testIdleInput() {
        for input in ["2:30", "2.5", "2,5", "2:16"] {
            XCTAssertEqual(IdleTime.ticks(input), 5)
        }
        for input in ["", "1:60", "-2", "nan", "inf"] {
            XCTAssertNil(IdleTime.ticks(input))
        }
        for tick in 1...480 {
            XCTAssertEqual(IdleTime.ticks(IdleTime.display(tick)), tick)
        }
    }

    func testLegacyAndHalfMinutes() throws {
        let json = #"{"enabled":true,"minutes":[5,15,30],"limits":[55,35,20],"fade":8}"#
        var profile = try JSONDecoder().decode(Profile.self, from: Data(json.utf8))
        profile.minutes = [0.5, 1, 1.5]
        let saved = try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(profile))
        XCTAssertEqual([29,30,59,60,89,90].map {
            saved.target(Double($0), baseline: 90, paused: false)
        }, [90,55,55,35,35,20])
    }
}
