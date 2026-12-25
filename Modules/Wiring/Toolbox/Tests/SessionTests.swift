import Testing
import Toolkit

private final class Service: Sendable {}

@Test func replacesLogin() async throws {
  let current = CurrentSession()
  let user = UserSession.User(id: "a", name: "A", email: "")
  let first = UserSession(user: user) { "first" }
  current.start(first)
  let service = first.shared { Service() }
  #expect(service === first.shared { Service() })

  current.start(UserSession(user: user) { "second" })
  #expect(service !== current.get().shared { Service() })
  await #expect(throws: SessionEnded.self) { try await first.token() }
  #expect(try await current.get().token() == "second")
}

@Test func signOutDuringTokenRefresh() async {
  let current = CurrentSession()
  let user = UserSession.User(id: "a", name: "A", email: "")
  let session = UserSession(user: user) {
    current.end()
    return "stale"
  }
  current.start(session)
  await #expect(throws: SessionEnded.self) { try await session.token() }
}

@Test func nestedOverridesRestoreOuterProvider() async {
  let outer = Service()
  let inner = Service()
  await Plugboard.with(outer) {
    await Plugboard.with(inner) {
      #expect(Plugboard.resolve(Service.self) === inner)
    }
    #expect(Plugboard.resolve(Service.self) === outer)
  }
}
