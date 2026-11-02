import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register } from 'claude-code'

import type { AgentNow, LogLine, Run, Stage } from '../types'

// The mod shows and logs the kitsune pipeline. It decides no permission:
// the classifier and the gates do that. State comes from the file the pipeline
// skill writes, .git/ranger/pipeline.json, so the pipeline never depends on the mod.

const PANE = 'kitsune'
const POLL_MS = 5000
const ACTIVE = new Set(['build', 'review', 'fix', 'verify', 'ship'])
// A run the file still calls active after this long was interrupted: it no longer blocks the queue.
const STALE_MS = 6 * 60 * 60 * 1000
const WATCH_MS = 2 * 60 * 1000
const MAX_SEND_BACKS = 3
const MARKER = '<!-- kitsune -->'

const runs = atom({ plugin: 'kitsune', key: 'runs' } as const, [] as Run[], { shape: 'runs-3' })
const queue = atom({ plugin: 'kitsune', key: 'queue' } as const, [] as string[], { shape: 'queue-1' })
// The working agent is its own value, not a field of a run: the tool call can come before the file names the run.
const agentNow = atom({ plugin: 'kitsune', key: 'agent' } as const, null as AgentNow | null, { shape: 'agent-1' })
// The run the pane last opened itself for, so a pane Max closed stays closed.
const opened = atom({ plugin: 'kitsune', key: 'opened' } as const, '', { shape: 'opened-1' })

type PipelineFile = {
  feature?: string
  stage?: string
  started?: string
  fixRounds?: number
  blockers?: number
  pr?: string
  prNumber?: number
  stages?: Stage[]
  briefThrough?: string
}

// Module state: reset on reload, which is fine, every value below is re-derived.
let stateFile = '.git/ranger/pipeline.json'
let repoRoot = ''
let gitDir = ''
let commonDir = ''
let knownCwd = ''
let idle = true
let polling = false
const toasted = new Map<string, string>()
let submitted: string | null = null
let stopPolling: (() => void) | null = null

const isActive = (run: Pick<Run, 'stage' | 'started'>, now: number): boolean => ACTIVE.has(run.stage) && now - Date.parse(run.started) < STALE_MS

const activeRun = (list: Run[], now: number): Run | null => list.find(run => isActive(run, now)) ?? null

async function findGitDir($: EngineInterface): Promise<void> {
  // Built aside and assigned together, so a poll that interleaves never sees half of it.
  // Failing to find a repo clears the facts: nothing is watched or read from the old one.
  let next = { stateFile: '.git/ranger/pipeline.json', gitDir: '', commonDir: '', repoRoot: '' }
  try {
    const dir = await $.process.run(['git', 'rev-parse', '--absolute-git-dir'])
    if (dir.exitCode === 0 && dir.stdout.trim()) {
      next.gitDir = dir.stdout.trim()
      next.stateFile = `${next.gitDir}/ranger/pipeline.json`
    }
    const common = await $.process.run(['git', 'rev-parse', '--path-format=absolute', '--git-common-dir'])
    if (common.exitCode === 0 && common.stdout.trim()) next.commonDir = common.stdout.trim()
    const top = await $.process.run(['git', 'rev-parse', '--show-toplevel'])
    if (top.exitCode === 0 && top.stdout.trim()) next.repoRoot = top.stdout.trim()
  } catch {
    // not a repo: the default path simply never exists
    next = { stateFile: '.git/ranger/pipeline.json', gitDir: '', commonDir: '', repoRoot: '' }
  }
  ;({ stateFile, gitDir, commonDir, repoRoot } = next)
}

// $.process.run follows the session's directory, which /cd, a host directory change or a
// worktree move relocates without a new session.start: the repo facts follow it.
async function followCwd($: EngineInterface): Promise<void> {
  let cwd: string
  try {
    cwd = await $.session.cwd()
  } catch {
    return
  }
  if (cwd === knownCwd) return
  knownCwd = cwd
  await findGitDir($)
}

