import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register } from 'claude-code'

import type { AgentNow, AgentRun, BrainState, LogLine, Run, Stage } from '../types'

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
const SPIN = '⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏'

const runs = atom({ plugin: 'kitsune', key: 'runs' } as const, [] as Run[], { shape: 'runs-4' })
const queue = atom({ plugin: 'kitsune', key: 'queue' } as const, [] as string[], { shape: 'queue-1' })
// The working agent is its own value, not a field of a run: the tool call can come before the file names the run.
const agentNow = atom({ plugin: 'kitsune', key: 'agent' } as const, null as AgentNow | null, { shape: 'agent-1' })
// The run the pane last opened itself for, so a pane Max closed stays closed.
const opened = atom({ plugin: 'kitsune', key: 'opened' } as const, '', { shape: 'opened-1' })
// Step rows Max toggled, by `<feature>@<started>/<step>`, so a later run of the feature starts folded again.
const expanded = atom({ plugin: 'kitsune', key: 'expanded' } as const, {} as Record<string, boolean>, { shape: 'expanded-1' })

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
// The 64 px icon as base64, read once per session start. Never in state, which is written on every change.
let icon: string | null = null
// The heartbeat: one redraw a second while a run is on, none otherwise.
let tick = 0
let stopBeat: (() => void) | null = null
// The run last seen active, so one turning stale (nothing written) still redraws the pane once.
let lastActive = ''
// Polls in a row that found the file unreadable. Past the cap the file counts as absent.
let unreadable = 0
const UNREADABLE_CAP = 3
// The brain's state file, found once per session start, its text as last read and what the pane draws of it.
// Module state like the icon: never in state, and the next poll reads it again after a reload.
let brainFile = ''
let brainText: string | null = null
let brain: BrainState | null = null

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

// A file that exists and cannot be read (a poll caught it half written) is not a missing file: the first changes nothing.
const UNREADABLE = Symbol('unreadable')

async function readState($: EngineInterface): Promise<PipelineFile | null | typeof UNREADABLE> {
  try {
    if (!(await $.fs.exists(stateFile))) return null
    const parsed = JSON.parse(await $.fs.read(stateFile)) as PipelineFile
    return parsed && typeof parsed.feature === 'string' ? parsed : null
  } catch {
    return UNREADABLE
  }
}

async function readPipelineFile($: EngineInterface): Promise<PipelineFile | null> {
  const state = await readState($)
  return state === UNREADABLE ? null : state
}

// Basic Memory's `brain` project names the folder, else it is the checkout's brain/ beside the plugin.
// ranger: shortcut — reads ~/.basic-memory only and ignores BASIC_MEMORY_CONFIG_DIR. Read it too once a machine moves the config.
async function findBrain($: EngineInterface): Promise<void> {
  let dir = `${$.plugin.root.replace(/\/+$/, '').split('/').slice(0, -3).join('/')}/brain`
  try {
    const home = (await $.process.run(['printenv', 'HOME'])).stdout.trim()
    const config = `${home}/.basic-memory/config.json`
    if (home.startsWith('/') && (await $.fs.exists(config))) {
      const path = (JSON.parse(await $.fs.read(config)) as { projects?: { brain?: { path?: unknown } } })?.projects?.brain?.path
      if (typeof path === 'string' && path.startsWith('/')) dir = path.replace(/\/+$/, '')
    }
  } catch {
    // no readable config: the checkout's brain/
  }
  brainFile = `${dir}/.kitsune/state.json`
}

const count = (n: unknown): number => (typeof n === 'number' && Number.isFinite(n) ? n : 0)

