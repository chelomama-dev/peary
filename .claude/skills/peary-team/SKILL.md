---
name: peary-team
description: Run Peary's end-to-end AI team - Claude leads and splits the work between itself and Claude subagents (backend, Flutter app, tests, review, research) - from a roadmap item to merged PRs. Use when starting a feature or roadmap item, when the owner asks to split work, delegate, run things in parallel, or "work as a team", and whenever a subagent's work needs briefing or reviewing.
---

# Peary team

Peary is built by a small AI team under one human owner. Claude is the **lead**: it plans, splits the work,
briefs the others, reviews everything and merges (with the `github-flow` skill). The shared rules for every
member are in `AGENTS.md`; the lanes there are the source of truth.

## Who's who

| Member | How to start it | Owns | Good for |
|---|---|---|---|
| Owner (human) | ask in the reply, or `AskUserQuestion` when blocked | scope, decisions, everything in **Owner only** | |
| Claude (lead) | this session | planning, contract and docs, infra `infra/`, CI `.github/` | planning, contract, small fixes, reviews, merges |
| App subagent | T3 `delegate_task`, `isolation: "worktree"`, `role: "implementation"` | the Flutter app `mobile/` | app features and their tests |
| Backend subagent | the same | `src/`, `tests/` | backend slices and their tests |
| Reviewer | T3 `delegate_task`, `isolation: "worktree"`, `role: "review"` | nothing: it reports, it doesn't push | PRs it didn't write |
| Researcher | the `Agent` tool (`Explore`, `Plan`) in the foreground | nothing | quick research |

Everyone is Claude (`providerInstanceId: "claudeAgent"`); the owner took Gemini off the project on 2026-11-30, so
never delegate to another provider unless the owner asks. Call `orchestrator_capabilities` once per thread before the
first `delegate_task`.

**Spend the limit with care.** All the agents share the owner's 5-hour Claude limit, and on 2026-11-29 it ran out in
the middle of PR #23. So:

- Two writing subagents at once at most (usually one backend and one app). The lead doesn't write a slice meanwhile.
- `model`: `claude-sonnet-5-5` for a well-specified slice, `claude-opus-5-5` for concurrency, auth, multi-tenancy, hard
  bugs and reviews.
- One review per PR, and a short re-check of the fixes.
- Tell every subagent to commit after each finished step, so a cut-off loses little.

Don't pass `runtimeMode`: delegates inherit the lead's, and asking for more than it has is rejected. Say in the brief
that it works autonomously and doesn't stop to ask for permission.

## The loop for a roadmap item

1. **Pick and slice.** Take the next unchecked item of `docs/roadmap.md`. Split it into slices that can run in
   parallel without touching the same files: usually *contract*, *backend*, *app*, sometimes *infra*.
2. **Contract first.** The lead writes the `docs/api.md` change (and an ADR if a decision is hard to undo) in
   its own PR and merges it. Nothing else starts against a contract that isn't on `main`. If the contract
   already covers the item, skip this step.
3. **Fan out in parallel**, each on its own branch and worktree:
   - An app subagent: the `mobile/` slice, in demo mode until the API has the endpoint.
   - A backend subagent: one vertical slice.
   - Run them in the background and keep working; don't poll. Each finished delegate wakes the lead.
4. **Review every PR** with the `github-flow` skill: CI, contract, ADRs, `AGENTS.md`. Anything non-trivial also gets a
   reviewer subagent that starts cold and reports findings by severity; it reproduces a bug before calling it
   blocking. The lead does the small fixes; larger ones go to a **new** delegate with the findings.
5. **Merge in order**: contract, backend, app. Update each next branch after a merge (strict checks).
   **After each merge, clean up its branches and worktrees** (`github-flow` step 6), local and on origin.
6. **Close the loop**: tick the item in `docs/roadmap.md` (in the last PR or a small docs PR), and tell the owner
   in a few lines what shipped, what's pending and what needs them.

## Writing a brief

Delegates start cold: they don't see this conversation. Every brief has:

- **Context**: one line on Peary, and "read `AGENTS.md`, `docs/api.md` and the ADRs first".
- **Lane and limits**: the paths they may touch and the ones they must not.
- **Method**: the Superpowers skills that apply (`AGENTS.md`, Superpowers): `test-driven-development` for logic,
  `systematic-debugging` for bugs, `verification-before-completion` before reporting. Name the `flutter-*` and `dart-*`
  skills and `DESIGN.md` for app work.
- **The task**: what to build, which contract sections, the UI text (Spanish) or behaviour expected.
- **Done means**: the exact build and test commands that must pass.
- **Git**: branch name, commit style and attribution line, push, open a PR, **don't merge**.
- **Report**: what was built, contract doubts, and the last line
  `PR <full URL>, head <SHA>, checks and reviews <state>`.
- No secrets, no tenant or client IDs in the brief.

Subagents doing review or research don't need the git part; ask for findings ranked by severity, each with
file and line.

## Owner only (stop and ask)

- Anything in Azure or Entra that needs the portal or the owner's credentials: tenants, subscriptions, user flows,
  app registrations the first time, cost-relevant resources.
- Secrets and keys: Firebase project and `google-services.json`, signing keys, GitHub environment secrets.
- Product scope, roadmap order, an ADR that changes a decision, anything that touches real family data.
- Store publishing and public releases.
- A delegate keeps failing the same way after one corrected retry.

Ask with a short, self-contained question and a recommendation, then keep going with whatever doesn't depend on
the answer.
