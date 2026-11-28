/**
 * `lane land <name> -m <message>`, an integrator's workspace lane landed from the lane itself, so
 * two integrators edit the workspace at once and its main checkout holds no edit of theirs,
 * docs/agents/lanes.md, "An integrator edits the workspace in a lane of its own".
 */
type step =
  | Hand({cwd: string, dir: string})
  | Exec({cwd: string, program: string, args: array<string>})

/** A task run as landing on the main line, which bump and the versions part read. */
let landing = (~cwd, args) => Exec({
  cwd,
  program: "env",
  args: Array.concat([`${Form.landingVariable}=1`, "mise", "run"], args),
})

/**
 * A commit an earlier landing made and could not move main to, folded back into the working copy,
 * so a landing run again makes one commit, nothing where there is none.
 */
let fold = (~cwd) => Exec({
  cwd,
  program: "sh",
  args: [
    "-c",
    "jj log --no-graph -r 'main..@-' -T 'commit_id' | grep -q . && jj squash --from 'main..@-' --into @ --use-destination-message || true",
  ],
})

/**
 * The base checkout's working copy moved onto the new main where that is clean, said and left
 * where it holds a conflict, stands on a commit main lacks, or would conflict there.
 */
let settle = (~base) => Exec({
  cwd: base,
  program: "sh",
  args: [
    "-c",
    [
      "say() { echo \"lane land: the base checkout's working copy $1, so it stays where it is\"; }",
      "if [ -n \"$(jj log --no-graph -r '@ & conflicts()' -T commit_id)\" ]; then say 'holds a conflict'",
      "elif [ -z \"$(jj log --no-graph -r '@- & ::main' -T commit_id)\" ]; then say 'stands on a commit main lacks'",
      "elif ! jj rebase -s @ -d main >/dev/null 2>&1; then say 'could not be rebased'",
      "elif [ -n \"$(jj log --no-graph -r '@ & conflicts()' -T commit_id)\" ]; then jj undo >/dev/null 2>&1; say 'would conflict on main'",
      "fi",
    ]->Array.join("\n"),
  ],
})

/** The steps in order, each stopping the landing where it fails and leaving the lane as it is. */
let steps = (~cwd, ~dir, ~message, ~base) => [
  Hand({cwd, dir}),
  Exec({cwd, program: "jj", args: ["git", "fetch"]}),
  Exec({cwd, program: "jj", args: ["rebase", "-b", "@", "-d", "main"]}),
  fold(~cwd),
  landing(~cwd, ["bump"]),
  landing(~cwd, ["check", "workspace"]),
  Exec({cwd, program: "jj", args: ["commit", "-m", message]}),
  Exec({cwd, program: "jj", args: ["bookmark", "move", "main", "--to", "@-"]}),
  landing(~cwd, ["push", "--dry-run"]),
  landing(~cwd, ["push"]),
  settle(~base),
]

/**
 * What landing lane `name` takes, or why it cannot, a workspace lane alone and a message the
 * commit hook would pass, since a commit run by this task is one no tool hook sees.
 */
let plan = (
  ~name,
  ~base,
  ~message: option<string>,
  ~problems: string => array<string>,
  workspaces: array<Lane_state.found>,
) =>
  switch (workspaces, message) {
  | ([], _) => Error(`lanes/${name} holds no jj workspace`)
  | ([one], _) if one.rel != "canmi" =>
    Error(`lane land lands a workspace lane alone, and lanes/${name}/${one.rel} is not one`)
  | ([_], None) => Error(`lane land ${name} takes the commit's message, -m "<message>"`)
  | ([one], Some(text)) =>
    switch problems(text) {
    | [] => Ok(steps(~cwd=one.path, ~dir=`lanes/${name}/${one.rel}`, ~message=text, ~base))
    | found => Error(`the message would be refused:\n  ${found->Array.join("\n  ")}`)
    }
  | (_, _) => Error(`lane land lands a workspace lane alone, and lanes/${name} holds several`)
  }

/** The message `-m` or `--message` gives, none where neither does. */
let messageOf = (argv: array<string>) =>
  switch argv->Array.findIndex(arg => arg == "-m" || arg == "--message") {
  | -1 => None
  | at => argv[at + 1]
  }
