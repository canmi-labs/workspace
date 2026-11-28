/**
 * After a `lane open`, every open lane of every repository still in that repository's `jj
 * workspace list`, a lane dropped from it named with what to do, `lane-open-together` in the plan.
 */
/** The lanes a repository's workspace list lacks, of those holding a workspace of it on disk. */
let missing = (~listed: array<string>, ~opened: array<string>) =>
  opened->Array.filter(name => !(listed->Array.includes(name)))

/** What is said of a lane dropped from its repository's workspace list. */
let said = (~lane, ~rel) =>
  `lanes/${lane}/${rel} dropped out of jj workspace list, its files untouched on disk; copy its ` ++
  `edits aside, run mise run lane close ${lane}, and open it again`

/** Every open lane on disk by the path of the repository it holds, each path once. */
let byRepository = (~root) => {
  let found: Map.t<string, array<string>> = Map.make()
  Lane_state.names(root)->Array.forEach(lane =>
    Lane_state.workspacesOf(
      ~root,
      ~subdirs=Lane_state.realSubdirs,
      ~isWorkspace=Lane_state.realIsWorkspace,
      lane,
    )->Array.forEach(one =>
      found->Map.set(one.rel, Array.concat(found->Map.get(one.rel)->Option.getOr([]), [lane]))
    )
  )
  found
}

/** The workspace names `jj workspace list` gives in `cwd`, none where it cannot be read. */
let listedIn = cwd => {
  let answer = Node.spawnSync(
    "jj",
    ["workspace", "list", "-T", "name ++ \"\\n\""],
    {cwd, encoding: "utf8", maxBuffer: 268435456},
  )
  answer.status->Nullable.toOption == Some(0)
    ? Some(answer.stdout->Nullable.getOr("")->String.split("\n")->Array.filter(line => line != ""))
    : None
}

/** Every lane dropped from its repository's workspace list, each a line to show. */
let problems = (~root, ~listed=listedIn) =>
  byRepository(~root)
  ->Map.entries
  ->Iterator.toArray
  ->Array.flatMap(((rel, opened)) => {
    let source = rel == "canmi" ? root : Node.join([root, "repos", rel])
    switch listed(source) {
    | Some(names) => missing(~listed=names, ~opened)->Array.map(lane => said(~lane, ~rel))
    | None => []
    }
  })
