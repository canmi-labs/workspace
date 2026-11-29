/**
 * The frames the bridge sends Lookout, one JSON object each, the shape its board validates in the
 * workshop's apps/lookout, src/lib/wire.ts.
 */
type planItem = {
  source: string,
  id: string,
  says: string,
  line: string,
  standing: string,
  why: option<string>,
  defect: bool,
  parked: bool,
}

type context = {tokens: float, percent: float, compactions: float}

type seat = {
  name: string,
  role: string,
  thread: option<string>,
  lastTurnAt: option<float>,
  context: option<context>,
}

type event = {at: float, kind: string, to: option<string>, text: string}

/** An object of the fields that are present, an absent one left out rather than sent as null. */
let object = (fields: array<(string, option<JSON.t>)>) => JSON.Object(
  fields
  ->Array.filterMap(((key, value)) => value->Option.map(value => (key, value)))
  ->Dict.fromArray,
)

let text = value => Some(JSON.String(value))
let number = value => Some(JSON.Number(value))
let flag = value => Some(JSON.Boolean(value))
let maybeText = value => value->Option.map(value => JSON.String(value))
let maybeNumber = value => value->Option.map(value => JSON.Number(value))

let frame = (kind, fields) => object([("kind", text(kind)), ...fields])->JSON.stringify

let beat = () => frame("beat", [])

let plan = (items: array<planItem>, ~at) =>
  frame(
    "plan",
    [
      ("at", number(at)),
      (
        "items",
        Some(
          JSON.Array(
            items->Array.map(item =>
              object([
                ("source", text(item.source)),
                ("id", text(item.id)),
                ("says", text(item.says)),
                ("line", text(item.line)),
                ("standing", text(item.standing)),
                ("why", maybeText(item.why)),
                ("defect", flag(item.defect)),
                ("parked", flag(item.parked)),
              ])
            ),
          ),
        ),
      ),
    ],
  )

let sessions = (seats: array<seat>, ~at) =>
  frame(
    "sessions",
    [
      ("at", number(at)),
      (
        "sessions",
        Some(
          JSON.Array(
            seats->Array.map(seat =>
              object([
                ("name", text(seat.name)),
                ("role", text(seat.role)),
                ("thread", maybeText(seat.thread)),
                ("lastTurnAt", maybeNumber(seat.lastTurnAt)),
                ("contextTokens", maybeNumber(seat.context->Option.map(({tokens}) => tokens))),
                ("contextPercent", maybeNumber(seat.context->Option.map(({percent}) => percent))),
                (
                  "compactions",
                  maybeNumber(seat.context->Option.map(({compactions}) => compactions)),
                ),
              ])
            ),
          ),
        ),
      ),
    ],
  )

/** A job as the board reads it, its session named where the session's transcript is known. */
let job = (job: Ledger.job, ~names: Dict.t<string>) =>
  object([
    ("id", text(job.id)),
    ("session", maybeText(names->Dict.get(job.session))),
    ("by", text(job.by)),
    ("command", text(job.command)),
    ("startedAt", number(job.started)),
    ("endedAt", maybeNumber(job.ended)),
    ("status", maybeNumber(job.status->Option.map(Int.toFloat))),
    ("readAt", maybeNumber(job.read)),
  ])

let jobs = (rows: array<JSON.t>) => frame("jobs", [("jobs", Some(JSON.Array(rows)))])

let events = (rows: array<event>) =>
  frame(
    "events",
    [
      (
        "events",
        Some(
          JSON.Array(
            rows->Array.map(event =>
              object([
                ("at", number(event.at)),
                ("kind", text(event.kind)),
                ("to", maybeText(event.to)),
                ("text", text(event.text)),
              ])
            ),
          ),
        ),
      ),
    ],
  )

/** The first word of `rest` and what follows it, or none of an empty string. */
let word = rest =>
  switch rest->String.indexOf(" ") {
  | -1 => rest == "" ? None : Some((rest, ""))
  | at => Some((rest->String.slice(~start=0, ~end=at), rest->String.slice(~start=at + 1)))
  }

/** A line of the watchdog's event file, a moment, a kind, `to=<role>` maybe, then its text. */
let eventOf = (line: string): option<event> =>
  word(line->String.trim)->Option.flatMap(((moment, rest)) => {
    let at = Date.fromString(moment)->Date.getTime
    switch (Float.isNaN(at), word(rest)) {
    | (false, Some((kind, rest))) =>
      switch word(rest) {
      | Some((target, text)) if target->String.startsWith("to=") =>
        Some({at, kind, to: Some(target->String.slice(~start=3)), text})
      | _ => Some({at, kind, to: None, text: rest})
      }
    | _ => None
    }
  })

/** A line of contexts.txt, its moment, `context`, a name, a role, tokens, share and compactions. */
let contextOf = (line: string): option<(string, context)> => {
  let words = line->String.trim->String.split(" ")
  let at = index => words->Array.get(index)->Option.getOr("")
  let count = value => Float.fromString(value)->Option.filter(value => !Float.isNaN(value))
  switch (at(1), count(at(4)), count(at(6)->String.replace("%", "")), count(at(10))) {
  | ("context", Some(tokens), Some(percent), Some(compactions)) =>
    Some((at(2), {tokens, percent, compactions}))
  | _ => None
  }
}