async function readPipelineFile($: EngineInterface): Promise<PipelineFile | null> {
  try {
    if (!(await $.fs.exists(stateFile))) return null
    const parsed = JSON.parse(await $.fs.read(stateFile)) as PipelineFile
    return parsed && typeof parsed.feature === 'string' ? parsed : null
  } catch {
    return null
  }
}

const showAgent = (agent: AgentNow | null, active: Run | null): agent is AgentNow =>
  !!agent && (!!active || agent.type.startsWith('kitsune:'))

const shortType = (type: string): string => type.replace(/^kitsune:/, '')

const mins = (ms: number): string => `${Math.max(0, Math.round(ms / 60000))}m`

async function refreshStatus($: EngineInterface, now: number): Promise<void> {
  const active = activeRun(await read($, runs), now)
  const agent = await read($, agentNow)
  const head = active ? `kitsune ${active.feature} · ${active.stage}` : 'kitsune'
  if (showAgent(agent, active)) $.ui.status(`${head} · ${shortType(agent.type)} ${mins(now - agent.startedAt)}`)
  else $.ui.status(active ? head : undefined)
}

const cleanStages = (stages: unknown): Stage[] =>
  Array.isArray(stages) ? stages.filter(stage => typeof stage?.name === 'string' && typeof stage?.status === 'string') : []

async function sync($: EngineInterface): Promise<void> {
  await followCwd($)
  const file = await readPipelineFile($)
  const now = await $.clock.now()
  if (!file || !file.feature) {
    // No file, no run: whatever state still calls active was interrupted.
    await update($, runs, list => list.map(run => (ACTIVE.has(run.stage) ? { ...run, stage: 'stopped' } : run)))
    await refreshStatus($, now)
    return
  }
  const feature = file.feature
  const filePr = typeof file.prNumber === 'number' ? file.prNumber : undefined
  await update($, runs, list => {
    const old = list.find(run => run.feature === feature)
    // The same slug in another repo is another run, and not this session's.
    const owned = !!old?.owned && old.repo === commonDir
    // A new PR is a new watch. A lower number is a stale file from another checkout and changes nothing.
    const fresh = owned && filePr !== undefined && (!old?.watch || filePr > (old?.prNumber ?? 0))
    const kept = owned && !fresh ? old : undefined
    const next: Run = {
      feature,
      // The file stays at done (or stopped) after a merge. The watch knows better.
      stage: kept?.merged && !ACTIVE.has(file.stage ?? '') ? 'merged' : (file.stage ?? 'started'),
      started: file.started ?? old?.started ?? new Date(now).toISOString(),
      fixRounds: file.fixRounds ?? old?.fixRounds ?? 0,
      blockers: file.blockers ?? old?.blockers ?? 0,
      pr: file.pr ?? old?.pr,
      prNumber: fresh ? filePr : owned ? old?.prNumber : (filePr ?? old?.prNumber),
      stages: file.stages ? cleanStages(file.stages) : (old?.stages ?? []),
      owned,
      repo: owned ? commonDir : undefined,
      worktree: fresh ? repoRoot : kept?.worktree,
      watch: fresh ? 'on' : kept?.watch,
      lastSeenAt: kept?.lastSeenAt,
      sendBacks: kept?.sendBacks ?? 0,
      merged: kept?.merged,
      retroPending: kept?.retroPending,
      usage: old?.usage ?? { input: 0, output: 0 },
      log: old?.log ?? [],
      updated: now,
    }
    // One session runs one pipeline: a run of another feature still called active was interrupted.
    const others = list.filter(run => run.feature !== feature).map(run => (ACTIVE.has(run.stage) ? { ...run, stage: 'stopped' } : run))
    return [...others, next].slice(-20)
  })
  const active = activeRun(await read($, runs), now)
  if (active) {
    const id = `${active.feature}@${active.started}`
    if ((await read($, opened)) !== id) {
      await update($, opened, () => id)
      try {
        // Unasked, the engine draws a pane only from 144 columns (110 once Max has opened it) and answers isPlaced false.
        const placed = await $.ui.open({ id: PANE, title: 'Kitsune' })
        if (!placed.isPlaced) $.ui.toast(`Kitsune: the pane for ${active.feature} waits undrawn (${placed.reason}). /kitsune opens it.`)
      } catch {
        // a refused pane leaves the run as it is
      }
    }
  }
  await refreshStatus($, now)
  $.ui.invalidate('ui.render')
}

