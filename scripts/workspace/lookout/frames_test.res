open Testing

describe("a line of the watchdog's event file", () => {
  test("reads its moment, kind, target and text", () => {
    let line = "2026-11-28T22:25:58.036Z unread to=supervisor ended 0, nobody read it: 2026"
    expect(Frames.eventOf(line))->toEqual(
      Some({
        Frames.at: Date.fromString("2026-11-28T22:25:58.036Z")->Date.getTime,
        kind: "unread",
        to: Some("supervisor"),
        text: "ended 0, nobody read it: 2026",
      }),
    )
  })

  test("reads one with no target, and refuses one with no moment", () => {
    let line = "2026-11-28T22:27:58.368Z context workspace-28 advisor 604064 tokens"
    expect(Frames.eventOf(line)->Option.map(event => (event.kind, event.to, event.text)))->toEqual(
      Some(("context", None, "workspace-28 advisor 604064 tokens")),
    )
    expect(Frames.eventOf("not a moment unread"))->toEqual(None)
    expect(Frames.eventOf(""))->toEqual(None)
  })
})

describe("a line of contexts.txt", () => {
  test("reads the name, the tokens, the share and the compactions", () => {
    let line = "2026-11-28T22:27:58.368Z context workspace-df advisor 288025 tokens, 29% of the window, 8 compactions"
    expect(Frames.contextOf(line))->toEqual(
      Some(("workspace-df", {Frames.tokens: 288025., percent: 29., compactions: 8.})),
    )
    expect(Frames.contextOf("2026-11-28T22:27:58.368Z unread to=supervisor x"))->toEqual(None)
  })
})

describe("a frame", () => {
  test("leaves an absent field out rather than sending null", () => {
    let seat = {
      Frames.name: "workspace-53",
      role: "integrator",
      thread: None,
      lastTurnAt: Some(5.),
      context: None,
    }
    expect(
      Frames.sessions([seat], ~at=1.),
    )->toBe(`{"kind":"sessions","at":1,"sessions":[{"name":"workspace-53","role":"integrator","lastTurnAt":5}]}`)
  })

  test("names a job's session where its transcript is known", () => {
    let one: Ledger.job = {
      id: "j",
      by: "session",
      session: "uuid",
      command: "mise run check",
      cwd: "/",
      pid: 1,
      started: 1.,
      output: "/o",
      limit: None,
      quiet: false,
      ended: Some(2.),
      status: Some(0),
      read: None,
    }
    expect(
      Frames.job(one, ~names=Dict.fromArray([("uuid", "workspace-53")]))->JSON.stringify,
    )->toBe(`{"id":"j","session":"workspace-53","by":"session","command":"mise run check","startedAt":1,"endedAt":2,"status":0}`)
  })

  test("carries a plan item's line, standing and what it waits on", () => {
    let item = {
      Frames.source: "workspace",
      id: "plan-board",
      says: "Lookout",
      line: "webstack",
      standing: "awaits",
      why: Some("waits on the author"),
      defect: false,
      parked: false,
    }
    expect(
      Frames.plan([item], ~at=1.),
    )->toBe(`{"kind":"plan","at":1,"items":[{"source":"workspace","id":"plan-board","says":"Lookout","line":"webstack","standing":"awaits","why":"waits on the author","defect":false,"parked":false}]}`)
  })
})
