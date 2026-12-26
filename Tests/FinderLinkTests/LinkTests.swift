import Foundation
import Testing
@testable import FinderLink

@Suite struct Links {
    private let name = "com.zawalid.pathbar.test." + UUID().uuidString

    @Test func aMessageIsAnswered() throws {
        let server = try #require(LinkServer(name: name) { Data("got ".utf8) + $0 })
        defer { server.stop() }
        for text in ["été", "", String(repeating: "x", count: 200_000)] {
            #expect(LinkClient.send(Data(text.utf8), to: name, wait: 2) == Data("got ".utf8) + Data(text.utf8))
        }
    }

    @Test func nobodyThere() throws {
        #expect(LinkClient.send(Data("a".utf8), to: name, wait: 2) == nil)
        let server = try #require(LinkServer(name: name) { $0 })
        server.stop()
        #expect(LinkClient.send(Data("a".utf8), to: name, wait: 2) == nil)
    }

    @Test func aSlowAnswerIsNotWaitedFor() throws {
        let server = try #require(LinkServer(name: name) { data in
            Thread.sleep(forTimeInterval: 1)
            return data
        })
        defer { server.stop() }
        let start = ContinuousClock.now
        #expect(LinkClient.send(Data("a".utf8), to: name, wait: 0.1) == nil)
        #expect(ContinuousClock.now - start < .milliseconds(700))
    }

    @Test func oneServerForEachName() throws {
        let server = try #require(LinkServer(name: name) { $0 })
        defer { server.stop() }
        #expect(LinkServer(name: name) { _ in nil } == nil)
        #expect(LinkClient.send(Data("a".utf8), to: name, wait: 2) == Data("a".utf8))
    }

    @Test func messagesSurviveTheTrip() throws {
        let messages: [MenuMessage] = [
            .ask(MenuQuestion(isBackground: false, folder: "/a \"b\"\né", items: ["/x", "/y"])), .choose(menu: "m", choice: 3),
        ]
        for message in messages { #expect(try JSONDecoder().decode(MenuMessage.self, from: JSONEncoder().encode(message)) == message) }
    }
}
