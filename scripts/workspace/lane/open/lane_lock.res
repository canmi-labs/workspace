/**
 * The lock two `lane open` runs share, `lanes/.opening` holding the pid of the one under way, so
 * two never overlap, `lane-open-together` in the model's plan.
 */
let file = root => Node.join([Lane_state.lanes(root), ".opening"])

/** Whether a process lives, by a signal that only asks. */
let alive = pid =>
  try {
    Node.signal(pid, 0)
    true
  } catch {
  | _ => false
  }

let written = (path, pid) =>
  try {
    Node.writeFileExclusive(path, Int.toString(pid))
    true
  } catch {
  | _ => false
  }

/** The lock taken for `pid`, or who holds it, one left by an ended process taken over. */
let take = (~root, ~pid=Node.pid, ~alive=alive) => {
  Node.mkdirAll(Lane_state.lanes(root))
  let path = file(root)
  if written(path, pid) {
    Ok()
  } else {
    let holder = try Int.fromString(Node.readFileSync(path)->String.trim) catch {
    | _ => None
    }
    switch holder {
    | Some(other) if other != pid && alive(other) =>
      Error(
        `another lane open is under way, pid ${Int.toString(
            other,
          )} in lanes/.opening; run it again once it ends`,
      )
    | _ =>
      Node.rmSync(path, {recursive: false, force: true})
      written(path, pid) ? Ok() : Error("lanes/.opening could not be taken")
    }
  }
}

let release = (~root) => Node.rmSync(file(root), {recursive: false, force: true})
