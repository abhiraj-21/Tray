import Foundation

/// Developer aid: `Tray --todo-test` checks the local to-do ordering rules (open items stay above
/// completed ones, reordering stays within a section) and exits non-zero if anything fails.
enum DevTodoTest {
    static func run() -> Int32 {
        var failures = 0

        func item(_ title: String, done: Bool = false) -> TodoItem { TodoItem(title: title, done: done) }
        func titles(_ todos: [TodoItem]) -> String {
            todos.map { $0.done ? "[\($0.title)]" : $0.title }.joined(separator: " ")
        }
        func check(_ name: String, _ actual: [TodoItem], _ expected: String) {
            let got = titles(actual)
            let ok = got == expected
            if !ok { failures += 1 }
            print("\(ok ? "PASS" : "FAIL")  \(name): \(got)\(ok ? "" : "  (expected \(expected))")")
        }

        let a = item("a"), b = item("b"), c = item("c"), x = item("x", done: true), y = item("y", done: true)
        let list = [a, b, c, x, y]

        // --- normalizing
        check("mixed list puts completed items last, order kept",
              TodoOrder.normalized([x, a, y, b]), "a b [x] [y]")
        check("all open is unchanged", TodoOrder.normalized([c, a, b]), "c a b")

        // --- moving open items
        check("move open item to top", TodoOrder.moved(list, id: c.id, to: 0), "c a b [x] [y]")
        check("move open item down one", TodoOrder.moved(list, id: a.id, to: 1), "b a c [x] [y]")
        check("open item dragged past completed ones stops at end of open section",
              TodoOrder.moved(list, id: a.id, to: 4), "b c a [x] [y]")
        check("negative target clamps to top", TodoOrder.moved(list, id: b.id, to: -3), "b a c [x] [y]")

        // --- moving completed items
        check("completed item dragged to top stays below open items",
              TodoOrder.moved(list, id: y.id, to: 0), "a b c [y] [x]")
        check("completed item reorders within completed section",
              TodoOrder.moved(list, id: x.id, to: 4), "a b c [y] [x]")
        check("unknown id leaves list unchanged", TodoOrder.moved(list, id: UUID(), to: 0), "a b c [x] [y]")

        // --- toggling
        check("completing an item moves it to the top of the completed section",
              TodoOrder.toggled(list, id: a.id), "b c [a] [x] [y]")
        check("reopening an item moves it to the bottom of the open section",
              TodoOrder.toggled(list, id: y.id), "a b c y [x]")
        check("completing the only open item", TodoOrder.toggled([a, x], id: a.id), "[a] [x]")
        check("reopening into an empty open section", TodoOrder.toggled([x, y], id: y.id), "y [x]")

        print(failures == 0 ? "All to-do ordering checks passed." : "\(failures) to-do ordering check(s) failed.")
        return failures == 0 ? 0 : 1
    }
}
