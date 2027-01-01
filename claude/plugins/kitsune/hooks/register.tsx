import { atom, read, update } from 'claude-code'
import type { AgentInfo, Elements, EngineInterface, Register, RenderChildren, RenderSurface, ThemeKey, TurnUsage } from 'claude-code'

import type { AgentRun, BrainState, EndedAgent, LogLine, MainTurn, ModWork, Pass, Run, RunRecord, Shaping, Stage, Target, Usage } from '../types'

// The mod shows and logs the kitsune pipeline. It decides no permission:
// the classifier and the gates do that. State comes from the file the pipeline
// skill writes, .git/ranger/pipeline.json, so the pipeline never depends on the mod.

const PANE = 'kitsune'
const POLL_MS = 5000
const ACTIVE = new Set(['build', 'review', 'fix', 'verify', 'ship'])
// The most fix rounds a run has, as the pipeline skill sets it: two, and one more for nits alone.
const FIX_LIMIT = 3
// A run the file still calls active after this long was interrupted: it no longer blocks the queue.
const STALE_MS = 6 * 60 * 60 * 1000
const WATCH_MS = 2 * 60 * 1000
// Counts the send-backs the mod submits for a comment. One a run starts itself is none of them.
const MAX_SEND_BACKS = 3
// In the title row of a send-back the run started itself.
const OWN_SEND_BACK = 'own send-back'
const MARKER = '<!-- kitsune -->'
const SPIN = '⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏'

const runs = atom({ plugin: 'kitsune', key: 'runs' } as const, [] as Run[], { shape: 'runs-4' })
const queue = atom({ plugin: 'kitsune', key: 'queue' } as const, [] as string[], { shape: 'queue-1' })
// The run or busy stretch the pane last opened itself for, so a pane Max closed stays closed.
const opened = atom({ plugin: 'kitsune', key: 'opened' } as const, '', { shape: 'opened-1' })
// Agent cards Max toggled, by `agent:<id>`. Step keys an older version stored are ignored.
const expanded = atom({ plugin: 'kitsune', key: 'expanded' } as const, {} as Record<string, boolean>, { shape: 'expanded-1' })
// The agents of this session that ended, newest last.
const finished = atom({ plugin: 'kitsune', key: 'finished' } as const, [] as EndedAgent[], { shape: 'finished-1' })
const MAX_FINISHED = 30
// The feature a shaping is for. A shaping an older version stored holds a list and is for its first.
const featureOf = (one: Shaping): string | undefined => one.feature ?? (one as { features?: string[] }).features?.[0]

// The open shapings of this session, oldest first, from the start of the feature skill until a run takes one or the
// session ends. The oldest go beyond the cap.
const shapings = atom({ plugin: 'kitsune', key: 'shapings' } as const, [] as Shaping[], { shape: 'shapings-1' })
const MAX_SHAPINGS = 5
// The mod's own main turn, owed or under way, and what the main turn under way counts for. In state, so a reload in
// the middle of a turn forgets neither. A value an older version stored keeps `owed`, and its other fields are ignored.
const modWork = atom({ plugin: 'kitsune', key: 'mod' } as const, { owed: false, main: null } as ModWork, { shape: 'mod-1' })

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
  ownSendBack?: boolean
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
// The heartbeat: one redraw a second while a run is on or an agent works, none otherwise.
let tick = 0
// Whether an agent works (pending, running or waiting) and how many, as the agent list said at its last read.
let busy = false
// Whether the current busy stretch opened the pane itself (not a reload, not an idle teammate waking).
let stretchOpened = false
// The status line's text as last set. Null until the first set, so a reload sets it once.
let lastStatus: string | undefined | null = null
// The latest tool call of each agent, by agent id: the tool and its target, known before the call runs.
// Module memory only: a state write would redraw the pane per call.
const lastCalls = new Map<string, { tool: string; what: string }>()
// The calls of agents under way, by tool_use_id, so a permission request finds the call it is about.
const inFlight = new Map<string, { agentId: string; tool: string; what: string }>()
// The calls that started to run (`tool.run`) and have not ended, so a later permission request is never matched to one.
const runningCalls = new Set<string>()
// The calls put to Max, by tool_use_id: whose, and when the request began. Two calls of one agent are two entries.
const asking = new Map<string, { agentId: string; since: number }>()
// A request answered within this long marks nothing: a hook answers in a moment, a person does not.
const ASK_MS = 2000
// What each agent's turn end and its Agent call said about how it ended, for an agent that leaves the list.
const turnEnds = new Map<string, EndedAgent['result']>()
const callEnds = new Map<string, EndedAgent['result']>()
// The agents of the last good read of the agent list, so one that leaves the list is known to have ended.
let lastListed = new Map<string, AgentInfo>()
// The tool_use_id of each running Agent call of the session, so its spawn finds its run-history entry.
const callStarts = new Set<string>()
// The agent each Agent call under way spawned, by the call's tool_use_id, so a call that errors knows whose end it is.
const spawnedBy = new Map<string, string>()
// The status each listed agent had at the last agent-list read, so an agent that turns running from idle is no new start.
let seenStatus = new Map<string, string>()
// The working agents at the last good read of the agent list. A failed read keeps the status line's agent part.
let lastWorking: AgentInfo[] = []
// Agent-list reads that set module memory are numbered as they are asked. Their answers can arrive out of order,
// so each consumer notes the read it last took and drops an answer asked before that one.
let listAsked = 0
// The read `busy` and `seenStatus` come from, and the read the status line comes from.
let busyFrom = 0
let statusFrom = 0
// The refresh that last set the status text. A pane answer sets the text unless a newer refresh already did.
let statusShown = 0
// The tick the status line's pane read was asked in, null when none is out. While one younger than BEAT_READ_TICKS is
// out, a refresh asks no second one and sets its text from the pane state known.
let statusPaneRead: number | null = null
let stopBeat: (() => void) | null = null
// The tick whose read of the agent list is under way, 0 when none, and how many ticks such a read is waited for.
let beatRead = 0
const BEAT_READ_TICKS = 10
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
// Whether the pane is shown, as the engine last said: null when it cannot say. The band hides only on true.
let paneUp: boolean | null = null
// Pane reads are numbered like the status reads: an answer asked before the newest one applied is dropped.
// The `/kitsune` command's own write takes the newest number.
let paneAsked = 0
let paneFrom = 0
// The id of the latest run seen live since the session started or the mod reloaded: once it ended, the band shows its
// totals until Max's next prompt clears this.
let bandRun = ''
// The prompts that clear the totals: Max's own, at the terminal, through Remote Control or an SDK host. A mod's prompt
// (origin `plugin`) starts a run that takes the band anyway, or is the retro, which starts none. Named one by one, so an
// origin the engine adds later clears nothing.
const CLEARS = new Set(['composer', 'bridge', 'sdk'])
// The mod's own slash commands. Typed, each is a prompt of Max too, and it clears nothing: `/kitsune` only opens the
// pane, and the totals are back in the band once it closes.
const OWN_COMMANDS = new Set(['kitsune', 'kitsune:queue'])

const isActive = (run: Pick<Run, 'stage' | 'started'>, now: number): boolean => ACTIVE.has(run.stage) && now - Date.parse(run.started) < STALE_MS

const activeRun = (list: Run[], now: number): Run | null => list.find(run => isActive(run, now)) ?? null

const runId = (run: Pick<Run, 'feature' | 'started'>): string => `${run.feature}@${run.started}`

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

const shortType = (type: string): string => type.replace(/^kitsune:/, '')

const fmtMins = (m: number): string => {
  return m < 60 ? `${m}m` : `${Math.floor(m / 60)}h${String(m % 60).padStart(2, '0')}m`
}
const mins = (ms: number): string => fmtMins(Math.max(0, Math.round(ms / 60000)))
// Agent elapsed time truncates: under one minute reads 0m.
const agentMins = (ms: number): string => fmtMins(Math.max(0, Math.floor(ms / 60000)))

// A time as the pane draws it: seconds under a minute, nothing at zero or for a value that is no time.
const span = (ms: number): string => {
  if (!(ms > 0)) return ''
  return ms < 60000 ? `${Math.floor(ms / 1000)}s` : agentMins(ms)
}

// One stage entry's time. A running entry counts to now while the run is on; an entry without an end
// in a run that ended adds nothing. An entry that cannot be read, or ends before it starts, is zero.
const entryMs = (stage: Stage, live: boolean, now: number): number => {
  const end = stage.status === 'running' ? (live ? now : NaN) : Date.parse(stage.ended ?? '')
  const ms = end - Date.parse(stage.started ?? '')
  return ms > 0 ? ms : 0
}

type Timed = Pick<Run, 'stage' | 'started' | 'stages' | 'record'>

// Every pass of the feature the mod knows, oldest first: the record's, with the pass under way as the state file has it.
// Ordered by start: a stale state file of an older pass in another worktree is not the latest pass.
const startOf = (pass: Pass): number => {
  const ms = Date.parse(pass.started)
  return Number.isNaN(ms) ? Infinity : ms
}
const passesOf = (run: Timed): Pass[] =>
  [...(run.record?.passes ?? []).filter(pass => pass.started !== run.started), { started: run.started, stages: run.stages }].sort(
    (a, b) => startOf(a) - startOf(b) || 0,
  )

// From the start of shaping to the start of the first pass. Zero when either is unknown.
const shapingMs = (run: Timed): number => {
  const ms = Date.parse(passesOf(run)[0]!.started) - Date.parse(run.record?.shapingStarted ?? '')
  return ms > 0 ? ms : 0
}

// The parts of a run's time, in the split's order, each with how many entries gave it time.
// Shape is the shaping time. Every other part is its stage entries over all passes; an entry of another name adds nothing.
const PARTS = ['shape', 'build', 'review', 'fix', 'verify', 'ship']

const partsOf = (run: Timed, now: number): Array<{ name: string; ms: number; n: number }> => {
  const live = isActive(run, now)
  const parts = PARTS.map(name => ({ name, ms: 0, n: 0 }))
  parts[0]!.ms = shapingMs(run)
  for (const pass of passesOf(run)) {
    for (const stage of pass.stages) {
      const part = stage.name === 'shape' ? undefined : parts.find(one => one.name === stage.name)
      // Only the pass under way has an entry that still runs.
      const ms = part ? entryMs(stage, live && pass.started === run.started, now) : 0
      if (!part || !ms) continue
      part.ms += ms
      part.n += 1
    }
  }
  return parts
}

// The time a pass's entries cover. Entries that ran side by side, as the review and the verify of a first pass do,
// count once. An entry the parts leave out adds nothing here either.
const coveredMs = (stages: Stage[], live: boolean, now: number): number => {
  const spans = stages
    .filter(stage => stage.name !== 'shape' && PARTS.includes(stage.name))
    .map(stage => ({ from: Date.parse(stage.started ?? ''), ms: entryMs(stage, live, now) }))
    .filter(one => one.ms > 0)
    .sort((a, b) => a.from - b.from)
  let total = 0
  let end = -Infinity
  for (const { from, ms } of spans) {
    const to = from + ms
    if (to > end) total += to - Math.max(from, end)
    end = Math.max(end, to)
  }
  return total
}

// A run's time: its shaping and what the stage entries of every pass cover. Without entries that ran side by side it
// is the sum of the split's parts. With them the parts add up to more, since each part keeps its own time.
const runTime = (run: Timed, now: number): number => {
  const live = isActive(run, now)
  return shapingMs(run) + passesOf(run).reduce((sum, pass) => sum + coveredMs(pass.stages, live && pass.started === run.started, now), 0)
}

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
const two = (n: number): string => String(n).padStart(2, '0')
const dayOf = (date: Date): string => `${MONTHS[date.getMonth()]} ${date.getDate()}`
const clockOf = (date: Date): string => `${two(date.getHours())}:${two(date.getMinutes())}`

// When a run ran, in the machine's local time: from the start of shaping, else of the first pass, to the latest end
// of a stage entry. Nothing without an entry that ended.
const whenRan = (run: Timed): string => {
  const passes = passesOf(run)
  const ends = passes.flatMap(pass => pass.stages.map(stage => Date.parse(stage.ended ?? ''))).filter(ms => !Number.isNaN(ms))
  // The same condition as the label: a shaping start that gives no shaping time is not a start.
  const from = shapingMs(run) > 0 ? Date.parse(run.record!.shapingStarted!) : Date.parse(passes[0]!.started)
  if (!ends.length || Number.isNaN(from)) return ''
  const start = new Date(from)
  const end = new Date(Math.max(...ends))
  return dayOf(start) === dayOf(end) && start.getFullYear() === end.getFullYear()
    ? `${dayOf(start)} · ${clockOf(start)} to ${clockOf(end)}`
    : `${dayOf(start)} ${clockOf(start)} to ${dayOf(end)} ${clockOf(end)}`
}

// A first pass whose first entry is a fix is a send-back.
const sendBackFirst = (run: Timed): boolean => passesOf(run)[0]!.stages[0]?.name === 'fix'

// A token count written short: as it is under 1,000, then 640K, 1.2M and 98M. Rounded down, so a count never reads
// as the next range.
const short = (n: number): string =>
  n < 1000 ? String(n) : n < 1e6 ? `${Math.floor(n / 1000)}K` : n < 1e7 ? `${(Math.floor(n / 1e5) / 10).toFixed(1)}M` : `${Math.floor(n / 1e6)}M`

