import Testing

@Suite("Suites that load pages take turns")
struct PageTurnsTests {
  @Test("Clearing website data waits for every page suite, and later ones wait for it")
  func clearingRunsAlone() async {
    let turns = PageTurns(slots: 2)
    var running: [String] = [], order: [String] = []
    func run(_ name: String, _ needs: Int) -> Task<Void, Never> {
      Task {
        await turns.take(needs)
        running.append(name)
        order.append(name)
        #expect(running.count <= 2 && (needs == 1 || running == [name]))
        for _ in 0..<20 { await Task.yield() }
        running.removeAll { $0 == name }
        turns.giveBack(needs)
      }
    }
    let all = [run("a", 1), run("b", 1), run("c", 1), run("clear", 2), run("d", 1), run("e", 1)]
    for one in all { await one.value }
    #expect(order == ["a", "b", "c", "clear", "d", "e"])
    #expect(running.isEmpty)
  }
}
