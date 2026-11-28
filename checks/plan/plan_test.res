open Testing

let item = (~repos=["workspace"], ~line=?, ~defect=?, ~parked=?, id): Work.item => {
  id,
  says: id,
  repos,
  after: [],
  holds: Owes("a test"),
  ?line,
  ?defect,
  ?parked,
}

describe("the line of a plan item", () => {
  test("is monoflake's for an item of a monoflake repository's plan", () => {
    expect(Plan.lineOf(item("a", ~repos=["monoflake/cloud"]), ~owner="monoflake/cloud"))->toEqual(
      Work.Monoflake,
    )
  })

  test("is monoflake's for a workspace item naming any monoflake repository", () => {
    expect(
      Plan.lineOf(item("a", ~repos=["workspace", "monoflake/driver"]), ~owner="workspace"),
    )->toEqual(Work.Monoflake)
  })

  test("is side's for an item naming side projects alone, the shared rfcs passed over", () => {
    expect(Plan.lineOf(item("a", ~repos=["seam", "canmi/rfcs"]), ~owner="workspace"))->toEqual(
      Work.Side,
    )
    expect(Plan.lineOf(item("a", ~repos=["apps/rdm"]), ~owner="workspace"))->toEqual(Work.Side)
  })

  test("is base's for an item naming the workspace alone", () => {
    expect(Plan.lineOf(item("a"), ~owner="workspace"))->toEqual(Work.Base)
    expect(
      Plan.lineOf(item("a", ~repos=["workspace", "canmi-labs/works"]), ~owner="workspace"),
    )->toEqual(Work.Webstack)
  })

  test("is webstack's for the rest, a side project beside canmi/web among them", () => {
    expect(Plan.lineOf(item("a", ~repos=["canmi/web", "seam"]), ~owner="workspace"))->toEqual(
      Work.Webstack,
    )
    expect(Plan.lineOf(item("a", ~repos=["seamless"]), ~owner="workspace"))->toEqual(Work.Webstack)
  })

  test("is the one an item marks over the one it would be given", () => {
    expect(
      Plan.lineOf(item("a", ~repos=["monoflake/cloud"], ~line=Webstack), ~owner="workspace"),
    )->toEqual(Work.Webstack)
  })
})

describe("what plan lists", () => {
  let plain: Plan.asked = {defects: false, parked: false, line: None}
  let direction = item("direction")
  let defect = item("defect", ~defect=true)
  let parked = item("parked", ~parked=true)
  let both = item("both", ~defect=true, ~parked=true)
  let all = [direction, defect, parked, both]
  let shown = asked =>
    all->Array.filter(one => Plan.listed(one, ~owner="workspace", ~asked))->Array.map(one => one.id)

  test("the direction not parked by default", () => {
    expect(shown(plain))->toEqual(["direction"])
  })

  test("the defects not parked on --defects", () => {
    expect(shown({...plain, defects: true}))->toEqual(["defect"])
  })

  test("every parked item on --parked, a defect among them", () => {
    expect(shown({...plain, parked: true}))->toEqual(["parked", "both"])
  })

  test("both sets on both flags, never the direction", () => {
    expect(shown({...plain, defects: true, parked: true}))->toEqual(["defect", "parked", "both"])
  })

  test("only the asked line's", () => {
    let mono = item("mono", ~repos=["monoflake/platform"])
    let listed = line => Plan.listed(mono, ~owner="workspace", ~asked={...plain, line: Some(line)})
    expect(listed(Work.Monoflake))->toBe(true)
    expect(listed(Work.Webstack))->toBe(false)
  })
})

describe("a line marked where it is given", () => {
  let problems = items =>
    Plan.problemsIn(
      items,
      ~repos=["monoflake/cloud", "canmi/web"],
      ~rules=[],
      ~has=_ => true,
      ~passes=_ => None,
      ~rfc=(_, _) => true,
      ~committed=(_, _) => None,
    )

  test("is refused as a mark that says nothing", () => {
    expect(problems([item("a", ~repos=["canmi/web"], ~line=Webstack)]))->toEqual([
      "plan a: marks the line webstack, which its plan and repositories already give",
    ])
  })

  test("is kept where it differs from the one given", () => {
    expect(problems([item("a", ~repos=["canmi/web"], ~line=Monoflake)]))->toEqual([])
  })
})

describe("the marks of a repository's plan", () => {
  let parsed = text => Repo_plan.parse(text, ~owner="fixture/cloud")

  test("reads a line, a defect and parked", () => {
    let read = parsed(`{"items": [
      {"id": "a", "says": "a", "holds": {"owes": "x"}, "line": "webstack", "defect": true, "parked": true}
    ]}`)
    switch read {
    | Ok([one]) =>
      expect(one.line)->toEqual(Some(Work.Webstack))
      expect(one.defect)->toEqual(Some(true))
      expect(one.parked)->toEqual(Some(true))
    | _ => expect(read)->toEqual(Error("one item"))
    }
  })

  test("refuses a line that is none of the three", () => {
    expect(
      parsed(`{"items": [{"id": "a", "says": "a", "holds": {"owes": "x"}, "line": "web"}]}`),
    )->toEqual(Error("a: line web is not one of base, monoflake, webstack, side"))
  })

  test("refuses a mark written false", () => {
    expect(
      parsed(`{"items": [{"id": "a", "says": "a", "holds": {"owes": "x"}, "parked": false}]}`),
    )->toEqual(Error("a: parked is written only as true, and left out otherwise"))
  })
})

describe("the deferred list a check ends with", () => {
  let source = (items): Repo_plan.source => {
    owner: "fixture/cloud",
    file: "model/plan.json",
    isPrivate: false,
    text: "",
    items,
    boundary: {exports: [], depends: []},
  }
  let waits = (~parked=?, ~repos=["fixture/cloud"], id): Work.item => {
    id,
    says: id,
    repos,
    after: [],
    holds: Owes("x"),
    waits: Author,
    ?parked,
  }
  let plain = line => line->String.replaceRegExp(/\u001b\[\d+m/g, "")

  test("leaves a parked item out and counts it in one line", () => {
    let sources = [source([waits("kept"), waits("quiet", ~parked=true), item("ready")])]
    expect(
      Repo_plan.waitingIn(sources, ~repo=None, ~hidden=false, ~due=_ => false)->Array.map(plain),
    )->toEqual(["deferred fixture/cloud:kept: kept -- fixture/cloud; until the author says"])
    expect(
      Repo_plan.parkedLine(Repo_plan.parkedIn(sources, ~repo=None))->Array.map(plain),
    )->toEqual(["deferred and parked: 1; mise run plan --parked lists them"])
  })

  test("counts only the parked items naming the repository asked", () => {
    let sources = [source([waits("one", ~parked=true), waits("two", ~parked=true, ~repos=["x"])])]
    expect(Repo_plan.parkedIn(sources, ~repo=Some("x")))->toBe(1)
  })

  test("says nothing where nothing is parked", () => {
    expect(Repo_plan.parkedLine(0))->toEqual([])
  })
})