// Who works and who waits for Max, as the status line and the band say it: one working agent as its type and minutes,
// several as a count, none as nothing.
const agentWords = (working: AgentInfo[], now: number): { works: string; waits: string } => {
  const [only] = working
  const waits = working.filter(agent => waitsForMax(agent.id, now)).length
  return {
    works: only && working.length === 1 ? `${shortType(only.type)} ${agentMins(now - only.startTime)}` : working.length > 1 ? `${working.length} agents` : '',
    waits: waits ? waitWords(waits) : '',
  }
}

// The run and the working agents, minutes only, so the text changes once a minute, or when an agent starts or stops waiting for Max. Set only on a change.
// `from` is the agent list the caller just read and that read's number, else the list is read here.
async function refreshStatus($: EngineInterface, now: number, from?: { list: AgentInfo[] | null; asked: number }): Promise<void> {
  const asked = from?.asked ?? ++listAsked
  const active = activeRun(await read($, runs), now)
  const polled = from ? from.list : await liveAgents($)
  // An unreadable list keeps the working agents last known, so a run still shows on an engine without the list.
  // Their minutes keep counting: a read that fails once is far more likely than agents that ended unseen.
  const working = polled ? polled.filter(agent => BUSY.has(agent.status)) : lastWorking
  // After the last await: an answer asked before the one the status already comes from changes nothing.
  if (asked < statusFrom) return
  statusFrom = asked
  lastWorking = working
  const asks = !!active || working.length > 0
  const show = (shown: boolean | null | undefined): void => {
    // A newer refresh already set the text while this one waited on the pane list. One that only started later does not count.
    if (asked < statusShown) return
    statusShown = asked
    const hint = asks && !(shown ?? true)
    const { works, waits } = agentWords(working, now)
    const pieces = [active ? `kitsune ${active.feature} · ${active.stage}` : 'kitsune', works, waits, hint && '/kitsune opens the pane']
    const text = active || working.length ? joined(pieces) : undefined
    if (text === lastStatus) return
    lastStatus = text
    $.ui.status(text)
  }
  // The pane list is not awaited, so one that never answers holds neither the caller nor the band. The refresh that asks
  // sets its text when the answer comes, unless a newer refresh set text first, and the answer updates the pane state
  // known. While that read is out, a later refresh asks no second one and sets its text at once from that state.
  if (!asks) show(null)
  else if (statusPaneRead !== null && tick - statusPaneRead < BEAT_READ_TICKS) show(paneUp)
  else {
    const mine = tick
    statusPaneRead = mine
    askPane($, shown => {
      if (statusPaneRead === mine) statusPaneRead = null
      show(shown)
    })
  }
}

// Stage entries as the pane reads them: a name and a status, and a start and an end only when they are text.
const cleanStages = (stages: unknown): Stage[] =>
  Array.isArray(stages)
    ? stages
        .filter(stage => typeof stage?.name === 'string' && typeof stage?.status === 'string')
        .map(({ name, status, started, ended }) => ({
          name,
          status,
          ...(typeof started === 'string' ? { started } : {}),
          ...(typeof ended === 'string' ? { ended } : {}),
        }))
    : []

// --- the record: one file per feature next to its run log, written by the session that owns the run, read by every other.

const zero = (): Usage => ({ input: 0, output: 0, cacheRead: 0, cacheWrite: 0 })
const tally = (n: unknown): number => Math.max(0, count(n))
const cleanUsage = (raw: unknown): Usage => {
  const usage = (raw && typeof raw === 'object' ? raw : {}) as Record<string, unknown>
  return { input: tally(usage.input), output: tally(usage.output), cacheRead: tally(usage.cacheRead), cacheWrite: tally(usage.cacheWrite) }
}
const plus = (a: Usage, b: Usage): Usage => ({ input: a.input + b.input, output: a.output + b.output, cacheRead: a.cacheRead + b.cacheRead, cacheWrite: a.cacheWrite + b.cacheWrite })
const fromTurn = (usage: TurnUsage | undefined): Usage =>
  usage
    ? { input: tally(usage.input_tokens), output: tally(usage.output_tokens), cacheRead: tally(usage.cache_read_input_tokens), cacheWrite: tally(usage.cache_creation_input_tokens) }
    : zero()
const total = (usage: Usage): number => usage.input + usage.output + usage.cacheRead + usage.cacheWrite

// Files in the run-logs folder are named after the feature, so only ASCII letters, digits, `.`, `_` and `-` pass, the
// first a letter or a digit, and never `..`. Any other name builds no path at all, and nothing leaves the run-logs folder.
const goodName = (feature: string): boolean => /^[A-Za-z0-9][A-Za-z0-9._-]*$/.test(feature) && !feature.includes('..')
const runFile = (feature: string, extension: 'json' | 'log'): string | null =>
  goodName(feature) ? `${commonDir || '.git'}/ranger/run-logs/${feature}.${extension}` : null

// The file tools that write a file, and the feature whose spec file a path is. Read takes a path too and
// writes nothing. The path may be absolute or relative, and in a worktree the repo root is another one, so the file is
// found by its own parts, `docs/specs/<name>/<file>`. Only the three files the feature skill writes bind: `rulings.md`
// does not, since the pipeline's own first step writes it. A name that fails the record's name check binds nothing,
// `_template` included, since it starts with `_`. A path with a `..` part anywhere binds nothing.
const WRITE_TOOLS = new Set(['Write', 'Edit', 'MultiEdit', 'NotebookEdit'])
const specFeature = (path: string): string | null => {
  const clean = path.replace(/\\/g, '/')
  if (clean.split('/').includes('..')) return null
  const name = /(?:^|\/)docs\/specs\/([^/]+)\/(?:intent|spec|plan)\.md$/.exec(clean)?.[1]
  return name && goodName(name) ? name : null
}

// The record as another session wrote it, or null for a file that does not parse, is another feature's or has the wrong shape.
const cleanRecord = (raw: unknown, feature: string): RunRecord | null => {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return null
  const record = raw as Record<string, unknown>
  if (record.feature !== feature || !Array.isArray(record.passes)) return null
  const shaped = record.shapingStarted
  return {
    ...(typeof shaped === 'string' && !Number.isNaN(Date.parse(shaped)) ? { shapingStarted: shaped } : {}),
    passes: (record.passes as Array<Record<string, unknown> | null>)
      .filter(pass => typeof pass?.started === 'string')
      .map(pass => ({ started: pass!.started as string, stages: cleanStages(pass!.stages) })),
    usage: cleanUsage(record.usage),
    agents: Array.isArray(record.agents)
      ? (record.agents as Array<Record<string, unknown> | null>)
          .filter(agent => typeof agent?.id === 'string' && typeof agent?.part === 'string')
          .map(agent => ({ id: agent!.id as string, part: agent!.part as string }))
      : [],
  }
}

// Reads in a row that found a feature's record unreadable, one per poll. Past UNREADABLE_CAP the record
// counts as none.
const unreadableRecords = new Map<string, number>()

// The record on disk, null for none, and UNREADABLE for a file that exists and cannot be read (a poll caught it half
// written), as the state file's reader does: the first changes nothing a session already knows. A record that stays
// unreadable past the cap counts as none, so a claim can write over it. Only the timer's poll counts: the other syncs
// (a turn end, a tool call, a claim, a session start) and the reads of the writer add nothing, so one half-written moment counts once.
async function readRecord($: EngineInterface, feature: string, counted = false): Promise<RunRecord | null | typeof UNREADABLE> {
  const path = runFile(feature, 'json')
  if (!path) return null
  try {
    const record = (await $.fs.exists(path)) ? cleanRecord(JSON.parse(await $.fs.read(path)), feature) : null
    unreadableRecords.delete(feature)
    return record
  } catch {
    const count = (unreadableRecords.get(feature) ?? 0) + (counted ? 1 : 0)
    unreadableRecords.set(feature, count)
    return count > UNREADABLE_CAP ? null : UNREADABLE
  }
}

// The record on disk has a pass the session's own does not: the session that runs that pass wrote it.
const hasOtherPass = (disk: RunRecord, mine: RunRecord): boolean => {
  const known = new Set(mine.passes.map(pass => pass.started))
  return disk.passes.some(pass => !known.has(pass.started))
}

// The text last written per feature, so the owner writes only after a change.
const written = new Map<string, string>()

// A change the writer has not written yet, and whether the one writer is running.
let dirty = false
let writerRunning = false

// The owner session writes the record of each run it owns, whole, when it changed. A session that owns nothing writes nothing.
// No hook waits on a write: this marks the change and starts the one writer when none runs. A change that arrives during
// a write makes the same writer write once more after it, so the newest record is the last one written. A write that
// never returns holds no hook, and stops the record writes of every session in this process until the mod reloads.
function persist($: EngineInterface): void {
  dirty = true
  if (writerRunning) return
  writerRunning = true
  void (async () => {
    try {
      while (dirty) {
        dirty = false
        try {
          await persistNow($)
        } catch {
          // best effort, as the run log: the next change or the poll writes it again
        }
      }
    } finally {
      writerRunning = false
    }
  })()
}

// The feature the state file named at the last sync, none when it names no run.
let namedFeature = ''

// On the timer's poll: the run the state file names, when this session writes it and its text differs from the one last
// written, has a write that was skipped (an unreadable file) or failed, so the poll asks for it again. A run the state
// file no longer names is left alone: its record may be one another session extended, which only a change here finds out.
async function persistStale($: EngineInterface): Promise<void> {
  for (const run of await read($, runs)) {
    const known = runFile(run.feature, 'json')
    if (run.feature !== namedFeature || !run.writes || run.repo !== commonDir || !run.record || !known) continue
    if (written.get(known) !== JSON.stringify({ feature: run.feature, ...run.record })) return persist($)
  }
}

async function persistNow($: EngineInterface): Promise<void> {
  for (const first of await read($, runs)) {
    const known = runFile(first.feature, 'json')
    if (!first.writes || first.repo !== commonDir || !first.record || !known) continue
    if (written.get(known) === JSON.stringify({ feature: first.feature, ...first.record })) continue
    // A record on disk with a pass this session does not have was written by the session that runs that pass:
    // this one's record is older and must not overwrite it.
    const disk = await readRecord($, first.feature)
    // The run as it is now, after the read: what is written is the newest record at the moment of the write.
    const run = (await read($, runs)).find(one => one.feature === first.feature)
    if (!run?.writes || run.repo !== commonDir || !run.record) continue
    const text = JSON.stringify({ feature: run.feature, ...run.record })
    if (written.get(known) === text) continue
    // A file that cannot be read may be half way through another session's write: this one's older record stays off it.
    // The poll asks again, and a file that stays unreadable counts as none after the cap.
    if (disk === UNREADABLE || (disk && hasOtherPass(disk, run.record))) continue
    written.set(known, text)
    try {
      await $.fs.write(known, text)
    } catch {
      // best effort, as the run log: the text counts as unwritten, so the next change or the poll writes it again
      written.delete(known)
    }
  }
}

// The record with the pass that started at `started` as the state file has it now.
const withPass = (record: RunRecord, started: string, stages: Stage[]): RunRecord => {
  const pass = { started, stages }
  const at = record.passes.findIndex(known => known.started === started)
  return { ...record, passes: at < 0 ? [...record.passes, pass] : record.passes.map((known, index) => (index === at ? pass : known)) }
}

// Adds an agent once, with the part it worked in.
const withAgent = (record: RunRecord, id: string | undefined, part: string): RunRecord =>
  !id || record.agents.some(agent => agent.id === id) ? record : { ...record, agents: [...record.agents, { id, part }] }

