actor HeldLookups {
    private(set) var calls = 0
    private var opened = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func arrive() async {
        calls += 1
        if !opened { await withCheckedContinuation { waiting.append($0) } }
    }

    func open() {
        opened = true
        waiting.forEach { $0.resume() }
        waiting = []
    }
}