// The state file's text as the pane draws it: null when it is not a retain's state, UNREADABLE when it is no JSON.
function brainState(text: string): BrainState | null | typeof UNREADABLE {
  let raw: Record<string, unknown>
  try {
    raw = JSON.parse(text) as Record<string, unknown>
  } catch {
    return UNREADABLE
  }
  if (!raw || typeof raw !== 'object' || typeof raw.at !== 'string') return null
  const at = raw.at
  const notes = raw.notes && typeof raw.notes === 'object' && !Array.isArray(raw.notes) ? (raw.notes as Record<string, unknown>) : {}
  const recent = Array.isArray(raw.recent) ? (raw.recent as Array<Record<string, unknown> | null>) : []
  return {
    at,
    facts: count(raw.facts),
    ops: count(raw.ops),
    errors: count(raw.errors),
    notes: Object.fromEntries(Object.entries(notes).filter(([, n]) => typeof n === 'number')) as Record<string, number>,
    recent: recent
      .filter(write => typeof write?.op === 'string' && typeof write?.path === 'string')
      .slice(0, 5)
      .map(write => ({ at: typeof write!.at === 'string' ? write!.at : at, op: write!.op as string, path: write!.path as string })),
  }
}

// On the run file's poll. The same text redraws nothing, and a file caught half written keeps what is drawn.
async function syncBrain($: EngineInterface): Promise<void> {
  let text: string | null
  try {
    text = brainFile && (await $.fs.exists(brainFile)) ? await $.fs.read(brainFile) : null
  } catch {
    return
  }
  if (text === brainText) return
  const next = text === null ? null : brainState(text)
  if (next === UNREADABLE) return
  brainText = text
  brain = next
  $.ui.invalidate('ui.render')
}

const showAgent = (agent: AgentNow | null, active: Run | null): agent is AgentNow =>
  !!agent && (!!active || agent.type.startsWith('kitsune:'))

const shortType = (type: string): string => type.replace(/^kitsune:/, '')

const mins = (ms: number): string => {
  const m = Math.max(0, Math.round(ms / 60000))
  return m < 60 ? `${m}m` : `${Math.floor(m / 60)}h${String(m % 60).padStart(2, '0')}m`
}

async function refreshStatus($: EngineInterface, now: number): Promise<void> {
  const active = activeRun(await read($, runs), now)
  const agent = await read($, agentNow)
  const head = active ? `kitsune ${active.feature} · ${active.stage}` : 'kitsune'
  if (showAgent(agent, active)) $.ui.status(`${head} · ${shortType(agent.type)} ${mins(now - agent.startedAt)}`)
  else $.ui.status(active ? head : undefined)
}

const cleanStages = (stages: unknown): Stage[] =>
  Array.isArray(stages) ? stages.filter(stage => typeof stage?.name === 'string' && typeof stage?.status === 'string') : []

function heartbeat($: EngineInterface, on: boolean): void {
  if (on && !stopBeat) {
    stopBeat = $.clock.every(1000, () => {
      tick += 1
      $.ui.invalidate('ui.render')
    }).cancel
  } else if (!on && stopBeat) {
    stopBeat()
    stopBeat = null
  }
}

// A run that stops was interrupted, and so were its agents: they end failed, and their time stops growing.
const failRunning = (run: Run, now: number): Run => ({
  ...run,
  agents: run.agents.map(agent => (agent.status === 'running' ? { ...agent, status: 'failed', endedAt: now } : agent)),
})

const stopped = (run: Run, now: number): Run => ({ ...failRunning(run, now), stage: 'stopped' })

// A run that is no longer active (stopped, ended or stale) leaves no turn end for its agents.
const finalise = (list: Run[], now: number): Run[] => list.map(run => (isActive(run, now) ? run : failRunning(run, now)))

const drawn = (list: Run[]): string =>
  JSON.stringify(list.map(r => [r.feature, r.started, r.stage, r.stages, r.pr, r.fixRounds, r.blockers, r.usage]))

