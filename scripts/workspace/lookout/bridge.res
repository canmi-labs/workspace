/**
 * Lookout's bridge, one WebSocket to its board held while work goes on, sending the plan, the
 * seats, the jobs and the watchdog's events as each changes, and leaving once all go quiet.
 */
type socket
type socketOptions = {headers: Dict.t<string>}
type closed = {code: int, reason: string}
type received = {data: string}

@new external connect: (string, socketOptions) => socket = "WebSocket"
@send external send: (socket, string) => unit = "send"
@send external close: socket => unit = "close"
@get external readyState: socket => int = "readyState"
@set external onOpen: (socket, unit => unit) => unit = "onopen"
@set external onClose: (socket, closed => unit) => unit = "onclose"
@set external onMessage: (socket, received => unit) => unit = "onmessage"
@set external onError: (socket, unit => unit) => unit = "onerror"
@val external setInterval: (unit => unit, int) => unit = "setInterval"
@val external setTimeout: (unit => unit, int) => unit = "setTimeout"
@get external mtimeMs: Node.stats => float = "mtimeMs"

/** How often the files are looked at, a beat is sent and the plan is read again, in seconds. */
let lookSeconds = 5
let beatSeconds = 30
let planSeconds = 60

/** The newest jobs and events a connection starts with. */
let jobsKept = 500
let eventsKept = 200

type options = {address: string, tokenFile: option<string>, idleMinutes: float, dry: bool}

let usage = "usage: lookout bridge [--to <url>] [--token-file <file>] [--idle <minutes>] [--dry-run]"

let rec parse = (given, options) =>
  switch given {
  | list{} => Ok(options)
  | list{"--to", address, ...rest} => parse(rest, {...options, address})
  | list{"--token-file", file, ...rest} => parse(rest, {...options, tokenFile: Some(file)})
  | list{"--idle", minutes, ...rest} =>
    switch Float.fromString(minutes) {
    | Some(idleMinutes) if idleMinutes > 0. => parse(rest, {...options, idleMinutes})
    | _ => Error(`--idle takes minutes, not ${minutes}`)
    }
  | list{"--dry-run", ...rest} => parse(rest, {...options, dry: true})
  | list{other, ..._} => Error(`${other} is not an option; ${usage}`)
  }

let mtimeOf = path => Node.stat(path)->Option.mapOr(0., mtimeMs)

let contexts = () => Node.join([Ledger.home(), "contexts.txt"])

/** The bridge's token, from LOOKOUT_BRIDGE_TOKEN or a `BRIDGE_TOKEN=` line of a file. */
let token = (options: options) =>
  switch (Node.env->Dict.get("LOOKOUT_BRIDGE_TOKEN"), options.tokenFile) {
  | (Some(value), _) if value != "" => Some(value)
  | (_, Some(file)) if Node.existsSync(file) =>
    Node.readFileSync(file)
    ->String.split("\n")
    ->Array.find(line => line->String.startsWith("BRIDGE_TOKEN="))
    ->Option.map(line => line->String.slice(~start=13)->String.trim)
  | _ => None
  }

/** Each registered session with its transcript, its role and the thread it last joined. */
let registered = (): array<(Frames.seat, string)> => {
  let directory = Ledger.sessions()
  let threads = Dict.make()
  if Node.existsSync(Ledger.registrationsFile()) {
    Node.readFileSync(Ledger.registrationsFile())
    ->String.split("\n")
    ->Array.forEach(line =>
      switch Payload.parse(line) {
      | Some(fields) =>
        switch (fields->Payload.text("name"), fields->Payload.text("thread")) {
        | (Some(name), Some(thread)) => threads->Dict.set(name, thread)
        | _ => ()
        }
      | None => ()
      }
    )
  }
  let known = Dict.make()
  if Node.existsSync(contexts()) {
    Node.readFileSync(contexts())
    ->String.split("\n")
    ->Array.forEach(line =>
      Frames.contextOf(line)->Option.forEach(((name, context)) => known->Dict.set(name, context))
    )
  }
  !Node.existsSync(directory)
    ? []
    : Node.readdir(directory)
      ->Array.filter(file => file->String.endsWith(".json"))
      ->Array.filterMap(file =>
        Payload.parse(Node.readFileSync(Node.join([directory, file])))->Option.flatMap(fields =>
          switch (fields->Payload.text("name"), fields->Payload.text("role")) {
          | (Some(name), Some(role)) =>
            let transcript = fields->Payload.text("transcript")->Option.getOr("")
            let turn = mtimeOf(transcript)
            Some((
              {
                Frames.name,
                role,
                thread: threads->Dict.get(name),
                lastTurnAt: turn > 0. ? Some(turn) : None,
                context: known->Dict.get(name),
              },
              transcript,
            ))
          | _ => None
          }
        )
      )
}