function heartbeat($: EngineInterface, on: boolean): void {
  if (on && !stopBeat) {
    // Each tick reads the agent list first, so an agent the list stops calling working leaves within a second.
    stopBeat = $.clock.every(1000, async () => {
      tick += 1
      // A tick that finds an earlier one still reading starts no second read and only redraws.
      // A read still out after ten ticks is given up on, so one lost answer cannot stop the reads for good.
      if (!beatRead || tick - beatRead >= BEAT_READ_TICKS) {
        const mine = tick
        beatRead = mine
        try {
          await syncAgents($)
        } finally {
          if (beatRead === mine) beatRead = 0
        }
      }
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
  JSON.stringify(list.map(r => [r.feature, r.started, r.stage, r.stages, r.pr, r.fixRounds, r.blockers, r.record]))

// `open` false leaves a live run's pane unopened, for the next sync that may open it.
async function sync($: EngineInterface, poll = false, open = true): Promise<void> {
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
  namedFeature = file?.feature ?? ''
  const now = await $.clock.now()
  if (!file || !file.feature) {
    // No file, no run: whatever state still calls active was interrupted.
    const settle = (list: Run[]): Run[] => finalise(list.map(run => (ACTIVE.has(run.stage) ? stopped(run, now) : run)), now)
    const before = await read($, runs)
    if (JSON.stringify(settle(before)) !== JSON.stringify(before)) {
      await update($, runs, settle)
      $.ui.invalidate('ui.render')
    }
    heartbeat($, busy)
    lastActive = ''
    await refreshStatus($, now)
    return
  }
  const feature = file.feature
  const filePr = typeof file.prNumber === 'number' ? file.prNumber : undefined
  // What the owner of the run wrote. Only a session that does not own the run takes it from the file.
  const disk = await readRecord($, feature, poll)
  const build = (list: Run[]): Run[] => {
    const old = list.find(run => run.feature === feature)
    // The same slug in another repo is another run, and not this session's.
    const owned = !!old?.owned && old.repo === commonDir
    // A new PR is a new watch. A lower number is a stale file from another checkout and changes nothing.
    const fresh = owned && filePr !== undefined && (!old?.watch || filePr > (old?.prNumber ?? 0))
    const kept = owned && !fresh ? old : undefined
    const started = file.started ?? old?.started ?? new Date(now).toISOString()
    const stages = file.stages ? cleanStages(file.stages) : (old?.stages ?? [])
    // The session that claimed the pass keeps the record and adds the pass under way to it. A pass it did not claim is
    // written by another session: this one lets go of the record and shows what is on disk, so the two never overwrite each other.
    // The record on disk holds a pass this session does not have when another session ran a send-back: the session
    // lets go of the record then, even though its own state file is unchanged.
    const writes = !!old?.writes && old.repo === commonDir && started === old.started && !(old.record && disk && disk !== UNREADABLE && hasOtherPass(disk, old.record))
    // A record on disk that cannot be read for now leaves the one the session had. So does a name that gets no file:
    // the session's own state holds the only copy, and a send-back adds to it.
    const record = writes ? old?.record && withPass(old.record, started, stages) : disk === UNREADABLE || !runFile(feature, 'json') ? old?.record : (disk ?? undefined)
    const next: Run = {
      feature,
      // The file stays at done (or stopped) after a merge. The watch knows better.
      stage: kept?.merged && !ACTIVE.has(file.stage ?? '') ? 'merged' : (file.stage ?? 'started'),
      started,
      fixRounds: file.fixRounds ?? old?.fixRounds ?? 0,
      blockers: file.blockers ?? old?.blockers ?? 0,
      pr: file.pr ?? old?.pr,
      prNumber: fresh ? filePr : owned ? old?.prNumber : (filePr ?? old?.prNumber),
      stages,
      // A send-back rewrites the file with a new `started` and new stages: the first run's agents are not this one's.
      agents: file.started && file.started !== old?.started ? [] : (old?.agents ?? []),
      owned,
      writes,
      repo: owned ? commonDir : undefined,
      worktree: fresh ? repoRoot : kept?.worktree,
      watch: fresh ? 'on' : kept?.watch,
      lastSeenAt: kept?.lastSeenAt,
      sendBacks: kept?.sendBacks ?? 0,
      merged: kept?.merged,
      retroPending: kept?.retroPending,
      ...(record ? { record } : {}),
      ...(file.ownSendBack === true ? { ownSendBack: true } : {}),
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
  if (changed) {
    await update($, runs, build)
    persist($)
  }
  const active = activeRun(await read($, runs), now)
  heartbeat($, !!active || busy)
  const activeId = active ? runId(active) : ''
  const flipped = activeId !== lastActive
  lastActive = activeId
  if (activeId) bandRun = activeId
  if (active && open) await openUnasked($, active, now)
  await refreshStatus($, now)
  if ((changed && drawn(built) !== drawn(current)) || flipped) $.ui.invalidate('ui.render')
}

// True only when the engine says the session draws on the terminal and on nothing else. A read that fails says no.
async function terminalOnly($: EngineInterface): Promise<boolean> {
  try {
    const surfaces = await $.session.surfaces()
    return surfaces.length === 1 && surfaces[0] === 'terminal'
  } catch {
    return false
  }
}

// Opens the pane without the keyboard, once per key: a run's id, so a pane Max closed stays closed for the run,
// or one busy stretch outside a run. A pane the engine leaves undrawn gets one toast.
async function openUnasked($: EngineInterface, active: Run | null, now: number): Promise<void> {
  const key = active ? runId(active) : `agents@${now}`
  const what = active ? `the pane for ${active.feature}` : 'the pane'
  // A poll that finds the key already taken writes nothing.
  if ((await read($, opened)) === key) return
  // The once-per-key check sits inside the update, so of two syncs that find the key new only the one whose update changed it goes on.
  let current = ''
  let fresh = false
  await update($, opened, last => {
    current = last
    fresh = last !== key
    return key
  })
  if (!fresh) return
  // A run that starts inside a busy stretch whose agent already opened the pane takes that open over.
  if (active && busy && stretchOpened && current.startsWith('agents@')) return
  try {
    // Unasked, the engine draws a pane only from 144 columns (110 once Max has opened it) and answers isPlaced false.
    const placed = await $.ui.open({ id: PANE, title: 'Kitsune' })
    if (!active) stretchOpened = true
    if (placed.isPlaced) return
    const toast = (): void => $.ui.toast(`Kitsune: ${what} waits undrawn (${placed.reason}). /kitsune opens it.`)
    // On a session drawn on the terminal alone the band draws a live run beside the pane that waits undrawn, so it says
    // nothing there. The surface list is not awaited: one that never answers holds no sync, and then nothing is said.
    if (!active) toast()
    else
      void terminalOnly($)
        .then(only => {
          if (!only) toast()
        })
        .catch(() => undefined)
  } catch {
    // a refused pane leaves the session as it is
  }
}

// Reads the agent list: the heartbeat runs while an agent works, and the pane redraws once when that changes.
// An agent that starts in a session that was not busy opens the pane, unless `open` is false (a session start
// or a reload finds agents that started before it). The engine's list is the only source of who works.
async function syncAgents($: EngineInterface, open = true): Promise<void> {
  const asked = ++listAsked
  const list = await liveAgents($)
  // An answer asked before the one `busy` already comes from is dropped: the newer one has done this work.
  if (asked < busyFrom) return
  busyFrom = asked
  const started = !!list?.some(agent => BUSY.has(agent.status) && !BUSY.has(seenStatus.get(agent.id) ?? '') && seenStatus.get(agent.id) !== 'idle')
  // A failed read keeps the statuses last seen, so an idle teammate that wakes after it is still no new start.
  if (list) seenStatus = new Map(list.map(agent => [agent.id, agent.status]))
  const was = busy
  // A failed read leaves busy as it was. Set before the first await after the guard, so an older read cannot overwrite a newer one.
  if (list) busy = list.some(agent => BUSY.has(agent.status))
  if (list) await recordEnds($, list, await $.clock.now(), asked)
  if (!busy) stretchOpened = false
  const now = await $.clock.now()
  const active = activeRun(await read($, runs), now)
  heartbeat($, busy || !!active)
  if (busy !== was) $.ui.invalidate('ui.render')
  if (busy && !was && open && started) await openUnasked($, active, now)
  await refreshStatus($, now, { list, asked })
}

// Whether the pane is in front of Max now: placed, and not a tab behind another pane. Null when a placed pane has no
// `isShown`, undefined when the list could not be read. The status line's hint counts both as shown, the band as not
// shown. A null is an answer and replaces what was known, an undefined is none and keeps it.
async function paneShown($: EngineInterface): Promise<boolean | null | undefined> {
  try {
    const pane = (await $.ui.panes()).find(one => one.id === PANE && one.isPlaced)
    return !pane ? false : typeof pane.isShown === 'boolean' ? pane.isShown : null
  } catch {
    return undefined
  }
}

// Asks for the pane list and does not wait for it: a list that never answers holds nothing. The read is numbered, so a
// late answer lands or is dropped in `notePane`, and the answer then goes to `then`. Its failure is nobody's rejection.
function askPane($: EngineInterface, then?: (shown: boolean | null | undefined) => void): void {
  const asked = ++paneAsked
  void paneShown($)
    .then(shown => {
      // An answer older than `/kitsune`'s own note, or a newer read, is not taken: the pane state stays, and `then` gets that state.
      const took = notePane($, shown, asked)
      then?.(took ? shown : paneUp)
    })
    .catch(() => undefined)
}

// Whether the session draws on the terminal, where the band is, as the engine's surface list says. A list that cannot
// be read counts as yes, so the band still follows the pane.
async function onTerminal($: EngineInterface): Promise<boolean> {
  try {
    return (await $.session.surfaces()).includes('terminal')
  } catch {
    return true
  }
}

// The pane's answer as last asked. A change redraws, so the band leaves or comes back. A read that threw keeps the
// last known answer, so the engine's pane list failing once does not bring the band back beside an open pane.
// Says whether the answer was taken: false when it was asked before one already applied.
function notePane($: EngineInterface, shown: boolean | null | undefined, asked: number): boolean {
  if (asked < paneFrom) return false
  paneFrom = asked
  if (shown === undefined || shown === paneUp) return true
  paneUp = shown
  $.ui.invalidate('ui.render')
  return true
}

// A session owns a run when its own Agent call spawns a kitsune: agent while the file names that run
// as running. A finished run's file left in the checkout gives nobody its PR.
// The owner keeps the feature's record: the one it already keeps, else the file another session wrote, else a new one.
// A run takes the open shapings that are for its feature only at the claim that gives its record its
// first pass, and only those that started before that pass. Every later claim takes none. A send-back (its first
// stage entry is a fix) takes none. Who started the run does not matter.
// The main turn under way started this pass, so it counts for this run, whatever it counted for before.
async function claim($: EngineInterface): Promise<void> {
  await sync($)
  const file = await readPipelineFile($)
  if (!file?.feature || !isActive({ stage: file.stage ?? '', started: file.started ?? '' }, await $.clock.now())) return
  const feature = file.feature
  const before = (await read($, runs)).find(run => run.feature === feature)
  if (!before) return
  const disk = before.writes && before.repo === commonDir ? null : await readRecord($, feature)
  const open = await read($, shapings)
  let taken: Shaping[] = []
  let unread = false
  // The record is built from the run as it is at the write, so a turn that ended during the reads above stays in it.
  await update($, runs, list =>
    list.map(run => {
      if (run.feature !== feature) return run
      const mine = run.writes && run.repo === commonDir ? run.record : undefined
      // A record on disk that cannot be read for now, with no copy of its own: the run is this session's, but it does
      // not write, so the record is not overwritten from nothing. The next claim reads it again.
      unread = !mine && disk === UNREADABLE
      if (unread) return { ...run, owned: true, repo: commonDir }
      const known = mine ?? (disk && disk !== UNREADABLE ? disk : (run.record ?? { passes: [], usage: zero(), agents: [] }))
      const first = !known.passes.length && run.stages[0]?.name !== 'fix'
      taken = first ? open.filter(one => featureOf(one) === feature && Date.parse(one.started) < Date.parse(run.started)) : []
      // Oldest first, so the record's start of shaping is the earliest of them.
      const record = taken.reduce(
        (sum, one) => one.agents.reduce((acc, id) => withAgent(acc, id, 'shape'), { ...sum, usage: plus(sum.usage, one.usage) }),
        taken.length ? { ...withPass(known, run.started, run.stages), shapingStarted: taken[0]!.started } : withPass(known, run.started, run.stages),
      )
      return { ...run, owned: true, writes: true, repo: commonDir, record }
    }),
  )
  if (unread) return
  if (taken.length) await dropShapings($, feature, taken)
  await retargetMain($, () => ({ feature }))
  persist($)
}

// The shapings a run took, by their start, and the run's feature: a turn that counted for one of them lands in that run.
// Module memory: a reload ends every agent turn's target, and the main turn's moved to the run at the claim.
const takenBy = new Map<string, string>()

// The run holds the shapings now, so they leave the open ones. A turn that ended since they were read added to them:
// that goes to the run too, or the drop would lose it. A turn that ends after the drop finds the run by `takenBy`.
async function dropShapings($: EngineInterface, feature: string, taken: Shaping[]): Promise<void> {
  const ids = new Set(taken.map(one => one.started))
  for (const id of ids) takenBy.set(id, feature)
  const late: Shaping[] = []
  await update($, shapings, list => {
    late.splice(0, late.length, ...list.filter(one => ids.has(one.started)))
    return list.filter(one => !ids.has(one.started))
  })
  let usage = zero()
  const agents: string[] = []
  for (const now of late) {
    const was = taken.find(one => one.started === now.started)!
    usage = plus(usage, {
      input: now.usage.input - was.usage.input,
      output: now.usage.output - was.usage.output,
      cacheRead: now.usage.cacheRead - was.usage.cacheRead,
      cacheWrite: now.usage.cacheWrite - was.usage.cacheWrite,
    })
    agents.push(...now.agents.filter(id => !was.agents.includes(id)))
  }
  if (!total(usage) && !agents.length) return
  const add = (record: RunRecord): RunRecord => agents.reduce((one, id) => withAgent(one, id, 'shape'), { ...record, usage: plus(record.usage, usage) })
  await update($, runs, list => list.map(run => (run.feature === feature && run.record ? { ...run, record: add(run.record) } : run)))
}

// The mod's work as state holds it. A value an older version stored has no `main` and reads as none.
const modOf = (work: Partial<ModWork> | null | undefined): ModWork => ({
  owed: work?.owed === true,
  main: work?.main && typeof work.main.key === 'string' ? work.main : null,
})

const readMod = async ($: EngineInterface): Promise<ModWork> => modOf(await read($, modWork))

// Points the main turn under way to what `to` gives for it. Nothing new writes nothing.
async function retargetMain($: EngineInterface, to: (main: MainTurn) => Target | null): Promise<void> {
  const main = (await readMod($)).main
  if (!main || JSON.stringify(to(main)) === JSON.stringify(main.target)) return
  await update($, modWork, now => {
    const work = modOf(now)
    return work.main ? { ...work, main: { ...work.main, target: to(work.main) } } : work
  })
}

const FEATURE_SKILL = 'kitsune:feature'

// The feature skill started. An open shaping that is for no feature yet keeps its start, since the skill started
// again before any spec was written is the same shaping. Once the newest one is for a feature, a new one opens.
// The main turn under way began before the shaping, so it counted for nothing. It is the turn that started the
// skill, and the skill asks its rounds inside it, so it counts for the shaping now, unless the mod submitted it.
// A new shaping takes that turn from an older one too, since the newest open shaping is the one turns count for.
// A failure leaves the prompt and the call alone.
async function startShaping($: EngineInterface, at?: number): Promise<void> {
  try {
    const started = new Date(at ?? (await $.clock.now())).toISOString()
    let opened = false
    await update($, shapings, list => {
      const newest = list.at(-1)
      opened = !newest || featureOf(newest) !== undefined
      return opened ? [...list, { started, usage: zero(), agents: [] }].slice(-MAX_SHAPINGS) : list
    })
    const newest = (await read($, shapings)).at(-1)
    if (!newest || (await readMod($)).main?.mod) return
    await retargetMain($, main => (main.target === null || (opened && 'shape' in main.target) ? { shape: newest.started } : main.target))
  } catch {
    // no shaping time for this feature
  }
}

// The main conversation wrote one of the feature skill's files for `feature`. The newest open shaping is for
// it, unless it is already for a feature. A failure leaves the call alone.
async function bindShaping($: EngineInterface, feature: string): Promise<void> {
  try {
    const newest = (await read($, shapings)).at(-1)
    if (!newest || featureOf(newest)) return
    await update($, shapings, list =>
      list.map((one, at) => (at === list.length - 1 && !featureOf(one) ? { ...one, feature } : one)),
    )
  } catch {
    // the shaping stays for no feature
  }
}

// The target of each agent turn under way, by `<agent id>/<turn id>`, set when it starts. Module memory only.
// The main turn's is in state, `mod.main`, so a reload in the middle of it keeps it.
const turns = new Map<string, Target | null>()

const turnKey = (e: { agentId?: string; turnId: string }): string => `${e.agentId ?? ''}/${e.turnId}`

// What a turn that starts now counts for, one feature: the active run this session writes, else the newest open
// shaping. Its end adds its tokens there once. While a main turn the mod submitted (a send-back, the queue's
// pipeline, a retro) is under way, no shaping: it is not Max's shaping.
async function targetNow($: EngineInterface): Promise<Target | null> {
  const active = activeRun(await read($, runs), await $.clock.now())
  if (active?.writes && active.repo === commonDir && active.record) return { feature: active.feature }
  if ((await readMod($)).main?.mod) return null
  const newest = (await read($, shapings)).at(-1)
  return newest ? { shape: newest.started } : null
}

// Adds a turn's tokens and its agent to what the turn counts for, once. A shaping a run has taken counts in that run:
// the shaping is checked inside its own update, so one dropped since it was read sends the turn to the run that took it.
// Nothing new writes nothing.
async function addTurn($: EngineInterface, target: Target, agentId: string | undefined, usage: Usage): Promise<void> {
  const fresh = total(usage) > 0
  let feature: string | undefined
  if ('shape' in target) {
    const open = (await read($, shapings)).find(one => one.started === target.shape)
    if (open) {
      if (!fresh && (!agentId || open.agents.includes(agentId))) return
      let landed = false
      await update($, shapings, list =>
        list.map(one => {
          if (one.started !== target.shape) return one
          landed = true
          return { ...one, usage: plus(one.usage, usage), agents: agentId && !one.agents.includes(agentId) ? [...one.agents, agentId] : one.agents }
        }),
      )
      if (landed) return
    }
    feature = takenBy.get(target.shape)
  } else {
    feature = target.feature
  }
  const run = (await read($, runs)).find(one => one.feature === feature && one.writes && one.repo === commonDir && one.record)
  if (!run?.record) return
  // The stage of the entry the agent was recorded under, since two entries can run at once. An agent without one,
  // and the main session, count for the first running stage.
  const own = agentId ? run.agents.find(agent => agent.agentId === agentId) : undefined
  const part =
    'shape' in target ? 'shape' : (own && run.stages[own.entry]?.name) || (run.stages.find(stage => stage.status === 'running')?.name ?? run.stage)
  const next = (record: RunRecord): RunRecord => withAgent({ ...record, usage: plus(record.usage, usage) }, agentId, part)
  if (JSON.stringify(next(run.record)) === JSON.stringify(run.record)) return
  await update($, runs, list => list.map(one => (one.feature === run.feature && one.writes && one.record ? { ...one, record: next(one.record) } : one)))
  persist($)
  $.ui.invalidate('ui.render')
}

// The stage entries an agent type works in. A first pass and a fix check run a review entry and a verify entry at the
// same time, so the first running entry is not always the agent's own.
// A Map, since the type is text a model wrote: a type named as a property every object has finds nothing here.
const STAGES_OF = new Map([
  ['builder', ['build', 'fix']],
  ['reviewer', ['review']],
  ['verifier', ['verify']],
  ['shipper', ['ship']],
])

// The running entry an agent of this type belongs to: the one of its kind, else the first running one.
const entryOf = (stages: Stage[], type: string): number => {
  const names = STAGES_OF.get(type.slice(type.lastIndexOf(':') + 1)) ?? []
  const own = stages.findIndex(stage => stage.status === 'running' && names.includes(stage.name))
  return own >= 0 ? own : stages.findIndex(stage => stage.status === 'running')
}

// The active run records the agent under the running entry of its kind when the call starts,
// but only when this session owns the run. Nothing to add writes nothing.
async function addAgent($: EngineInterface, agent: Pick<AgentRun, 'type' | 'model' | 'description' | 'startedAt' | 'callId'>): Promise<void> {
  if (!activeRun(await read($, runs), agent.startedAt)?.owned) return
  await update($, runs, list => {
    const active = activeRun(list, agent.startedAt)
    if (!active?.owned) return list
    const entry = entryOf(active.stages, agent.type)
    const added: AgentRun = { ...agent, entry, lastTool: '', status: 'running' }
    return list.map(run => (run.feature === active.feature ? { ...run, agents: [...run.agents, added] } : run))
  })
}

// Changes every running agent `match` picks, in whichever run holds it, and returns the ids of those it had.
// Nothing matched writes nothing: the engine redraws a pane on every write to a value it read.
async function patchAgents(
  $: EngineInterface,
  match: (agent: AgentRun) => boolean,
  fields: Partial<AgentRun> | ((agent: AgentRun) => Partial<AgentRun>),
): Promise<string[]> {
  const hit = (agent: AgentRun) => agent.status === 'running' && match(agent)
  const hits = (await read($, runs)).flatMap(run => run.agents.filter(hit))
  if (!hits.length) return []
  const change = (agent: AgentRun) => ({ ...agent, ...(typeof fields === 'function' ? fields(agent) : fields) })
  await update($, runs, list => list.map(run => ({ ...run, agents: run.agents.map(agent => (hit(agent) ? change(agent) : agent)) })))
  return hits.flatMap(agent => (agent.agentId ? [agent.agentId] : []))
}

// The last tool an agent of the run history called, when the module heard one.
const lastToolOf = (agent: AgentRun): Partial<AgentRun> => {
  const tool = agent.agentId ? lastCalls.get(agent.agentId)?.tool : undefined
  return tool ? { lastTool: tool } : {}
}

const toastOnce = ($: EngineInterface, feature: string, text: string): void => {
  if (toasted.get(feature) === text) return
  toasted.set(feature, text)
  $.ui.toast(text)
}

type Comment = { login: string; body: string; at: string }

// A comment counts only under `me`, the login gh is signed in as, compared exactly. The caller never passes an empty one.
const newestNewComment = (comments: Comment[], me: string, since: string): string | null => {
  const sinceMs = Date.parse(since)
  let newest: string | null = null
  for (const { login, body, at } of comments) {
    const atMs = Date.parse(at)
    if (login !== me || !body.trim() || body.includes(MARKER)) continue
    if (!(atMs > sinceMs)) continue
    if (newest === null || atMs > Date.parse(newest)) newest = at
  }
  return newest
}

// The login gh is signed in as on `host`, or null when gh does not name one: a failed call, no JSON, no login text.
// A failed call can print an error's JSON on stdout, so the exit code is read first.
async function ghLogin($: EngineInterface, host: string): Promise<string | null> {
  const user = await $.process.run(['gh', 'api', '--hostname', host, 'user'])
  if (user.exitCode !== 0) return null
  try {
    const login = (JSON.parse(user.stdout) as { login?: unknown }).login
    return typeof login === 'string' && login ? login : null
  } catch {
    return null
  }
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
    // Only at the tip that was checked above: a commit made on the branch since then makes git refuse, and it stays.
    // update-ref does not refuse a branch some worktree still has checked out, as branch -D did, so look first.
    const listed = await git('worktree', 'list', '--porcelain')
    if (listed.exitCode !== 0) return failed($, feature, 'git worktree list', listed.stderr)
    if (listed.stdout.split('\n').includes(`branch refs/heads/${branch}`)) {
      return failed($, feature, 'deleting the branch', `${branch} is still checked out in a worktree`)
    }
    const deleted = await git('update-ref', '-d', `refs/heads/${branch}`, tip.stdout.trim())
    if (deleted.exitCode !== 0) return failed($, feature, 'git update-ref -d', deleted.stderr)
    // What branch -D cleared as well: the branch's upstream settings. None there is no failure.
    await git('config', '--remove-section', `branch.${branch}`)
  }
  // No repo of Max's deletes head branches on merge, so origin keeps the branch: it goes once its tip is in the PR.
  const remote = await git('rev-parse', '--verify', '--quiet', `refs/remotes/origin/${branch}`)
  if (remote.exitCode === 0 && !head) {
    notes += ` origin/${branch} stays: the PR's head is unknown, so it cannot be checked.`
  } else if (remote.exitCode === 0) {
    const carried = await git('merge-base', '--is-ancestor', remote.stdout.trim(), head)
    if (carried.exitCode === 0) {
      // With a lease on the tip that was just checked: origin refuses when somebody pushed to the branch since the fetch.
      const lease = `--force-with-lease=refs/heads/${branch}:${remote.stdout.trim()}`
      const pushed = await git('push', lease, 'origin', `:refs/heads/${branch}`)
      notes += pushed.exitCode === 0 ? ` origin/${branch} is deleted too.` : ` origin/${branch} was not deleted: it moved since the check or the push failed, so look at it by hand.`
    } else {
      notes += ` origin/${branch} has commits the merged PR does not, so it stays.`
    }
  }
  // What docker holds under the branch's name goes with it (rules/git.md). No docker is not a failure: the script exits 0.
  const project = primary.split('/').pop() ?? ''
  const containers = await $.process.run(['bash', `${$.plugin.root}/scripts/cleanup-containers.sh`, project, branch])
  const removed = containers.stdout.trim()
  const unowned = containers.stderr.split('\n').find(line => line.includes('left alone'))
  if (containers.exitCode !== 0) notes += ` Some containers of ${branch} could not be removed: ${containers.stderr.trim().slice(0, 120)}`
  else if (unowned) notes += ` ${unowned.replace(/^cleanup-containers: /, '').slice(0, 200)}`
  if (containers.exitCode === 0 && removed) notes += ` ${removed.split('\n').length} containers, networks or volumes of ${branch} removed.`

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

  const repo = await $.process.run(['gh', 'repo', 'view', '--json', 'owner,name,url'])
  if (repo.exitCode !== 0) return null
  const { owner, name, url } = JSON.parse(repo.stdout) as { owner: { login: string }; name: string; url?: string }
  // Whose comments count: the account gh is signed in as, never the repo's owner, who is an organisation in a
  // repo Max does not own. gh api asks its default host unless told, so the host of the PR is named in each call.
  // No login means nobody's comment counts.
  const host = /^https:\/\/([^/]+)\//.exec(url ?? '')?.[1]
  const me = host ? await ghLogin($, host) : null
  const noLogin = `Kitsune: the gh login could not be read, so no comment on ${feature} starts a send-back.`
  if (!host || !me) {
    toastOnce($, feature, noLogin)
    return null
  }
  // A good read forgets that toast, so the next failure says so again. Any other toast stays remembered.
  if (toasted.get(feature) === noLogin) toasted.delete(feature)
  // Newest first, so one page always holds what is new. A failed read retries: moving
  // lastSeenAt past inline comments nobody read would lose them.
  const inline = await $.process.run([
    'gh', 'api', '--hostname', host, `repos/${owner.login}/${name}/pulls/${n}/comments?per_page=100&sort=created&direction=desc`,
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
  const newest = newestNewComment(comments, me, brief && Date.parse(brief) > Date.parse(seen) ? brief : seen)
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
// The main turn that starts next is the mod's own: set before the submit, since the turn can start before it returns.
async function entered($: EngineInterface, text: string): Promise<boolean> {
  try {
    await update($, modWork, now => ({ ...modOf(now), owed: true }))
    if (!('drop' in (await $.prompt.submit({ text })))) return true
  } catch {
    // refused as below, and so is a state write that failed: nothing was submitted, the work is still owed
  }
  try {
    await update($, modWork, now => ({ ...modOf(now), owed: false }))
  } catch {
    // the same write failing again: the flag stays, and the next main turn counts as the mod's once
  }
  return false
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
    const path = runFile(feature, 'log')
    if (!path) throw new Error('no log for this name')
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

// One step of the runbook and the time of its entries.
type Step = { name: string; status: Stage['status']; ms: number }

const FEATURE_STEPS = ['shape', 'build', 'review', 'verify', 'ship']
const SEND_BACK_STEPS = ['fix', 'review', 'verify', 'ship']

// The step an entry fills: the first entry the first step that takes entries (shape takes none),
// a later one the step of its name, a fix the review step, since the fix rounds are the review loop.
const stepOf = (steps: string[], name: string, index: number): string | null => {
  if (index === 0) return steps[0] === 'shape' ? steps[1]! : steps[0]!
  if (name === 'fix') return 'review'
  return name !== 'shape' && steps.includes(name) ? name : null
}

const stepsOf = (run: Pick<Run, 'stages'>): string[] => (run.stages[0]?.name === 'fix' ? SEND_BACK_STEPS : FEATURE_STEPS)

// The step each agent of a run with a known id runs in, by agent id.
const agentSteps = (run: Run): Map<string, string> => {
  const steps = stepsOf(run)
  const named = new Map<string, string>()
  for (const agent of run.agents) {
    const stage = run.stages[agent.entry]
    const step = agent.agentId && stage ? stepOf(steps, stage.name, agent.entry) : null
    if (agent.agentId && step) named.set(agent.agentId, step)
  }
  return named
}

// The fixed steps of a run, filled from the entries of its state file. Pure: the pane draws what this returns.
function runbook(run: Timed, now: number): Step[] {
  const steps = stepsOf(run)
  const filled = run.stages.map((stage, index) => stepOf(steps, stage.name, index))
  const live = isActive(run, now)
  let behind = false
  return steps.map(name => {
    if (name === 'shape') return { name, status: 'done', ms: shapingMs(run) }
    // An entry still to come fills nothing yet.
    const entries = run.stages.filter((stage, index) => filled[index] === name && stage.status !== 'todo')
    const status: Stage['status'] = entries.some(stage => stage.status === 'running') ? 'running' : !entries.length || behind ? 'todo' : 'done'
    behind ||= status === 'running'
    return { name, status, ms: entries.reduce((sum, stage) => sum + entryMs(stage, live, now), 0) }
  })
}

// What a run is, for its badge and for what its card shows.
type RunKind = 'running' | 'done' | 'merged' | 'stopped'

const kindOf = (run: Run, now: number): RunKind =>
  isActive(run, now) ? 'running' : run.stage === 'merged' || run.merged ? 'merged' : run.stage === 'done' ? 'done' : 'stopped'

const KIND_TONE: Record<RunKind, ThemeKey> = { running: 'success', done: 'success', merged: 'merged', stopped: 'warning' }

// The PR's number, from the file's prNumber or the number at the end of its URL.
const prOf = (run: Run): string => {
  const n = run.prNumber ?? Number(/\/pull\/(\d+)/.exec(run.pr ?? '')?.[1])
  return Number.isFinite(n) && n > 0 ? `PR ${n}` : ''
}

// --- drawing helpers. One row of text is a list of parts, each with its own style, cut together at a width.

type Part = { text: string; color?: ThemeKey; bg?: ThemeKey; bold?: boolean; dim?: boolean }
type Row = Array<Part | string | false | null | undefined>

const parts = (row: Row): Part[] => row.filter(Boolean).map(part => (typeof part === 'string' ? { text: part } : (part as Part)))

// Cut at `columns` characters, the last one an ellipsis, so a row never wraps and never runs past its box.
function fit(row: Row, columns: number): Part[] {
  const all = parts(row)
  if (all.reduce((n, part) => n + [...part.text].length, 0) <= columns) return all
  let left = Math.max(0, columns - 1)
  const out: Part[] = []
  for (const part of all) {
    const chars = [...part.text]
    if (chars.length <= left) {
      out.push(part)
      left -= chars.length
      continue
    }
    out.push({ ...part, text: `${chars.slice(0, left).join('')}…` })
    break
  }
  return out
}

const joined = (items: Array<string | false | null | undefined>, by = ' · '): string => items.filter(Boolean).join(by)

const plural = (n: number, word: string): string => `${n} ${word}${n === 1 ? '' : 's'}`

// "1 waits for you", "3 wait for you".
const waitWords = (n: number): string => `${n} ${n === 1 ? 'waits' : 'wait'} for you`

const STEP_TONE: Record<string, ThemeKey> = { shape: 'permission', fix: 'warning', build: 'claude', review: 'suggestion', verify: 'success', ship: 'merged' }

// How the stage bar draws: the running step's spinner (none without one), how a time is written, and whether the
// review step has its `fix n/3` row.
type StageOpts = { spin: string | null; time: (ms: number) => string; fixRow: boolean }

// The drawing helpers the pane and the band share, for one surface's elements and one moment.
function drawing({ Box, Text }: Pick<Elements[RenderSurface], 'Box' | 'Text'>, now: number) {
  // One part as drawn: plain text, or a Text of its own for a colour, emphasis or dim.
  const styled = (part: Part, index: number) => {
    if (!part.color && !part.bg && !part.bold && !part.dim) return part.text
    const style: Record<string, unknown> = {}
    if (part.color) style.color = part.color
    if (part.bg) style.backgroundColor = part.bg
    if (part.bold) style.weight = 'bold'
    if (part.dim) style.dimColor = true
    return h(Text, { key: String(index), ...style }, part.text)
  }
  // One row of text, cut at `width`. A dim row is dim as a whole, and no caller gives one emphasis.
  const line = (key: string, row: Row, width: number, dim = false) =>
    h(Text, { key, wrap: 'truncate-end', ...(dim ? { dimColor: true } : {}) }, ...fit(row, width).map(styled))
  // Whole percent: the engine takes no fraction. A share that cannot be read is empty.
  const pct = (share: number, to: (n: number) => number = Math.floor): string => `${to(Math.min(1, Math.max(0, share || 0)) * 100)}%`
  // A bar: a box with a background inside a box, the inner one as wide as the share.
  const bar = (key: string, share: number, tone: ThemeKey, to?: (n: number) => number) => (
    <Box key={key} flexDirection="row" height={1} backgroundColor="inactive">
      <Box height={1} width={pct(share, to)} backgroundColor={tone} />
    </Box>
  )
  // The stage bar: one segment per step of the runbook, a bar under each name.
  const stageBar = (run: Run, live: boolean, columns: number, { spin, time, fixRow }: StageOpts) => {
    const book = runbook(run, now)
    const width = Math.max(1, Math.floor((columns - (book.length - 1)) / book.length))
    return (
      <Box key="stages" flexDirection="row" gap={1}>
        {book.map(step => {
          const running = step.status === 'running'
          const ms = step.ms ? ` ${time(step.ms)}` : ''
          // A running step of a run that ended was interrupted: it stops, and only a live run moves.
          const label: Row =
            step.status === 'todo'
              ? [step.name]
              : running && live
                ? [spin !== null && { text: spin, color: 'claude' }, spin !== null && ' ', { text: step.name, bold: true }, ms]
                : running
                  ? [{ text: '■', color: 'warning' }, ' ', step.name]
                  : [step.name, ' ', { text: '✔', color: 'success' }, ms]
          const tone: ThemeKey = step.status === 'done' ? 'success' : live ? 'claude' : 'warning'
          return (
            <Box key={step.name} flexDirection="column" width={width}>
              {line('label', label, width, step.status === 'todo')}
              {bar('bar', step.status === 'todo' ? 0 : 1, tone)}
              {fixRow && step.name === 'review' && run.fixRounds > 0 && line('fix', [`fix ${run.fixRounds}/${FIX_LIMIT}`], width)}
            </Box>
          )
        })}
      </Box>
    )
  }
  // The parts of a run that took time, and the run's time.
  const timedOf = (run: Run) => {
    const parts = partsOf(run, now)
    return { timed: parts.filter(part => part.ms > 0), time: parts.reduce((sum, part) => sum + part.ms, 0) }
  }
  // Where the time went: one segment per part that took time, as wide as its share. Nothing for a run that did not
  // finish or took no time.
  const splitBar = (run: Run, kind: RunKind) => {
    const { timed, time } = timedOf(run)
    if ((kind !== 'done' && kind !== 'merged') || !(time > 0)) return null
    return (
      <Box key="split" flexDirection="row" height={1} backgroundColor="inactive">
        {timed.map(part => <Box key={part.name} height={1} width={pct(part.ms / time)} backgroundColor={STEP_TONE[part.name] ?? 'subtle'} />)}
      </Box>
    )
  }
  // The split's legend: one entry per part that took time, its name in the part's colour, then its time.
  const legend = (run: Run, time: (ms: number) => string): Array<{ name: string; row: Row }> =>
    timedOf(run).timed.map(part => ({
      name: part.name,
      row: [{ text: part.name, color: STEP_TONE[part.name] }, ` ${time(part.ms)}${part.n > 1 ? ` in ${part.n} ${part.name === 'fix' ? 'rounds' : 'passes'}` : ''}`],
    }))
  return { styled, line, bar, stageBar, splitBar, legend }
}

// --- the Agents section: the engine's agent list, read at every draw and never stored.

const LIVE = new Set(['pending', 'running', 'waiting', 'idle'])
const BUSY = new Set(['pending', 'running', 'waiting'])
const MAX_AGENT_ROWS = 12
const MAX_FINISHED_ROWS = 8
// A card narrower than this takes no child card inside it.
const MIN_CARD = 12
// From this share of its context an agent's bar turns to the warning colour.
const CONTEXT_WARN = 0.8

type AgentLine = { agent: AgentInfo; depth: number }

const byStart = (a: AgentInfo, b: AgentInfo): number => a.startTime - b.startTime || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0)

// The live agents as a tree: each under its listed parent, siblings oldest first.
// No recursion: a parent that is unknown, ended or the agent itself puts it at the top,
// and agents caught in a parent loop are drawn at the top once nothing else reaches them.
function agentTree(list: AgentInfo[]): AgentLine[] {
  // Sorted once, so roots and every child list come out oldest first.
  const live = list.filter(agent => LIVE.has(agent.status)).sort(byStart)
  const ids = new Set(live.map(agent => agent.id))
  const children = new Map<string, AgentInfo[]>()
  const roots: AgentInfo[] = []
  for (const agent of live) {
    const parent = agent.parentId
    if (parent && parent !== agent.id && ids.has(parent)) children.set(parent, [...(children.get(parent) ?? []), agent])
    else roots.push(agent)
  }
  const lines: AgentLine[] = []
  const seen = new Set<string>()
  const walk = (root: AgentInfo): void => {
    const stack: AgentLine[] = [{ agent: root, depth: 0 }]
    while (stack.length) {
      const line = stack.pop()!
      if (seen.has(line.agent.id)) continue
      seen.add(line.agent.id)
      lines.push(line)
      for (const kid of [...(children.get(line.agent.id) ?? [])].reverse()) stack.push({ agent: kid, depth: line.depth + 1 })
    }
  }
  for (const root of roots) walk(root)
  for (const agent of live) if (!seen.has(agent.id)) walk(agent)
  return lines
}

// Null when the engine has no agent list or the call fails: the pane then draws `Agents · list unavailable`, no hint and no cards.
async function liveAgents($: EngineInterface): Promise<AgentInfo[] | null> {
  try {
    const list = await $.agent.list()
    return Array.isArray(list) ? list : null
  } catch {
    return null
  }
}

// Model text drawn in one row. What may pass is named: letters, marks, numbers, punctuation, symbols and space
// separators. Every other character becomes a space: controls, format characters (bidi controls, zero-width
// characters, the soft hyphen), line and paragraph separators, private-use, unassigned and lone surrogates.
const flat = (text: string): string => text.replace(/[^\p{L}\p{M}\p{N}\p{P}\p{S}\p{Zs}]/gu, ' ')

// The target of a tool call: the command, the file path or the search pattern, else nothing.
const target = (tool: string, input: unknown): string => {
  const args = (input && typeof input === 'object' ? input : {}) as Record<string, unknown>
  if (tool === 'Bash' && typeof args.command === 'string') return args.command
  if (typeof args.file_path === 'string') return args.file_path
  if (typeof args.notebook_path === 'string') return args.notebook_path
  if (typeof args.pattern === 'string') return args.pattern
  return ''
}

// Whether a call of the agent has waited for Max's answer for two seconds or more.
const waitsForMax = (id: string, now: number): boolean => [...asking.values()].some(ask => ask.agentId === id && now - ask.since >= ASK_MS)

// The call a permission request is about: one of the agent's calls under way with that tool and not yet asked,
// the one with the same target first, never one that already started. The request names no call id.
const askedCall = (agentId: string, tool: string, what: string): string | undefined => {
  const open = [...inFlight].filter(([id, call]) => call.agentId === agentId && call.tool === tool && !asking.has(id) && !runningCalls.has(id))
  return (open.find(([, call]) => call.what === what) ?? open[0])?.[0]
}

const RESULT: Record<string, EndedAgent['result']> = { completed: 'completed', failed: 'failed', killed: 'killed' }
const turnResult = (reason: string): EndedAgent['result'] => (reason === 'answer' ? 'completed' : reason === 'aborted' ? 'killed' : 'failed')

// The ids recorded as ended while the module ran, so one the 30-row cap dropped is not added again.
const recorded = new Set<string>()
// The agent-list read the finished list last took.
let endsFrom = 0

// A call that ran, was refused or ended waits for nothing more.
const callOver = (id: string): void => {
  inFlight.delete(id)
  runningCalls.delete(id)
  asking.delete(id)
}

// An agent that ended has no latest call, no call under way and nothing put to Max.
const forget = (id: string): void => {
  lastCalls.delete(id)
  for (const [call, open] of inFlight) if (open.agentId === id) inFlight.delete(call)
  for (const [call, ask] of asking) if (ask.agentId === id) asking.delete(call)
}

// Records the agents the list calls ended and those that left it since the last read, takes an agent that works
// again off the list, and fills a result a later source gave. Nothing new writes nothing.
async function recordEnds($: EngineInterface, list: AgentInfo[], now: number, asked: number): Promise<void> {
  // A read asked before the one already recorded is older news: it changes nothing.
  if (asked < endsFrom) return
  endsFrom = asked
  const listed = new Map(list.map(agent => [agent.id, agent]))
  const gone = [...lastListed.values()].filter(agent => LIVE.has(agent.status) && !listed.has(agent.id))
  const seenLive = new Set([...lastListed.values()].filter(agent => LIVE.has(agent.status)).map(agent => agent.id))
  const live = new Set(list.filter(agent => LIVE.has(agent.status)).map(agent => agent.id))
  const before = await read($, finished)
  if (asked !== endsFrom) return
  // With the cap full, an agent that started before the oldest kept row and was never seen live by this module is one
  // the cap dropped earlier (a reload forgot `recorded`), not a new end.
  const oldest = before.length >= MAX_FINISHED ? Math.min(...before.map(row => row.startedAt)) : -Infinity
  const ended = [...list.filter(agent => !LIVE.has(agent.status) && !recorded.has(agent.id) && (seenLive.has(agent.id) || agent.startTime >= oldest)), ...gone]
  if (!ended.length && !before.some(row => live.has(row.id) || !row.result)) {
    lastListed = listed
    // A row the cap dropped can work again too: its next end is recorded anew.
    for (const id of live) recorded.delete(id)
    return
  }
  const steps = new Map((await read($, runs)).flatMap(run => [...agentSteps(run)]))
  const resultOf = (id: string, status = ''): EndedAgent['result'] => RESULT[status] ?? turnEnds.get(id) ?? callEnds.get(id)
  const build = (rows: EndedAgent[]): EndedAgent[] => {
    const next = rows.filter(row => !live.has(row.id)).map(row => {
      const result = row.result ?? resultOf(row.id)
      return result ? { ...row, result } : row
    })
    const known = new Set(next.map(row => row.id))
    for (const agent of ended) {
      if (known.has(agent.id)) continue
      known.add(agent.id)
      const step = steps.get(agent.id)
      const result = resultOf(agent.id, agent.status)
      next.push({
        id: agent.id,
        type: agent.type,
        ...(agent.model ? { model: agent.model } : {}),
        ...(step ? { step } : {}),
        startedAt: agent.startTime,
        // First seen already ended: when it ended is unknown, so the row shows no time rather than the time the mod was away.
        endedAt: seenLive.has(agent.id) ? now : agent.startTime,
        ...(result ? { result } : {}),
        tokens: agent.tokenCount,
      })
    }
    return next.slice(-MAX_FINISHED)
  }
  // A newer read that ran while this one waited has done this work, from the list this one found: what left the list
  // in between is that read's to find, so the list this read saw is taken only when it goes on.
  if (asked !== endsFrom) return
  lastListed = listed
  // Only a read no newer one superseded says an agent works again, so an older read never undoes a newer one's record.
  for (const id of live) recorded.delete(id)
  for (const agent of ended) {
    recorded.add(agent.id)
    forget(agent.id)
  }
  const built = build(before)
  if (JSON.stringify(built) === JSON.stringify(before)) return
  await update($, finished, build)
  for (const row of built) {
    if (!row.result) continue
    turnEnds.delete(row.id)
    callEnds.delete(row.id)
  }
  $.ui.invalidate('ui.render')
}

// The line breaks a summary is split on: newlines and the Unicode line and paragraph separators.
const LINES = /\r?\n|[\u2028\u2029]/

const firstLine = (text: string): string => flat(text.split(LINES).map(line => line.trim()).find(Boolean) ?? '').trim()

const alias = (model: string): string => /(opus|sonnet|haiku|fable)/i.exec(model)?.[1]?.toLowerCase() ?? model

// An agent's elapsed time reads 0s at the start, where a run's time of zero reads nothing.
const elapsed = (ms: number): string => span(ms) || '0s'

const thousands = (n: number): string => (n >= 1000 ? `${Math.round(n / 1000)}k` : String(n))

const MARKS: Record<string, string> = { pending: '·', waiting: '…', idle: '○' }

// Cut at the pane's edge by characters, so a row never wraps. The Text's own cut covers wide characters.
const cut = (text: string, columns: number): string => {
  const chars = [...text]
  return chars.length <= columns ? text : `${chars.slice(0, Math.max(0, columns - 1)).join('')}…`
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
    lastActive = ''
    unreadable = 0
    namedFeature = ''
    icon = await readIcon($)
    await findGitDir($)
    await findBrain($)
    brainText = null
    brain = null
    await $.command.register({ name: 'kitsune', description: 'Open the Kitsune pane: live agents, pipelines, queue, run log' })
    paneUp = null
    // A pane read asked before this start answers for the old session: its number is now too low to count.
    paneFrom = ++paneAsked
    bandRun = ''
    stopPolling?.()
    stopBeat?.()
    stopBeat = null
    beatRead = 0
    busy = false
    lastWorking = []
    stretchOpened = false
    lastStatus = null
    // A refresh asked in the old session answers for it: its number is too low to set text, and its pane read no longer counts as out.
    statusShown = ++listAsked
    statusPaneRead = null
    // The memory of the old session's agents is not the new session's.
    // The mod's own turn and the main turn under way are in state and stay: a reload in the middle of one must not forget it.
    for (const memory of [lastCalls, inFlight, runningCalls, asking, turnEnds, callEnds, recorded, spawnedBy, turns, takenBy, unreadableRecords]) memory.clear()
    lastListed = new Map()
    const stopSync = $.clock.every(POLL_MS, async () => {
      // First, and not awaited: a throw below must not stop the band from following the pane, and a surface or pane
      // list that never answers must not hold the sync. Also while nothing is live and a run's totals show, but not in a
      // session that never saw a run, and only on the terminal, the one surface with a band. The engine raises
      // `ui.close` when a pane closes. None was found for a pane that goes behind another pane or becomes shown without
      // `/kitsune`, so only those follow this poll.
      if (bandRun) void onTerminal($).then(yes => yes && askPane($)).catch(() => undefined)
      await sync($, true)
      await persistStale($)
      await syncAgents($)
      await syncBrain($)
    }).cancel
    const stopWatch = $.clock.every(WATCH_MS, () => watchTick($)).cancel
    stopPolling = () => {
      stopSync()
      stopWatch()
    }
    await sync($)
    await syncAgents($, false)
    await syncBrain($)
    return next(e)
  })

  on('command.run', { command: 'kitsune' }, async $ => {
    const placed = await $.ui.open({ id: PANE, title: 'Kitsune' })
    // The band leaves at once, not at the next poll.
    if (placed?.isPlaced) notePane($, true, ++paneAsked)
    return { text: 'Kitsune pane opened.' }
  })

  // The pane closes, by Max or by a plugin: the band is back at once. The mod only notes it and never keeps the pane
  // open: it returns what `next` answers. The close's result is void, so a `{ deny }` is the one refusal this reads. A
  // hook beneath that keeps the pane open by answering without `next` is not seen, and the poll corrects the band within
  // five seconds. A read of the pane asked before the close takes an older number and is dropped.
  on('ui.close', async ($, e, next) => {
    const answer = await next(e)
    if (e.id === PANE && !(answer && typeof answer === 'object' && 'deny' in answer)) notePane($, false, ++paneAsked)
    return answer
  }).catch((_$, e, next) => (next.called ? undefined : next(e)))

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

  // The feature skill typed as a slash command starts a shaping, once the prompt entered: one a hook beneath dropped
  // starts none. The mod only notes it and passes on what the hooks beneath answered, unchanged.
  // The prompt's turn starts inside `next`, before the shaping, so `startShaping` points it to the shaping.
  // A prompt that entered clears the band's totals when Max wrote it (the origins in `CLEARS`) and no run is live. A
  // mod's prompt leaves them, and so does one that runs a command of the mod (`OWN_COMMANDS`). A prompt typed during a
  // run's turn fires here too, so one queued while the run is live clears nothing. The state is brought up to date
  // first, as the poll does: a run another session drives is otherwise known only as of the last poll, and a prompt
  // within five seconds of its end would clear nothing.
  on('prompt.submit', async ($, e, next) => {
    // The run whose totals showed when the prompt arrived: the only one this prompt may clear.
    const shown = bandRun
    const answer = await next(e)
    if ('drop' in answer) return answer
    if (e.command?.name === FEATURE_SKILL || /^\/kitsune:feature(\s|$)/.test(e.text)) await startShaping($)
    // Not awaited, as the `tool.run` hook's refresh: the sync waits on the agent list with no limit, and
    // a lost read must not hold the prompt. Not a poll, so the prompt adds nothing to the count of unreadable record
    // reads (the state file's own count still grows with every sync). The clearing waits on reads, so it clears only
    // while `bandRun` is still the run that showed when the prompt arrived: a sync that took a new live run in between wins.
    // Its sync opens no pane: the engine counts an open from a prompt's hook as asked for and places the pane at any
    // width. A run found live here gets its pane from the next poll, within five seconds.
    if (shown && CLEARS.has(e.origin?.kind) && !OWN_COMMANDS.has(e.command?.name ?? '')) {
      void (async () => {
        await sync($, false, false)
        if (!activeRun(await read($, runs), await $.clock.now()) && bandRun === shown) {
          bandRun = ''
          $.ui.invalidate('ui.render')
        }
      })().catch(() => undefined) // the totals stay until the next prompt
    }
    return answer
  })

  on('turn.start', async ($, e, next) => {
    let mod = false
    if (e.agentId === undefined) {
      idle = false
      // The main turn the mod owed is the mod's own. Any other main turn ends what the last one marked. The mod's own
      // bookkeeping never stops a turn, as for an agent's below.
      try {
        const work = await readMod($)
        mod = work.owed
        if (work.owed || work.main) await update($, modWork, () => ({ owed: false, main: mod ? { key: turnKey(e), mod, target: null } : null }))
      } catch {
        // the turn starts anyway
      }
    } else {
      // It works again: an earlier turn's end says nothing of how this one ends.
      turnEnds.delete(e.agentId)
      // The mod's own bookkeeping never stops a turn: a failed read is redone at the next poll.
      try {
        await syncAgents($)
      } catch {
        // the turn starts anyway
      }
    }
    const started = await next(e)
    // A turn counts for what was on when it started: the run this session owns, or the shaping.
    // The turn has started by now: it does not wait for this bookkeeping. A throw here is the engine's to skip, and it
    // delivers what `next` answered, so the turn starts anyway and its end counts for what is on then.
    const target = await targetNow($)
    if (e.agentId === undefined) {
      const main = { key: turnKey(e), mod, target }
      await update($, modWork, now => ({ ...modOf(now), main }))
    } else {
      turns.set(turnKey(e), target)
      if (target) await addTurn($, target, e.agentId, zero())
    }
    return started
  })

  on('turn.complete', async ($, e, next) => {
    const done = await next(e)
    if (e.agentId === undefined) idle = true
    else {
      // The run history takes the agent's last tool once, here. A subagent nothing tracks ends without a write.
      const endedAt = await $.clock.now()
      const status = e.reason === 'answer' ? 'done' : 'failed'
      await patchAgents($, agent => agent.agentId === e.agentId, agent => ({ endedAt, status, ...lastToolOf(agent) }))
      turnEnds.set(e.agentId, turnResult(e.reason))
    }
    // What was on at the turn's start, so the turn that ends the run counts in full. A turn whose start
    // this module did not hear counts for what is on now. With nothing on the tokens are nobody's.
    // The main turn's target is in state, so a reload during the turn keeps it.
    // A failing state read here loses this turn's count at most and no longer skips sync. Sync itself is unguarded,
    // so a throw there still skips the queue's next start.
    const key = turnKey(e)
    try {
      const main = e.agentId === undefined ? (await readMod($)).main : null
      const target = main?.key === key ? main.target : turns.has(key) ? turns.get(key)! : await targetNow($)
      turns.delete(key)
      if (main?.key === key) {
        await update($, modWork, now => {
          const work = modOf(now)
          return work.main?.key === key ? { ...work, main: null } : work
        })
      }
      if (target) await addTurn($, target, e.agentId, fromTurn(e.usage))
    } catch {
      turns.delete(key)
    }
    const now = await $.clock.now()
    await sync($)
    if (e.agentId !== undefined) await syncAgents($)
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
    if (e.agentId !== undefined) {
      const what = target(e.tool, e)
      lastCalls.set(e.agentId, { tool: e.tool, what })
      inFlight.set(e.tool_use_id, { agentId: e.agentId, tool: e.tool, what })
    }
    // An agent's own call only notes its tool: no state write, so no redraw.
    if (isAgentCall) {
      callStarts.add(e.tool_use_id)
      const type = call.subagent_type ?? 'general-purpose'
      if (type === 'kitsune:retro') {
        // The retro runs after the merge and owns nothing. It ends the watch of the feature its prompt names,
        // so a by-hand retro is not followed by a second one from the next poll.
        const named = String(call.prompt ?? '').split(/[^\w-]+/)
        await update($, runs, list => list.map(run => (named.includes(run.feature) ? { ...run, watch: 'off' as const, merged: true } : run)))
      } else {
        // The entry is read at call time: a kitsune: agent claims, which reads the file, any other reads it here.
        await (type.startsWith('kitsune:') ? claim($) : sync($))
        const model = call.model ?? (await agentFileModel($, type))
        await addAgent($, { type, model, description: call.description ?? '', startedAt, callId: e.tool_use_id })
      }
    }
    let ran: Awaited<ReturnType<typeof next>>
    try {
      ran = await next(e)
      // The model starting the feature skill starts a shaping too, once the call was not refused, from the call's start.
      if (e.tool === 'Skill' && e.agentId === undefined && (e as { skill?: unknown }).skill === FEATURE_SKILL && !ran.deny && !ran.isError) await startShaping($, startedAt)
      // The main conversation wrote a file into a feature's spec folder. A write an agent made binds nothing.
      const spec = e.agentId === undefined && WRITE_TOOLS.has(e.tool) && !ran.deny && !ran.isError ? specFeature(target(e.tool, e)) : null
      if (spec) await bindShaping($, spec)
    } catch (error) {
      if (isAgentCall) {
        callStarts.delete(e.tool_use_id)
        const endedAt = await $.clock.now()
        const ended = await patchAgents($, agent => agent.callId === e.tool_use_id, agent => ({ endedAt, status: 'failed', ...lastToolOf(agent) }))
        for (const id of ended) forget(id)
      }
      // An Agent call that throws ended the agent it spawned as failed.
      const spawned = spawnedBy.get(e.tool_use_id)
      spawnedBy.delete(e.tool_use_id)
      if (e.tool === 'Agent' && spawned) {
        callEnds.set(spawned, 'failed')
        forget(spawned)
      }
      throw error
    } finally {
      // The call ran, was refused or ended: whatever it waited for is over.
      callOver(e.tool_use_id)
    }
    // Read once the call returned, then dropped.
    const spawnedNow = spawnedBy.get(e.tool_use_id)
    spawnedBy.delete(e.tool_use_id)
    let ending: string | undefined
    if (e.tool === 'Agent') {
      const answered = ran.result as { status?: string; agentId?: string } | undefined
      const id = answered?.agentId ?? spawnedNow
      // A call that errors ended its agent as failed, one that completed ended it, also when the list cannot be read.
      // A background launch or a teammate's spawn returns at once and ends nothing.
      const result = ran.isError || ran.deny ? 'failed' : answered?.status === 'completed' ? 'completed' : undefined
      if (id && result) {
        callEnds.set(id, result)
        ending = id
      }
    }
    if (isAgentCall) {
      callStarts.delete(e.tool_use_id)
      // The engine launched the agent in the background and answered at once: the turn.complete with its id ends it.
      const launched = ran.result as { status?: string; agentId?: string } | undefined
      const agentId = launched?.status === 'async_launched' ? launched.agentId : undefined
      if (agentId) {
        await patchAgents($, agent => agent.callId === e.tool_use_id && !agent.agentId, { agentId })
      } else {
        // It ran in the foreground and has already ended. Its spawn may have given it its id.
        const endedAt = await $.clock.now()
        const status = ran.isError || ran.deny ? 'failed' : 'done'
        const ended = await patchAgents($, agent => agent.callId === e.tool_use_id, agent => ({ endedAt, status, ...lastToolOf(agent) }))
        for (const id of ended) forget(id)
      }
      await syncAgents($)
    }
    // After the patch above took the agent's last tool: a foreground agent that ends with no turn end has no other source for it.
    if (ending) forget(ending)
    const text = ran.deny ?? (ran.isError ? String(ran.text ?? '') : '')
    if (!text) return ran
    const active = activeRun(await read($, runs), await $.clock.now())
    if (!active) return ran
    const what = [...target(e.tool, e)].slice(0, 80).join('')
    await appendLog($, active.feature, { ts: await $.clock.now(), tool: e.tool, what, text: text.slice(0, 300) })
    return ran
    // A throw before the `try` reaches here with `next` not called: the call runs now, and what the hook noted of it goes
    // when it ends, as the `finally` does for every other path.
  }).catch((_$, e, next) => {
    if (next.called) return undefined
    return next(e).finally(() => {
      callOver(e.tool_use_id)
      callStarts.delete(e.tool_use_id)
      spawnedBy.delete(e.tool_use_id)
    })
  })

  // A run-history entry gets its agent id when the engine starts the agent, so a foreground agent
  // names its step while it runs. The Agent call's tool_use_id ties the spawn to the entry.
  on('agent.spawn', async ($, e, next) => {
    const spawned = await next(e)
    const agentId = spawned.agentId
    if (agentId && e.tool_use_id) spawnedBy.set(e.tool_use_id, agentId)
    if (e.parentAgentId === undefined && agentId && callStarts.has(e.tool_use_id)) {
      await patchAgents($, agent => agent.callId === e.tool_use_id && !agent.agentId, { agentId })
    }
    return spawned
  }).catch((_$, e, next) => (next.called ? undefined : next(e)))

  // A call that was allowed starts to run: whatever it waited for is over, so its agent no longer waits for Max.
  // The mod only notes it and passes the call on unchanged. The bookkeeping is in the `try`, so a failure there still
  // reaches the one `next(e)`: a second one would start nothing and answer a deny.
  on('tool.run', async ($, e, next) => {
    try {
      runningCalls.add(e.tool_use_id)
      if (asking.delete(e.tool_use_id)) {
        $.ui.invalidate('ui.render')
        // Not awaited: it waits on the agent list with no limit, and a lost read must not hold a call Max allowed.
        // Its failure is nobody's unhandled rejection.
        void $.clock.now().then(now => refreshStatus($, now)).catch(() => undefined)
      }
    } catch {
      // the mark goes when the call ends, as before
    }
    return next(e)
    // A second `next(e)` outside a `.catch` starts nothing and resolves to a deny. In a `.catch`, `next` is replay-safe
    // (the types' `Caught`): called, `next(e)` resolves to what the first call settled to, and not called, it runs the
    // tool once. So both forms are safe here. This one is the form of the `tool.call` hook: when `next` ran, the handler
    // returns `undefined`, which leaves this hook absent and the engine takes the answer it already had.
  }).catch((_$, e, next) => (next.called ? undefined : next(e)))

  // A permission request to a person names the agent whose call is held. The mod only notes it: it returns what
  // the hooks beneath answer, unchanged, and decides nothing. A request a hook beneath answered is no wait for Max.
  on('classic.PermissionRequest', async ($, e, next) => {
    const call = e.agent_id ? askedCall(e.agent_id, e.tool_name, target(e.tool_name, e.tool_input)) : undefined
    if (call && e.agent_id) asking.set(call, { agentId: e.agent_id, since: await $.clock.now() })
    let answer: Awaited<ReturnType<typeof next>>
    try {
      answer = await next(e)
    } catch (error) {
      if (call) asking.delete(call)
      throw error
    }
    if (call && answer?.decision) asking.delete(call)
    return answer
    // A failure of this hook answers what the hooks beneath answered: replayed when they ran, run once when not.
  }).catch((_$, e, next) => next(e))

  // The band above the terminal prompt: the run while it is live, then its totals until Max's next prompt.
  // At most three rows, whole minutes and no spinner, so the band changes only with what it shows: a minute, the stage,
  // the agents, a wait mark or the tokens, never each second. Desktop, VS Code and mobile have the pane, so they get no band.
  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    if (e.surface !== 'terminal' || e.props.hasSurvey || paneUp === true) return next(e)
    let now: number
    let list: Run[]
    try {
      now = await $.clock.now()
      list = await read($, runs)
    } catch {
      // No run state to draw from: no band, and nothing else changes.
      return next(e)
    }
    const run = activeRun(list, now) ?? (bandRun ? list.find(one => runId(one) === bandRun) : undefined)
    if (!run) return next(e)
    const { Box, Text } = $.ui.resolve(e)
    const { line, stageBar, splitBar, legend } = drawing({ Box, Text }, now)
    const columns = Math.max(1, e.props.bodyColumns)
    const kind = kindOf(run, now)
    const live = kind === 'running'
    const tokens = run.record ? total(run.record.usage) : 0
    // A live run shows no token text until the record counts some. An ended run without a record says so.
    const counted = !run.record ? !live && 'tokens not recorded' : (tokens > 0 || !live) && `${short(tokens)} tokens`
    const meta = joined([run.ownSendBack && OWN_SEND_BACK, agentMins(runTime(run, now)), counted, run.fixRounds > 0 && `fix ${run.fixRounds}/${FIX_LIMIT}`, run.blockers > 0 && plural(run.blockers, 'blocker')])
    // This session's agents work for the run only when the session owns it: a run of another session names none of them.
    const { works, waits } = live && run.owned ? agentWords(lastWorking, now) : { works: '', waits: '' }
    const title: Row = [
      { text: flat(run.feature), bold: true },
      ' ',
      { text: ` ${kind} `, bg: KIND_TONE[kind], color: 'inverseText' },
      `  ${meta}`,
      works && ` · ${works}`,
      waits && { text: ` · ${waits}`, color: 'warning' },
    ]
    const split = splitBar(run, kind)
    return (
      <Box key="band" flexDirection="column">
        {line('title', title, columns)}
        {live || kind === 'stopped' ? stageBar(run, live, columns, { spin: null, time: agentMins, fixRow: false }) : null}
        {split}
        {/* The legend in one row, its entries spaced as the pane spaces them, cut at the band's width. */}
        {split && line('legend', legend(run, agentMins).flatMap((entry, index): Row => (index ? ['   ', ...entry.row] : entry.row)), columns)}
      </Box>
    )
  })

  on('ui.render', { component: 'Pane', requestId: PANE }, async ($, e) => {
    const { Box, Text, Button } = $.ui.resolve(e)
    const list = await read($, runs)
    const waiting = await read($, queue)
    const toggled = await read($, expanded)
    const ended = await read($, finished)
    const now = await $.clock.now()
    const active = activeRun(list, now)
    // The latest run is the active one, else the one updated last. Only it shows its runbook.
    const [latest, ...rest] = active ? [active, ...list.filter(run => run !== active)] : [...list].sort((a, b) => b.updated - a.updated)
    const earlier = rest.sort((a, b) => b.updated - a.updated).slice(0, 5)
    const spin = SPIN[tick % SPIN.length]
    // Every live agent of the session, read at each draw and never stored.
    const agents = await liveAgents($)
    const toggle = async (key: string) => {
      const listed = new Set((agents ?? []).map(one => `agent:${one.id}`))
      // A fold key of an agent no longer listed goes, and so does a step key an older version stored,
      // so the state does not keep every agent ever pressed. An unreadable list prunes nothing.
      await update($, expanded, all => ({
        ...(agents === null ? all : Object.fromEntries(Object.entries(all).filter(([name]) => listed.has(name)))),
        [key]: !all[key],
      }))
      $.ui.invalidate('ui.render')
    }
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
    const columns = Math.max(1, e.props.bodyColumns)
    // A section's border and padding take two columns on each side.
    const inner = Math.max(1, columns - 4)
    const { styled, line, bar, stageBar, splitBar, legend } = drawing({ Box, Text }, now)
    // Every section is a box with a border and a title row. A tone colours the border, else it is dim.
    const section = (key: string, title: Row, children: unknown[], tone?: ThemeKey) =>
      h(
        Box,
        { key, flexDirection: 'column', borderStyle: 'round', ...(tone ? { borderColor: tone } : { borderDimColor: true }), paddingX: 1 },
        line(`${key}/title`, title, inner),
        ...children,
      )
    const tile = (key: string, label: string, value: string, second?: string | false) => (
      <Box key={key} flexDirection="column" borderStyle="round" borderDimColor paddingX={1}>
        {line('label', [label], inner - 4)}
        {line('value', [{ text: value, bold: true }], inner - 4)}
        {second ? line('second', [second], inner - 4) : null}
      </Box>
    )
    // After a run: what it took, as tiles, and for a finished one where the time went.
    const totals = (run: Run, kind: RunKind) => {
      const time = runTime(run, now)
      const shaped = shapingMs(run)
      const split = splitBar(run, kind)
      const { record } = run
      const fresh = record ? record.usage.input + record.usage.output : 0
      const cached = record ? record.usage.cacheRead + record.usage.cacheWrite : 0
      const shapers = record ? record.agents.filter(agent => agent.part === 'shape').length : 0
      const workers = record ? record.agents.length - shapers : 0
      const label = sendBackFirst(run) ? 'Send-back' : shaped === 0 ? 'Pipeline' : prOf(run) ? 'Start to PR' : 'Start to stop'
      return [
        <Box key="tiles" flexDirection="row" flexWrap="wrap" gap={1}>
          {tile('time', label, span(time), shaped > 0 && `pipeline ${span(time - shaped)}`)}
          {tile('tokens', 'Tokens', record ? short(total(record.usage)) : 'not recorded', cached > 0 && `${short(fresh)} new, rest cached`)}
          {tile('agents', 'Agents', record ? String(record.agents.length) : 'not recorded', shapers > 0 && workers > 0 && `${shapers} shaping, ${workers} pipeline`)}
          {tile('fix', 'Fix rounds', String(run.fixRounds), `the limit is ${FIX_LIMIT}`)}
        </Box>,
        split && line('split/title', ['Where the time went'], inner),
        split,
        // One entry per part, and entries that do not fit in one row continue in the next, as the tiles do.
        split && (
          <Box key="split/legend" flexDirection="row" flexWrap="wrap" columnGap={3}>
            {legend(run, span).map(entry => line(entry.name, entry.row, inner))}
          </Box>
        ),
      ]
    }
    const runCard = (run: Run) => {
      const kind = kindOf(run, now)
      const live = kind === 'running'
      const tokens = run.record ? total(run.record.usage) : 0
      const meta = live
        ? joined([run.ownSendBack && OWN_SEND_BACK, span(runTime(run, now)), tokens > 0 && `${short(tokens)} tokens`, run.fixRounds > 0 && `fix ${run.fixRounds}/${FIX_LIMIT}`, run.blockers > 0 && plural(run.blockers, 'blocker'), prOf(run)])
        : joined([run.ownSendBack && OWN_SEND_BACK, run.blockers > 0 && plural(run.blockers, 'blocker'), prOf(run)])
      const ran = live ? '' : whenRan(run)
      const title: Row = [{ text: flat(run.feature), bold: true }, ' ', { text: ` ${kind} `, bg: KIND_TONE[kind], color: 'inverseText' }, meta && `  ${meta}`, ran && `  ${ran}`]
      return section('run', title, [kind === 'running' || kind === 'stopped' ? stageBar(run, live, inner, { spin: spin!, time: span, fixRow: true }) : null, ...(live ? [] : totals(run, kind))])
    }
    const ago = (at: string) => `${Number.isNaN(Date.parse(at)) ? '?' : mins(now - Date.parse(at))} ago`
    const working = agents?.filter(one => BUSY.has(one.status)).length ?? 0
    const stepFor = active ? agentSteps(active) : new Map<string, string>()
    const viewed = e.props.view.agentId
    const tree = agents ? agentTree(agents) : []
    const shown = tree.slice(0, MAX_AGENT_ROWS)
    const hidden = tree.slice(MAX_AGENT_ROWS)
    const waitsYou = (one: AgentInfo) => BUSY.has(one.status) && waitsForMax(one.id, now)
    const asks = (lines: AgentLine[]) => lines.filter(({ agent: one }) => waitsYou(one)).length
    const waits = asks(tree)
    const hiddenWaits = asks(hidden)
    // Unfolded: the summary up to 6 lines, the task when it says more, the folder when it is another, and the transcript.
    const detail = (one: AgentInfo, width: number, dim: boolean) => {
      const summary = one.label.split(LINES).map(text => flat(text).trim()).filter(Boolean).slice(0, 6)
      const back = viewed === one.id
      return [
        ...summary.map((text, index) => line(`summary/${index}`, [text], width, dim)),
        one.description.trim() && one.description.trim() !== one.label.trim() ? line('task', [`task: ${flat(one.description)}`], width, dim) : null,
        knownCwd && one.cwd && one.cwd !== knownCwd ? line('cwd', [`in ${flat(one.cwd)}`], width, dim) : null,
        <Button key={`agent:${one.id}/view`} plain onPress={async () => {
          try {
            const shown = await $.ui.view(back ? {} : { agentId: one.id })
            if (shown.deny) $.ui.toast(`Kitsune: the transcript stays as it is: ${shown.deny}`)
          } catch (error) {
            $.ui.toast(`Kitsune: the transcript stays as it is: ${String(error)}`)
          }
        }}>
          {cut(back ? 'Back to the main conversation' : 'Show transcript', width)}
        </Button>,
      ]
    }
    // A card: its first row the button that folds it, then the latest tool call, the summary and the context in use.
    const card = (one: AgentInfo, width: number, kids: RenderChildren[]) => {
      const key = `agent:${one.id}`
      const asksYou = waitsYou(one)
      const dim = !asksYou && (one.status === 'pending' || one.status === 'idle')
      const word = asksYou ? 'waits for you' : one.status === 'pending' ? 'pending' : one.status === 'waiting' ? 'held' : one.status === 'idle' ? 'idle' : ''
      const mark: Part = asksYou ? { text: '!', color: 'warning' } : one.status === 'running' ? { text: spin!, color: 'success' } : { text: MARKS[one.status] ?? '·' }
      const model = joined([one.model ? alias(one.model) : '', one.effort !== undefined ? String(one.effort) : ''], ' ')
      const step = stepFor.get(one.id)
      const first: Row = [
        mark,
        ' ',
        { text: shortType(flat(one.type)), bold: !dim },
        step && ` · ${step}`,
        model && ` · ${model}`,
        word && { text: ` · ${word}`, ...(asksYou ? { color: 'warning' as const } : {}) },
        ` · ${elapsed(now - one.startTime)}`,
      ]
      const call = lastCalls.get(one.id)
      const summary = firstLine(one.label)
      const open = !!toggled[key]
      const share = one.contextWindowSize ? one.tokenCount / one.contextWindowSize : 0
      // The bar, the colour and the text all use this one whole percent.
      const percent = Math.min(100, Math.round(share * 100))
      const barWidth = Math.max(1, Math.min(10, Math.floor(width / 3)))
      return (
        <Box key={`card:${one.id}`} flexDirection="column" borderStyle="round" {...(asksYou ? { borderColor: 'warning' as const } : { borderDimColor: true })} paddingX={1}>
          <Button key={key} plain {...(dim ? { dimColor: true } : {})} onPress={() => toggle(key)}>
            <Text wrap="truncate-end">{fit(first, width).map(styled)}</Text>
          </Button>
          {call && line('call', [call.tool, call.what && ` ${call.tool === 'Bash' ? cut(flat(call.what), 80) : flat(call.what)}`], width, dim)}
          {!open && summary ? line('summary', [summary], width, dim) : null}
          {one.tokenCount > 0 && one.contextWindowSize ? (
            <Box key="context" flexDirection="row" gap={1}>
              <Box key="track" flexDirection="column" width={barWidth}>
                {bar('bar', share, percent >= CONTEXT_WARN * 100 ? 'warning' : 'suggestion', Math.round)}
              </Box>
              {line('tokens', [`${thousands(one.tokenCount)} · ${percent}% of context`], Math.max(1, width - barWidth - 1), dim)}
            </Box>
          ) : one.tokenCount > 0 ? (
            line('tokens', [`${thousands(one.tokenCount)} tokens`], width, dim)
          ) : null}
          {open && detail(one, width, dim)}
          {kids}
        </Box>
      )
    }
    // The cards nest as the agents do. A child that would leave its card too narrow sits beside it instead.
    type Node = { agent: AgentInfo; kids: Node[] }
    const roots: Node[] = []
    const path: Node[] = []
    for (const { agent: one, depth } of shown) {
      const node: Node = { agent: one, kids: [] }
      const parent = depth > 0 ? path[depth - 1] : undefined
      ;(parent ? parent.kids : roots).push(node)
      path.length = parent ? depth : 0
      path.push(node)
    }
    const draw = (node: Node, width: number): RenderChildren[] => {
      const nest = width - 4 >= MIN_CARD
      const kids = node.kids.flatMap(kid => draw(kid, nest ? width - 4 : width))
      return nest ? [card(node.agent, width, kids)] : [card(node.agent, width, []), ...kids]
    }
    const workingBox =
      agents === null
        ? section('working', [{ text: 'Agents · list unavailable', bold: true }], [])
        : tree.length > 0 &&
          section('working', [{ text: 'Working now', bold: true }, ` · ${working}`, waits > 0 && { text: ` · ${waitWords(waits)}`, color: 'warning' }], [
            ...roots.flatMap(node => draw(node, inner - 4)),
            hidden.length > 0 && line('more', [`${hidden.length} more`, hiddenWaits > 0 && { text: ` · ${waitWords(hiddenWaits)}`, color: 'warning' }], inner),
          ])
    // The agents that ended, newest first.
    // An ended agent that works again is a card already, and its row stays until the next poll takes it off the state.
    const carded = new Set(tree.map(({ agent }) => agent.id))
    const newest = [...ended].reverse().filter(row => !carded.has(row.id))
    const endMark = (row: EndedAgent): Part =>
      row.result === 'completed'
        ? { text: '✔', color: 'success' }
        : row.result === 'failed'
          ? { text: '✘', color: 'error' }
          : row.result === 'killed'
            ? { text: '■', color: 'warning' }
            : { text: '·' }
    const finishedBox =
      newest.length > 0 &&
      section('finished', [{ text: 'Finished', bold: true }, ` · ${newest.length}`], [
        ...newest.slice(0, MAX_FINISHED_ROWS).map(row =>
          line(
            `ended:${row.id}`,
            [
              endMark(row),
              ' ',
              joined([
                shortType(flat(row.type)),
                row.model && alias(row.model),
                row.step,
                row.result === 'failed' ? 'failed' : row.result === 'killed' ? 'stopped' : '',
                span(row.endedAt - row.startedAt),
                row.tokens > 0 && thousands(row.tokens),
              ]),
            ],
            inner,
          ),
        ),
        newest.length > MAX_FINISHED_ROWS && line('finished/more', [`${newest.length - MAX_FINISHED_ROWS} earlier`], inner),
      ])
    // The active run's last five denials.
    const denials =
      !!active?.log.length &&
      section(
        'denials',
        [{ text: 'Denials', bold: true }],
        active.log.slice(-5).map((entry, index) => line(`denial/${index}`, [flat(`${entry.tool} ${entry.what}`), ': ', flat(entry.text)], inner)),
        'error',
      )
    const earlierRow = (run: Run) => {
      const tokens = run.record ? total(run.record.usage) : 0
      return line(`earlier:${run.feature}`, [joined([flat(run.feature), kindOf(run, now), span(runTime(run, now)), tokens > 0 && `${short(tokens)} tokens`, prOf(run)])], inner, true)
    }
    const queueRow: Row = [{ text: 'Queue', bold: true }, ` ${waiting.map(flat).join(', ')}`]
    const earlierBox = earlier.length
      ? section('earlier', [{ text: 'Earlier runs', bold: true }], [...earlier.map(earlierRow), waiting.length > 0 && line('queue', queueRow, inner)])
      : waiting.length > 0 && section('earlier', queueRow, [])
    // The brain: notes per space, the last retain and its last five writes.
    const brainBox = section(
      'brain',
      [{ text: 'Brain', bold: true }],
      brain
        ? [
            line('notes', [`notes: ${Object.entries(brain.notes).map(([space, n]) => `${flat(space)} ${n}`).join(' · ') || 'none'}`], inner),
            line(
              'retain',
              ['last retain ', { text: ago(brain.at), dim: true }, `: ${plural(brain.facts, 'fact')}, ${plural(brain.ops, 'op')}, `, { text: plural(brain.errors, 'error'), ...(brain.errors > 0 ? { color: 'error' as const } : {}) }],
              inner,
            ),
            ...brain.recent.map((write, index) => line(`write/${index}`, [{ text: ago(write.at), dim: true }, ` · ${flat(write.op)} · ${flat(write.path)}`], inner)),
          ]
        : [line('none', ['No brain state yet'], inner)],
    )
    const empty = agents !== null && list.length === 0 && tree.length === 0 && newest.length === 0
    // The header's word: a pipeline run, agents at work outside one, or nothing.
    const word = active ? 'running' : working ? 'working' : 'idle'

    return (
      <Box flexDirection="column" gap={1}>
        <Box key="header" flexDirection="row" gap={1}>
          {picture}
          {line('word', [{ text: word, bold: word !== 'idle', ...(active ? { color: 'success' as const } : {}) }], columns - 5)}
        </Box>
        {empty && (
          <Box key="hint" flexDirection="column">
            {line('hint/1', ['No pipeline has run in this session.'], columns, true)}
            {line('hint/2', ['/kitsune:feature or /kitsune:pipeline starts one, /kitsune:queue lines them up.'], columns, true)}
          </Box>
        )}
        {latest && runCard(latest)}
        {workingBox}
        {finishedBox}
        {denials}
        {earlierBox}
        {brainBox}
      </Box>
    )
  })
}