async function sync($: EngineInterface): Promise<void> {
  await followCwd($)
  let state = await readState($)
  if (state === UNREADABLE) {
    // Half written for a poll or two: nothing is known, so nothing is stopped. Unreadable for good counts as no file.
    unreadable += 1
    if (unreadable <= UNREADABLE_CAP) return
    state = null
  } else {
    unreadable = 0
  }
  const file = state
  const now = await $.clock.now()
  if (!file || !file.feature) {
    // No file, no run: whatever state still calls active was interrupted.
    const settle = (list: Run[]): Run[] => finalise(list.map(run => (ACTIVE.has(run.stage) ? stopped(run, now) : run)), now)
    const before = await read($, runs)
    if (JSON.stringify(settle(before)) !== JSON.stringify(before)) {
      await update($, runs, settle)
      $.ui.invalidate('ui.render')
    }
    heartbeat($, false)
    lastActive = ''
    await refreshStatus($, now)
    return
  }
  const feature = file.feature
  const filePr = typeof file.prNumber === 'number' ? file.prNumber : undefined
  const build = (list: Run[]): Run[] => {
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
      // A send-back rewrites the file with a new `started` and new stages: the first run's agents are not this one's.
      agents: file.started && file.started !== old?.started ? [] : (old?.agents ?? []),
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
      updated: old?.updated ?? now,
    }
    // One session runs one pipeline: a run of another feature still called active was interrupted.
    const others = list.filter(run => run.feature !== feature).map(run => (ACTIVE.has(run.stage) ? stopped(run, now) : run))
    const built = finalise([...others, next.stage === 'stopped' ? stopped(next, now) : next].slice(-20), now)
    // `updated` moves only with something drawn, so a poll that finds nothing new changes nothing.
    return drawn(built) === drawn(list) ? built : built.map(run => (run.feature === feature ? { ...run, updated: now } : run))
  }
  const current = await read($, runs)
  const built = build(current)
  // A write redraws the pane, so a poll that finds the same list writes nothing.
  const changed = JSON.stringify(built) !== JSON.stringify(current)
  if (changed) await update($, runs, build)
  const active = activeRun(await read($, runs), now)
  heartbeat($, !!active)
  const activeId = active ? `${active.feature}@${active.started}` : ''
  const flipped = activeId !== lastActive
  lastActive = activeId
  if (active) {
    const id = activeId
    if (flipped) {
      // An agent that is not a kitsune: one was shown for the run before. It is not the new run's.
      const stale = await read($, agentNow)
      if (stale && !stale.type.startsWith('kitsune:')) await update($, agentNow, () => null)
    }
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
  if ((changed && drawn(built) !== drawn(current)) || flipped) $.ui.invalidate('ui.render')
}

// A session owns a run when its own Agent call spawns a kitsune: agent while the file names that run
// as running. A finished run's file left in the checkout gives nobody its PR.
async function claim($: EngineInterface): Promise<void> {
  await sync($)
  const file = await readPipelineFile($)
  if (!file?.feature || !isActive({ stage: file.stage ?? '', started: file.started ?? '' }, await $.clock.now())) return
  await update($, runs, list => list.map(run => (run.feature === file.feature ? { ...run, owned: true, repo: commonDir } : run)))
}

// The active run records the agent under the entry the file names as running when the call starts,
// but only when this session owns the run. Nothing to add writes nothing.
async function addAgent($: EngineInterface, agent: Pick<AgentRun, 'type' | 'model' | 'description' | 'startedAt'>): Promise<void> {
  if (!activeRun(await read($, runs), agent.startedAt)?.owned) return
  await update($, runs, list => {
    const active = activeRun(list, agent.startedAt)
    if (!active?.owned) return list
    const entry = active.stages.findIndex(stage => stage.status === 'running')
    const added: AgentRun = { ...agent, entry, lastTool: '', status: 'running' }
    return list.map(run => (run.feature === active.feature ? { ...run, agents: [...run.agents, added] } : run))
  })
}

