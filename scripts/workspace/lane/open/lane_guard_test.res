open Testing

let scratch = prefix => Node.mkdtempSync(Node.join([Node.tmpdir(), prefix]))

describe("the lock two lane opens share", () => {
  test("is taken by one open and refused to another while that one lives", () => {
    let root = scratch("lane-lock-")
    expect(Lane_lock.take(~root, ~pid=11, ~alive=_ => true))->toEqual(Ok())
    expect(Lane_lock.take(~root, ~pid=12, ~alive=_ => true)->Result.isError)->toBe(true)
    Lane_lock.release(~root)
    expect(Lane_lock.take(~root, ~pid=12, ~alive=_ => true))->toEqual(Ok())
  })

  test("is taken over where the open holding it has ended", () => {
    let root = scratch("lane-lock-")
    expect(Lane_lock.take(~root, ~pid=11, ~alive=_ => true))->toEqual(Ok())
    expect(Lane_lock.take(~root, ~pid=12, ~alive=_ => false))->toEqual(Ok())
    expect(Node.readFileSync(Lane_lock.file(root)))->toBe("12")
  })

  test("is a file beside the lanes, which no listing of lanes reads", () => {
    let root = scratch("lane-lock-")
    expect(Lane_lock.take(~root, ~pid=11, ~alive=_ => true))->toEqual(Ok())
    expect(Lane_state.names(root))->toEqual([])
  })
})

describe("the lanes an open leaves", () => {
  test("name every lane a repository's workspace list lacks", () => {
    expect(Lane_kept.missing(~listed=["default", "b"], ~opened=["a", "b"]))->toEqual(["a"])
    expect(Lane_kept.missing(~listed=["default", "a", "b"], ~opened=["a", "b"]))->toEqual([])
  })

  test("are each checked against the workspace list of the repository they hold", () => {
    let root = scratch("lane-kept-")
    ["one", "two"]->Array.forEach(
      lane =>
        Node.mkdirAll(Node.join([Lane_state.lanes(root), lane, "monoflake", "driver", ".jj"])),
    )
    let asked = []
    let lost = Lane_kept.problems(
      ~root,
      ~listed=cwd => {
        asked->Array.push(cwd)
        Some(["default", "two"])
      },
    )
    expect(asked)->toEqual([Node.join([root, "repos", "monoflake/driver"])])
    expect(lost)->toEqual([Lane_kept.said(~lane="one", ~rel="monoflake/driver")])
  })
})