// A session owns a run when its own Agent call spawns a kitsune: agent while the file names that run
// as running. A finished run's file left in the checkout gives nobody its PR.
async function claim($: EngineInterface): Promise<void> {
  await sync($)
  const file = await readPipelineFile($)
  if (!file?.feature || !isActive({ stage: file.stage ?? '', started: file.started ?? '' }, await $.clock.now())) return
  await update($, runs, list => list.map(run => (run.feature === file.feature ? { ...run, owned: true, repo: commonDir } : run)))
}

// Another agent started meanwhile keeps the line.
const endAgent = ($: EngineInterface, startedAt: number) => update($, agentNow, agent => (agent?.startedAt === startedAt ? null : agent))

const toastOnce = ($: EngineInterface, feature: string, text: string): void => {
  if (toasted.get(feature) === text) return
  toasted.set(feature, text)
  $.ui.toast(text)
}

type Comment = { login: string; body: string; at: string }

const newestNewComment = (comments: Comment[], owner: string, since: string): string | null => {
  const sinceMs = Date.parse(since)
  let newest: string | null = null
  for (const { login, body, at } of comments) {
    const atMs = Date.parse(at)
    if (login.toLowerCase() !== owner.toLowerCase() || !body.trim() || body.includes(MARKER)) continue
    if (!(atMs > sinceMs)) continue
    if (newest === null || atMs > Date.parse(newest)) newest = at
  }
  return newest
}

async function patch($: EngineInterface, feature: string, fields: Partial<Run>, now: number): Promise<void> {
  await update($, runs, list => list.map(run => (run.feature === feature ? { ...run, ...fields, updated: now } : run)))
  $.ui.invalidate('ui.render')
}

const failed = ($: EngineInterface, feature: string, what: string, stderr: string): false => {
  toastOnce($, feature, `Kitsune: cleanup of ${feature} failed at ${what}, retrying: ${stderr.trim().slice(0, 120)}`)
  return false
}

