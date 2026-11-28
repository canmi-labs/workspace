open Testing

let found = (name, rel): Lane_state.found => {lane: name, rel, path: `/base/lanes/${name}/${rel}`}
let clean = _ => []

describe("landing a workspace lane", () => {
  test(
    "hands it in as the integrator, rebases, bumps, checks, commits, moves main and pushes",
    () => {
      let plan = Lane_land.plan(
        ~name="wave",
        ~message=Some("fix: a thing"),
        ~problems=clean,
        [found("wave", "canmi")],
      )
      let shown =
        plan
        ->Result.getOr([])
        ->Array.map(
          step =>
            switch step {
            | Lane_land.Hand({dir}) => `hand ${dir}`
            | Exec({cwd, program, args}) => `${cwd}: ${program} ${args->Array.join(" ")}`
            },
        )
      expect(shown)->toEqual([
        "hand lanes/wave/canmi",
        "/base/lanes/wave/canmi: jj git fetch",
        "/base/lanes/wave/canmi: jj rebase -b @ -d main",
        "/base/lanes/wave/canmi: sh -c jj log --no-graph -r 'main..@-' -T 'commit_id' | grep -q . && jj squash --from 'main..@-' --into @ --use-destination-message || true",
        "/base/lanes/wave/canmi: env LANE_LANDING=1 mise run bump",
        "/base/lanes/wave/canmi: env LANE_LANDING=1 mise run check workspace",
        "/base/lanes/wave/canmi: jj commit -m fix: a thing",
        "/base/lanes/wave/canmi: jj bookmark move main --to @-",
        "/base/lanes/wave/canmi: env LANE_LANDING=1 mise run push --dry-run",
        "/base/lanes/wave/canmi: env LANE_LANDING=1 mise run push",
      ])
    },
  )

  test("hands its lane in under the integrator's judging", () => {
    let steps =
      Lane_land.plan(
        ~name="wave",
        ~message=Some("fix: a"),
        ~problems=clean,
        [found("wave", "canmi")],
      )
      ->Result.getOr([])
      ->Array.map(Lane.landed)
    switch steps[0] {
    | Some(Lane.Handed({integrator, all})) => expect((integrator, all))->toEqual((true, true))
    | _ => expect("a Handed step first")->toBe("")
    }
  })

  test("refuses a lane of another repository, of several, of none, and one with no message", () => {
    let refused = (~message=Some("fix: a"), workspaces) =>
      Lane_land.plan(~name="wave", ~message, ~problems=clean, workspaces)->Result.isError
    expect(refused([found("wave", "monoflake/platform")]))->toBe(true)
    expect(refused([found("wave", "canmi"), found("wave", "monoflake/platform")]))->toBe(true)
    expect(refused([]))->toBe(true)
    expect(refused(~message=None, [found("wave", "canmi")]))->toBe(true)
  })

  test("refuses a message the commit hook would refuse, since no tool hook sees its commit", () => {
    expect(
      Lane_land.plan(
        ~name="wave",
        ~message=Some("Fixed things"),
        ~problems=History.problems,
        [found("wave", "canmi")],
      )->Result.isError,
    )->toBe(true)
  })

  test("reads the message from -m or --message", () => {
    expect(Lane_land.messageOf(["land", "wave", "-m", "fix: a"]))->toEqual(Some("fix: a"))
    expect(Lane_land.messageOf(["land", "wave", "--message", "fix: b"]))->toEqual(Some("fix: b"))
    expect(Lane_land.messageOf(["land", "wave"]))->toEqual(None)
  })
})

describe("the repositories a lane reads", () => {
  test("are the base workspace's, read from a lane's copy of it", () => {
    expect(Registry.baseOf("/home/w/lanes/wave/canmi"))->toBe("/home/w")
    expect(Registry.baseOf("/home/w"))->toBe("/home/w")
  })
})

describe("a lane being landed", () => {
  test("is on the main line only while `lane land` marks it so", () => {
    let lane = Node.join([Node.tmpdir(), "no-such-lane"])
    Node.env->Dict.delete(Form.landingVariable)
    expect(Form.onMainLine(lane))->toBe(false)
    Node.env->Dict.set(Form.landingVariable, "1")
    expect(Form.onMainLine(lane))->toBe(true)
    Node.env->Dict.delete(Form.landingVariable)
  })
})

describe("a path a lane reads under repos/", () => {
  test("is the base workspace's checkout, the lane's own registry file aside", () => {
    let own = "/w/lanes/wave/canmi/repos"
    let cloned = "/w/repos"
    expect(Registry.locatedIn(`${own}/monoflake/cloud/rustfmt.toml`, ~own, ~cloned))->toBe(
      "/w/repos/monoflake/cloud/rustfmt.toml",
    )
    expect(Registry.locatedIn(`${own}/registry.toml`, ~own, ~cloned))->toBe(`${own}/registry.toml`)
    expect(Registry.locatedIn("/w/lanes/wave/canmi/hooks/run.toml", ~own, ~cloned))->toBe(
      "/w/lanes/wave/canmi/hooks/run.toml",
    )
    expect(Registry.locatedIn("/w/repos/x/run.toml", ~own="/w/repos", ~cloned="/w/repos"))->toBe(
      "/w/repos/x/run.toml",
    )
  })
})