/** Each session's id, its transcript's name, to the name it registered under. */
let namesOf = (seats: array<(Frames.seat, string)>) =>
  seats
  ->Array.filterMap(((seat, transcript)) =>
    transcript == ""
      ? None
      : Some((Node.basename(transcript)->String.replace(".jsonl", ""), seat.name))
  )
  ->Dict.fromArray

let eventLines = () =>
  Node.existsSync(Ledger.events())
    ? Node.readFileSync(Ledger.events())->String.split("\n")->Array.filter(line => line != "")
    : []

/** The plan frame from a child that loads the plan compiled last, or none where it fails. */
let planFrame = () => {
  let script = Node.join([Registry.root, "scripts", "workspace", "lookout", "plan_items.res.mjs"])
  let printed = Node.output("node", [script])
  printed->String.startsWith("{") ? Some(printed) : None
}

/** What has been sent on this connection, so each look sends only what changed. */
type sent = {
  mutable plan: string,
  mutable planAt: float,
  mutable seats: string,
  mutable jobs: Dict.t<string>,
  mutable events: int,
  mutable stamps: string,
}

let fresh = () => {plan: "", planAt: 0., seats: "", jobs: Dict.make(), events: 0, stamps: ""}

/** The frames that differ from what `sent` holds, each recorded there as it is returned. */
let changed = (sent: sent, ~now, ~first) => {
  let frames = []
  if now -. sent.planAt >= Int.toFloat(planSeconds * 1000) {
    sent.planAt = now
    switch planFrame() {
    | Some(frame) =>
      let body = frame->String.replaceRegExp(/"at":[0-9.]+,/, "")
      if body != sent.plan {
        sent.plan = body
        frames->Array.push(frame)
      }
    | None => Console.error("lookout: the plan could not be read")
    }
  }
  let stamps =
    [Ledger.file(), Ledger.events(), contexts(), Ledger.sessions(), Ledger.registrationsFile()]
    ->Array.map(path => Float.toString(mtimeOf(path)))
    ->Array.join(",")
  let seats = registered()
  let turns = seats->Array.map(((seat, _)) => seat.lastTurnAt->Option.getOr(0.)->Float.toString)
  let stamps = `${stamps};${turns->Array.join(",")}`
  if first || stamps != sent.stamps {
    sent.stamps = stamps
    let seatsFrame = Frames.sessions(seats->Array.map(((seat, _)) => seat), ~at=now)
    let body = seatsFrame->String.replaceRegExp(/"at":[0-9.]+,/, "")
    if body != sent.seats {
      sent.seats = body
      frames->Array.push(seatsFrame)
    }
    let names = namesOf(seats)
    let all = Ledger.jobs()
    let recent = all->Array.slice(~start=Math.Int.max(0, all->Array.length - jobsKept))
    let rows = recent->Array.filterMap(one => {
      let row = Frames.job(one, ~names)
      let body = row->JSON.stringify
      sent.jobs->Dict.get(one.id) == Some(body)
        ? None
        : {
            sent.jobs->Dict.set(one.id, body)
            Some(row)
          }
    })
    if rows != [] {
      frames->Array.push(Frames.jobs(rows))
    }
    let lines = eventLines()
    let total = lines->Array.length
    let start = first || total < sent.events ? Math.Int.max(0, total - eventsKept) : sent.events
    sent.events = total
    let newer = lines->Array.slice(~start)->Array.filterMap(Frames.eventOf)
    if newer != [] {
      frames->Array.push(Frames.events(newer))
    }
  }
  frames
}