// Returns true once the cleanup is done, false when it has to wait.
async function housekeeping($: EngineInterface, run: Run, base: string, head: string, now: number): Promise<boolean> {
  const { feature, worktree } = run
  const branch = `feat/${feature}`
  const running = activeRun(await read($, runs), now)
  if (!idle || running) {
    toastOnce($, feature, `Kitsune: ${feature} is merged, cleanup waits for ${running ? `the run of ${running.feature} to end` : 'the session to be idle'}.`)
    return false
  }
  const git = (...args: string[]) => $.process.run(['git', ...args])
  const status = await git('status', '--porcelain')
  if (status.exitCode !== 0 || status.stdout.trim()) {
    toastOnce($, feature, `Kitsune: ${feature} is merged, cleanup waits for a clean tree.`)
    return false
  }
  // A worktree folder that vanished would otherwise still hold the branch against the switch and the delete.
  await git('worktree', 'prune')
  const fetched = await git('fetch')
  if (fetched.exitCode !== 0) return failed($, feature, 'git fetch', fetched.stderr)

  // -D is needed for a squash merge, so check by hand that it loses no commit the PR did not carry.
  const tip = await git('rev-parse', '--verify', '--quiet', `refs/heads/${branch}`)
  const hasBranch = tip.exitCode === 0
  if (hasBranch) {
    // The plain fetch does not bring the PR head once the remote branch is gone.
    const pulled = await git('fetch', 'origin', `refs/pull/${run.prNumber}/head`)
    if (pulled.exitCode !== 0) return failed($, feature, 'git fetch of the PR head', pulled.stderr)
    const carried = await git('merge-base', '--is-ancestor', tip.stdout.trim(), head)
    // Exit 1 means local commits the PR lacks. Anything else (128, an unknown commit) is a failure that retries.
    if (head && carried.exitCode > 1) return failed($, feature, 'git merge-base', carried.stderr)
    if (!head || carried.exitCode !== 0) {
      toastOnce($, feature, `Kitsune: ${branch} has commits the merged PR does not, so it stays. Delete it by hand to finish.`)
      return false
    }
  }

  let notes = ''
  const current = await git('branch', '--show-current')
  if (current.stdout.trim() === branch) {
    const inWorktree = gitDir !== commonDir
    const moved = inWorktree ? await git('switch', '--detach', `origin/${base}`) : await git('switch', base)
    if (moved.exitCode !== 0) return failed($, feature, 'moving off the branch', moved.stderr)
    // A base that cannot fast-forward holds work of its own: it stays as it is and the cleanup goes on.
    if (!inWorktree && (await git('merge', '--ff-only', `origin/${base}`)).exitCode !== 0) {
      notes += ` ${base} could not fast-forward to origin/${base}, so update it by hand.`
    }
  }

  // Before the branch: git refuses to delete a branch another worktree has checked out.
  const primary = commonDir.replace(/\/\.git$/, '')
  const own = worktree === repoRoot
  if (worktree && !own && worktree !== primary && (await $.fs.exists(worktree))) {
    // A worktree that has moved on is no longer the run's.
    const there = await git('-C', worktree, 'branch', '--show-current')
    if (there.stdout.trim() === branch) {
      const removed = await git('worktree', 'remove', worktree)
      if (removed.exitCode !== 0) return failed($, feature, 'git worktree remove', removed.stderr)
    } else {
      notes += ` ${worktree} is on another branch, so it stays.`
    }
  }
  if (hasBranch) {
    const deleted = await git('branch', '-D', branch)
    if (deleted.exitCode !== 0) return failed($, feature, 'git branch -D', deleted.stderr)
  }

  await patch($, feature, { merged: true, watch: 'off', stage: 'merged' }, now)
  toasted.delete(feature)
  const kept = own && gitDir !== commonDir ? ' This worktree stays, and archiving the session removes it.' : ''
  $.ui.toast(`Kitsune: ${feature} is merged and ${branch} is deleted.${kept}${notes}`)
  return true
}

// Why this session cannot take a send-back now: other work in the tree would ride into the
// PR, and git refuses to switch to a branch another worktree has checked out.
// The skill switches to feat/<feature> and nothing switches back, so a session on any
// other branch would be left there: only the feature branch and the PR's base may take it.
async function sendBackBlocked($: EngineInterface, feature: string, base: string): Promise<string | null> {
  // A worktree folder that vanished must not look like it holds the branch.
  await $.process.run(['git', 'worktree', 'prune'])
  const status = await $.process.run(['git', 'status', '--porcelain'])
  if (status.exitCode !== 0 || status.stdout.trim()) return 'the tree is not clean'
  const head = await $.process.run(['git', 'branch', '--show-current'])
  if (head.exitCode !== 0) return 'git branch failed'
  const on = head.stdout.trim()
  if (on !== `feat/${feature}` && on !== base) return `this session is on ${on || 'a detached HEAD'}, not feat/${feature} or ${base}`
  const list = await $.process.run(['git', 'worktree', 'list', '--porcelain'])
  if (list.exitCode !== 0) return 'git worktree list failed'
  const holder = list.stdout
    .split(/\n\n+/)
    .map(entry => entry.split('\n'))
    .find(lines => lines.includes(`branch refs/heads/feat/${feature}`))
  const path = holder?.[0]?.replace(/^worktree /, '')
  return path && path !== repoRoot ? `feat/${feature} is checked out in ${path}` : null
}