// Changes every running agent `match` picks, in whichever run holds it, and says whether it changed one.
// Nothing matched writes nothing: the engine redraws a pane on every write to a value it read.
async function patchAgents($: EngineInterface, match: (agent: AgentRun) => boolean, fields: Partial<AgentRun>): Promise<boolean> {
  const hit = (agent: AgentRun) => agent.status === 'running' && match(agent)
  if (!(await read($, runs)).some(run => run.agents.some(hit))) return false
  await update($, runs, list => list.map(run => ({ ...run, agents: run.agents.map(agent => (hit(agent) ? { ...agent, ...fields } : agent)) })))
  return true
}

// Changes the working agent when `match` picks it, and says whether it did. Nothing matched writes nothing.
async function patchAgentNow($: EngineInterface, match: (agent: AgentNow) => boolean, change: (agent: AgentNow) => AgentNow | null): Promise<boolean> {
  const now = await read($, agentNow)
  if (!now || !match(now)) return false
  // An agent the pane no longer draws (its run ended) is neither written nor redrawn.
  if (!showAgent(now, activeRun(await read($, runs), await $.clock.now()))) return false
  await update($, agentNow, agent => (agent && match(agent) ? change(agent) : agent))
  return true
}

// Another agent started meanwhile keeps the line.
const endAgent = ($: EngineInterface, startedAt: number) => patchAgentNow($, agent => agent.startedAt === startedAt, () => null)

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
async function housekeeping($: EngineInterface, run: Run, branch: string, base: string, head: string, now: number): Promise<boolean> {
  const { feature, worktree } = run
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
  // --prune: a branch GitHub or the step below deleted leaves no origin/<branch> behind.
  const fetched = await git('fetch', '--prune')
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
  // No repo of Max's deletes head branches on merge, so origin keeps the branch: it goes once its tip is in the PR.
  const remote = await git('rev-parse', '--verify', '--quiet', `refs/remotes/origin/${branch}`)
  if (remote.exitCode === 0 && !head) {
    notes += ` origin/${branch} stays: the PR's head is unknown, so it cannot be checked.`
  } else if (remote.exitCode === 0) {
    const carried = await git('merge-base', '--is-ancestor', remote.stdout.trim(), head)
    if (carried.exitCode === 0) {
      const pushed = await git('push', 'origin', '--delete', branch)
      notes += pushed.exitCode === 0 ? ` origin/${branch} is deleted too.` : ` origin/${branch} could not be deleted, so delete it by hand.`
    } else {
      notes += ` origin/${branch} has commits the merged PR does not, so it stays.`
    }
  }
  // What docker holds under the branch's name goes with it (rules/git.md). No docker is not a failure: the script exits 0.
  const project = primary.split('/').pop() ?? ''
  const containers = await $.process.run(['bash', `${$.plugin.root}/scripts/cleanup-containers.sh`, project, branch])
  const removed = containers.stdout.trim()
  if (containers.exitCode !== 0) notes += ` Some containers of ${branch} could not be removed: ${containers.stderr.trim().slice(0, 120)}`
  else if (removed) notes += ` ${removed.split('\n').length} containers, networks or volumes of ${branch} removed.`

  await patch($, feature, { merged: true, watch: 'off', stage: 'merged' }, now)
  toasted.delete(feature)
  const kept = own && gitDir !== commonDir ? ' This worktree stays, and archiving the session removes it.' : ''
  const gone = hasBranch ? 'is deleted' : 'was gone already'
  $.ui.toast(`Kitsune: ${feature} is merged and ${branch} ${gone}.${kept}${notes}`)
  return true
}

