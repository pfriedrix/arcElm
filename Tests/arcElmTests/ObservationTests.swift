import Observation
import Testing
@testable import arcElm

private struct EquatableReducer: Reducer {
    struct State: Equatable, Sendable { var count = 0 }
    enum Action: Sendable { case increment, nothing, reload }
    enum Event: Sendable { case reloaded(Int) }

    func reduce(into state: inout State, _ message: Message) -> Effect {
        switch message {
        case .action(.increment):
            state.count += 1
            return .none
        case .action(.nothing):
            return .none
        case .action(.reload):
            let count = state.count
            return .send(.reloaded(count))
        case let .event(.reloaded(count)):
            state.count = count
            return .none
        }
    }
}

/// A state whose `==` ignores `note`, as a hand-written `==` may.
private struct NoteReducer: Reducer {
    struct State: Equatable, Sendable {
        var count = 0
        var note = ""
        static func == (lhs: State, rhs: State) -> Bool { lhs.count == rhs.count }
    }
    enum Action: Sendable { case noted(String) }

    func reduce(into state: inout State, _ message: Message) -> Effect {
        switch message {
        case let .action(.noted(note)):
            state.note = note
            return .none
        }
    }
}

private struct PlainReducer: Reducer {
    struct State: Sendable { var count = 0 }
    enum Action: Sendable { case nothing }

    func reduce(into state: inout State, _ message: Message) -> Effect {
        .none
    }
}

/// Counts how many times a reader of `store.state` would be told to update.
@MainActor
private final class Observed<R: Reducer> {
    private(set) var changes = 0
    private let store: Store<R>

    init(_ store: Store<R>) {
        self.store = store
        track()
    }

    private func track() {
        withObservationTracking { _ = store.state } onChange: { [weak self] in
            MainActor.assumeIsolated {
                self?.changes += 1
                self?.track()
            }
        }
    }
}

@MainActor
struct ObservationTests {
    @Test func `An action that leaves an equatable state unchanged doesn't notify observers`() {
        let store = Store(initial: EquatableReducer.State(), reducer: EquatableReducer(), trace: .ignore)
        let observed = Observed(store)

        store.send(.nothing)

        #expect(observed.changes == 0)
    }

    @Test func `An event from an effect that leaves an equatable state unchanged doesn't notify observers`() {
        let store = Store(initial: EquatableReducer.State(), reducer: EquatableReducer(), trace: .ignore)
        let observed = Observed(store)

        store.send(.reload)

        #expect(observed.changes == 0)
    }

    @Test func `An action that changes an equatable state notifies observers`() {
        let store = Store(initial: EquatableReducer.State(), reducer: EquatableReducer(), trace: .ignore)
        let observed = Observed(store)

        store.send(.increment)

        #expect(observed.changes == 1)
        #expect(store.state.count == 1)
    }

    @Test func `A change its == ignores is kept without notifying observers`() {
        let store = Store(initial: NoteReducer.State(), reducer: NoteReducer(), trace: .ignore)
        let observed = Observed(store)

        store.send(.noted("synced"))

        #expect(store.state.note == "synced")
        #expect(observed.changes == 0)
    }

    @Test func `A state that isn't equatable notifies observers after every action`() {
        let store = Store(initial: PlainReducer.State(), reducer: PlainReducer(), trace: .ignore)
        let observed = Observed(store)

        store.send(.nothing)

        #expect(observed.changes == 1)
    }
}