// The cleanup is done and cannot be undone, so a refused retro keeps the watch on with the retro owed.
function retroPending($: EngineInterface, feature: string, now: number): Pending {
  return {
    text: `Run the kitsune retro for the feature ${feature}.`,
    undo: () => patch($, feature, { watch: 'on', retroPending: true }, now),
  }
}

// A sentence to submit, and how to put the saved state back when the engine refuses it.
type Pending = { text: string; undo: () => Promise<void> }

// Returns the sentence to submit, if any. Its state is saved first, so a poll that
// comes while the turn runs does not send it twice, and undone when the prompt is refused.
async function watchOne($: EngineInterface, run: Run, now: number): Promise<Pending | null> {
  const { feature } = run
  if (run.retroPending) {
    if (!idle) return null
    // Off before the submit, so a poll during the retro turn does not send it twice.
    await patch($, feature, { watch: 'off', retroPending: false }, now)
    return retroPending($, feature, now)
  }
  const n = String(run.prNumber)
  const view = await $.process.run(['gh', 'pr', 'view', n, '--json', 'state,comments,reviews,baseRefName,headRefOid'])
  if (view.exitCode !== 0) return null
  const pr = JSON.parse(view.stdout) as {
    state?: string
    baseRefName?: string
    headRefOid?: string
    comments?: Array<{ author?: { login?: string }; body?: string; createdAt?: string }>
    reviews?: Array<{ author?: { login?: string }; body?: string; submittedAt?: string }>
  }
  if (pr.state === 'MERGED') {
    return (await housekeeping($, run, pr.baseRefName ?? 'main', pr.headRefOid ?? '', now)) ? retroPending($, feature, now) : null
  }
  if (pr.state === 'CLOSED') {
    // ranger: shortcut — a closed PR stays polled at the full rate so a reopen is seen. Slow it down if gh ever rate-limits.
    toastOnce($, feature, `Kitsune: the PR of ${feature} is closed without a merge, the watch stays on in case it reopens.`)
    return null
  }
  if (!idle) return null

  const repo = await $.process.run(['gh', 'repo', 'view', '--json', 'owner,name'])
  if (repo.exitCode !== 0) return null
  const { owner, name } = JSON.parse(repo.stdout) as { owner: { login: string }; name: string }
  // Newest first, so one page always holds what is new. A failed read retries: moving
  // lastSeenAt past inline comments nobody read would lose them.
  const inline = await $.process.run([
    'gh', 'api', `repos/${owner.login}/${name}/pulls/${n}/comments?per_page=100&sort=created&direction=desc`,
  ])
  if (inline.exitCode !== 0) return null
  const inlineComments = JSON.parse(inline.stdout) as Array<{ user?: { login?: string }; body?: string; created_at?: string }>

  const comments: Comment[] = [
    ...(pr.comments ?? []).map(c => ({ login: c.author?.login ?? '', body: c.body ?? '', at: c.createdAt ?? '' })),
    ...(pr.reviews ?? []).map(r => ({ login: r.author?.login ?? '', body: r.body ?? '', at: r.submittedAt ?? '' })),
    ...inlineComments.map(c => ({ login: c.user?.login ?? '', body: c.body ?? '', at: c.created_at ?? '' })),
  ]
  // Comments from before the run began are not this run's business.
  // A comment the last brief already read needs no run of its own, even when the poll has not seen it yet.
  const seen = run.lastSeenAt ?? run.started
  const file = await readPipelineFile($)
  const brief = file?.feature === feature ? file.briefThrough : undefined
  const newest = newestNewComment(comments, owner.login, brief && Date.parse(brief) > Date.parse(seen) ? brief : seen)
  if (!newest) return null
  if (run.sendBacks >= MAX_SEND_BACKS) {
    await patch($, feature, { lastSeenAt: newest }, now)
    $.ui.toast(`Kitsune: ${feature} had ${MAX_SEND_BACKS} send-backs, so this comment starts none. /kitsune:pipeline ${feature} runs one by hand.`)
    return null
  }
  // lastSeenAt stays put until the run can start, so the comment starts it at a later poll.
  const running = activeRun(await read($, runs), now)
  const blocked = running ? `the run of ${running.feature} is active` : await sendBackBlocked($, feature, pr.baseRefName ?? 'main')
  if (blocked) {
    toastOnce($, feature, `Kitsune: a comment on ${feature} waits, ${blocked}.`)
    return null
  }
  toasted.delete(feature)
  await patch($, feature, { lastSeenAt: newest, sendBacks: run.sendBacks + 1 }, now)
  return {
    text: `Run the kitsune pipeline send-back for the feature ${feature}.`,
    undo: () => patch($, feature, { lastSeenAt: run.lastSeenAt, sendBacks: run.sendBacks }, now),
  }
}