// Why this session cannot take a send-back now: other work in the tree would ride into the
// PR, and git refuses to switch to a branch another worktree has checked out.
// The skill switches to the PR's branch and nothing switches back, so a session on any
// other branch would be left there: only the PR's branch and its base may take it.
async function sendBackBlocked($: EngineInterface, branch: string, base: string): Promise<string | null> {
  // A worktree folder that vanished must not look like it holds the branch.
  await $.process.run(['git', 'worktree', 'prune'])
  const status = await $.process.run(['git', 'status', '--porcelain'])
  if (status.exitCode !== 0 || status.stdout.trim()) return 'the tree is not clean'
  const head = await $.process.run(['git', 'branch', '--show-current'])
  if (head.exitCode !== 0) return 'git branch failed'
  const on = head.stdout.trim()
  if (on !== branch && on !== base) return `this session is on ${on || 'a detached HEAD'}, not ${branch} or ${base}`
  const list = await $.process.run(['git', 'worktree', 'list', '--porcelain'])
  if (list.exitCode !== 0) return 'git worktree list failed'
  const holder = list.stdout
    .split(/\n\n+/)
    .map(entry => entry.split('\n'))
    .find(lines => lines.includes(`branch refs/heads/${branch}`))
  const path = holder?.[0]?.replace(/^worktree /, '')
  return path && path !== repoRoot ? `${branch} is checked out in ${path}` : null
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
  const view = await $.process.run(['gh', 'pr', 'view', n, '--json', 'state,comments,reviews,baseRefName,headRefOid,headRefName'])
  if (view.exitCode !== 0) return null
  const pr = JSON.parse(view.stdout) as {
    state?: string
    baseRefName?: string
    headRefOid?: string
    headRefName?: string
    comments?: Array<{ author?: { login?: string }; body?: string; createdAt?: string }>
    reviews?: Array<{ author?: { login?: string }; body?: string; submittedAt?: string }>
  }
  // The pipeline names its branch feat/<feature>, but a run may ship from another, so the PR's head names it.
  const branch = pr.headRefName || `feat/${feature}`
  if (pr.state === 'MERGED') {
    return (await housekeeping($, run, branch, pr.baseRefName ?? 'main', pr.headRefOid ?? '', now)) ? retroPending($, feature, now) : null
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
  const blocked = running ? `the run of ${running.feature} is active` : await sendBackBlocked($, branch, pr.baseRefName ?? 'main')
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

async function readIcon($: EngineInterface): Promise<string | null> {
  try {
    const { base64 } = await $.fs.read(`${$.plugin.root}/.claude-plugin/icon-64.png`, { as: 'bytes' })
    return typeof base64 === 'string' && base64 ? base64 : null
  } catch {
    return null
  }
}

// The desktop pane has no image element and draws an Svg as an image, so the PNG rides inside one.
const iconSvg = (png: string): string =>
  `<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64"><image href="data:image/png;base64,${png}" width="64" height="64"/></svg>`

// One row of the runbook. `ms` is null while no entry of the step has a time.
type Step = { name: string; status: Stage['status']; ms: number | null; agents: AgentRun[] }

const FEATURE_STEPS = ['shape', 'build', 'review', 'verify', 'ship']
const SEND_BACK_STEPS = ['fix', 'review', 'verify', 'ship']

// The step an entry fills: the first entry the first step that takes entries (shape takes none),
// a later one the step of its name, a fix the review step, since the fix rounds are the review loop.
const stepOf = (steps: string[], name: string, index: number): string | null => {
  if (index === 0) return steps[0] === 'shape' ? steps[1]! : steps[0]!
  if (name === 'fix') return 'review'
  return name !== 'shape' && steps.includes(name) ? name : null
}

// The fixed steps of a run, filled from the entries of its state file. Pure: the pane draws what this returns.
function runbook(run: Pick<Run, 'stage' | 'started' | 'stages' | 'agents'>, now: number): Step[] {
  const steps = run.stages[0]?.name === 'fix' ? SEND_BACK_STEPS : FEATURE_STEPS
  const filled = run.stages.map((stage, index) => stepOf(steps, stage.name, index))
  const live = isActive(run, now)
  let behind = false
  return steps.map(name => {
    if (name === 'shape') return { name, status: 'done', ms: null, agents: [] }
    // An entry still to come fills nothing yet.
    const entries = run.stages.filter((stage, index) => filled[index] === name && stage.status !== 'todo')
    const status: Stage['status'] = entries.some(stage => stage.status === 'running') ? 'running' : !entries.length || behind ? 'todo' : 'done'
    behind ||= status === 'running'
    // A running entry counts to now while the run is on. In a run that ended it has no end, so it adds nothing.
    const times = entries
      .map(stage => (stage.status === 'running' ? (live ? now : NaN) : Date.parse(stage.ended ?? '')) - Date.parse(stage.started ?? ''))
      .filter(ms => !Number.isNaN(ms))
    const agents = run.agents.filter(agent => agent.entry >= 0 && filled[agent.entry] === name)
    return { name, status, ms: times.length ? times.reduce((a, b) => a + b, 0) : null, agents }
  })
}

const agentRow = (agent: AgentRun, now: number): string =>
  `${shortType(agent.type)} · ${agent.model} · ${mins((agent.endedAt ?? now) - agent.startedAt)}${agent.lastTool ? ` · ${agent.lastTool}` : ''} · ${agent.status}`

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
    lastActive = ''
    unreadable = 0
    icon = await readIcon($)
    await findGitDir($)
    await findBrain($)
    brainText = null
    brain = null
    await $.command.register({ name: 'kitsune', description: 'Open the Kitsune pane: pipelines, queue, run log' })
    stopPolling?.()
    stopBeat?.()
    stopBeat = null
    const stopSync = $.clock.every(POLL_MS, async () => {
      await sync($)
      await syncBrain($)
    }).cancel
    const stopWatch = $.clock.every(WATCH_MS, () => watchTick($)).cancel
    stopPolling = () => {
      stopSync()
      stopWatch()
    }
    await sync($)
    await syncBrain($)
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
      // A subagent nothing tracks ends without a write or a redraw.
      const ended = await patchAgentNow($, agent => agent.agentId === e.agentId, () => null)
      const status = e.reason === 'answer' ? 'done' : 'failed'
      const listed = await patchAgents($, agent => agent.agentId === e.agentId, { endedAt: await $.clock.now(), status })
      if (ended || listed) {
        await refreshStatus($, await $.clock.now())
        $.ui.invalidate('ui.render')
      }
    }
    const usage = e.usage
    const now = await $.clock.now()
    // With no run on, the token count is nobody's, and a write would redraw the pane.
    if (usage && activeRun(await read($, runs), now)) {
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
    // The pane draws an agent while a run is on or when it is a kitsune: one (the rule of showAgent).
    // Any other agent with no run on is nobody's: it is neither written nor redrawn.
    let shown = false
    if (isAgentCall) {
      const type = call.subagent_type ?? 'general-purpose'
      const model = call.model ?? (await agentFileModel($, type))
      if (type === 'kitsune:retro') {
        shown = true
        await update($, agentNow, () => ({ type, model, description: call.description ?? '', startedAt, lastTool: '' }))
        // The retro runs after the merge and owns nothing. It ends the watch of the feature its prompt names,
        // so a by-hand retro is not followed by a second one from the next poll.
        const named = String(call.prompt ?? '').split(/[^\w-]+/)
        await update($, runs, list => list.map(run => (named.includes(run.feature) ? { ...run, watch: 'off', merged: true } : run)))
      } else {
        // The entry is read at call time: a kitsune: agent claims, which reads the file, any other reads it here.
        await (type.startsWith('kitsune:') ? claim($) : sync($))
        shown = type.startsWith('kitsune:') || !!activeRun(await read($, runs), startedAt)
        if (shown) {
          await update($, agentNow, () => ({ type, model, description: call.description ?? '', startedAt, lastTool: '' }))
          await addAgent($, { type, model, description: call.description ?? '', startedAt })
        }
      }
      if (shown) {
        await refreshStatus($, startedAt)
        $.ui.invalidate('ui.render')
      }
    } else if (e.agentId !== undefined) {
      // Only the agent's own calls: the orchestrator's tools run beside it. A call of the session itself,
      // or of a subagent nothing tracks, writes nothing and redraws nothing.
      const working = await patchAgentNow($, agent => agent.agentId === e.agentId, agent => ({ ...agent, lastTool: e.tool }))
      const listed = await patchAgents($, agent => agent.agentId === e.agentId, { lastTool: e.tool })
      if (working || listed) $.ui.invalidate('ui.render')
    }
    let ran: Awaited<ReturnType<typeof next>>
    try {
      ran = await next(e)
    } catch (error) {
      if (isAgentCall) {
        await endAgent($, startedAt)
        await patchAgents($, agent => agent.startedAt === startedAt && !agent.agentId, { endedAt: await $.clock.now(), status: 'failed' })
      }
      throw error
    }
    if (isAgentCall && shown) {
      // The engine launches the agent in the background and answers at once. The turn.complete with this agentId ends the line.
      const launched = (ran.result as { status?: string; agentId?: string } | undefined)
      const agentId = launched?.status === 'async_launched' ? launched.agentId : undefined
      const mine = (agent: { startedAt: number; agentId?: string }) => agent.startedAt === startedAt && !agent.agentId
      if (agentId) {
        await update($, agentNow, agent => (agent?.startedAt === startedAt ? { ...agent, agentId } : agent))
        await patchAgents($, mine, { agentId })
      } else {
        // It ran in the foreground and has already ended.
        await endAgent($, startedAt)
        await patchAgents($, mine, { endedAt: await $.clock.now(), status: ran.isError || ran.deny ? 'failed' : 'done' })
      }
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
    const { Box, Text, Button } = $.ui.resolve(e)
    const list = await read($, runs)
    const waiting = await read($, queue)
    const toggled = await read($, expanded)
    const now = await $.clock.now()
    const minutes = (run: Run) => Math.max(0, Math.round((now - Date.parse(run.started)) / 60000))
    const agent = await read($, agentNow)
    const k = (n: number) => (n >= 1000 ? `${Math.round(n / 1000)}k` : String(n))
    const active = activeRun(list, now)
    // The latest run is the active one, else the one updated last. Only it shows its runbook.
    const [latest, ...rest] = active ? [active, ...list.filter(run => run !== active)] : [...list].sort((a, b) => b.updated - a.updated)
    const earlier = rest.sort((a, b) => b.updated - a.updated).slice(0, 5)
    const spin = SPIN[tick % SPIN.length]
    // Every step row starts folded, the running one too, since the box shows what runs. Kept per run.
    const foldKey = (run: Run, step: string) => `${run.feature}@${run.started}/${step}`
    // Picture elements take no dimColor: the icon stays at full strength and the word beside it carries the state.
    // A table is completed with every element name, so the surface, not the table, says which one draws.
    const surface = e.surface
    const picture = !icon ? (
      <Text>=^.^=</Text>
    ) : surface === 'terminal' ? (
      h($.ui.resolve({ surface, component: e.component }).Image, { source: { png: icon }, columns: 4, rows: 2, alt: 'Kitsune' })
    ) : surface === 'desktop' || surface === 'vscode' || surface === 'mobile' ? (
      h($.ui.resolve({ surface, component: e.component }).Svg, { source: iconSvg(icon), alt: 'Kitsune', width: 32, height: 32 })
    ) : (
      <Text>=^.^=</Text>
    )
    const runLine = (run: Run) => (
      <Text dimColor={!isActive(run, now)}>
        {isActive(run, now) ? '▶' : run.stage === 'done' || run.stage === 'merged' ? '✔' : '■'} {run.feature} · {run.stage} · {minutes(run)} min ·{' '}
        {k(run.usage.input + run.usage.output)} tokens
        {run.fixRounds ? ` · fix ${run.fixRounds}/3` : ''}
        {run.blockers ? ` · ${run.blockers} blocker${run.blockers === 1 ? '' : 's'}` : ''}
        {run.pr ? ` · ${run.pr}` : ''}
      </Text>
    )
    const stepRows = (run: Run) => {
      const live = isActive(run, now)
      return runbook(run, now).map(step => {
        const key = foldKey(run, step.name)
        const open = !!toggled[key]
        // A running step of a run that ended was interrupted: it stops, and only a live run moves.
        const mark = step.status === 'todo' ? '·' : step.status === 'done' ? '✔' : live ? spin : '■'
        const text = [
          `${mark} ${step.name}${step.status !== 'todo' && step.ms !== null ? ` ${mins(step.ms)}` : ''}`,
          step.name === 'review' && run.fixRounds > 0 ? `fix ${run.fixRounds}/3` : '',
          !open && step.agents.length ? step.agents.map(row => shortType(row.type)).join(', ') : '',
        ].filter(Boolean).join(' · ')
        return [
          <Button key={`${run.feature}/${step.name}`} plain dimColor={step.status === 'todo'} onPress={async () => {
            await update($, expanded, all => ({ ...all, [key]: !all[key] }))
            $.ui.invalidate('ui.render')
          }}>
            {text}
          </Button>,
          ...(open ? step.agents.map(row => <Text>{agentRow(row, now)}</Text>) : []),
        ]
      })
    }
    // What runs now: the agent, else the stage with the orchestrator, and the run's last denials.
    // The spinner is there only while a run is on, so a retro after the run moves nothing.
    const ago = (at: string) => `${Number.isNaN(Date.parse(at)) ? '?' : mins(now - Date.parse(at))} ago`
    const counted = (n: number, word: string) => `${n} ${word}${n === 1 ? '' : 's'}`
    // The brain under the earlier runs: notes per space, the last retain and its last five writes.
    const brainRows = brain
      ? [
          <Text key="brain">Brain</Text>,
          <Text key="brain/notes">notes: {Object.entries(brain.notes).map(([space, n]) => `${space} ${n}`).join(' · ') || 'none'}</Text>,
          <Text key="brain/retain">
            {`last retain ${ago(brain.at)}: ${counted(brain.facts, 'fact')}, ${counted(brain.ops, 'op')}, ${counted(brain.errors, 'error')}`}
          </Text>,
          ...brain.recent.map((write, index) => (
            <Text key={`brain/recent/${index}`} dimColor>
              {`${ago(write.at)} · ${write.op} · ${write.path}`}
            </Text>
          )),
        ]
      : [
          <Text key="brain" dimColor>
            No brain state yet
          </Text>,
        ]
    const box = (active || showAgent(agent, active)) && (
      <Box key="now" borderStyle="round" borderDimColor paddingX={1} flexDirection="column">
        {showAgent(agent, active) ? (
          [
            <Text>
              {active ? `${spin} ` : ''}{shortType(agent.type)} · {agent.model} · {mins(now - agent.startedAt)}
              {agent.lastTool ? ` · ${agent.lastTool}` : ''}
            </Text>,
            agent.description ? <Text dimColor>{agent.description}</Text> : null,
          ]
        ) : (
          <Text>{spin} {active?.stage} · orchestrator</Text>
        )}
        {active?.log.slice(-5).map(line => (
          <Text dimColor>
            {line.tool} {line.what}: {line.text.slice(0, 90)}
          </Text>
        ))}
      </Box>
    )

    return (
      <Box flexDirection="column">
        <Box flexDirection="row" gap={1}>
          {picture}
          <Text dimColor={!active}>{active ? 'running' : 'idle'}</Text>
        </Box>
        {list.length === 0 && (
          <Text dimColor>No pipeline has run in this session. /kitsune:feature or /kitsune:pipeline starts one, /kitsune:queue lines them up.</Text>
        )}
        {latest && runLine(latest)}
        {latest && stepRows(latest)}
        {box}
        {earlier.map(runLine)}
        {waiting.length > 0 && <Text dimColor>Queue: {waiting.join(', ')}</Text>}
        {brainRows}
      </Box>
    )
  })
}
