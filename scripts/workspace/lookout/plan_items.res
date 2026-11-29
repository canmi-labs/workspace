/**
 * The plan as `mise run plan` joins it, every item with its line and standing, printed as the
 * bridge's plan frame. The bridge runs it as a child so each read loads the plan compiled last.
 */
let lineName = (line: Work.line) =>
  switch line {
  | Base => "base"
  | Monoflake => "monoflake"
  | Webstack => "webstack"
  | Side => "side"
  }

/** Its standing as the board names it, and what it waits on as the plan prints it. */
let standingOf = (state: Plan.state): (string, option<string>) =>
  switch state {
  | Done => ("done", None)
  | Under => ("under", None)
  | Ready => ("ready", None)
  | Behind(ids) => ("behind", Some(`after ${ids->Array.map(Repo_plan.label)->Array.join(", ")}`))
  | Awaits(Author) => ("awaits", Some("waits on the author"))
  | Awaits(Closes(id)) => ("awaits", Some(`waits on ${id}`))
  }

let items = (): array<Frames.planItem> => {
  let (sources, _) = Repo_plan.load()
  let merged = Repo_plan.merge(sources)
  let all = merged->Array.map(({item}) => item)
  merged->Array.map(({owner, item}) => {
    let (standing, why) = standingOf(Plan.stateOf(all, item, ~committed=Plan.onMain))
    {
      Frames.source: owner,
      id: item.id,
      says: item.says,
      line: lineName(Plan.lineOf(item, ~owner)),
      standing,
      why,
      defect: item.defect->Option.getOr(false),
      parked: item.parked->Option.getOr(false),
    }
  })
}

if Node.isMain {
  Node.write(Frames.plan(items(), ~at=Date.now()))
}