async function watchTick($: EngineInterface): Promise<void> {
  if (polling) return
  polling = true
  let pending: Pending | null = null
  try {
    await followCwd($)
    if (!commonDir) return
    const now = await $.clock.now()
    for (const run of await read($, runs)) {
      if (run.watch !== 'on' || run.repo !== commonDir) continue
      try {
        pending = await watchOne($, run, now)
      } catch {
        // gh gave something unreadable: the next poll asks again
      }
      if (pending) break
    }
  } finally {
    polling = false
  }
  if (!pending) return
  // The lock is released first: a submit may take as long as the turn it starts.
  idle = false
  if (await entered($, pending.text)) return
  // The engine refused it (Stop or Esc, say): no turn began, so the work is still owed.
  idle = true
  await pending.undo()
}

// False when the engine refused the prompt, which it answers with { drop } rather than a rejection.
async function entered($: EngineInterface, text: string): Promise<boolean> {
  try {
    return !('drop' in (await $.prompt.submit({ text })))
  } catch {
    return false
  }
}

async function startNext($: EngineInterface): Promise<string | null> {
  const list = await read($, queue)
  const feature = list[0]
  if (!feature || submitted === feature) return null
  await update($, queue, rest => rest.slice(1))
  submitted = feature
  // A text that begins with a slash is refused here; the model runs the skill from the sentence.
  if (await entered($, `Run the kitsune pipeline skill for the feature ${feature}.`)) return feature
  // Refused: the feature goes back to the front, and the next finished turn tries again.
  submitted = null
  await update($, queue, rest => [feature, ...rest.filter(f => f !== feature)])
  return null
}

async function appendLog($: EngineInterface, feature: string, line: LogLine): Promise<void> {
  await update($, runs, all =>
    all.map(run => (run.feature === feature ? { ...run, log: [...run.log, line].slice(-200) } : run)),
  )
  try {
    const path = `${commonDir || '.git'}/ranger/run-logs/${feature}.log`
    const previous = (await $.fs.exists(path)) ? await $.fs.read(path) : ''
    const stamp = new Date(line.ts).toISOString()
    await $.fs.write(path, `${previous}${stamp} ${line.tool} ${line.what}\n  ${line.text.replace(/\n/g, ' ')}\n`)
  } catch {
    // the log file is best effort; the pane still has the line
  }
  $.ui.invalidate('ui.render')
}

const stageRow = (stage: Stage, run: Run, now: number): string => {
  if (stage.status === 'todo') return `· ${stage.name}`
  const running = stage.status === 'running'
  const from = Date.parse(stage.started ?? '')
  const to = running ? now : Date.parse(stage.ended ?? '')
  const time = Number.isNaN(from) || Number.isNaN(to) ? '' : ` ${mins(to - from)}`
  const name = running && stage.name === 'fix' ? `fix ${run.fixRounds}/3` : stage.name
  return `${running ? '▶' : '✔'} ${name}${time}`
}