/** The newest moment anything moved, a transcript, the ledger or the watchdog's events. */
let lastActivity = () =>
  [
    mtimeOf(Ledger.file()),
    mtimeOf(Ledger.events()),
    ...registered()->Array.map(((seat, _)) => seat.lastTurnAt->Option.getOr(0.)),
  ]->Array.reduce(0., Math.max)

let dryRun = () => {
  let frames = changed(fresh(), ~now=Date.now(), ~first=true)
  frames->Array.forEach(frame => {
    let kind = Payload.parse(frame)->Option.flatMap(fields => fields->Payload.text("kind"))
    Console.log(
      `would send ${kind->Option.getOr("?")}, ${Int.toString(frame->String.length)} bytes`,
    )
  })
  0
}

let run = (options: options, token) => {
  let url = options.address->String.replaceRegExp(/^http/, "ws") ++ "/bridge"
  let current: ref<option<socket>> = ref(None)
  let sent = ref(fresh())
  let first = ref(true)
  let backoff = ref(lookSeconds)
  let lastBeat = ref(0.)
  let rec open_ = () => {
    let socket = connect(url, {headers: Dict.fromArray([("authorization", `Bearer ${token}`)])})
    socket->onOpen(() => {
      Console.log(`lookout: connected to ${options.address}`)
      current := Some(socket)
      sent := fresh()
      first := true
      backoff := lookSeconds
    })
    socket->onMessage(({data}) => Console.error(`lookout: the board said ${data}`))
    socket->onError(() => ())
    socket->onClose(({code, reason}) => {
      current := None
      Console.log(
        `lookout: closed ${Int.toString(code)} ${reason}, again in ${Int.toString(
            backoff.contents,
          )} s`,
      )
      setTimeout(open_, backoff.contents * 1000)
      backoff := Math.Int.min(backoff.contents * 2, 60)
    })
  }
  open_()
  setInterval(() => {
    let now = Date.now()
    if now -. lastActivity() > options.idleMinutes *. 60000. {
      Console.log(
        `lookout: nothing moved for ${Float.toString(options.idleMinutes)} minutes, leaving`,
      )
      current.contents->Option.forEach(close)
      Node.exit(0)
    }
    switch current.contents {
    | Some(socket) if readyState(socket) == 1 =>
      let frames = changed(sent.contents, ~now, ~first=first.contents)
      first := false
      frames->Array.forEach(frame => socket->send(frame))
      if frames == [] && now -. lastBeat.contents >= Int.toFloat(beatSeconds * 1000) {
        socket->send(Frames.beat())
      }
      if frames != [] || now -. lastBeat.contents >= Int.toFloat(beatSeconds * 1000) {
        lastBeat := now
      }
    | _ => ()
    }
  }, lookSeconds * 1000)
}

let main = args =>
  switch args->List.fromArray {
  | list{"bridge", ...rest} =>
    switch parse(
      rest,
      {address: "http://localhost:26530", tokenFile: None, idleMinutes: 15., dry: false},
    ) {
    | Error(reason) =>
      Console.error(reason)
      Some(2)
    | Ok(options) if options.dry => Some(dryRun())
    | Ok(options) =>
      switch token(options) {
      | None =>
        Console.error("lookout: no token, set LOOKOUT_BRIDGE_TOKEN or pass --token-file")
        Some(2)
      | Some(token) =>
        run(options, token)
        None
      }
    }
  | _ =>
    Console.error(usage)
    Some(2)
  }

if Node.isMain {
  main(Node.args())->Option.forEach(Node.exit)
}
