---
name: One Check Taking an Argument
title: 'The `check-*` gates might be one `check` taking what to check'
status: accepted
supersedes: []
blocked-by: []
commits: []
references: []
---

## Question

`new-rfc`, the rfcs repository's, and web's `check-*` gates are each a verb and its object joined
by a hyphen, while `new rfc <scope> <slug>` and `check rfc` read as the action they are. Making the
object an argument means `check`, today the whole-repository type check taking nothing, becomes a
dispatcher over every `check-*`, and `verify`'s gate table names them anew; the workspace's own
`check <name>` names a repository, not a gate, so the two would read alike and mean different
things. Worth deciding with any other reason to rename the gates.

## Decision

Decided by the author on 2026-10-26: a task is named by one word, an action of it its first
argument, nested by spaces, never a name joined by a hyphen, the rule `task-nested` in the
workspace's model/rules/toolchain.res, its why in the workspace's docs/toolchain.md. This
repository's `new-rfc` became `rfc new` that day; web's `check-*` gates wait with web, the
workspace's deferred `task-names-nested-rest`.