// The pipeline names a model only to override the agent file, so the file is where it usually is.
async function agentFileModel($: EngineInterface, type: string): Promise<string> {
  if (!type.startsWith('kitsune:')) return 'inherit'
  try {
    const text = await $.fs.read(`${$.plugin.root}/agents/${shortType(type)}.md`)
    return /^model:\s*(\S+)/m.exec(text)?.[1] ?? 'inherit'
  } catch {
    return 'inherit'
  }
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    idle = true
    await findGitDir($)
    await $.command.register({ name: 'kitsune', description: 'Open the Kitsune pane: pipelines, queue, run log' })
    stopPolling?.()
    const stopSync = $.clock.every(POLL_MS, () => sync($)).cancel
    const stopWatch = $.clock.every(WATCH_MS, () => watchTick($)).cancel
    stopPolling = () => {
      stopSync()
      stopWatch()
    }
    await sync($)
    return next(e)
  })

  on('command.run', { command: 'kitsune' }, async $ => {
    await $.ui.open({ id: PANE, title: 'Kitsune' })
    return { text: 'Kitsune pane opened.' }
  })

  on('command.run', { command: 'kitsune:queue' }, async ($, e) => {
    const feature = e.args.trim().split(/\s+/)[0] ?? ''
    if (!feature) {
      const list = await read($, queue)
      return { text: list.length ? `Queued: ${list.join(', ')}` : 'Queue is empty. /kitsune:queue <feature> adds one.' }
    }
    await update($, queue, list => (list.includes(feature) ? list : [...list, feature]))
    const active = activeRun(await read($, runs), await $.clock.now())
    if (active) return { text: `Queued ${feature} behind ${active.feature}.` }
    // A prompt cannot be submitted from inside a command's own hook: it would
    // wait on the turn this hook holds. A timer continuation after the hook is fine.
    $.clock.after(0, () => startNext($))
    return { text: `Starting the pipeline for ${feature}.` }
  })

  on('turn.start', async ($, e, next) => {
    if (e.agentId === undefined) idle = false
    return next(e)
  })

  on('turn.complete', async ($, e, next) => {
    const done = await next(e)
    if (e.agentId === undefined) idle = true
    else {
      await update($, agentNow, agent => (agent?.agentId === e.agentId ? null : agent))
      await refreshStatus($, await $.clock.now())
      $.ui.invalidate('ui.render')
    }
    const usage = e.usage
    const now = await $.clock.now()
    if (usage) {
      await update($, runs, list => {
        const active = activeRun(list, now)
        if (!active) return list
        return list.map(run =>
          run.feature === active.feature
            ? { ...run, usage: { input: run.usage.input + usage.input_tokens, output: run.usage.output + usage.output_tokens } }
            : run,
        )
      })
    }
    await sync($)
    if (e.agentId === undefined && !activeRun(await read($, runs), now)) {
      submitted = null
      await startNext($)
    }
    return done
  })

  on('tool.call', async ($, e, next) => {
    const call = e as { subagent_type?: string; model?: string; description?: string; prompt?: string }
    const isAgentCall = e.tool === 'Agent' && e.agentId === undefined
    const startedAt = await $.clock.now()
    if (isAgentCall) {
      const type = call.subagent_type ?? 'general-purpose'
      const model = call.model ?? (await agentFileModel($, type))
      await update($, agentNow, () => ({ type, model, description: call.description ?? '', startedAt, lastTool: '' }))
      if (type === 'kitsune:retro') {
        // The retro runs after the merge and owns nothing. It ends the watch of the feature its prompt names,
        // so a by-hand retro is not followed by a second one from the next poll.
        const named = String(call.prompt ?? '').split(/[^\w-]+/)
        await update($, runs, list => list.map(run => (named.includes(run.feature) ? { ...run, watch: 'off', merged: true } : run)))
      } else if (type.startsWith('kitsune:')) await claim($)
      await refreshStatus($, startedAt)
    } else {
      // Only the agent's own calls: the orchestrator's tools run beside it.
      await update($, agentNow, agent => (agent?.agentId !== undefined && agent.agentId === e.agentId ? { ...agent, lastTool: e.tool } : agent))
    }
    $.ui.invalidate('ui.render')
    let ran: Awaited<ReturnType<typeof next>>
    try {
      ran = await next(e)
    } catch (error) {
      await endAgent($, startedAt)
      throw error
    }
    if (isAgentCall) {
      // The engine launches the agent in the background and answers at once. The turn.complete with this agentId ends the line.
      const launched = (ran.result as { status?: string; agentId?: string } | undefined)
      const agentId = launched?.status === 'async_launched' ? launched.agentId : undefined
      if (agentId) await update($, agentNow, agent => (agent?.startedAt === startedAt ? { ...agent, agentId } : agent))
      else await endAgent($, startedAt)
      await refreshStatus($, await $.clock.now())
      $.ui.invalidate('ui.render')
    }
    const text = ran.deny ?? (ran.isError ? String(ran.text ?? '') : '')
    if (!text) return ran
    const active = activeRun(await read($, runs), await $.clock.now())
    if (!active) return ran
    const input = e as { command?: string; file_path?: string }
    const what = e.tool === 'Bash' ? String(input.command ?? '').slice(0, 80) : String(input.file_path ?? '')
    await appendLog($, active.feature, { ts: await $.clock.now(), tool: e.tool, what, text: text.slice(0, 300) })
    return ran
  }).catch((_$, e, next) => (next.called ? undefined : next(e)))

  on('ui.render', { component: 'Pane', requestId: PANE }, async ($, e) => {
    const { Box, Text } = $.ui.resolve(e)
    const list = await read($, runs)
    const waiting = await read($, queue)
    const now = await $.clock.now()
    const minutes = (run: Run) => Math.max(0, Math.round((now - Date.parse(run.started)) / 60000))
    const agent = await read($, agentNow)
    const k = (n: number) => (n >= 1000 ? `${Math.round(n / 1000)}k` : String(n))
    const active = activeRun(list, now)
    const recent = [...list].sort((a, b) => b.updated - a.updated).slice(0, 6)

    return (
      <Box flexDirection="column">
        <Text>=^.^=</Text>
        {recent.length === 0 && (
          <Text dimColor>No pipeline has run in this session. /kitsune:feature or /kitsune:pipeline starts one, /kitsune:queue lines them up.</Text>
        )}
        {recent.map(run => (
          <Text dimColor={!isActive(run, now)}>
            {isActive(run, now) ? '▶' : run.stage === 'done' || run.stage === 'merged' ? '✔' : '■'} {run.feature} · {run.stage} · {minutes(run)} min ·{' '}
            {k(run.usage.input + run.usage.output)} tokens
            {run.fixRounds ? ` · fix ${run.fixRounds}/3` : ''}
            {run.blockers ? ` · ${run.blockers} blocker${run.blockers === 1 ? '' : 's'}` : ''}
            {run.pr ? ` · ${run.pr}` : ''}
          </Text>
        ))}
        {active && active.stages.map(stage => <Text dimColor={stage.status === 'todo'}>{stageRow(stage, active, now)}</Text>)}
        {showAgent(agent, active) && (
          <Text>
            {shortType(agent.type)} · {agent.model} · {mins(now - agent.startedAt)}
            {agent.lastTool ? ` · ${agent.lastTool}` : ''}
            {agent.description ? ` · ${agent.description}` : ''}
          </Text>
        )}
        {waiting.length > 0 && <Text dimColor>Queue: {waiting.join(', ')}</Text>}
        {active && active.log.slice(-5).map(line => (
          <Text dimColor>
            {line.tool} {line.what}: {line.text.slice(0, 90)}
          </Text>
        ))}
      </Box>
    )
  })
}
