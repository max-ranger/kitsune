import type { AgentInfo, On, UiPane } from 'claude-code'
import { expect, mock, test } from 'claude-code/testing'
import type { Engine } from 'claude-code/testing'

const PANE = {
  plugin: 'kitsune',
  component: 'Pane',
  requestId: 'kitsune',
  props: {
    title: 'Kitsune',
    isFocused: false,
    bodyColumns: 80,
    placement: 'dock',
    scroll: { offset: 0, bodyRows: 20 },
    view: {},
  },
} as const

// The band above the prompt, on the terminal at 80 columns, with no survey.
const BAND = {
  plugin: 'kitsune',
  component: 'AbovePrompt',
  surface: 'terminal',
  props: { hasSurvey: false, isCollapsed: false, isWorking: false, maxRows: 20, bodyColumns: 80, scroll: { offset: 0, bodyRows: 20 }, view: {} },
} as const

const STATE = JSON.stringify({
  feature: 'client-update-nudges',
  stage: 'review',
  started: '2026-10-29T20:00:00.000Z',
  fixRounds: 1,
  blockers: 0,
})

// On Windows the engine resolves a path before a hook sees it, so the mod's `/repo/.git` reaches a fake as
// `C:\repo\.git`. The fakes compare paths in the form the mod wrote, and read every path through this first.
// Only that resolved form is rewritten, a drive letter followed by a backslash: the test sandbox has no `process` to
// ask for the platform, and any other path is left as it came, so a stray backslash the mod wrote still fails a test.
const posix = (path: string): string => (/^[A-Za-z]:\\/.test(path) ? path.slice(2).replace(/\\/g, '/') : path)

const gitDir = (_: unknown, e: { argv: readonly string[] }) => ({
  value: {
    exitCode: 0,
    stdout: e.argv.includes('--show-toplevel') ? '/repo\n' : '/repo/.git\n',
    stderr: '',
    isStdoutTruncated: false,
    isStderrTruncated: false,
  },
})

test('without a pipeline file the pane says so, on every surface', async ($, on) => {
  mock.clock(on)
  on('ui.status', () => ({ value: undefined }))
  on('command.register', (_, e) => ({ value: { command: e.name } }))
  on('process.run', gitDir)
  on('fs.exists', () => ({ value: false }))
  on('agent.list', () => ({ value: [] }))
  on('session.start', (_, e) => ({ cwd: e.cwd }))

  await $.session.start({ cwd: '/repo', surface: 'terminal', isInteractive: true })

  for (const surface of ['terminal', 'desktop'] as const) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await rows(ui, 'hint')).toEqual(['No pipeline has run in this session.', '/kitsune:feature or /kitsune:pipeline starts one, /kitsune:queue lines them up.'])
    for (const hint of ((await ui.find({ key: 'hint' }))?.children ?? []) as Node[]) expect(hint.props?.dimColor).toBe(true)
    await ui.unmount()
  }
})

test('a pipeline file becomes a row with feature and stage', async ($, on) => {
  mock.clock(on)
  on('ui.status', () => ({ value: undefined }))
  on('command.register', (_, e) => ({ value: { command: e.name } }))
  on('process.run', gitDir)
  on('fs.exists', () => ({ value: true }))
  on('fs.read', () => ({ value: STATE }))
  on('session.start', (_, e) => ({ cwd: e.cwd }))

  await $.session.start({ cwd: '/repo', surface: 'terminal', isInteractive: true })

  for (const surface of ['terminal', 'desktop'] as const) {
    const ui = await $.ui.mount({ ...PANE, surface })
    const row = await runTitle(ui)
    expect(row).toMatch(/^client-update-nudges  running  /)
    expect(row).toContain('fix 1/3')
    expect(await segments(ui)).toContain('shape ✔')
    await ui.unmount()
  }
})

test('a denied tool call during a run lands in the pane and the run log', async ($, on) => {
  const written: Array<{ path: string; text: string }> = []
  mock.clock(on)
  on('ui.status', () => ({ value: undefined }))
  on('command.register', (_, e) => ({ value: { command: e.name } }))
  on('process.run', gitDir)
  on('fs.exists', (_, e) => ({ value: e.path.endsWith('pipeline.json') }))
  on('fs.read', () => ({ value: STATE }))
  on('fs.write', (_, e) => {
    written.push({ path: posix(e.path), text: e.text })
    return { value: undefined }
  })
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('tool.call', () => ({ deny: 'Review gate: 3 source file(s) staged and no /code-review has run' }))

  await $.session.start({ cwd: '/repo', surface: 'terminal', isInteractive: true })
  await $.tool.call({ tool: 'Bash', command: 'git commit -m x' })

  expect(written.length).toBe(1)
  expect(written[0]?.path).toBe('/repo/.git/ranger/run-logs/client-update-nudges.log')
  expect(written[0]?.text).toContain('Bash git commit -m x')
  expect(written[0]?.text).toContain('Review gate')

  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await ui.find({ type: 'Text', text: /Review gate/ }))?.text).toContain('git commit -m x')
  await ui.unmount()
})

test('/kitsune:queue starts the pipeline when nothing runs', async ($, on) => {
  const submitted: string[] = []
  const clock = mock.clock(on)
  on('ui.status', () => ({ value: undefined }))
  on('command.register', (_, e) => ({ value: { command: e.name } }))
  on('process.run', gitDir)
  on('fs.exists', () => ({ value: false }))
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('prompt.submit', (_, e) => {
    submitted.push(e.text)
    return { text: e.text }
  })

  await $.session.start({ cwd: '/repo', surface: 'terminal', isInteractive: true })

  const first = await $.command.run({
    command: 'kitsune:queue',
    args: 'alpha',
    origin: { kind: 'composer' },
    presentation: { isFullscreen: false, columns: 80 },
  })
  expect(first.text).toContain('Starting the pipeline for alpha')
  await clock.advance(10)
  expect(submitted).toEqual(['Run the kitsune pipeline skill for the feature alpha.'])
})

// --- the panel and the watcher

const NOW = Date.parse('2026-10-30T12:00:00.000Z')
const TWO_MINUTES = 120000
const SEND_BACK = 'Run the kitsune pipeline send-back for the feature alpha.'
const RETRO = 'Run the kitsune retro for the feature alpha.'
const WORKTREE = '/repo/.claude/worktrees/w'
const OWNER_COMMENT = { author: { login: 'max-ranger' }, body: 'rename this', createdAt: '2026-10-30T12:01:00Z' }

type World = {
  file?: Record<string, unknown>
  pr?: Record<string, unknown>
  inline?: unknown[]
  // The repo on GitHub: its owner's login and the host in its url. max-ranger and github.com unless the test says otherwise.
  repoOwner?: string
  host?: string
  // What `gh api user` answers on each host. Unset, github.com names max-ranger. A host that is not named fails the call.
  logins?: Record<string, unknown>
  dirty?: boolean
  head?: string
  toplevel?: string
  absoluteGitDir?: string
  commonDir?: string
  cwd?: string
  // When set, the pipeline file exists only at this path.
  filePath?: string
  // The next prompt.submit answers { drop } this many times, as the engine does after Stop.
  drops?: number
  failing?: string[]
  exitCodes?: Record<string, number>
  worktrees?: string
  otherWorktreeBranch?: string
  // The run's worktree folder is gone and git still lists it until a prune.
  vanished?: boolean
  // The local branch of the run does not exist: Max deleted it by hand.
  noBranch?: boolean
  // The run's local branch, feat/alpha unless the test says otherwise.
  branch?: string
  // origin still has the run's branch after the pruned fetch.
  remote?: boolean
  // What the container cleanup script prints: the names it removed, one per line.
  removed?: string
  leftAlone?: string
  // `gh pr view` stays out until the test calls gate.releaseGh.
  holdGh?: boolean
  // `ui.open` answers { isPlaced: false } with this reason, as the engine does for an unasked pane on a narrow terminal.
  unplaced?: string
  // What the engine's surface list answers, none when unset. 'fail' makes the call throw.
  surfaces?: string[] | 'fail'
  // The plugin's icon file cannot be read.
  noIcon?: boolean
  // The agent ids the engine answers Agent calls with, in order; 'a1' once they run out.
  agentIds?: string[]
  // The pipeline file reads as half written JSON.
  garbled?: boolean
  // The text of the brain's state file, which exists only when this is set.
  brain?: string
  // What the engine's agent list answers, none when unset. 'fail' makes the call throw.
  // A function answers each read itself, so a test can make one read answer late.
  agents?: AgentInfo[] | 'fail' | (() => AgentInfo[] | Promise<AgentInfo[]>)
  // What the engine's pane list answers; unset, nothing answers it.
  panes?: UiPane[]
  // Set, every other tool call is denied with this reason.
  deny?: string
  // How many `ui.open` calls throw before the engine answers them again.
  openFails?: number
  // Set, the session's Agent calls run in the foreground: this runs inside the call, which then answers completed.
  foreground?: (toolUseId: string) => Promise<void>
  // Set, a foreground Agent call answers with its agent's result as an error.
  agentError?: boolean
  spawnStatus?: string
  // Set, an agent's own tool call runs this before it answers, so the test can hold it.
  hold?: (input: Record<string, unknown>) => Promise<void>
  // The run-log folder's JSON files by path: what the mod wrote there, and what a test put there first.
  disk?: Record<string, string>
  // Set, the session's state is kept here instead of by the engine, one store per session (sessionStores).
  // Set, this runs before each state write: a test makes a write throw, or ends a turn in the middle of one.
  // The ids of the turns that reached the engine.
  turnStarts?: string[]
  beforeSet?: (e: { key?: string; value: { value: unknown } }) => Promise<void>
  // Set, this runs before each file write lands: a test holds the mod's write of a record.
  beforeWrite?: (path: string) => Promise<void>
  // Set, this runs before each file read answers: a test holds the mod's read of a record.
  beforeRead?: (path: string) => Promise<void>
  stores?: { at: number; maps: Array<Map<string, { value: unknown; version: number }>> }
}

// Basic Memory's config names the brain, so the mod reads its state file there.
const HOME = '/home/max'
const BM_CONFIG = `${HOME}/.basic-memory/config.json`
const BRAIN_FILE = '/home/max/notes/brain/.kitsune/state.json'

// Stands in for the 64 px icon: a whole 1x1 PNG, base64, since the engine checks the header.
const ICON = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='

const run = (stdout: string, exitCode = 0) => ({
  value: { exitCode, stdout, stderr: exitCode ? 'failed' : '', isStdoutTruncated: false, isStderrTruncated: false },
})

// The runs the mod wrote last, as setup's hook on state writes saw them.
let lastRuns: unknown[] = []
// How many state writes setup's hook saw.
let stateWrites = 0
// The clock of the last setup. The mod writes the record in the background, so a test settles it before it reads the file.
let lastClock: ReturnType<typeof mock.clock> | null = null
const writerDone = (): Promise<void> => lastClock!.settle()

// Everything beneath the mod: git and gh answer from `world`, the rest is recorded.
function setup(on: On, world: World) {
  const seen = {
    submitted: [] as string[],
    toasts: [] as string[],
    commands: [] as string[],
    opened: [] as string[],
    status: [] as Array<string | undefined>,
    views: [] as string[],
    writes: [] as string[],
    openArgs: [] as unknown[],
  }
  const gate = { releaseGh: (): void => {} }
  const clock = mock.clock(on, { now: NOW })
  lastRuns = []
  lastClock = clock
  stateWrites = 0
  on('state.set', async ($, e, next) => {
    stateWrites += 1
    await world.beforeSet?.(e as never)
    // A shaped value is written as its shape and the value.
    if ((e as { key?: string }).key === 'runs') lastRuns = (e as { value: { value: unknown[] } }).value.value
    const stores = world.stores
    if (!stores) return next(e)
    const map = stores.maps[stores.at]!
    const version = (map.get(stateName(e))?.version ?? 0) + 1
    map.set(stateName(e), { value: (e as { value: unknown }).value, version })
    return { value: { isSet: true, version } } as never
  })
  on('session.cwd', () => ({ value: world.cwd ?? '/repo' }))
  on('ui.status', (_, e) => {
    seen.status.push((e as { text?: string }).text)
    return { value: undefined }
  })
  on('ui.toast', (_, e) => {
    seen.toasts.push(e.text)
    return { value: undefined }
  })
  on('ui.open', (_, e) => {
    seen.opened.push(e.id)
    seen.openArgs.push(e)
    if (world.openFails) {
      world.openFails -= 1
      throw new Error('the pane was refused')
    }
    return { value: world.unplaced ? { isPlaced: false, reason: world.unplaced } : { isPlaced: true } }
  })
  if (world.surfaces) {
    on('session.surfaces', () => {
      if (world.surfaces === 'fail') throw new Error('no surface list')
      return { value: world.surfaces as never }
    })
  }
  on('command.register', (_, e) => ({ value: { command: e.name } }))
  // Read at each call, so a test can put another folder in place.
  const disk = (): Record<string, string> => (world.disk ??= {})
  on('fs.exists', (_, e) => {
    const path = posix(e.path)
    return {
      value:
        path in disk() ||
        (path.endsWith('pipeline.json')
          ? !!world.file && (!world.filePath || path === world.filePath)
          : (path === WORKTREE && !world.vanished) || path === '/repo' || path === BM_CONFIG || (path === BRAIN_FILE && world.brain !== undefined)),
    }
  })
  on('fs.read', async (_, e) => {
    const path = posix(e.path)
    await world.beforeRead?.(path)
    if (path in disk()) return { value: disk()[path]! }
    if (path === BM_CONFIG) return { value: JSON.stringify({ projects: { main: { path: `${HOME}/basic-memory` }, brain: { path: '/home/max/notes/brain/' } } }) }
    if (path === BRAIN_FILE) return { value: world.brain ?? '' }
    if (path.endsWith('/.claude-plugin/icon-64.png')) {
      if (world.noIcon || e.as !== 'bytes') throw new Error(`ENOENT: ${path}`)
      return { value: { base64: ICON } }
    }
    return path.endsWith('builder.md')
      ? { value: '---\nname: builder\nmodel: opus\n---\nbody' }
      : { value: world.garbled ? '{"feature":"al' : JSON.stringify(world.file ?? {}) }
  })
  on('fs.write', async (_, e) => {
    const path = posix(e.path)
    await world.beforeWrite?.(path)
    seen.writes.push(path)
    if (path.endsWith('.json')) disk()[path] = e.text
    return { value: undefined }
  })
  if (world.panes) on('ui.panes', () => ({ value: world.panes ?? [] }))
  // 'fail' stands for an engine without the agent list: the call throws.
  on('agent.list', () => {
    if (world.agents === 'fail') throw new Error('no agent list')
    if (typeof world.agents === 'function') return Promise.resolve(world.agents()).then(value => ({ value }))
    return { value: world.agents ?? [] }
  })
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('turn.start', (_, e) => {
    world.turnStarts?.push(e.turnId)
    return { turnId: e.turnId }
  })
  on('turn.complete', () => ({ text: '' }))
  // The engine launches every subagent in the background: the Agent call answers at once.
  on('tool.call', async (_, e) => {
    if (world.deny && e.tool !== 'Agent') return { deny: world.deny }
    if (world.hold && e.agentId !== undefined) await world.hold(e as Record<string, unknown>)
    if (e.tool !== 'Agent' || e.agentId !== undefined) return { result: 'ok', text: 'ok' }
    const agentId = world.agentIds?.shift() ?? 'a1'
    if (!world.foreground) return { result: { status: world.spawnStatus ?? 'async_launched', agentId }, text: 'Async agent launched successfully' }
    await world.foreground(e.tool_use_id)
    return world.agentError ? { result: { status: 'completed', agentId }, text: 'it broke', isError: true } : { result: { status: 'completed', agentId }, text: 'done' }
  })
  on('prompt.submit', (_, e) => {
    seen.submitted.push(e.text)
    if (world.drops) {
      world.drops -= 1
      return { drop: 'the session was stopped and nobody has sent input since' }
    }
    return { text: e.text }
  })
  on('process.run', (_, e) => {
    const line = e.argv.join(' ')
    if (line === 'printenv HOME') return run(`${HOME}\n`)
    if (line.includes('--show-toplevel')) return run(`${world.toplevel ?? '/repo'}\n`)
    if (line.includes('--absolute-git-dir')) return run(`${world.absoluteGitDir ?? '/repo/.git'}\n`)
    if (line.includes('--git-common-dir')) return run(`${world.commonDir ?? '/repo/.git'}\n`)
    const pruned = seen.commands.includes('git worktree prune')
    if (e.argv[0] === 'gh' && e.argv[1] === 'pr') seen.views.push(e.argv[3] ?? '')
    if (e.argv[0] === 'gh' && e.argv[1] === 'pr' && world.holdGh) {
      return new Promise(resolve => {
        gate.releaseGh = () => resolve(run(JSON.stringify(world.pr ?? { state: 'OPEN' })))
      })
    }
    if (e.argv[0] === 'gh' && e.argv[1] === 'pr') return run(JSON.stringify(world.pr ?? { state: 'OPEN' }))
    const host = world.host ?? 'github.com'
    const repoOwner = world.repoOwner ?? 'max-ranger'
    if (e.argv[0] === 'gh' && e.argv[1] === 'repo') {
      return run(JSON.stringify({ name: 'app', owner: { login: repoOwner }, url: `https://${host}/${repoOwner}/app` }))
    }
    if (line.startsWith('gh api --hostname ') && e.argv[4] === 'user' && e.argv.length === 5) {
      const user = (world.logins ?? { 'github.com': { login: 'max-ranger' } })[e.argv[3] ?? '']
      // As gh answers a token GitHub refuses: the error's JSON on stdout and exit code 1.
      return user === undefined ? run('{"message":"Bad credentials","status":"401"}', 1) : run(JSON.stringify(user))
    }
    if (line === `gh api --hostname ${host} repos/${repoOwner}/app/pulls/7/comments?per_page=100&sort=created&direction=desc`) return run(JSON.stringify(world.inline ?? []))
    if (e.argv[0] === 'gh') return run('[]')
    if (line === 'git status --porcelain') {
      return world.failing?.includes('git status') ? run('', 128) : run(world.dirty ? ' M a.ts\n' : '')
    }
    if (line === 'git worktree list --porcelain') {
      if (world.failing?.includes('git worktree list')) return run('', 128)
      if (world.vanished && !pruned) return run(`worktree /repo\n\nworktree ${WORKTREE}\nHEAD 2\nbranch refs/heads/feat/alpha\n`)
      return run(world.worktrees ?? '')
    }
    // Any checkout asked by path, the primary one included, is on the run's branch unless the test says otherwise.
    if (line.startsWith('git -C ') && line.endsWith(' branch --show-current')) return run(`${world.otherWorktreeBranch ?? 'feat/alpha'}\n`)
    if (line === `git rev-parse --verify --quiet refs/remotes/origin/${world.branch ?? 'feat/alpha'}`) return world.remote ? run('rtip7\n') : run('', 1)
    if (line.startsWith('git rev-parse --verify')) return world.noBranch || line !== `git rev-parse --verify --quiet refs/heads/${world.branch ?? 'feat/alpha'}` ? run('', 1) : run('tip7\n')
    if (e.argv[0] === 'bash' && e.argv[1]?.endsWith('/scripts/cleanup-containers.sh')) {
      seen.commands.push(`cleanup-containers ${e.argv.slice(2).join(' ')}`)
      const answer = run(world.removed ?? '', world.failing?.includes('cleanup-containers') ? 1 : 0)
      return world.leftAlone ? { value: { ...answer.value, stderr: world.leftAlone } } : answer
    }
    if (line === 'git branch --show-current') return run(`${world.head ?? 'feat/alpha'}\n`)
    if (line.startsWith('git config --remove-section branch.')) return run('')
    seen.commands.push(line)
    if (world.vanished && !pruned && line === 'git update-ref -d refs/heads/feat/alpha tip7') return run('', 1)
    const code = Object.entries(world.exitCodes ?? {}).find(([bad]) => line.startsWith(bad))?.[1]
    return run('', code ?? (world.failing?.some(bad => line.startsWith(bad)) ? 1 : 0))
  })
  // The session runs the pipeline: its own Agent call spawns a kitsune: agent while the file names the run.
  const own = async ($: Engine): Promise<void> => {
    const final = world.file
    world.file = { ...DONE, ...final, stage: 'ship' }
    await start($)
    await $.tool.call({ tool: 'Agent', description: 'ship', prompt: 'p', subagent_type: 'kitsune:shipper' })
    world.file = final
    await clock.advance(5000)
  }
  return { clock, seen, gate, own }
}

const DONE = { feature: 'alpha', stage: 'done', started: '2026-10-30T11:00:00.000Z', prNumber: 7, pr: 'https://github.com/max-ranger/app/pull/7' }
const start = ($: Engine) =>
  $.session.start({ cwd: '/repo', surface: 'terminal', isInteractive: true })

test('the pane opens once per run, so a pane Max closed stays closed', async ($, on) => {
  const { clock, seen } = setup(on, { file: { feature: 'alpha', stage: 'build', started: '2026-10-30T11:59:00.000Z' } })
  await start($)
  await clock.advance(20000)
  expect(seen.opened).toEqual(['kitsune'])
})

test('during a live run whose pane was opened for it, three polls write the opened key no more', async ($, on) => {
  let openedWrites = 0
  const beforeSet = async (e: { key?: string }): Promise<void> => {
    if (e.key === 'opened') openedWrites += 1
  }
  const { clock } = setup(on, { file: { feature: 'alpha', stage: 'build', started: '2026-10-30T11:59:00.000Z' }, beforeSet })
  await start($)
  await clock.advance(5000)
  expect(openedWrites).toBe(1)
  await clock.advance(15000)
  expect(openedWrites).toBe(1)
})

test('a finished run does not open the pane', async ($, on) => {
  const { seen } = setup(on, { file: DONE })
  await start($)
  expect(seen.opened).toEqual([])
})

test('one new owner comment submits the send-back once, and the same comment never again', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: { state: 'OPEN', comments: [OWNER_COMMENT] } })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([SEND_BACK])
  await $.turn.complete({ answer: '', durationMs: 1, isAborted: false, turnId: 't', reason: 'answer' })
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([SEND_BACK])
})

test('a dirty tree submits nothing, and the comment still starts the run afterwards', async ($, on) => {
  const world: World = { file: DONE, pr: { state: 'OPEN', comments: [OWNER_COMMENT] }, dirty: true }
  const { clock, seen, own } = setup(on, world)
  await own($)
  await clock.advance(2 * TWO_MINUTES)
  expect(seen.submitted).toEqual([])
  expect(seen.toasts.length).toBe(1)
  expect(seen.toasts[0]).toContain('not clean')

  world.dirty = false
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([SEND_BACK])
})

test('a branch checked out in another worktree makes the comment wait, the session\'s own does not', async ($, on) => {
  const held = `worktree /repo\nHEAD 1\nbranch refs/heads/main\n\nworktree ${WORKTREE}\nHEAD 2\nbranch refs/heads/feat/alpha\n`
  const world: World = { file: DONE, pr: { state: 'OPEN', comments: [OWNER_COMMENT] }, worktrees: held }
  const { clock, seen, own } = setup(on, world)
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([])
  expect(seen.toasts[0]).toContain(WORKTREE)

  world.worktrees = 'worktree /repo\nHEAD 1\nbranch refs/heads/feat/alpha\n'
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([SEND_BACK])
})

test('a comment the last brief already read starts no run, a later one does', async ($, on) => {
  const file = { ...DONE, briefThrough: '2026-10-30T12:01:00Z' }
  const world: World = { file, pr: { state: 'OPEN', comments: [OWNER_COMMENT] } }
  const { clock, seen, own } = setup(on, world)
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([])

  world.pr = { state: 'OPEN', comments: [OWNER_COMMENT, { ...OWNER_COMMENT, createdAt: '2026-10-30T12:02:00Z' }] }
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([SEND_BACK])
})

for (const [name, pr, inline] of [
  ['a review body', { state: 'OPEN', reviews: [{ author: { login: 'max-ranger' }, body: 'no', submittedAt: '2026-10-30T12:01:00Z' }] }, []],
  ['an inline comment', { state: 'OPEN' }, [{ user: { login: 'max-ranger' }, body: 'here', created_at: '2026-10-30T12:01:00Z' }]],
] as const) {
  test(`${name} starts a send-back too`, async ($, on) => {
    const { clock, seen, own } = setup(on, { file: DONE, pr, inline: [...inline] })
    await own($)
    await clock.advance(TWO_MINUTES)
    expect(seen.submitted).toEqual([SEND_BACK])
  })
}

for (const [name, comment] of [
  ['the marker', { ...OWNER_COMMENT, body: 'Fixed. <!-- kitsune -->' }],
  ['another author', { ...OWNER_COMMENT, author: { login: 'someone' } }],
  ['an old date', { ...OWNER_COMMENT, createdAt: '2026-10-30T10:00:00Z' }],
] as const) {
  test(`a comment with ${name} starts nothing`, async ($, on) => {
    const { clock, seen, own } = setup(on, { file: DONE, pr: { state: 'OPEN', comments: [comment] } })
    await own($)
    await clock.advance(TWO_MINUTES)
    expect(seen.submitted).toEqual([])
  })
}

// Whose comment counts is the account gh is signed in as on the PR's host. The repo's owner is an organisation in a repo Max does not own.
const INLINE_COMMENT = { user: { login: 'max-ranger' }, body: 'here', created_at: '2026-10-30T12:01:00Z' }
const TWO_HOSTS = { 'github.com': { login: 'max-ranger' }, 'ghe.example.com': { login: 'mranger' } }

for (const [name, world] of [
  ['a comment under the gh login', { repoOwner: 'acme', pr: { state: 'OPEN', comments: [OWNER_COMMENT] } }],
  ['an inline comment under the gh login', { repoOwner: 'acme', pr: { state: 'OPEN' }, inline: [INLINE_COMMENT] }],
  [
    'a comment under the login gh has on the host of the PR',
    { host: 'ghe.example.com', logins: TWO_HOSTS, pr: { state: 'OPEN', comments: [{ ...OWNER_COMMENT, author: { login: 'mranger' } }] } },
  ],
] as Array<[string, World]>) {
  test(`in a repo the gh login does not own, ${name} starts a send-back`, async ($, on) => {
    const { clock, seen, own } = setup(on, { file: DONE, ...world })
    await own($)
    await clock.advance(TWO_MINUTES)
    expect(seen.submitted).toEqual([SEND_BACK])
  })
}

for (const [name, world] of [
  ["under the repo owner's login, which is not the gh login", { repoOwner: 'acme', pr: { state: 'OPEN', comments: [{ ...OWNER_COMMENT, author: { login: 'acme' } }] } }],
  ['under the gh login in other letter case', { pr: { state: 'OPEN', comments: [{ ...OWNER_COMMENT, author: { login: 'Max-Ranger' } }] } }],
  [
    'under the login gh has on another host',
    { host: 'ghe.example.com', logins: TWO_HOSTS, pr: { state: 'OPEN', comments: [OWNER_COMMENT] } },
  ],
  ["under the gh login, when the repo's url names no host", { host: '', pr: { state: 'OPEN', comments: [OWNER_COMMENT] } }],
  ['without an author, when gh names an empty login', { logins: { 'github.com': { login: '' } }, pr: { state: 'OPEN', comments: [{ ...OWNER_COMMENT, author: undefined }] } }],
  ['without an author, when gh names no login', { logins: { 'github.com': {} }, pr: { state: 'OPEN', comments: [{ ...OWNER_COMMENT, author: undefined }] } }],
  ['by an account named null, when gh answers null for the login', { logins: { 'github.com': { login: null } }, pr: { state: 'OPEN', comments: [{ ...OWNER_COMMENT, author: { login: 'null' } }] } }],
  ['by an account named null, when gh answers null', { logins: { 'github.com': null }, pr: { state: 'OPEN', comments: [{ ...OWNER_COMMENT, author: { login: 'null' } }] } }],
] as Array<[string, World]>) {
  test(`a comment ${name} starts nothing`, async ($, on) => {
    const { clock, seen, own } = setup(on, { file: DONE, ...world })
    await own($)
    await clock.advance(2 * TWO_MINUTES)
    expect(seen.submitted).toEqual([])
  })
}

test('a gh login that cannot be read starts nothing and says so once, and the comment starts the run after a good read', async ($, on) => {
  const world: World = { file: DONE, logins: {}, pr: { state: 'OPEN', comments: [OWNER_COMMENT] } }
  const { clock, seen, own } = setup(on, world)
  await own($)
  await clock.advance(2 * TWO_MINUTES)
  expect(seen.submitted).toEqual([])
  expect(seen.toasts.length).toBe(1)
  expect(seen.toasts[0]).toContain('gh login could not be read')
  world.logins = undefined
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([SEND_BACK])
})

test('a gh login that cannot be read a second time says so a second time', async ($, on) => {
  const world: World = { file: DONE, logins: {}, pr: { state: 'OPEN' } }
  const { clock, seen, own } = setup(on, world)
  await own($)
  await clock.advance(2 * TWO_MINUTES)
  expect(seen.toasts.length).toBe(1)
  world.logins = undefined
  await clock.advance(TWO_MINUTES)
  world.logins = {}
  await clock.advance(2 * TWO_MINUTES)
  expect(seen.toasts.length).toBe(2)
  expect(seen.submitted).toEqual([])
})

test('an empty approval starts nothing', async ($, on) => {
  const reviews = [{ author: { login: 'max-ranger' }, body: '', state: 'APPROVED', submittedAt: '2026-10-30T12:01:00Z' }]
  const { clock, seen, own } = setup(on, { file: DONE, pr: { state: 'OPEN', reviews } })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([])
})

test('a comment waits while a run is active', async ($, on) => {
  const file = { ...DONE, stage: 'review', started: '2026-10-30T11:59:00.000Z' }
  const { clock, seen, own } = setup(on, { file, pr: { state: 'OPEN', comments: [OWNER_COMMENT] } })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([])
  expect(seen.toasts[0]).toContain('run of alpha is active')
})

test('a comment waits for a running turn, and starts the send-back after it', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: { state: 'OPEN', comments: [OWNER_COMMENT] } })
  await own($)
  await $.turn.start({ text: 'hello', turnId: 't' })
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([])
  await $.turn.complete({ answer: '', durationMs: 1, isAborted: false, turnId: 't', reason: 'answer' })
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([SEND_BACK])
})

test('a subagent ending its turn does not make the session idle', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: { state: 'OPEN', comments: [OWNER_COMMENT] } })
  await own($)
  await $.turn.start({ text: 'hello', turnId: 't' })
  await $.turn.complete({ answer: '', durationMs: 1, isAborted: false, turnId: 's', reason: 'answer', agentId: 'a1' })
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([])
})

const MERGED = { state: 'MERGED', baseRefName: 'develop', headRefOid: 'head7', headRefName: 'feat/alpha' }
const STEP = 'feat/alpha-step-2'

test('a merge in the primary checkout moves to the base, deletes the branch, marks it and starts the retro', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: MERGED })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).toEqual(['git worktree prune', 'git fetch --prune', 'git fetch origin refs/pull/7/head', 'git merge-base --is-ancestor tip7 head7', 'git switch develop', 'git merge --ff-only origin/develop', 'git update-ref -d refs/heads/feat/alpha tip7', 'cleanup-containers repo feat/alpha'])
  expect(seen.submitted).toEqual([RETRO])
  expect(seen.toasts[0]).toContain('merged')

  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await runTitle(ui)).toBe('alpha  merged   PR 7')
  await ui.unmount()

  // The file still says done. The retro's turn ends, so the session is idle and a poll that
  // still watched would see MERGED and clean up again.
  const cleanup = seen.commands.length
  await $.turn.complete({ answer: '', durationMs: 1, isAborted: false, turnId: 't', reason: 'answer' })
  await clock.advance(2 * TWO_MINUTES)
  expect(seen.commands.length).toBe(cleanup)
  expect(seen.submitted).toEqual([RETRO])
  const after = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await runTitle(after)).toBe('alpha  merged   PR 7')
  await after.unmount()
})

test('a merged PR from a branch other than feat/<feature> moves off that branch and deletes it, not feat/<feature>', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: { ...MERGED, headRefName: STEP }, head: STEP, branch: STEP })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).toEqual(['git worktree prune', 'git fetch --prune', 'git fetch origin refs/pull/7/head', 'git merge-base --is-ancestor tip7 head7', 'git switch develop', 'git merge --ff-only origin/develop', `git update-ref -d refs/heads/${STEP} tip7`, `cleanup-containers repo ${STEP}`])
  expect(seen.commands).not.toContain('git update-ref -d refs/heads/feat/alpha tip7')
  expect(seen.toasts.at(-1)).toContain(`${STEP} is deleted`)
  expect(seen.submitted).toEqual([RETRO])
})

test('a merged PR whose branch is gone already deletes nothing, claims no deletion, and starts the retro', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: { ...MERGED, headRefName: STEP }, noBranch: true, head: 'develop' })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).toEqual(['git worktree prune', 'git fetch --prune', `cleanup-containers repo ${STEP}`])
  expect(seen.toasts.at(-1)).toContain(`${STEP} was gone already`)
  expect(seen.toasts.join('\n')).not.toContain('deleted')
  expect(seen.submitted).toEqual([RETRO])
})

test('gh naming no head branch falls back to feat/<feature>', async ($, on) => {
  const { headRefName: _, ...noName } = MERGED
  const { clock, seen, own } = setup(on, { file: DONE, pr: noName })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).toContain('git update-ref -d refs/heads/feat/alpha tip7')
  expect(seen.toasts.at(-1)).toContain('feat/alpha is deleted')
  expect(seen.submitted).toEqual([RETRO])
})

test('a merge deletes the branch on origin too, once origin\'s tip is in the PR', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: MERGED, remote: true })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).toEqual(['git worktree prune', 'git fetch --prune', 'git fetch origin refs/pull/7/head', 'git merge-base --is-ancestor tip7 head7', 'git switch develop', 'git merge --ff-only origin/develop', 'git update-ref -d refs/heads/feat/alpha tip7', 'git merge-base --is-ancestor rtip7 head7', 'git push --force-with-lease=refs/heads/feat/alpha:rtip7 origin :refs/heads/feat/alpha', 'cleanup-containers repo feat/alpha'])
  expect(seen.toasts.at(-1)).toContain('origin/feat/alpha is deleted too')
  expect(seen.submitted).toEqual([RETRO])
})

test('origin\'s branch with commits the merged PR lacks stays, and the cleanup still finishes', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: MERGED, remote: true, exitCodes: { 'git merge-base --is-ancestor rtip7': 1 } })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).not.toContain('git push --force-with-lease=refs/heads/feat/alpha:rtip7 origin :refs/heads/feat/alpha')
  expect(seen.commands).toContain('git update-ref -d refs/heads/feat/alpha tip7')
  expect(seen.toasts.at(-1)).toContain('origin/feat/alpha has commits the merged PR does not')
  expect(seen.submitted).toEqual([RETRO])
})

test('origin\'s branch is deleted only under a lease on the tip that was checked, never by its name alone', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: MERGED, remote: true })
  await own($)
  await clock.advance(TWO_MINUTES)
  const pushes = seen.commands.filter(line => line.startsWith('git push'))
  expect(pushes).toEqual(['git push --force-with-lease=refs/heads/feat/alpha:rtip7 origin :refs/heads/feat/alpha'])
})

test('origin\'s branch that moved after the check stays: the lease is refused, the toast says so and the cleanup still finishes', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: MERGED, remote: true, failing: ['git push --force-with-lease'] })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands.filter(line => line.startsWith('git push'))).toHaveLength(1)
  expect(seen.toasts.at(-1)).toContain('origin/feat/alpha was not deleted')
  expect(seen.toasts.at(-1)).not.toContain('is deleted too')
  expect(seen.submitted).toEqual([RETRO])
})

test('a local branch that got a commit after the check stays: git refuses the delete at the old tip, and no retro starts', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: MERGED, remote: true, failing: ['git update-ref -d'] })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).toContain('git update-ref -d refs/heads/feat/alpha tip7')
  expect(seen.commands.some(line => line.startsWith('git branch -D') || line.startsWith('git branch -d'))).toBe(false)
  expect(seen.commands.some(line => line.startsWith('git push'))).toBe(false)
  expect(seen.commands.some(line => line.startsWith('cleanup-containers'))).toBe(false)
  expect(seen.submitted).toEqual([])
})

test('a branch another worktree still has checked out is not deleted under it', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: MERGED, worktrees: 'worktree /repo\n\nworktree /elsewhere\nHEAD 2\nbranch refs/heads/feat/alpha\n' })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands.some(line => line.startsWith('git update-ref'))).toBe(false)
  expect(seen.submitted).toEqual([])
})

test('containers that only share the branch\'s name and carry no label are named in the toast as left alone', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: MERGED, leftAlone: 'cleanup-containers: left alone, no label says they are of feat/alpha: repo-feat-alpha-cache\n' })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.toasts.at(-1)).toContain('left alone, no label says they are of feat/alpha: repo-feat-alpha-cache')
  expect(seen.submitted).toEqual([RETRO])
})

test('origin\'s branch stays when the PR head is unknown, and the toast says it could not be checked', async ($, on) => {
  const { headRefOid: _, ...noHead } = MERGED
  const { clock, seen, own } = setup(on, { file: DONE, pr: noHead, remote: true, noBranch: true, head: 'develop' })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands.some(line => line.startsWith('git merge-base'))).toBe(false)
  expect(seen.commands).not.toContain('git push --force-with-lease=refs/heads/feat/alpha:rtip7 origin :refs/heads/feat/alpha')
  expect(seen.toasts.at(-1)).toContain('origin/feat/alpha stays')
  expect(seen.submitted).toEqual([RETRO])
})

test('a merge removes the containers named for the branch and counts them in the toast', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: MERGED, removed: 'repo-feat-alpha-db\nrepo-feat-alpha_default\n' })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).toContain('cleanup-containers repo feat/alpha')
  expect(seen.toasts.at(-1)).toContain('2 containers, networks or volumes of feat/alpha removed')
  expect(seen.submitted).toEqual([RETRO])
})

test('containers that cannot be removed do not stop the cleanup or the retro', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: MERGED, failing: ['cleanup-containers'] })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).toContain('git update-ref -d refs/heads/feat/alpha tip7')
  expect(seen.toasts.at(-1)).toContain('could not be removed')
  expect(seen.submitted).toEqual([RETRO])
})

test('a base that cannot fast-forward says so in the toast and the cleanup finishes', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: MERGED, failing: ['git merge --ff-only'] })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).toContain('git update-ref -d refs/heads/feat/alpha tip7')
  expect(seen.toasts[0]).toContain('could not fast-forward')
  expect(seen.submitted).toEqual([RETRO])
})

test('a merge in the session\'s own worktree detaches at the base and keeps the worktree', async ($, on) => {
  const { clock, seen, own } = setup(on, {
    file: DONE,
    pr: MERGED,
    toplevel: '/repo/.claude/worktrees/w',
    absoluteGitDir: '/repo/.git/worktrees/w',
  })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).toEqual(['git worktree prune', 'git fetch --prune', 'git fetch origin refs/pull/7/head', 'git merge-base --is-ancestor tip7 head7', 'git switch --detach origin/develop', 'git update-ref -d refs/heads/feat/alpha tip7', 'cleanup-containers repo feat/alpha'])
  expect(seen.toasts[0]).toContain('archiving the session removes it')
  expect(seen.commands).not.toContain(`git worktree remove ${WORKTREE}`)
})

test('a dirty tree skips all of it with one toast and retries at the next poll', async ($, on) => {
  const world: World = { file: DONE, pr: MERGED, dirty: true }
  const { clock, seen, own } = setup(on, world)
  await own($)
  await clock.advance(2 * TWO_MINUTES)
  expect(seen.commands).toEqual([])
  expect(seen.submitted).toEqual([])
  expect(seen.toasts.length).toBe(1)
  expect(seen.toasts[0]).toContain('clean tree')

  world.dirty = false
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([RETRO])
})

test('a running turn skips the cleanup with a toast', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: MERGED })
  await own($)
  await $.turn.start({ text: 'hello', turnId: 't' })
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).toEqual([])
  expect(seen.toasts[0]).toContain('idle')
})

test('local commits the PR did not carry keep the branch', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: MERGED, failing: ['git merge-base'] })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).toEqual(['git worktree prune', 'git fetch --prune', 'git fetch origin refs/pull/7/head', 'git merge-base --is-ancestor tip7 head7'])
  expect(seen.submitted).toEqual([])
  expect(seen.toasts[0]).toContain('stays')
})

test('a PR head git does not know is a failure that retries, not local commits', async ($, on) => {
  const world: World = { file: DONE, pr: MERGED, exitCodes: { 'git merge-base': 128 } }
  const { clock, seen, own } = setup(on, world)
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).toEqual(['git worktree prune', 'git fetch --prune', 'git fetch origin refs/pull/7/head', 'git merge-base --is-ancestor tip7 head7'])
  expect(seen.toasts[0]).toContain('retrying')
  expect(seen.submitted).toEqual([])
  world.exitCodes = {}
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([RETRO])
})

test('a failed step stops the cleanup before the branch goes, and it retries', async ($, on) => {
  const world: World = { file: DONE, pr: MERGED, failing: ['git switch'] }
  const { clock, seen, own } = setup(on, world)
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).not.toContain('git update-ref -d refs/heads/feat/alpha tip7')
  expect(seen.submitted).toEqual([])
  world.failing = []
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).toContain('git update-ref -d refs/heads/feat/alpha tip7')
  expect(seen.submitted).toEqual([RETRO])
})

test('a PR closed and reopened is still watched: one toast, one send-back, one cleanup', async ($, on) => {
  const world: World = { file: DONE, pr: { state: 'CLOSED' } }
  const { clock, seen, own } = setup(on, world)
  await own($)
  await clock.advance(2 * TWO_MINUTES)
  expect(seen.toasts.filter(text => text.includes('closed'))).toHaveLength(1)
  world.pr = { state: 'OPEN', comments: [OWNER_COMMENT] }
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([SEND_BACK])
  await $.turn.complete(TURN_END)
  world.pr = MERGED
  await clock.advance(2 * TWO_MINUTES)
  expect(seen.submitted).toEqual([SEND_BACK, RETRO])
  expect(seen.commands.filter(line => line === 'git update-ref -d refs/heads/feat/alpha tip7')).toHaveLength(1)
})

test('a refused queue start puts the feature back', async ($, on) => {
  const { clock, seen } = setup(on, { drops: 1 })
  await start($)
  const args = { command: 'kitsune:queue', origin: { kind: 'composer' }, presentation: { isFullscreen: false, columns: 80 } } as const
  await $.command.run({ ...args, args: 'alpha' })
  await clock.advance(10)
  expect(seen.submitted.length).toBe(1)
  expect((await $.command.run({ ...args, args: '' })).text).toContain('alpha')
})

test('a session that moves to another repo leaves the old repo\'s watch alone, and picks it up again on return', async ($, on) => {
  const world: World = { file: DONE, filePath: '/repo/.git/ranger/pipeline.json', pr: { state: 'OPEN', comments: [OWNER_COMMENT] } }
  const { clock, seen, own } = setup(on, world)
  await own($)
  world.cwd = '/other'
  world.toplevel = '/other'
  world.absoluteGitDir = '/other/.git'
  world.commonDir = '/other/.git'
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([])

  world.cwd = '/repo'
  world.toplevel = '/repo'
  world.absoluteGitDir = '/repo/.git'
  world.commonDir = '/repo/.git'
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([SEND_BACK])
})

test('a worktree move in the same repo reads the pipeline file of the new git dir', async ($, on) => {
  const world: World = { file: DONE, filePath: '/repo/.git/worktrees/w1/ranger/pipeline.json' }
  const { clock } = setup(on, world)
  await start($)
  const before = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await runTitle(before)).toBeUndefined()
  await before.unmount()

  world.cwd = '/repo/.claude/worktrees/w1'
  world.toplevel = '/repo/.claude/worktrees/w1'
  world.absoluteGitDir = '/repo/.git/worktrees/w1'
  await clock.advance(10000)
  const after = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await runTitle(after)).toBe('alpha  done   PR 7')
  await after.unmount()
})

test('a comment waits when the session is on an unrelated branch, and starts once it is on the base', async ($, on) => {
  const world: World = { file: DONE, pr: { state: 'OPEN', baseRefName: 'develop', comments: [OWNER_COMMENT] }, head: 'feat/other' }
  const { clock, seen, own } = setup(on, world)
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([])
  expect(seen.toasts[0]).toContain('feat/other')

  world.head = 'develop'
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([SEND_BACK])
})

test('a comment on a PR from a branch other than feat/<feature> starts the send-back while the session is on that branch', async ($, on) => {
  const world: World = { file: DONE, pr: { state: 'OPEN', baseRefName: 'develop', headRefName: STEP, comments: [OWNER_COMMENT] }, head: STEP }
  const { clock, seen, own } = setup(on, world)
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.toasts.join('\n')).not.toContain('waits')
  expect(seen.submitted).toEqual([SEND_BACK])
})

test('a PR branch checked out in another worktree makes the comment wait, though feat/<feature> is free', async ($, on) => {
  const held = `worktree /repo\nHEAD 1\nbranch refs/heads/develop\n\nworktree ${WORKTREE}\nHEAD 2\nbranch refs/heads/${STEP}\n`
  const world: World = { file: DONE, pr: { state: 'OPEN', baseRefName: 'develop', headRefName: STEP, comments: [OWNER_COMMENT] }, head: STEP, worktrees: held }
  const { clock, seen, own } = setup(on, world)
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([])
  expect(seen.toasts[0]).toContain(WORKTREE)
})

const finished = { state: 'OPEN', comments: [OWNER_COMMENT] }

test('a session that never spawned the run\'s agents acts on nothing, though it sees the file', async ($, on) => {
  const world: World = { file: DONE, pr: finished }
  const { clock, seen } = setup(on, world)
  await start($)
  await clock.advance(TWO_MINUTES)
  world.pr = MERGED
  await clock.advance(TWO_MINUTES)
  expect(seen.views).toEqual([])
  expect(seen.submitted).toEqual([])
  expect(seen.commands).toEqual([])
})

test('an Agent call of another type does not make the run this session\'s', async ($, on) => {
  const { clock, seen } = setup(on, { file: { ...DONE, stage: 'build' }, pr: finished })
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'look', prompt: 'p', subagent_type: 'Explore' })
  await clock.advance(TWO_MINUTES)
  expect(seen.views).toEqual([])
})

test('a kitsune agent spawned while the file only names a finished run does not claim that run', async ($, on) => {
  const { clock, seen } = setup(on, { file: DONE, pr: MERGED })
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'look', prompt: 'p', subagent_type: 'kitsune:reviewer' })
  await clock.advance(TWO_MINUTES)
  expect(seen.views).toEqual([])
  expect(seen.commands).toEqual([])
})

test('a kitsune agent spawned beside a run file more than 6 hours old does not claim that run', async ($, on) => {
  const old = { ...DONE, stage: 'ship', started: '2026-10-30T05:59:00.000Z' }
  const { clock, seen } = setup(on, { file: old, pr: finished })
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'build', prompt: 'p', subagent_type: 'kitsune:builder' })
  await clock.advance(TWO_MINUTES)
  expect(seen.views).toEqual([])
  expect(seen.submitted).toEqual([])
})

test('a PR number that arrives after the claim starts the watch', async ($, on) => {
  const file = { feature: 'alpha', stage: 'ship', started: DONE.started }
  const world: World = { file, pr: finished }
  const { clock, seen } = setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'ship', prompt: 'p', subagent_type: 'kitsune:shipper' })
  world.file = DONE
  await clock.advance(TWO_MINUTES)
  expect(seen.views).toEqual(['7'])
  expect(seen.submitted).toEqual([SEND_BACK])
})

test('a stale file with a lower PR number leaves the watch on the newer PR', async ($, on) => {
  const world: World = { file: { ...DONE, prNumber: 9 }, pr: { state: 'OPEN' } }
  const { clock, seen, own } = setup(on, world)
  await own($)
  world.file = DONE
  await clock.advance(TWO_MINUTES)
  expect(seen.views).toEqual(['9'])
})

const comment = (minute: number) => ({ state: 'OPEN', comments: [{ ...OWNER_COMMENT, createdAt: `2026-10-30T12:0${minute}:00Z` }] })

test('after three send-backs a comment gets a toast and no run, and the merge is still seen', async ($, on) => {
  const world: World = { file: DONE, pr: comment(1) }
  const { clock, seen, own } = setup(on, world)
  await own($)
  for (const minute of [1, 2, 3]) {
    world.pr = comment(minute)
    await clock.advance(TWO_MINUTES)
    await $.turn.complete({ answer: '', durationMs: 1, isAborted: false, turnId: 't', reason: 'answer' })
  }
  expect(seen.submitted).toEqual([SEND_BACK, SEND_BACK, SEND_BACK])

  world.pr = comment(4)
  await clock.advance(2 * TWO_MINUTES)
  expect(seen.submitted.length).toBe(3)
  expect(seen.toasts.filter(toast => toast.includes('3 send-backs')).length).toBe(1)

  world.pr = MERGED
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted.at(-1)).toBe(RETRO)
  expect(seen.submitted.length).toBe(4)
})

// A first run up to its ship, in one main turn: the shipper has reported and the file says done with PR 7. The run then
// starts its own send-back in the same turn: the file gets a new `started` and a builder works.
const ownSendBack = async ($: Engine, on: On, briefThrough: string) => {
  const world: World = { file: { feature: 'alpha', stage: 'ship', started: at('11:00'), stages: [entry('build', '11:00', '11:20'), entry('ship', '11:20')] }, pr: { state: 'OPEN' }, agentIds: ['s1', 'f1'] }
  const { clock, seen } = setup(on, world)
  await start($)
  await $.turn.start({ text: 'run the pipeline', turnId: 'main' })
  await $.tool.call({ tool: 'Agent', description: 'ship', prompt: 'p', subagent_type: 'kitsune:shipper' })
  world.file = { ...DONE, stages: [entry('build', '11:00', '11:20'), entry('ship', '11:20', '11:25')] }
  await clock.advance(5000)
  const file = { ...DONE, started: at('12:00'), ownSendBack: true, briefThrough }
  world.file = { ...file, stage: 'fix', stages: [entry('fix', '12:00')] }
  await clock.advance(5000)
  await $.tool.call({ tool: 'Agent', description: 'fix', prompt: 'p', subagent_type: 'kitsune:builder' })
  const complete = (turnId: string) => $.turn.complete({ answer: '', durationMs: 1, isAborted: false, turnId, reason: 'answer' })
  const end = async (): Promise<void> => {
    world.file = { ...file, stages: [entry('fix', '12:00', '12:01'), entry('ship', '12:01', '12:02')] }
    await clock.advance(5000)
    await complete('main')
  }
  return { world, clock, seen, complete, end }
}

test('a send-back the run starts itself submits nothing in its turn and does not count: three comments after it still start one each, the fourth none', async ($, on) => {
  const { world, clock, seen, complete, end } = await ownSendBack($, on, at('11:25'))
  world.pr = comment(1)
  await clock.advance(TWO_MINUTES)
  expect(seen.views.length).toBeGreaterThan(0)
  expect(seen.submitted).toEqual([])

  await end()
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([SEND_BACK])
  for (const minute of [2, 3]) {
    await complete('t')
    world.pr = comment(minute)
    await clock.advance(TWO_MINUTES)
  }
  expect(seen.submitted).toEqual([SEND_BACK, SEND_BACK, SEND_BACK])

  await complete('t')
  world.pr = comment(4)
  await clock.advance(2 * TWO_MINUTES)
  expect(seen.submitted.length).toBe(3)
  expect(seen.toasts.filter(toast => toast.includes('3 send-backs')).length).toBe(1)
})

test('a comment the brief of the run\'s own send-back read starts no send-back after it', async ($, on) => {
  const { world, clock, seen, end } = await ownSendBack($, on, at('12:01'))
  world.pr = comment(1)
  await end()
  await clock.advance(2 * TWO_MINUTES)
  expect(seen.submitted).toEqual([])
  expect(seen.views.length).toBeGreaterThan(0)
})

test('a refused send-back is not lost and does not count against the cap', async ($, on) => {
  const world: World = { file: DONE, pr: comment(1), drops: 1 }
  const { clock, seen, own } = setup(on, world)
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([SEND_BACK])
  // The same comment again: lastSeenAt was put back.
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([SEND_BACK, SEND_BACK])
  await $.turn.complete({ answer: '', durationMs: 1, isAborted: false, turnId: 't', reason: 'answer' })
  // Two more fit under the cap of three, because the refused one was not counted.
  for (const minute of [2, 3]) {
    world.pr = comment(minute)
    await clock.advance(TWO_MINUTES)
    await $.turn.complete({ answer: '', durationMs: 1, isAborted: false, turnId: 't', reason: 'answer' })
  }
  expect(seen.submitted.length).toBe(4)
})

test('a refused retro stays owed, and the next poll sends it without cleaning up twice', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: MERGED, drops: 1 })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([RETRO])
  const cleanup = seen.commands.length

  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([RETRO, RETRO])
  expect(seen.commands.length).toBe(cleanup)

  await $.turn.complete({ answer: '', durationMs: 1, isAborted: false, turnId: 't', reason: 'answer' })
  await clock.advance(2 * TWO_MINUTES)
  expect(seen.submitted).toEqual([RETRO, RETRO])
  expect(seen.commands.length).toBe(cleanup)
})

// The session ran the pipeline in a worktree, then moved back to the primary checkout.
const ranInWorktree = (fields: Partial<World> = {}): World => ({
  file: DONE,
  filePath: `/repo/.git/worktrees/w/ranger/pipeline.json`,
  cwd: WORKTREE,
  toplevel: WORKTREE,
  absoluteGitDir: '/repo/.git/worktrees/w',
  pr: MERGED,
  head: 'main',
  ...fields,
})
const backToPrimary = (world: World): void => {
  world.cwd = '/repo'
  world.toplevel = '/repo'
  world.absoluteGitDir = '/repo/.git'
}

test('a session that left the run\'s worktree removes it before the branch', async ($, on) => {
  const world = ranInWorktree({ pr: { state: 'OPEN' } })
  const { clock, seen, own } = setup(on, world)
  await own($)
  backToPrimary(world)
  world.pr = MERGED
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).toEqual([
    'git worktree prune',
    'git fetch --prune',
    'git fetch origin refs/pull/7/head',
    'git merge-base --is-ancestor tip7 head7',
    `git worktree remove ${WORKTREE}`,
    'git update-ref -d refs/heads/feat/alpha tip7',
    'cleanup-containers repo feat/alpha',
  ])
  expect(seen.submitted).toEqual([RETRO])
})

test('a worktree that moved to another branch is not removed, and the run\'s branch still goes', async ($, on) => {
  const world = ranInWorktree({ pr: { state: 'OPEN' }, otherWorktreeBranch: 'fix/other' })
  const { clock, seen, own } = setup(on, world)
  await own($)
  backToPrimary(world)
  world.pr = MERGED
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).toEqual([
    'git worktree prune',
    'git fetch --prune',
    'git fetch origin refs/pull/7/head',
    'git merge-base --is-ancestor tip7 head7',
    'git update-ref -d refs/heads/feat/alpha tip7',
    'cleanup-containers repo feat/alpha',
  ])
  expect(seen.toasts[0]).toContain('stays')
  expect(seen.submitted).toEqual([RETRO])
})

test('a merged PR from another branch leaves a worktree still on feat/<feature> alone', async ($, on) => {
  const world = ranInWorktree({ pr: { state: 'OPEN' }, branch: STEP })
  const { clock, seen, own } = setup(on, world)
  await own($)
  backToPrimary(world)
  world.pr = { ...MERGED, headRefName: STEP }
  await clock.advance(TWO_MINUTES)
  expect(seen.commands.some(line => line.startsWith('git worktree remove'))).toBe(false)
  expect(seen.commands).toContain(`git update-ref -d refs/heads/${STEP} tip7`)
  expect(seen.toasts.join('\n')).toContain(`${WORKTREE} is on another branch, so it stays.`)
})

test('a vanished worktree folder does not stop the cleanup', async ($, on) => {
  const world = ranInWorktree({ pr: { state: 'OPEN' }, vanished: true })
  const { clock, seen, own } = setup(on, world)
  await own($)
  backToPrimary(world)
  world.pr = MERGED
  await clock.advance(TWO_MINUTES)
  expect(seen.commands[0]).toBe('git worktree prune')
  expect(seen.commands).toContain('git update-ref -d refs/heads/feat/alpha tip7')
  expect(seen.commands).not.toContain(`git worktree remove ${WORKTREE}`)
  expect(seen.submitted).toEqual([RETRO])
})

test('a vanished worktree folder does not hold back a send-back', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: finished, vanished: true })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).toContain('git worktree prune')
  expect(seen.submitted).toEqual([SEND_BACK])
})

const TURN_END = { answer: '', durationMs: 1, isAborted: false, turnId: 't', reason: 'answer' } as const

test('a new PR for the same feature starts a new watch with a fresh count and a fresh time', async ($, on) => {
  const world: World = { file: DONE, pr: comment(1) }
  const { clock, seen, own } = setup(on, world)
  await own($)
  for (const minute of [1, 2, 3]) {
    world.pr = comment(minute)
    await clock.advance(TWO_MINUTES)
    await $.turn.complete(TURN_END)
  }
  // The cap is reached and lastSeenAt moves to the comment of 12:04.
  world.pr = comment(4)
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted.length).toBe(3)

  // A comment of 12:02 on the new PR is older than that time and newer than the run.
  world.file = { ...DONE, prNumber: 9 }
  world.pr = comment(2)
  await clock.advance(TWO_MINUTES)
  expect(seen.views.at(-1)).toBe('9')
  expect(seen.submitted).toEqual([SEND_BACK, SEND_BACK, SEND_BACK, SEND_BACK])
})

test('a same-slug file in another repo does not move the watch there', async ($, on) => {
  const world: World = { file: DONE, filePath: '/repo/.git/ranger/pipeline.json', pr: MERGED }
  const { clock, seen, own } = setup(on, world)
  await own($)
  world.cwd = '/other'
  world.toplevel = '/other'
  world.absoluteGitDir = '/other/.git'
  world.commonDir = '/other/.git'
  world.filePath = '/other/.git/ranger/pipeline.json'
  await clock.advance(2 * TWO_MINUTES)
  expect(seen.views).toEqual([])
  expect(seen.commands).toEqual([])
  expect(seen.submitted).toEqual([])
})

test('a file that still names an active run holds the cleanup although the session is idle', async ($, on) => {
  const file = { ...DONE, stage: 'review', started: '2026-10-30T11:59:00.000Z' }
  const { clock, seen, own } = setup(on, { file, pr: MERGED })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).toEqual([])
  expect(seen.submitted).toEqual([])
  expect(seen.toasts[0]).toContain('run of alpha')
})

test('a failed git status is not a clean tree', async ($, on) => {
  const world: World = { file: DONE, pr: MERGED, failing: ['git status'] }
  const { clock, seen, own } = setup(on, world)
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).toEqual([])
  expect(seen.submitted).toEqual([])
  expect(seen.toasts[0]).toContain('clean tree')
})

test('a branch Max deleted by hand is not fetched, checked or deleted, and the retro still starts', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: MERGED, noBranch: true, head: 'main' })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).toEqual(['git worktree prune', 'git fetch --prune', 'cleanup-containers repo feat/alpha'])
  expect(seen.submitted).toEqual([RETRO])
})

test('a branch that will not delete leaves the run unmarked, and the retro waits for the retry', async ($, on) => {
  const world: World = { file: DONE, pr: MERGED, failing: ['git update-ref -d'] }
  const { clock, seen, own } = setup(on, world)
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([])
  expect(seen.toasts[0]).toContain('retrying')
  world.failing = []
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([RETRO])
})

test('a poll that comes while the last one waits on gh does not start a second', async ($, on) => {
  const world: World = { file: DONE, pr: MERGED, holdGh: true }
  const { clock, seen, gate, own } = setup(on, world)
  await own($)
  await clock.advance(TWO_MINUTES)
  await clock.advance(TWO_MINUTES)
  expect(seen.views).toEqual(['7'])
  world.holdGh = false
  gate.releaseGh()
  await clock.advance(10)
  expect(seen.submitted).toEqual([RETRO])
})

test('an interrupted run does not keep the queue and the watch from the next feature', async ($, on) => {
  const interrupted = { feature: 'alpha', stage: 'build', started: '2026-10-30T11:59:00.000Z' }
  const world: World = { file: interrupted, pr: { state: 'OPEN', comments: [OWNER_COMMENT] }, head: 'feat/beta' }
  const { clock, seen, own } = setup(on, world)
  await own($)
  const beta = { ...DONE, feature: 'beta' }
  world.file = { ...beta, stage: 'ship' }
  await $.tool.call({ tool: 'Agent', description: 'ship', prompt: 'p', subagent_type: 'kitsune:shipper' })
  world.file = beta
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual(['Run the kitsune pipeline send-back for the feature beta.'])
})

test('a merge stays merged in the pane when the file says the last send-back stopped', async ($, on) => {
  const { clock, own } = setup(on, { file: { ...DONE, stage: 'stopped' }, pr: MERGED })
  await own($)
  await clock.advance(TWO_MINUTES)
  await clock.advance(10000)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await runTitle(ui)).toBe('alpha  merged   PR 7')
  await ui.unmount()
})

test('an Agent call from a subagent claims no run', async ($, on) => {
  const { clock, seen } = setup(on, { file: { ...DONE, stage: 'ship' }, pr: finished })
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'ship', prompt: 'p', subagent_type: 'kitsune:shipper', agentId: 'a1' } as never)
  await clock.advance(TWO_MINUTES)
  expect(seen.views).toEqual([])
})

test('the by-hand retro claims no run', async ($, on) => {
  const { clock, seen } = setup(on, { file: { ...DONE, stage: 'fix', started: '2026-10-30T11:59:00.000Z' }, pr: MERGED })
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'retro', prompt: 'p', subagent_type: 'kitsune:retro' })
  await clock.advance(TWO_MINUTES)
  expect(seen.views).toEqual([])
})

test('two new comments in newest-first order start one send-back, not two', async ($, on) => {
  const inline = [
    { user: { login: 'max-ranger' }, body: 'b', created_at: '2026-10-30T12:03:00Z' },
    { user: { login: 'max-ranger' }, body: 'a', created_at: '2026-10-30T12:01:00Z' },
  ]
  const { clock, seen, own } = setup(on, { file: DONE, pr: { state: 'OPEN' }, inline })
  await own($)
  await clock.advance(TWO_MINUTES)
  await $.turn.complete(TURN_END)
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([SEND_BACK])
})

for (const failing of ['git status', 'git worktree list']) {
  test(`a failed ${failing} is not a free tree for a send-back`, async ($, on) => {
    const { clock, seen, own } = setup(on, { file: DONE, pr: { state: 'OPEN', comments: [OWNER_COMMENT] }, failing: [failing] })
    await own($)
    await clock.advance(2 * TWO_MINUTES)
    expect(seen.submitted).toEqual([])
  })
}

test('a send-back that stopped before writing a new brief does not run its comment again', async ($, on) => {
  const file = { ...DONE, briefThrough: '2026-10-30T12:01:00Z' }
  const comments = [{ ...OWNER_COMMENT, createdAt: '2026-10-30T12:02:00Z' }]
  const { clock, seen, own } = setup(on, { file, pr: { state: 'OPEN', comments } })
  await own($)
  await clock.advance(TWO_MINUTES)
  await $.turn.complete(TURN_END)
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([SEND_BACK])
})

test('another feature\'s briefThrough does not swallow this feature\'s comment', async ($, on) => {
  const world: World = { file: DONE, pr: { state: 'OPEN', comments: [OWNER_COMMENT] } }
  const { clock, seen, own } = setup(on, world)
  await own($)
  world.file = { ...DONE, feature: 'beta', briefThrough: '2026-10-30T12:30:00Z' }
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([SEND_BACK])
})

test('two watched runs with a comment each start one send-back per poll, the second after the first', async ($, on) => {
  const world: World = { file: DONE, pr: { state: 'OPEN', comments: [OWNER_COMMENT] }, head: 'main' }
  const { clock, seen, own } = setup(on, world)
  await own($)
  const beta = { ...DONE, feature: 'beta', prNumber: 9 }
  world.file = { ...beta, stage: 'ship' }
  await $.tool.call({ tool: 'Agent', description: 'ship', prompt: 'p', subagent_type: 'kitsune:shipper' })
  world.file = beta
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([SEND_BACK])
  await $.turn.complete(TURN_END)
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([SEND_BACK, 'Run the kitsune pipeline send-back for the feature beta.'])
})

test('a retro that was refused waits for the running turn to end', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: MERGED, drops: 1 })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([RETRO])
  await $.turn.start({ text: 'hello', turnId: 't' })
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([RETRO])
  await $.turn.complete(TURN_END)
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted).toEqual([RETRO, RETRO])
})

test('a worktree that will not remove keeps the branch and the retro back', async ($, on) => {
  const world = ranInWorktree({ pr: { state: 'OPEN' }, failing: ['git worktree remove'] })
  const { clock, seen, own } = setup(on, world)
  await own($)
  backToPrimary(world)
  world.pr = MERGED
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).toContain(`git worktree remove ${WORKTREE}`)
  expect(seen.commands).not.toContain('git update-ref -d refs/heads/feat/alpha tip7')
  expect(seen.submitted).toEqual([])
})

test('a run started in the primary checkout never has that checkout removed as a worktree', async ($, on) => {
  const world: World = { file: DONE, pr: { state: 'OPEN' }, head: 'main' }
  const { clock, seen, own } = setup(on, world)
  await own($)
  world.cwd = WORKTREE
  world.toplevel = WORKTREE
  world.absoluteGitDir = '/repo/.git/worktrees/w'
  world.pr = MERGED
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).toContain('git update-ref -d refs/heads/feat/alpha tip7')
  expect(seen.commands.some(line => line.startsWith('git worktree remove'))).toBe(false)
})

test('a merged PR without a head commit keeps the branch and starts no retro', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: { state: 'MERGED', baseRefName: 'develop' } })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).not.toContain('git update-ref -d refs/heads/feat/alpha tip7')
  expect(seen.submitted).toEqual([])
  expect(seen.toasts[0]).toContain('stays')
})

test('a subagent ending its turn starts no queued feature, the main session\'s turn does', async ($, on) => {
  const world: World = { file: { feature: 'beta', stage: 'build', started: '2026-10-30T11:59:00.000Z' } }
  const { seen } = setup(on, world)
  await start($)
  const queued = await $.command.run({ command: 'kitsune:queue', args: 'gamma', origin: { kind: 'composer' }, presentation: { isFullscreen: false, columns: 80 } })
  expect(queued.text).toContain('behind beta')
  world.file = { feature: 'beta', stage: 'done', started: '2026-10-30T11:59:00.000Z' }
  await $.turn.complete({ ...TURN_END, agentId: 'a1' })
  expect(seen.submitted).toEqual([])
  await $.turn.complete(TURN_END)
  expect(seen.submitted).toEqual(['Run the kitsune pipeline skill for the feature gamma.'])
})

// A pane the engine leaves undrawn, with a run live. The terminal's band draws that run, so only the other surfaces say
// that /kitsune opens the pane.
const UNDRAWN = 'unasked panes need 144 columns, the terminal has 100'
const BUILDING = { feature: 'alpha', stage: 'build', started: '2026-10-30T11:59:00.000Z' }

for (const surface of ['desktop', 'vscode', 'mobile'] as const) {
  test(`on ${surface}, a pane the engine leaves undrawn says once per run that /kitsune opens it`, async ($, on) => {
    const { clock, seen } = setup(on, { file: BUILDING, unplaced: UNDRAWN, surfaces: [surface] })
    await $.session.start({ cwd: '/repo', surface, isInteractive: true })
    await clock.advance(20000)
    expect(seen.opened).toEqual(['kitsune'])
    expect(seen.toasts.filter(text => text.includes('/kitsune opens it'))).toHaveLength(1)
    expect(seen.toasts[0]).toContain(UNDRAWN)
  })
}

test('on a session drawn on the terminal alone, a pane the engine leaves undrawn gets no toast while a run is live, since the band draws the run', async ($, on) => {
  const { clock, seen } = setup(on, { file: BUILDING, unplaced: UNDRAWN, surfaces: ['terminal'] })
  await start($)
  await clock.advance(20000)
  expect(seen.opened).toEqual(['kitsune'])
  expect(seen.toasts).toEqual([])
  expect(await bandNow($)).toHaveLength(6)
})

// A phone attached later has no band, so the session's first surface says nothing about it.
test('on the terminal with a phone attached, a pane the engine leaves undrawn says once per run that /kitsune opens it', async ($, on) => {
  const { clock, seen } = setup(on, { file: BUILDING, unplaced: UNDRAWN, surfaces: ['terminal', 'mobile'] })
  await start($)
  await clock.advance(20000)
  expect(seen.opened).toEqual(['kitsune'])
  expect(seen.toasts.filter(text => text.includes('/kitsune opens it'))).toHaveLength(1)
})

test('on the terminal, a surface list that cannot be read keeps the toast for an undrawn pane', async ($, on) => {
  const { clock, seen } = setup(on, { file: BUILDING, unplaced: UNDRAWN, surfaces: 'fail' })
  await start($)
  await clock.advance(20000)
  expect(seen.opened).toEqual(['kitsune'])
  expect(seen.toasts.filter(text => text.includes('/kitsune opens it'))).toHaveLength(1)
})

test('a surface list that never answers while a run is live and its pane waits undrawn holds neither the session start nor the poll: the band moves to the next stage', async ($, on) => {
  const world: World = { file: REVIEW_RUN, unplaced: UNDRAWN }
  const { clock, seen } = setup(on, world)
  // A read of the surface list never answers.
  on('session.surfaces', () => new Promise<never>(() => undefined))
  // The start opens the pane for the live run. The engine leaves it undrawn, so the toast asks for the surfaces. A start
  // that waited for them would leave this await open until the test kit's own limit.
  await start($)
  expect(seen.opened).toEqual(['kitsune'])
  world.file = VERIFY_RUN
  await clock.advance(5000)
  expect(await bandNow($)).toEqual(['alpha  running   20m', 'shape ✔', 'build ✔ 10m', 'review ✔ 5m', 'verify 5m', 'ship'])
  // Nothing said the session is on the terminal alone, and nothing said it is not: no toast either way.
  expect(seen.toasts).toEqual([])
})

// A turn end's sync and the poll's sync can both find a run new and reach the open together. A prompt's sync opens no pane.
test('a turn end and a poll that reach the open for the same new run while the first read is held give one open and one toast for the new run', async ($, on) => {
  let armed = false
  let release = (): void => {}
  const hold = new Promise<void>(resolve => (release = resolve))
  let held = false
  on('state.get', async ($, e, next) => {
    const answer = await next(e)
    if (armed && !held && (e as { key?: string }).key === 'opened') {
      held = true
      await hold
    }
    return answer
  })
  const world: World = { file: BUILDING, unplaced: UNDRAWN, surfaces: ['desktop'] }
  const { clock, seen } = setup(on, world)
  await $.session.start({ cwd: '/repo', surface: 'desktop', isInteractive: true })
  expect(seen.opened).toEqual(['kitsune'])
  // The first run ends, its totals show, and a second run goes live before the turn end's sync reads the state.
  world.file = { ...BUILDING, stage: 'done' }
  await clock.advance(5000)
  world.file = { feature: 'beta', stage: 'build', started: '2026-10-30T12:00:30.000Z' }
  armed = true
  const ended = $.turn.complete(TURN_END)
  await clock.settle()
  expect(held).toBe(true)
  await clock.advance(5000)
  release()
  await ended
  await clock.settle()
  await clock.advance(5000)
  expect(seen.opened).toEqual(['kitsune', 'kitsune'])
  expect(seen.toasts.filter(text => text.includes('/kitsune opens it'))).toHaveLength(2)
})

test('a by-hand retro in the owning session ends the watch, so the mod sends no second retro', async ($, on) => {
  const world: World = { file: DONE, pr: { state: 'OPEN' }, noBranch: true, head: 'develop' }
  const { clock, seen, own } = setup(on, world)
  await own($)
  await $.tool.call({ tool: 'Agent', description: 'retro', prompt: 'Retro for the feature alpha, PR 7, merge commit m1.', subagent_type: 'kitsune:retro' })
  world.pr = MERGED
  await clock.advance(2 * TWO_MINUTES)
  expect(seen.submitted).toEqual([])
  expect(seen.commands).toEqual([])
})

// --- the panel polish

const ACTIVE_FIX = {
  feature: 'alpha',
  stage: 'fix',
  started: '2026-10-30T11:40:00.000Z',
  fixRounds: 1,
  stages: [
    { name: 'build', status: 'done', started: '2026-10-30T11:40:00.000Z', ended: '2026-10-30T11:52:00.000Z' },
    { name: 'fix', status: 'running', started: '2026-10-30T11:56:00.000Z' },
  ],
}

// --- reading the drawn pane

type Node = { type: string; key?: string; props?: Record<string, unknown>; children?: unknown[] }
type Found = { text: string; key?: string; props: Record<string, unknown>; children: unknown[] }
type Drawn = {
  find: (q: { type?: string; key?: string; text?: string | RegExp }) => Promise<Found | undefined>
  findAll: (q: { type?: string; key?: string; text?: string | RegExp }) => Promise<Found[]>
  drawn: () => Promise<unknown>
}

const textOf = (node: unknown): string => {
  if (typeof node === 'string') return node
  if (!node || typeof node !== 'object') return ''
  const element = node as Node
  // A Button with one string child carries it as its label.
  if (!element.children?.length && typeof element.props?.label === 'string') return element.props.label
  return (element.children ?? []).map(textOf).join('')
}

// Each row of an element in document order: an outermost Text or Button, as the text it shows.
const rowsOf = (node: unknown): string[] => {
  if (!node || typeof node !== 'object') return []
  const element = node as Node
  if (element.type === 'Text' || element.type === 'Button') return [textOf(element)]
  return (element.children ?? []).flatMap(rowsOf)
}

// A section's rows, its title first, or undefined when the section is not drawn.
const rows = async (ui: Drawn, key: string): Promise<string[] | undefined> => {
  const found = await ui.find({ key })
  return found ? rowsOf(found) : undefined
}

// A Text carries no key of its own, so a section's title is its first row.
const runTitle = async (ui: Drawn): Promise<string | undefined> => (await rows(ui, 'run'))?.[0]

// The first Text of a section's box, as drawn.
const firstText = async (ui: Drawn, key: string): Promise<Node | undefined> =>
  ((await ui.find({ key }))?.children ?? []).find((child): child is Node => typeof child === 'object' && (child as Node).type === 'Text')

// The header's word, the Text beside the icon.
const word = async (ui: Drawn): Promise<Node | undefined> => (((await ui.find({ key: 'header' }))?.children ?? []) as Node[]).find(child => child.type === 'Text' && textOf(child) !== '=^.^=')

// The run card's badge: the part of its title row drawn on a background.
const badge = async (ui: Drawn): Promise<Node | undefined> =>
  ((await firstText(ui, 'run'))?.children ?? []).find((child): child is Node => typeof child === 'object' && !!(child as Node).props?.backgroundColor)

// The stage bar's segments, each as its rows joined by ' | '.
const segments = async (ui: Drawn): Promise<string[]> => ((await ui.find({ key: 'stages' }))?.children ?? []).map(segment => rowsOf(segment).join(' | '))

// Every bar under an element: a Box whose one child is a Box with a background and a width. Its fill as width and tone.
const barsOf = (node: unknown): Array<{ width: unknown; tone: unknown; track: unknown }> => {
  if (!node || typeof node !== 'object') return []
  const element = node as Node
  const kids = (element.children ?? []).filter((child): child is Node => typeof child === 'object' && child !== null)
  const [fill] = kids
  if (element.type === 'Box' && kids.length === 1 && fill?.type === 'Box' && fill.props?.backgroundColor && fill.props?.width !== undefined && !(fill.children ?? []).length) {
    return [{ width: fill.props.width, tone: fill.props.backgroundColor, track: element.props?.backgroundColor }]
  }
  return kids.flatMap(barsOf)
}

const tiles = async (ui: Drawn): Promise<string[]> => ((await ui.find({ key: 'tiles' }))?.children ?? []).map(tile => rowsOf(tile).join(' | '))

// The time split's legend, its entries joined as the pane spaces them.
const legendOf = async (ui: Drawn): Promise<string> => rowsOf(await ui.find({ key: 'split/legend' })).join('   ')

// When a run ran as the title row says it, in the test machine's local time: each instant moved by that machine's
// own offset for it, then read as UTC. So the test holds in any time zone.
const MONTH = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
const localOf = (iso: string): { day: string; time: string } => {
  const ms = Date.parse(iso)
  const moved = new Date(ms - new Date(ms).getTimezoneOffset() * 60000)
  const pad = (n: number) => String(n).padStart(2, '0')
  return { day: `${MONTH[moved.getUTCMonth()]} ${moved.getUTCDate()}`, time: `${pad(moved.getUTCHours())}:${pad(moved.getUTCMinutes())}` }
}
const ran = (from: string, to: string): string => {
  const [start, end] = [localOf(from), localOf(to)]
  return start.day === end.day ? `${start.day} · ${start.time} to ${end.time}` : `${start.day} ${start.time} to ${end.day} ${end.time}`
}

const stateName = (e: unknown): string => {
  const { plugin, key, id } = e as { plugin: string; key: string; id?: string }
  return `${plugin}/${key}/${id ?? ''}`
}

// The record of the feature alpha, where the session in /repo keeps it.
const RECORD = '/repo/.git/ranger/run-logs/alpha.json'

// The session's own state, kept here so a test can start a second session on the same folder: the second store
// starts empty, as a new session's state does, while the files on disk stay.
// setup's state writes go to world.stores once this set it.
const sessionStores = (on: On, world: World): { first: () => void; second: () => void } => {
  const stores = (world.stores = { at: 0, maps: [new Map(), new Map()] })
  on('state.get', (_, e) => {
    const kept = stores.maps[stores.at]!.get(stateName(e))
    return { value: { value: kept?.value, version: kept?.version ?? 0 } } as never
  })
  return { first: () => (stores.at = 0), second: () => (stores.at = 1) }
}

// A turn's usage with all four kinds the engine reports.
const usage = (input: number, output: number, cacheRead: number, cacheWrite: number) =>
  ({ input_tokens: input, output_tokens: output, cache_read_input_tokens: cacheRead, cache_creation_input_tokens: cacheWrite, model: 'claude-opus-4-1' }) as const

// One whole turn, start and end, of the main conversation or of an agent.
const turn = async ($: Engine, turnId: string, used: ReturnType<typeof usage>, agentId?: string): Promise<void> => {
  await $.turn.start({ turnId, ...(agentId ? { agentId } : {}) } as never)
  await $.turn.complete({ ...TURN_END, turnId, ...(agentId ? { agentId } : {}), usage: used } as never)
}

const FEATURE = { text: '/kitsune:feature alpha', command: { name: 'kitsune:feature', args: 'alpha' } } as never

// The main conversation writes a file into the feature's spec folder, so the open shaping is for that feature.
const writeSpec = ($: Engine, feature = 'alpha', path = `/repo/docs/specs/${feature}/spec.md`) =>
  $.tool.call({ tool: 'Write', file_path: path, content: 'spec' } as never)

// The run history's agents as the mod last wrote them to its state: type, model, the entry it started under,
// its minutes once ended, its last tool and its status. The pane no longer draws the history, so the test reads the write.
const history = (): string[] =>
  (lastRuns as Array<{ stages: Array<{ name: string }>; agents: Array<{ type: string; model: string; entry: number; startedAt: number; endedAt?: number; lastTool: string; status: string }> }>).flatMap(run =>
    run.agents.map(agent =>
      [
        agent.type.replace(/^kitsune:/, ''),
        agent.model,
        run.stages[agent.entry]?.name ?? 'no entry',
        agent.endedAt !== undefined ? `${Math.floor((agent.endedAt - agent.startedAt) / 60000)}m` : '',
        agent.lastTool,
        agent.status,
      ]
        .filter(Boolean)
        .join(' · '),
    ),
  )

test('the first row is the icon on every surface, with a word beside it that says whether a run is on', async ($, on) => {
  const world: World = { file: DONE }
  const { clock } = setup(on, world)
  await start($)

  const terminal = await $.ui.mount({ ...PANE, surface: 'terminal' })
  const image = await terminal.find({ type: 'Image' })
  expect(image?.props).toMatchObject({ source: { png: ICON }, rows: 2, alt: 'Kitsune' })
  const idle = await word(terminal)
  expect(textOf(idle)).toBe('idle')
  expect(idle?.props?.dimColor).toBeUndefined()
  expect(await terminal.find({ type: 'Text', text: /\^\.\^/ })).toBeUndefined()
  await terminal.unmount()

  for (const surface of ['desktop', 'vscode', 'mobile'] as const) {
    const ui = await $.ui.mount({ ...PANE, surface })
    const svg = await ui.find({ type: 'Svg' })
    expect(svg?.props).toMatchObject({ alt: 'Kitsune', width: 32, height: 32 })
    expect(String(svg?.props.source)).toContain(`<image href="data:image/png;base64,${ICON}"`)
    expect(String(svg?.props.source)).toMatch(/^<svg [^>]*>.*<\/svg>$/)
    await ui.unmount()
  }

  world.file = { ...ACTIVE_FIX, started: '2026-10-30T11:58:00.000Z' }
  await clock.advance(5000)
  for (const surface of ['terminal', 'desktop'] as const) {
    const ui = await $.ui.mount({ ...PANE, surface })
    const running = await word(ui)
    expect(textOf(running)).toBe('running')
    expect(running?.props?.dimColor).toBeUndefined()
    expect((running?.children?.[0] as Node).props).toMatchObject({ weight: 'bold', color: 'success' })
    expect(await ui.find({ type: 'Text', text: 'idle' })).toBeUndefined()
    await ui.unmount()
  }
})

test('the header word is working while agents work outside a run, and idle beside an idle teammate', async ($, on) => {
  const world: World = { agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'waiting' })] }
  const { clock } = setup(on, world)
  await start($)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(textOf(await word(ui))).toBe('working')
    await ui.unmount()
  }
  world.agents = [agentInfo({ id: 't1', type: 'teammate', status: 'idle' })]
  await clock.advance(5000)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(textOf(await word(ui))).toBe('idle')
    await ui.unmount()
  }
})

test('an icon file that cannot be read leaves the text mark on every surface', async ($, on) => {
  setup(on, { file: DONE, noIcon: true })
  await start($)
  for (const surface of ['terminal', 'desktop', 'vscode', 'mobile'] as const) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect((await ui.find({ type: 'Text', text: /\^\.\^/ }))?.text).toBe('=^.^=')
    expect(await ui.find({ type: 'Image' })).toBeUndefined()
    expect(await ui.find({ type: 'Svg' })).toBeUndefined()
    expect(textOf(await word(ui))).toBe('idle')
    await ui.unmount()
  }
})

test('the running step carries a spinner that moves once a second, the denials box is absent, and nothing redraws while no run is on', async ($, on) => {
  let redraws = 0
  on('ui.invalidate', () => {
    redraws += 1
    return { value: undefined }
  })
  const world: World = { file: DONE }
  const { clock } = setup(on, world)
  await start($)
  // Polls come every 5 s from the start, so a window that ends before the next one holds only the heartbeat.
  redraws = 0
  await clock.advance(4000)
  expect(redraws).toBe(0)

  world.file = ACTIVE_FIX
  await clock.advance(1000)
  const glyphs = async (): Promise<string> => {
    const ui = await $.ui.mount({ ...PANE, surface: 'terminal' })
    const review = (await segments(ui))[2] ?? ''
    expect(await ui.find({ type: 'Text', text: /orchestrator/ })).toBeUndefined()
    expect(await ui.find({ key: 'denials' })).toBeUndefined()
    await ui.unmount()
    expect(review).toMatch(new RegExp(`^${GLYPH} review 4m \\| fix 1/3$`))
    return review[0]!
  }
  const first = await glyphs()
  redraws = 0
  await clock.advance(1000)
  expect(redraws).toBe(1)
  const second = await glyphs()
  expect(second).not.toBe(first)
  await clock.advance(2000)
  expect(redraws).toBe(3)

  // The poll at 10 s sees the run end and stops the heartbeat.
  world.file = DONE
  await clock.advance(2000)
  redraws = 0
  await clock.advance(4000)
  expect(redraws).toBe(0)
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal' })
  const shown = [...(await ui.findAll({ type: 'Button' })), ...(await ui.findAll({ type: 'Text' }))].map(element => element.text)
  expect(shown.filter(text => new RegExp(GLYPH).test(text))).toEqual([])
  await ui.unmount()
})

const BUILD_DONE = { name: 'build', status: 'done', started: '2026-10-30T11:40:00.000Z', ended: '2026-10-30T11:52:00.000Z' }
const REVIEW_DONE = { name: 'review', status: 'done', started: '2026-10-30T11:52:00.000Z', ended: '2026-10-30T11:56:00.000Z' }

test('agents are recorded under the entry running at their call, the review step counts its fix entries, and no step is pressable', async ($, on) => {
  const base = { feature: 'alpha', stage: 'review', started: '2026-10-30T11:40:00.000Z' }
  const world: World = {
    file: { ...base, stages: [BUILD_DONE, { ...REVIEW_DONE, status: 'running', ended: undefined }] },
    agentIds: ['a1', 'a2', 'a3'],
  }
  const { clock } = setup(on, world)
  const end = (agentId: string, reason: 'answer' | 'error') =>
    $.turn.complete({ answer: '', durationMs: 1, isAborted: false, turnId: 's', reason, agentId } as never)
  await start($)

  // The first review: a reviewer that answers and a builder that fails.
  await $.tool.call({ tool: 'Agent', description: 'review', prompt: 'p', subagent_type: 'kitsune:reviewer', model: 'sonnet' })
  await $.tool.call({ tool: 'Bash', command: 'ls', agentId: 'a1' } as never)
  await clock.advance(120000)
  await end('a1', 'answer')
  await $.tool.call({ tool: 'Agent', description: 'fix', prompt: 'p', subagent_type: 'kitsune:builder' })
  await clock.advance(60000)
  await end('a2', 'error')

  // A fix, then the second review: both fill the review step.
  world.file = {
    ...base,
    stages: [BUILD_DONE, REVIEW_DONE, entry('fix', '11:56', '11:58'), entry('review', '11:58')],
  }
  await clock.advance(5000)
  await $.tool.call({ tool: 'Agent', description: 'review again', prompt: 'p', subagent_type: 'kitsune:reviewer', model: 'sonnet' })
  await $.tool.call({ tool: 'Read', file_path: '/x', agentId: 'a3' } as never)
  await clock.advance(60000)

  // Review is 4 + 2 minutes of done entries and 6 of the running one at 12:04.
  for (const surface of ['terminal', 'desktop'] as const) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await segments(ui)).toEqual(['shape ✔', 'build ✔ 12m', expect.stringMatching(new RegExp(`^${GLYPH} review 12m$`)), 'verify', 'ship'])
    // No button but the agents' own: a step is not pressable.
    expect((await ui.findAll({ type: 'Button' })).filter(button => !button.key?.startsWith('agent:'))).toEqual([])
    for (const button of await ui.findAll({ type: 'Button' })) {
      expect(button.props.hotkey).toBeUndefined()
      expect(button.props.autoFocus).toBeUndefined()
    }
    await ui.unmount()
  }
  expect(history()).toEqual([
    'reviewer · sonnet · review · 2m · Bash · done',
    'builder · opus · review · 1m · failed',
    // The history takes the last tool when the agent ends.
    'reviewer · sonnet · review · running',
  ])
})

// --- fix-loop: a first pass and a fix check run a review entry and a verify entry at the same time

const FIRST_PASS = {
  feature: 'alpha',
  stage: 'review',
  started: '2026-10-30T11:40:00.000Z',
  stages: [BUILD_DONE, { name: 'review', status: 'running', started: '2026-10-30T11:52:00.000Z' }, { name: 'verify', status: 'running', started: '2026-10-30T11:52:00.000Z' }],
}

test('an agent that starts while two entries run goes under the entry of its kind', async ($, on) => {
  const world: World = { file: FIRST_PASS, agentIds: ['a1', 'a2', 'a3'] }
  setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'code part', prompt: 'p', subagent_type: 'kitsune:reviewer', model: 'opus' })
  await $.tool.call({ tool: 'Agent', description: 'verify', prompt: 'p', subagent_type: 'kitsune:verifier', model: 'sonnet' })
  await $.tool.call({ tool: 'Agent', description: 'spec part', prompt: 'p', subagent_type: 'kitsune:reviewer', model: 'opus' })
  expect(history()).toEqual(['reviewer · opus · review · running', 'verifier · sonnet · verify · running', 'reviewer · opus · review · running'])
})

test('an agent with no running entry of its kind goes under the first running entry', async ($, on) => {
  const world: World = { file: FIRST_PASS, agentIds: ['a1', 'a2', 'a3', 'a4'] }
  setup(on, world)
  await start($)
  // No build or fix entry runs, and the shipper's entry does not exist yet.
  await $.tool.call({ tool: 'Agent', description: 'fix', prompt: 'p', subagent_type: 'kitsune:builder', model: 'sonnet' })
  await $.tool.call({ tool: 'Agent', description: 'ship', prompt: 'p', subagent_type: 'kitsune:shipper', model: 'sonnet' })
  // A type that is no agent of the pipeline, also one named as a property every object has.
  await $.tool.call({ tool: 'Agent', description: 'look', prompt: 'p', subagent_type: 'Explore', model: 'haiku' })
  await $.tool.call({ tool: 'Agent', description: 'odd', prompt: 'p', subagent_type: 'x:constructor', model: 'haiku' })
  expect(history()).toEqual([
    'builder · sonnet · review · running',
    'shipper · sonnet · review · running',
    'Explore · haiku · review · running',
    'x:constructor · haiku · review · running',
  ])
})

test('an agent\'s tokens go to the stage it was recorded under', async ($, on) => {
  const world: World = { file: FIRST_PASS, agentIds: ['a1', 'a2', 'a3'] }
  setup(on, world)
  await start($)
  // The three Agent calls of a first pass go out before any of the agents does a thing.
  await $.tool.call({ tool: 'Agent', description: 'code part', prompt: 'p', subagent_type: 'kitsune:reviewer', model: 'opus' })
  await $.tool.call({ tool: 'Agent', description: 'spec part', prompt: 'p', subagent_type: 'kitsune:reviewer', model: 'opus' })
  await $.tool.call({ tool: 'Agent', description: 'verify', prompt: 'p', subagent_type: 'kitsune:verifier', model: 'sonnet' })
  // The verifier is the first to call a tool and the first to end, while the review entry is still the first one running.
  await $.tool.call({ tool: 'Bash', command: 'ls', agentId: 'a3' } as never)
  await $.tool.call({ tool: 'Bash', command: 'ls', agentId: 'a1' } as never)
  await $.turn.complete({ ...TURN_END, agentId: 'a3', usage: { input_tokens: 300, output_tokens: 0 } } as never)
  await $.turn.complete({ ...TURN_END, agentId: 'a1', usage: { input_tokens: 500, output_tokens: 0 } } as never)
  await $.turn.complete({ ...TURN_END, agentId: 'a2', usage: { input_tokens: 70, output_tokens: 0 } } as never)
  expect((await recordOf(world))).toMatchObject({
    usage: { input: 870 },
    agents: [{ id: 'a3', part: 'verify' }, { id: 'a1', part: 'review' }, { id: 'a2', part: 'review' }],
  })
})

test('the tokens of an agent with no entry go to the first running stage', async ($, on) => {
  const world: World = { file: FIRST_PASS, agentIds: ['a1'] }
  setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'code part', prompt: 'p', subagent_type: 'kitsune:reviewer', model: 'opus' })
  // An agent the run never recorded, as one a reviewer started itself.
  await $.turn.complete({ ...TURN_END, agentId: 'z9', usage: { input_tokens: 40, output_tokens: 0 } } as never)
  expect((await recordOf(world))).toMatchObject({ usage: { input: 40 }, agents: [{ id: 'z9', part: 'review' }] })
})

test('a run\'s time counts entries that ran side by side once, and the split keeps each part\'s own time', async ($, on) => {
  // Review and verify both start at 11:30. Together they cover 20 minutes, not 35.
  const stages = [entry('build', '11:00', '11:30'), entry('review', '11:30', '11:45'), entry('verify', '11:30', '11:50'), entry('ship', '11:50', '11:55')]
  const world: World = { file: { ...DONE, stages } }
  setup(on, world)
  await start($)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await tiles(ui)).toEqual(['Pipeline | 55m', 'Tokens | not recorded', 'Agents | not recorded', 'Fix rounds | 0 | the limit is 3'])
    expect(await legendOf(ui)).toBe('build 30m   review 15m   verify 20m   ship 5m')
    // 30, 15, 20 and 5 of the 70 minutes the parts worked, in whole percent.
    expect((((await ui.find({ key: 'split' }))?.children ?? []) as Node[]).map(part => part.props?.width)).toEqual(['42%', '21%', '28%', '7%'])
    await ui.unmount()
  }
})

test('a live run whose review and verify run side by side counts their shared time once in its title', async ($, on) => {
  const world: World = { file: { ...FIRST_PASS, started: at('11:40'), stages: [entry('build', '11:40', '11:52'), entry('review', '11:52'), entry('verify', '11:52')] } }
  const { clock } = setup(on, world)
  await start($)
  // Eight minutes into the first pass: 12 of build and 8 of the pass, not 12 and 16.
  await clock.advance(Date.parse(at('12:00')) - NOW)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await runTitle(ui)).toBe('alpha  running   20m')
  // Both steps of the pass are drawn as running, each with its own eight minutes.
  expect(await segments(ui)).toEqual(['shape ✔', 'build ✔ 12m', expect.stringMatching(new RegExp(`^${GLYPH} review 8m$`)), expect.stringMatching(new RegExp(`^${GLYPH} verify 8m$`)), 'ship'])
  await ui.unmount()
})

test('a send-back is a new run and records only its own agents', async ($, on) => {
  const world: World = {
    file: { feature: 'alpha', stage: 'review', started: '2026-10-30T11:40:00.000Z', stages: [BUILD_DONE, { ...REVIEW_DONE, status: 'running', ended: undefined }] },
    agentIds: ['a1', 'a2'],
  }
  const { clock } = setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'first review', prompt: 'p', subagent_type: 'kitsune:reviewer', model: 'sonnet' })
  await clock.advance(60000)
  expect(history()).toEqual(['reviewer · sonnet · review · running'])

  world.file = { feature: 'alpha', stage: 'review', started: '2026-10-30T12:00:00.000Z', stages: [entry('fix', '12:00', '12:01'), entry('review', '12:01')] }
  await clock.advance(5000)
  await $.tool.call({ tool: 'Agent', description: 'fix it', prompt: 'p', subagent_type: 'kitsune:builder' })
  expect(history()).toEqual(['builder · opus · review · running'])
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await segments(ui)).toEqual(['fix ✔ 1m', expect.stringMatching(new RegExp(`^${GLYPH} review 5s$`)), 'verify', 'ship'])
  await ui.unmount()
})

test('up to five earlier runs show as one dim row each in their own box under the latest run, and only the latest run has a card', async ($, on) => {
  const earlier = (n: number) => ({ ...DONE, feature: `r${n}`, pr: undefined, stages: [BUILD_DONE] })
  const world: World = { file: earlier(1) }
  const { clock } = setup(on, world)
  await start($)
  for (const n of [2, 3, 4, 5, 6]) {
    world.file = earlier(n)
    await clock.advance(5000)
  }
  // With nothing active, the latest is the run updated last.
  const finished = await $.ui.mount({ ...PANE, surface: 'desktop' })
  // From the start of the first pass to the end of its last entry.
  expect(await runTitle(finished)).toBe(`r6  done   PR 7  ${ran(DONE.started, BUILD_DONE.ended)}`)
  expect(await rows(finished, 'earlier')).toEqual(['Earlier runs', 'r5 · done · 12m · PR 7', 'r4 · done · 12m · PR 7', 'r3 · done · 12m · PR 7', 'r2 · done · 12m · PR 7', 'r1 · done · 12m · PR 7'])
  for (const row of ((await finished.find({ key: 'earlier' }))?.children ?? []).slice(1) as Node[]) expect(row.props?.dimColor).toBe(true)
  await finished.unmount()

  world.file = ACTIVE_FIX
  await clock.advance(5000)
  for (const surface of ['terminal', 'desktop'] as const) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await runTitle(ui)).toMatch(/^alpha  running  /)
    expect(await rows(ui, 'earlier')).toEqual(['Earlier runs', 'r6 · done · 12m · PR 7', 'r5 · done · 12m · PR 7', 'r4 · done · 12m · PR 7', 'r3 · done · 12m · PR 7', 'r2 · done · 12m · PR 7'])
    expect(await ui.findAll({ key: 'run' })).toHaveLength(1)
    expect(await ui.findAll({ key: 'stages' })).toHaveLength(1)
    await ui.unmount()
  }
})

// A run state file's entry, at whole minutes of the test day. No end means it runs.
const at = (time: string) => `2026-10-30T${time}:00.000Z`
const entry = (name: string, from: string, to?: string) => ({ name, status: to ? 'done' : 'running', started: at(from), ...(to ? { ended: at(to) } : {}) })
const GLYPH = '[⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏]'

// The review loop: two fix rounds, each a fix entry, and a fix running after verify.
const LOOP = {
  feature: 'alpha',
  stage: 'fix',
  started: at('10:00'),
  fixRounds: 2,
  stages: [
    entry('build', '10:00', '10:40'),
    entry('review', '10:40', '10:55'),
    entry('fix', '10:55', '11:10'),
    entry('review', '11:10', '11:25'),
    entry('verify', '11:25', '11:40'),
    entry('fix', '11:40'),
    { name: 'ship', status: 'todo' },
  ],
}

test('the stage bar shows the five steps, fix rounds fill review, and the agent working now has a card that names its step', async ($, on) => {
  const world: World = { file: LOOP }
  const { clock, seen } = setup(on, world)
  await start($)
  world.agents = [agentInfo({ id: 'a1', type: 'kitsune:builder', model: 'claude-opus-4-1', status: 'running', description: 'fix findings' })]
  await $.tool.call({ tool: 'Agent', description: 'fix findings', prompt: 'p', subagent_type: 'kitsune:builder' })
  await clock.advance(60000)
  await $.tool.call({ tool: 'Bash', command: 'ls', agentId: 'a1' } as never)
  // The orchestrator's own tool is not the agent's.
  await $.tool.call({ tool: 'Read', file_path: '/x' })

  for (const surface of ['terminal', 'desktop'] as const) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await ui.find({ type: surface === 'terminal' ? 'Image' : 'Svg' })).toBeDefined()
    // Review is 15 + 15 + 15 minutes of done entries and 21 of the running fix.
    expect(await segments(ui)).toEqual(['shape ✔', 'build ✔ 40m', expect.stringMatching(new RegExp(`^${GLYPH} review 1h06m \\| fix 2/3$`)), 'verify', 'ship'])
    expect(await rows(ui, 'card:a1')).toEqual([expect.stringMatching(new RegExp(`^${GLYPH} builder · review · opus · 1m$`)), 'Bash ls'])
    expect((await ui.findAll({ type: 'Button' })).map(button => button.key)).toEqual(['agent:a1'])
    expect(await ui.find({ key: 'denials' })).toBeUndefined()
    expect(await ui.find({ type: 'Text', text: /orchestrator/ })).toBeUndefined()
    await ui.unmount()
  }
  expect(seen.status).toContain('kitsune alpha · fix · builder 1m')
  expect(seen.opened).toEqual(['kitsune'])

  world.agents = [agentInfo({ id: 'a1', type: 'kitsune:builder', status: 'completed', taskStatus: 'completed' })]
  await $.turn.complete({ ...TURN_END, agentId: 'a1' })
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await agentTexts(ui)).toEqual([])
  expect(await ui.find({ key: 'working' })).toBeUndefined()
  expect(await rows(ui, 'finished')).toEqual(['Finished · 1', '✔ builder · review · 1m'])
  await ui.unmount()
  // The background agent's history row took its last tool at its turn's end.
  expect(history()).toEqual(['builder · opus · fix · 1m · Bash · done'])
})

test('a send-back\'s stage bar is fix, review, verify and ship, and an entry of another name fills nothing', async ($, on) => {
  const file = {
    feature: 'alpha',
    stage: 'fix',
    started: at('11:30'),
    fixRounds: 1,
    stages: [entry('fix', '11:30', '11:40'), entry('review', '11:40', '11:45'), entry('lint', '11:45', '11:50'), entry('fix', '11:50')],
  }
  const world: World = { file }
  const { clock } = setup(on, world)
  await start($)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await segments(ui)).toEqual(['fix ✔ 10m', expect.stringMatching(new RegExp(`^${GLYPH} review 15m \\| fix 1/3$`)), 'verify', 'ship'])
  await ui.unmount()

  // Between two entries nothing runs: an entry still to come and one of another name fill no step.
  world.file = { ...file, stage: 'review', fixRounds: 0, stages: [entry('fix', '11:30', '11:40'), entry('lint', '11:40', '11:45'), { name: 'review', status: 'todo' }] }
  await clock.advance(5000)
  const between = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await segments(between)).toEqual(['fix ✔ 10m', 'review', 'verify', 'ship'])
  await between.unmount()
})

test('a finished run shows its totals and where the time went instead of the stage bar, a stopped one keeps its bar with the running step stopped', async ($, on) => {
  const stages = [entry('build', '11:00', '11:30'), entry('review', '11:30', '11:40'), entry('verify', '11:40', '11:50'), entry('ship', '11:50', '11:55')]
  const world: World = { file: { ...DONE, stages } }
  const { clock } = setup(on, world)
  await start($)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await ui.find({ key: 'stages' })).toBeUndefined()
    expect(await tiles(ui)).toEqual(['Pipeline | 55m', 'Tokens | not recorded', 'Agents | not recorded', 'Fix rounds | 0 | the limit is 3'])
    expect(await rows(ui, 'run')).toEqual([
      `alpha  done   PR 7  ${ran(at('11:00'), at('11:55'))}`,
      'Pipeline', '55m', 'Tokens', 'not recorded', 'Agents', 'not recorded', 'Fix rounds', '0', 'the limit is 3',
      'Where the time went',
      'build 30m', 'review 10m', 'verify 10m', 'ship 5m',
    ])
    // 30, 10, 10 and 5 of 55 minutes, in whole percent.
    expect(barsOf((await ui.find({ key: 'run' }))!).length).toBe(0)
    const split = await ui.find({ key: 'split' })
    expect(((split?.children ?? []) as Node[]).map(part => [part.props?.width, part.props?.backgroundColor])).toEqual([
      ['54%', 'claude'],
      ['18%', 'suggestion'],
      ['18%', 'success'],
      ['9%', 'merged'],
    ])
    expect(await ui.find({ key: 'denials' })).toBeUndefined()
    await ui.unmount()
  }

  world.file = { ...DONE, stage: 'stopped', stages: [stages[0], entry('review', '11:30')] }
  await clock.advance(5000)
  for (const surface of SURFACES) {
    const stopped = await $.ui.mount({ ...PANE, surface })
    expect(await segments(stopped)).toEqual(['shape ✔', 'build ✔ 30m', '■ review', 'verify', 'ship'])
    expect(await tiles(stopped)).toEqual(['Pipeline | 30m', 'Tokens | not recorded', 'Agents | not recorded', 'Fix rounds | 0 | the limit is 3'])
    expect(await stopped.find({ key: 'split' })).toBeUndefined()
    expect(await stopped.find({ key: 'denials' })).toBeUndefined()
    await stopped.unmount()
  }
})

// Counts the pane's real draws: each draw reads the fold state once, and nothing else reads it unpressed.
const countDraws = (on: On): { n: number } => {
  const draws = { n: 0 }
  on('state.get', ($, e, next) => {
    if ((e as { key?: string }).key === 'expanded') draws.n += 1
    return next(e)
  })
  return draws
}

test('with no run on and no agent working, a tool call of the session or of a subagent redraws nothing', async ($, on) => {
  const draws = countDraws(on)
  const { clock } = setup(on, { file: DONE })
  await start($)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await runTitle(ui)).toBe('alpha  done   PR 7')

  await clock.advance(90000)
  draws.n = 0
  await $.tool.call({ tool: 'Bash', command: 'git status' })
  await $.tool.call({ tool: 'Read', file_path: '/x', agentId: 'zz' } as never)
  await $.turn.complete({ ...TURN_END, agentId: 'zz', usage: { input_tokens: 5, output_tokens: 5 } } as never)
  await $.tool.call({ tool: 'Bash', command: 'ls', agentId: 'a1' } as never)
  await runTitle(ui)
  expect(draws.n).toBe(0)
  await ui.unmount()
})

test('a finished run polled again with no change leaves a mounted pane as drawn, a new stage redraws it', async ($, on) => {
  const draws = countDraws(on)
  const world: World = { file: DONE }
  const { clock } = setup(on, world)
  await start($)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await runTitle(ui)).toBe('alpha  done   PR 7')

  draws.n = 0
  await clock.advance(90000)
  await runTitle(ui)
  expect(draws.n).toBe(0)

  world.file = { ...DONE, stage: 'stopped' }
  await clock.advance(5000)
  expect(await runTitle(ui)).toBe('alpha  stopped   PR 7')
  expect(draws.n).toBe(1)
  await ui.unmount()
})

test('with no run on, an agent of another type, its tool call and its turn end redraw nothing', async ($, on) => {
  let redraws = 0
  on('ui.invalidate', () => {
    redraws += 1
    return { value: undefined }
  })
  const { clock, seen } = setup(on, { file: DONE, agentIds: ['x1'] })
  await start($)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  await clock.advance(90000)
  expect(await runTitle(ui)).toBe('alpha  done   PR 7')

  redraws = 0
  seen.status.length = 0
  await $.tool.call({ tool: 'Agent', description: 'look', prompt: 'p', subagent_type: 'Explore' })
  await $.tool.call({ tool: 'Grep', agentId: 'x1' } as never)
  await $.turn.complete({ ...TURN_END, agentId: 'x1' })
  expect(redraws).toBe(0)
  expect(seen.status.filter(Boolean)).toEqual([])
  expect(await runTitle(ui)).toBe('alpha  done   PR 7')
  expect(await ui.find({ type: 'Text', text: /Explore/ })).toBeUndefined()
  await ui.unmount()
})

test('a session that did not claim the run records no agent in it, though the file names the run as running', async ($, on) => {
  const stages = [entry('build', '11:40')]
  const { clock } = setup(on, { file: { feature: 'alpha', stage: 'build', started: at('11:40'), stages } })
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'look', prompt: 'p', subagent_type: 'Explore' })
  await clock.advance(5000)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await segments(ui)).toEqual(['shape ✔', expect.stringMatching(new RegExp(`^${GLYPH} build 20m$`)), 'review', 'verify', 'ship'])
  await ui.unmount()
  expect(history()).toEqual([])
})

test('a run that stops while an agent runs ends the agent as failed and stops its time', async ($, on) => {
  const stages = [entry('build', '11:40')]
  const world: World = { file: { feature: 'alpha', stage: 'build', started: at('11:40'), stages } }
  const { clock } = setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'build it', prompt: 'p', subagent_type: 'kitsune:builder' })
  world.file = { feature: 'alpha', stage: 'stopped', started: at('11:40'), stages }
  await clock.advance(5000)
  // Ten minutes later the history still holds the time of the stop.
  await clock.advance(600000)
  expect(history()).toEqual(['builder · opus · build · 0m · failed'])
})

test('an agent spawned during build stays under build when the file moves on to review', async ($, on) => {
  const world: World = { file: { feature: 'alpha', stage: 'build', started: at('11:40'), stages: [entry('build', '11:40')] } }
  const { clock } = setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'build it', prompt: 'p', subagent_type: 'kitsune:builder' })
  world.file = { feature: 'alpha', stage: 'review', started: at('11:40'), stages: [entry('build', '11:40', '11:50'), entry('review', '11:50')] }
  await clock.advance(5000)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await segments(ui)).toEqual(['shape ✔', 'build ✔ 10m', expect.stringMatching(new RegExp(`^${GLYPH} review 10m$`)), 'verify', 'ship'])
  await ui.unmount()
  expect(history()).toEqual(['builder · opus · build · running'])
})

const BUILD_RUN = { feature: 'alpha', stage: 'build', started: at('11:40'), stages: [entry('build', '11:40')] }

test('a kitsune: agent spawned while no file names a running run shows as a card, and there is no denials box', async ($, on) => {
  const world: World = {}
  setup(on, world)
  await start($)
  world.agents = [agentInfo({ id: 'a1', type: 'kitsune:builder', model: 'claude-opus-4-1', status: 'running' })]
  await $.tool.call({ tool: 'Agent', description: 'build it', prompt: 'p', subagent_type: 'kitsune:builder' })
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await agentTexts(ui)).toEqual([expect.stringMatching(new RegExp(`^${GLYPH} builder · opus · 0s$`))])
    expect(await ui.find({ key: 'denials' })).toBeUndefined()
    await ui.unmount()
  }
})

test('an agent of another type spawned during a run this session owns names its step on its card and in the history', async ($, on) => {
  const world: World = { file: BUILD_RUN, agentIds: ['a1', 'a2'] }
  const { seen } = setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'build it', prompt: 'p', subagent_type: 'kitsune:builder' })
  world.agents = [
    agentInfo({ id: 'a1', type: 'kitsune:builder', status: 'running' }),
    agentInfo({ id: 'a2', type: 'Explore', status: 'running', startTime: NOW + 1 }),
  ]
  await $.tool.call({ tool: 'Agent', description: 'look around', prompt: 'p', subagent_type: 'Explore' })
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await agentTexts(ui)).toEqual([
    expect.stringMatching(new RegExp(`^${GLYPH} builder · build · 0s$`)),
    expect.stringMatching(new RegExp(`^${GLYPH} Explore · build · 0s$`)),
  ])
  await ui.unmount()
  expect(history()).toEqual(['builder · opus · build · running', 'Explore · inherit · build · running'])
  expect(seen.status).toContain('kitsune alpha · build · 2 agents')
})

test('a poll that catches the file half written changes nothing, and the agent ends done later', async ($, on) => {
  const world: World = { file: BUILD_RUN }
  const { clock } = setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'build it', prompt: 'p', subagent_type: 'kitsune:builder' })
  world.garbled = true
  await clock.advance(5000)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await segments(ui))[1]).toMatch(new RegExp(`^${GLYPH} build 20m$`))
  await ui.unmount()
  expect(history()).toEqual(['builder · opus · build · running'])

  world.garbled = false
  await clock.advance(5000)
  await $.turn.complete({ ...TURN_END, agentId: 'a1' })
  expect(history()).toEqual(['builder · opus · build · 0m · done'])
})

test('a file that stays unreadable for four polls stops the run, fails its agent and ends the heartbeat', async ($, on) => {
  let redraws = 0
  on('ui.invalidate', () => {
    redraws += 1
    return { value: undefined }
  })
  const world: World = { file: BUILD_RUN }
  const { clock } = setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'build it', prompt: 'p', subagent_type: 'kitsune:builder' })
  world.garbled = true
  for (let i = 0; i < 3; i++) await clock.advance(5000)
  expect(history()).toEqual(['builder · opus · build · running'])
  await clock.advance(5000)
  expect(history()).toEqual(['builder · opus · build · 0m · failed'])
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await runTitle(ui)).toBe('alpha  stopped ')
  redraws = 0
  await clock.advance(10000)
  expect(redraws).toBe(0)
  await ui.unmount()
})

test('unreadable polls are counted in a row, a readable poll starts the count again', async ($, on) => {
  const world: World = { file: BUILD_RUN }
  const { clock } = setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'build it', prompt: 'p', subagent_type: 'kitsune:builder' })
  for (let i = 0; i < 3; i++) {
    world.garbled = true
    await clock.advance(5000)
    await clock.advance(5000)
    world.garbled = false
    await clock.advance(5000)
  }
  expect(history()).toEqual(['builder · opus · build · running'])
})

test('a file that vanishes ends the running agent of the run as failed', async ($, on) => {
  const world: World = { file: BUILD_RUN }
  const { clock } = setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'build it', prompt: 'p', subagent_type: 'kitsune:builder' })
  world.file = undefined
  await clock.advance(5000)
  expect(history()).toEqual(['builder · opus · build · 0m · failed'])
})

test('a run that turns stale while an agent runs ends the agent as failed and stops its time', async ($, on) => {
  const { clock } = setup(on, { file: { feature: 'alpha', stage: 'build', started: at('06:01'), stages: [entry('build', '06:01')] } })
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'build it', prompt: 'p', subagent_type: 'kitsune:builder' })
  await clock.advance(120000)
  await clock.advance(600000)
  expect(history()).toEqual(['builder · opus · build · 1m · failed'])
})

test('a run that ends while another type\'s agent runs: its calls and turn end redraw nothing, and a later run does not inherit it', async ($, on) => {
  let redraws = 0
  on('ui.invalidate', () => {
    redraws += 1
    return { value: undefined }
  })
  const world: World = { file: BUILD_RUN, agentIds: ['a1', 'a2'] }
  const { clock } = setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'build it', prompt: 'p', subagent_type: 'kitsune:builder' })
  await $.tool.call({ tool: 'Agent', description: 'look around', prompt: 'p', subagent_type: 'Explore' })
  world.file = { ...BUILD_RUN, stage: 'done' }
  await clock.advance(5000)

  redraws = 0
  await $.tool.call({ tool: 'Grep', agentId: 'a2' } as never)
  await $.turn.complete({ ...TURN_END, agentId: 'a2' })
  expect(redraws).toBe(0)

  world.file = { feature: 'beta', stage: 'build', started: at('12:00'), stages: [entry('build', '12:00')] }
  await clock.advance(5000)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await segments(ui))[1]).toMatch(new RegExp(`^${GLYPH} build 10s$`))
  expect(await ui.find({ type: 'Text', text: /Explore/ })).toBeUndefined()
  expect(await ui.find({ type: 'Text', text: /orchestrator/ })).toBeUndefined()
  await ui.unmount()
})

test('two presses on a card\'s first row without a redraw between fold it again', async ($, on) => {
  setup(on, { agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'waiting', label: 'one\ntwo' })] })
  await start($)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  // Both presses reach the handler of the same draw.
  await Promise.all([ui.press({ key: 'agent:a1' }), ui.press({ key: 'agent:a1' })])
  expect(await ui.find({ type: 'Button', key: 'agent:a1/view' })).toBeUndefined()
  await ui.unmount()
})

// --- the brain

const BRAIN = {
  at: '2026-10-30T11:48:00Z',
  session: 's1',
  facts: 5,
  ops: 3,
  errors: 0,
  notes: { me: 2, projects: 9, decisions: 0, learnings: 1 },
  recent: [
    { at: '2026-10-30T11:48:00Z', op: 'edit', path: 'projects/kitsune.md' },
    { at: '2026-10-30T11:48:00Z', op: 'write', path: 'learnings/supabase-rls.md' },
    { at: '2026-10-30T11:48:00Z', op: 'edit', path: 'me/max.md' },
    { at: '2026-10-30T10:30:00Z', op: 'write', path: 'sessions/2026-10-30-kitsune.md' },
    { at: '2026-10-30T10:30:00Z', op: 'edit', path: 'tasks/brain-pane.md' },
    { at: '2026-10-30T09:00:00Z', op: 'write', path: 'people/anna.md' },
  ],
}

const brainLines = async (ui: Drawn): Promise<string[]> => (await rows(ui, 'brain')) ?? []

test('the brain box shows notes per space, the last retain and five recent writes, with the ages dim', async ($, on) => {
  const world: World = { file: DONE, brain: JSON.stringify(BRAIN) }
  setup(on, world)
  await start($)
  for (const surface of ['terminal', 'desktop'] as const) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await brainLines(ui)).toEqual([
      'Brain',
      'notes: me 2 · projects 9 · decisions 0 · learnings 1',
      'last retain 12m ago: 5 facts, 3 ops, 0 errors',
      '12m ago · edit · projects/kitsune.md',
      '12m ago · write · learnings/supabase-rls.md',
      '12m ago · edit · me/max.md',
      '1h30m ago · write · sessions/2026-10-30-kitsune.md',
      '1h30m ago · edit · tasks/brain-pane.md',
    ])
    const box = (await ui.find({ key: 'brain' }))!.children as Node[]
    const [, age, , errors] = box[2]!.children as Node[]
    expect(age).toMatchObject({ props: { dimColor: true }, children: ['12m ago'] })
    // No errors: the count has no colour of its own.
    expect(errors).toBe('0 errors')
    expect((box[3]!.children![0] as Node).props).toMatchObject({ dimColor: true })
    expect(await ui.find({ type: 'Text', text: /No brain state/ })).toBeFalsy()
    await ui.unmount()
  }
})

test('without the brain state file the brain box says so', async ($, on) => {
  setup(on, { file: DONE })
  await start($)
  for (const surface of ['terminal', 'desktop'] as const) {
    const ui = await $.ui.mount({ ...PANE, surface })
    const texts = (await ui.findAll({ type: 'Text' })).map(element => element.text)
    expect(texts.at(-1)).toBe('No brain state yet')
    expect(await brainLines(ui)).toEqual(['Brain', 'No brain state yet'])
    expect((await ui.find({ type: 'Text', text: 'No brain state yet' }))?.props.dimColor).toBeUndefined()
    await ui.unmount()
  }
})

test('a brain state file that is not a retain\'s state shows the one line too', async ($, on) => {
  setup(on, { file: DONE, brain: JSON.stringify({ feature: 'alpha' }) })
  await start($)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await brainLines(ui)).toEqual(['Brain', 'No brain state yet'])
  await ui.unmount()
})

test('the brain box redraws when its file changes on the poll, the same file or one half written redraws nothing, and errors are in the error colour', async ($, on) => {
  let redraws = 0
  on('ui.invalidate', () => {
    redraws += 1
    return { value: undefined }
  })
  const world: World = { file: DONE }
  const { clock } = setup(on, world)
  await start($)
  redraws = 0
  await clock.advance(5000)
  expect(redraws).toBe(0)

  world.brain = JSON.stringify(BRAIN)
  await clock.advance(5000)
  expect(redraws).toBe(1)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await brainLines(ui)).toContain('last retain 12m ago: 5 facts, 3 ops, 0 errors')
  await ui.unmount()

  redraws = 0
  await clock.advance(5000)
  expect(redraws).toBe(0)

  world.brain = '{"at":"2026-10'
  await clock.advance(5000)
  expect(redraws).toBe(0)

  world.brain = JSON.stringify({ ...BRAIN, at: '2026-10-30T12:00:00Z', facts: 1, ops: 1, errors: 2 })
  await clock.advance(5000)
  expect(redraws).toBe(1)
  const again = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await brainLines(again)).toContain('last retain 0m ago: 1 fact, 1 op, 2 errors')
  expect((((await again.find({ key: 'brain' }))!.children as Node[])[2]!.children as Node[])[3]).toMatchObject({ props: { color: 'error' }, children: ['2 errors'] })
  await again.unmount()

  world.brain = undefined
  await clock.advance(5000)
  expect(redraws).toBe(2)
  const gone = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await gone.findAll({ type: 'Text' })).map(element => element.text).at(-1)).toBe('No brain state yet')
  await gone.unmount()
})

test('with no brain project in Basic Memory\'s config the state file is read from the checkout\'s brain folder', async ($, on) => {
  const read: string[] = []
  mock.clock(on, { now: NOW })
  on('ui.status', () => ({ value: undefined }))
  on('command.register', (_, e) => ({ value: { command: e.name } }))
  on('process.run', (_, e) => (e.argv.join(' ') === 'printenv HOME' ? run(`${HOME}\n`) : gitDir(_, e)))
  on('fs.exists', (_, e) => ({ value: posix(e.path) === BM_CONFIG || posix(e.path).endsWith('/brain/.kitsune/state.json') }))
  on('fs.read', (_, e) => {
    read.push(posix(e.path))
    return { value: posix(e.path) === BM_CONFIG ? JSON.stringify({ projects: { main: { path: `${HOME}/basic-memory` } } }) : JSON.stringify(BRAIN) }
  })
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  await $.session.start({ cwd: '/repo', surface: 'terminal', isInteractive: true })

  const brainRead = read.filter(path => path.endsWith('/brain/.kitsune/state.json'))
  expect(brainRead.length).toBe(1)
  expect(brainRead[0]!.startsWith(HOME)).toBe(false)
  expect(brainRead[0]).not.toContain('..')
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await brainLines(ui)).toContain('last retain 12m ago: 5 facts, 3 ops, 0 errors')
  await ui.unmount()
})

// --- the Working now section (pane-live-agents, pane-dashboard)

const SURFACES = ['terminal', 'desktop'] as const

// An agent as the engine's list answers it: the fields the type requires, then the test's own.
const agentInfo = (partial: Partial<AgentInfo> & Pick<AgentInfo, 'id'>): AgentInfo => ({
  type: 'general-purpose',
  status: 'running',
  kind: 'local_agent',
  taskStatus: 'running',
  label: '',
  description: '',
  startTime: NOW,
  cwd: '/repo',
  tokenCount: 0,
  tokenSamples: [],
  hasRow: true,
  ...partial,
})

// The cards' first rows in document order: the Buttons keyed agent:<id>.
const agentTexts = async (ui: Drawn): Promise<string[]> =>
  (await ui.findAll({ type: 'Button' })).filter(button => /^agent:[^/]+$/.test(button.key ?? '')).map(button => button.text)

// The title row of the Working now section.
const header = async (ui: Drawn) => (await rows(ui, 'working'))?.[0]

// The agents whose cards sit directly inside the card of `id`.
const kidsOf = async (ui: Drawn, id: string): Promise<string[]> =>
  ((await ui.find({ key: `card:${id}` }))?.children ?? []).flatMap(child => {
    const key = String((child as Node).props?.key ?? '')
    return key.startsWith('card:') ? [key.slice(5)] : []
  })

test('the Working now section has a card for every live agent of any type without a run, and the ended ones are finished rows', async ($, on) => {
  setup(on, {
    agents: [
      agentInfo({ id: 'b1', type: 'kitsune:builder', status: 'waiting' }),
      agentInfo({ id: 'e1', type: 'Explore', status: 'waiting' }),
      agentInfo({ id: 'x1', type: 'Plan', status: 'completed', taskStatus: 'completed' }),
      agentInfo({ id: 'x2', type: 'Plan', status: 'failed', taskStatus: 'failed' }),
      agentInfo({ id: 'x3', type: 'Plan', status: 'killed', taskStatus: 'killed' }),
    ],
  })
  await start($)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await agentTexts(ui)).toEqual(['… builder · held · 0s', '… Explore · held · 0s'])
    expect(await header(ui)).toBe('Working now · 2')
    expect(await rows(ui, 'finished')).toEqual(['Finished · 3', '■ Plan · stopped', '✘ Plan · failed', '✔ Plan'])
    await ui.unmount()
  }
})

test('a child agent\'s card sits inside its parent\'s card, siblings oldest first, and an agent whose parent is not listed is at the top', async ($, on) => {
  setup(on, {
    agents: [
      agentInfo({ id: 'c2', type: 'general-purpose', status: 'waiting', parentId: 'p', startTime: NOW - 10000 }),
      agentInfo({ id: 'o', type: 'claude-code-guide', status: 'waiting', parentId: 'gone', startTime: NOW - 20000 }),
      agentInfo({ id: 'c1', type: 'Explore', status: 'waiting', parentId: 'p', startTime: NOW - 30000 }),
      agentInfo({ id: 'self', type: 'Self', status: 'waiting', parentId: 'self', startTime: NOW - 5000 }),
      agentInfo({ id: 'p', type: 'Plan', status: 'waiting', startTime: NOW - 60000 }),
      agentInfo({ id: 'g', type: 'Grand', status: 'waiting', parentId: 'c1', startTime: NOW - 25000 }),
    ],
  })
  await start($)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await agentTexts(ui)).toEqual([
      '… Plan · held · 1m',
      '… Explore · held · 30s',
      '… Grand · held · 25s',
      '… general-purpose · held · 10s',
      '… claude-code-guide · held · 20s',
      '… Self · held · 5s',
    ])
    expect(await kidsOf(ui, 'p')).toEqual(['c1', 'c2'])
    expect(await kidsOf(ui, 'c1')).toEqual(['g'])
    expect(await kidsOf(ui, 'o')).toEqual([])
    const top = ((await ui.find({ key: 'working' }))!.children as Node[]).map(child => child.props?.key ?? child.type)
    expect(top).toEqual(['Text', 'card:p', 'card:o', 'card:self'])
    await ui.unmount()
  }
})

test('two agents that name each other as parent still draw once each, the later inside the earlier', async ($, on) => {
  setup(on, {
    agents: [
      agentInfo({ id: 'a', type: 'A', status: 'waiting', parentId: 'b', startTime: NOW - 2000 }),
      agentInfo({ id: 'b', type: 'B', status: 'waiting', parentId: 'a', startTime: NOW - 1000 }),
    ],
  })
  await start($)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await agentTexts(ui)).toEqual(['… A · held · 2s', '… B · held · 1s'])
    expect(await kidsOf(ui, 'a')).toEqual(['b'])
    await ui.unmount()
  }
})

test('a narrow pane stops nesting cards before they leave no room, and five levels still draw every card', async ($, on) => {
  const chain = Array.from({ length: 5 }, (_, n) => agentInfo({ id: `d${n}`, type: `T${n}`, status: 'running', parentId: n ? `d${n - 1}` : undefined, startTime: NOW + n }))
  setup(on, { agents: chain })
  await start($)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface, props: { ...PANE.props, bodyColumns: 24 } })
    expect((await agentTexts(ui)).map(text => text.slice(2, 4))).toEqual(['T0', 'T1', 'T2', 'T3', 'T4'])
    // 24 columns: the section leaves 16 for a card, a card inside it 12, and one more would leave 8.
    expect(await kidsOf(ui, 'd0')).toEqual(['d1', 'd2', 'd3', 'd4'])
    expect(await kidsOf(ui, 'd1')).toEqual([])
    for (const text of await agentTexts(ui)) expect([...text].length).toBeLessThanOrEqual(16)
    await ui.unmount()
  }
})

test('a card shows mark, type, model and effort, the state, the time, the summary\'s first line and the context in use, and a bare agent still draws', async ($, on) => {
  setup(on, {
    agents: [
      agentInfo({
        id: 'b1',
        type: 'kitsune:builder',
        status: 'waiting',
        model: 'claude-opus-4-1-20250805',
        effort: 'high',
        startTime: NOW - 42000,
        tokenCount: 12400,
        contextWindowSize: 200000,
        label: '\n  Writing the tests\nthen the code',
        description: 'build it',
      }),
      agentInfo({ id: 't1', type: 'teammate', status: 'idle', kind: 'in_process_teammate', startTime: NOW - 125000 }),
      agentInfo({ id: 'm1', type: 'Explore', status: 'pending', model: 'some-other-model', effort: 2048, tokenCount: 800 }),
    ],
  })
  await start($)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await agentTexts(ui)).toEqual(['○ teammate · idle · 2m', '… builder · opus high · held · 42s', '· Explore · some-other-model 2048 · pending · 0s'])
    expect(await rows(ui, 'card:b1')).toEqual(['… builder · opus high · held · 42s', 'Writing the tests', '12k · 6% of context'])
    expect(barsOf(await ui.find({ key: 'card:b1' }))).toEqual([{ width: '6%', tone: 'suggestion', track: 'inactive' }])
    // Tokens and no context size: the tokens as text and no bar.
    expect(await rows(ui, 'card:m1')).toEqual(['· Explore · some-other-model 2048 · pending · 0s', '800 tokens'])
    expect(barsOf(await ui.find({ key: 'card:m1' }))).toEqual([])
    // No tokens: neither.
    expect(await rows(ui, 'card:t1')).toEqual(['○ teammate · idle · 2m'])
    for (const text of await agentTexts(ui)) expect(text).not.toMatch(/undefined|NaN/)
    await ui.unmount()
  }
})

test('a context from 80 percent fills its bar in the warning colour', async ($, on) => {
  setup(on, {
    agents: [
      agentInfo({ id: 'a1', type: 'Explore', status: 'running', tokenCount: 160000, contextWindowSize: 200000 }),
      agentInfo({ id: 'a2', type: 'Plan', status: 'running', tokenCount: 158000, contextWindowSize: 200000, startTime: NOW + 1 }),
      // 79.6 percent prints as 80, so the bar is as wide and in the colour the text asks for.
      agentInfo({ id: 'a3', type: 'Review', status: 'running', tokenCount: 159200, contextWindowSize: 200000, startTime: NOW + 2 }),
    ],
  })
  await start($)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(barsOf(await ui.find({ key: 'card:a1' }))).toEqual([{ width: '80%', tone: 'warning', track: 'inactive' }])
    expect(barsOf(await ui.find({ key: 'card:a2' }))).toEqual([{ width: '79%', tone: 'suggestion', track: 'inactive' }])
    expect(barsOf(await ui.find({ key: 'card:a3' }))).toEqual([{ width: '80%', tone: 'warning', track: 'inactive' }])
    expect((await rows(ui, 'card:a3'))?.at(-1)).toBe('159k · 80% of context')
    expect((await rows(ui, 'card:a1'))?.at(-1)).toBe('160k · 80% of context')
    await ui.unmount()
  }
})

test('a card\'s first row is cut at the card\'s edge by the engine, as the other rows are, for a type of wide characters', async ($, on) => {
  setup(on, { agents: [agentInfo({ id: 'w1', type: '日本語'.repeat(20), status: 'running' })] })
  await start($)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    const button = (await ui.find({ key: 'agent:w1' }))!
    expect(button.children).toHaveLength(1)
    expect(button.children![0]).toMatchObject({ type: 'Text', props: { wrap: 'truncate-end' } })
    await ui.unmount()
  }
})

test('a long summary with line breaks and control characters is one row cut at the card\'s edge', async ($, on) => {
  setup(on, {
    agents: [agentInfo({ id: 'b1', type: 'Explore', status: 'waiting', label: `${'x'.repeat(30)}\u0007\u001b[31m${'y'.repeat(500)}\nsecond line` })],
  })
  await start($)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    const [, row] = (await rows(ui, 'card:b1'))!
    // 80 columns: the section takes 4, the card 4 more.
    expect([...row!].length).toBe(72)
    expect(row!.startsWith(`${'x'.repeat(30)}  [31m`)).toBe(true)
    expect(row!.endsWith('y…')).toBe(true)
    expect(row).not.toMatch(/[\u0000-\u001f]/)
    await ui.unmount()
  }
})

test('separators, bidi controls and zero-width characters in a summary become spaces, and separators split its lines', async ($, on) => {
  setup(on, {
    agents: [agentInfo({ id: 'b1', type: 'Explore', status: 'waiting', label: '\u2028x\u202ey\u2067z\u200bw\ufeffv\u2029second', description: '' })],
  })
  await start($)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await rows(ui, 'card:b1')).toEqual(['… Explore · held · 0s', 'x y z w v'])
    await ui.press({ key: 'agent:b1' })
    expect(await rows(ui, 'card:b1')).toEqual(['… Explore · held · 0s', 'x y z w v', 'second', 'Show transcript'])
    await ui.press({ key: 'agent:b1' })
    await ui.unmount()
  }
})

test('with no live agent the Working now section is absent, and the stage bar still draws', async ($, on) => {
  setup(on, { file: BUILD_RUN, agents: [agentInfo({ id: 'x1', status: 'completed', taskStatus: 'completed' })] })
  await start($)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await ui.find({ key: 'working' })).toBeUndefined()
    expect(await agentTexts(ui)).toEqual([])
    expect((await segments(ui))[1]).toMatch(new RegExp(`^${GLYPH} build 20m$`))
    await ui.unmount()
  }
})

test('an idle teammate has a dim card without emphasis and is not counted as working', async ($, on) => {
  setup(on, { agents: [agentInfo({ id: 't1', type: 'teammate', status: 'idle' })] })
  await start($)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await header(ui)).toBe('Working now · 0')
    const button = await ui.find({ type: 'Button', key: 'agent:t1' })
    expect(button?.props.dimColor).toBe(true)
    expect(nodes(button).filter(part => part.props?.weight)).toEqual([])
    await ui.unmount()
  }
})

test('an agent list that cannot be read says so in the section, and the rest of the pane draws', async ($, on) => {
  setup(on, { file: BUILD_RUN, agents: 'fail' })
  await start($)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await rows(ui, 'working')).toEqual(['Agents · list unavailable'])
    expect(await agentTexts(ui)).toEqual([])
    expect((await segments(ui))[1]).toMatch(new RegExp(`^${GLYPH} build 20m$`))
    expect(await brainLines(ui)).toEqual(['Brain', 'No brain state yet'])
    await ui.unmount()
  }
})

test('at most 12 cards draw, then one line says how many more', async ($, on) => {
  const agents = Array.from({ length: 15 }, (_, n) => agentInfo({ id: `a${String(n).padStart(2, '0')}`, status: 'waiting', startTime: NOW - 15000 + n * 1000 }))
  setup(on, { agents })
  await start($)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await agentTexts(ui)).toEqual(agents.slice(0, 12).map((_, n) => `… general-purpose · held · ${15 - n}s`))
    expect((await rows(ui, 'working'))?.at(-1)).toBe('3 more')
    expect(await header(ui)).toBe('Working now · 15')
    await ui.unmount()
  }
})

const AGENT_START = { turnId: 's', agentId: 'a1' } as never

test('the pane redraws once a second while an agent works, never for its tool calls, and not at all when nothing works', async ($, on) => {
  const draws = countDraws(on)
  const world: World = {}
  const { clock } = setup(on, world)
  await start($)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    const read = () => header(ui)
    await read()

    // Quiet: no agent and no run, so no timer draws.
    draws.n = 0
    for (let i = 0; i < 3; i++) {
      await clock.advance(1000)
      await read()
    }
    expect(draws.n).toBe(0)

    // An agent starts: one draw for the change, then one a second.
    world.agents = [agentInfo({ id: 'a1', type: 'Explore', status: 'running' })]
    await $.turn.start(AGENT_START)
    expect(await read()).toBe('Working now · 1')
    draws.n = 0
    for (let i = 0; i < 3; i++) {
      await clock.advance(1000)
      await read()
    }
    expect(draws.n).toBe(3)

    // Its tool call, with the clock still, draws nothing.
    draws.n = 0
    await $.tool.call({ tool: 'Bash', command: 'ls', agentId: 'a1' } as never)
    await read()
    expect(draws.n).toBe(0)

    // It ends: one draw for the change, then the timer stops.
    world.agents = [agentInfo({ id: 'a1', type: 'Explore', status: 'completed', taskStatus: 'completed' })]
    await $.turn.complete({ ...TURN_END, agentId: 'a1' })
    expect(await read()).toBeUndefined()
    draws.n = 0
    for (let i = 0; i < 6; i++) {
      await clock.advance(1000)
      await read()
    }
    expect(draws.n).toBe(0)
    await ui.unmount()
  }
})

test('a running agent\'s mark is in the success colour and moves once a second, a held one\'s does not', async ($, on) => {
  const { clock } = setup(on, {
    agents: [
      agentInfo({ id: 'r1', type: 'Explore', status: 'running', startTime: NOW - 120000 }),
      agentInfo({ id: 'w1', type: 'Plan', status: 'waiting', startTime: NOW - 60000 }),
    ],
  })
  await start($)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    const [running1, waiting1] = await agentTexts(ui)
    expect((((await ui.find({ key: 'agent:r1' }))!.children[0] as Node).children![0] as Node).props).toMatchObject({ color: 'success' })
    await clock.advance(1000)
    const [running2, waiting2] = await agentTexts(ui)
    expect(running1).toMatch(new RegExp(`^${GLYPH} Explore · 2m$`))
    expect(running2).toMatch(new RegExp(`^${GLYPH} Explore · 2m$`))
    expect(running2![0]).not.toBe(running1![0])
    expect(waiting1).toBe('… Plan · held · 1m')
    expect(waiting2).toBe('… Plan · held · 1m')
    // A held card is not dim, and its type has emphasis.
    expect((await ui.find({ key: 'agent:w1' }))?.props.dimColor).toBeUndefined()
    await ui.unmount()
  }
})

test('after a reload the session start finds the agents that still run and starts the heartbeat', async ($, on) => {
  const draws = countDraws(on)
  const { clock } = setup(on, { agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'running' })] })
  await start($)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await agentTexts(ui)).toEqual([expect.stringMatching(new RegExp(`^${GLYPH} Explore · \\ds$`))])
    draws.n = 0
    await clock.advance(1000)
    await header(ui)
    expect(draws.n).toBe(1)
    await ui.unmount()
  }
})

test('an older agent list read that is slow to record ends does not stop the heartbeat a newer read started', async ($, on) => {
  let redraws = 0
  on('ui.invalidate', () => {
    redraws += 1
    return { value: undefined }
  })
  let hold: Promise<void> | null = null
  let held = false
  on('state.get', async ($, e, next) => {
    if ((e as { key?: string }).key === 'finished' && hold && !held) {
      held = true
      await hold
    }
    return next(e)
  })
  const world: World = { agents: [] }
  const { clock } = setup(on, world)
  await start($)
  let release = (): void => {}
  hold = new Promise<void>(resolve => (release = resolve))
  // Read A sees no agent and pauses where it records the ends.
  const older = $.turn.complete({ ...TURN_END, agentId: 'zz', usage: { input_tokens: 1, output_tokens: 1 } } as never)
  await clock.settle()
  expect(held).toBe(true)
  // Read B sees the agent start and runs the heartbeat.
  world.agents = [agentInfo({ id: 'a1', type: 'Explore', status: 'running' })]
  await $.turn.complete({ ...TURN_END, agentId: 'zz', usage: { input_tokens: 1, output_tokens: 1 } } as never)
  release()
  await older
  redraws = 0
  await clock.advance(1000)
  expect(redraws).toBe(1)
})

const REVIEW_RUN = { feature: 'alpha', stage: 'review', started: at('11:40'), stages: [entry('build', '11:40', '11:50'), entry('review', '11:50')] }

for (const mode of ['background', 'foreground'] as const) {
  test(`a ${mode} agent of the session's run names its step on its card while it runs`, async ($, on) => {
    const world: World = { file: REVIEW_RUN, agentIds: ['r1'] }
    const reviewer = [agentInfo({ id: 'r1', type: 'kitsune:reviewer', status: 'waiting', startTime: NOW })]
    const cards: string[][] = []
    const read = async (): Promise<void> => {
      for (const surface of SURFACES) {
        const ui = await $.ui.mount({ ...PANE, surface })
        cards.push(await agentTexts(ui))
        await ui.unmount()
      }
    }
    if (mode === 'foreground') {
      // The engine starts the agent inside the Agent call and answers only once it ended.
      world.foreground = async toolUseId => {
        await $.agent.spawn({ ...SPAWN, tool_use_id: toolUseId, subagentType: 'kitsune:reviewer' })
        world.agents = reviewer
        await read()
      }
    }
    on('agent.spawn', () => ({ model: 'claude-sonnet-4-5', agentId: 'r1' }))
    setup(on, world)
    await start($)
    await $.tool.call({ tool: 'Agent', description: 'review', prompt: 'p', subagent_type: 'kitsune:reviewer', model: 'sonnet' })
    if (mode === 'background') {
      world.agents = reviewer
      await read()
    }
    expect(cards).toEqual([['… reviewer · review · held · 0s'], ['… reviewer · review · held · 0s']])
  })
}

const SPAWN = {
  tool_use_id: '',
  prompt: 'p',
  description: 'review',
  subagentType: 'general-purpose',
  provider: { plugin: 'engine', tier: 'core' },
  parentModel: 'claude-opus-4-1',
  background: false,
  fork: false,
} as const

test('a card\'s action line names the latest tool call and its target from the moment it starts, and the call writes nothing', async ($, on) => {
  const world: World = { agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'waiting' })] }
  setup(on, world)
  await start($)
  // Before its first call a card has no action line.
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await rows(ui, 'card:a1')).toEqual(['… Explore · held · 0s'])
    await ui.unmount()
  }
  const before = stateWrites
  await $.tool.call({ tool: 'Grep', pattern: 'x', agentId: 'a1' } as never)
  expect(stateWrites).toBe(before)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await rows(ui, 'card:a1')).toEqual(['… Explore · held · 0s', 'Grep x'])
    await ui.unmount()
  }
})

test('the action line holds the command for Bash cut at 80, the path for a file tool, the pattern for a search, else the tool alone', async ($, on) => {
  const world: World = { agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'running' })] }
  setup(on, world)
  await start($)
  const action = async (): Promise<string | undefined> => {
    const ui = await $.ui.mount({ ...PANE, surface: 'terminal', props: { ...PANE.props, bodyColumns: 200 } })
    const line = (await rows(ui, 'card:a1'))?.[1]
    await ui.unmount()
    return line
  }
  await $.tool.call({ tool: 'Bash', command: `echo ${'z'.repeat(100)}`, agentId: 'a1' } as never)
  expect(await action()).toBe(`Bash echo ${'z'.repeat(74)}…`)
  await $.tool.call({ tool: 'Edit', file_path: '/repo/src/Ledger.cs', old_string: 'a', new_string: 'b', agentId: 'a1' } as never)
  expect(await action()).toBe('Edit /repo/src/Ledger.cs')
  await $.tool.call({ tool: 'Glob', pattern: '**/*.cs', agentId: 'a1' } as never)
  expect(await action()).toBe('Glob **/*.cs')
  await $.tool.call({ tool: 'NotebookEdit', notebook_path: '/repo/n.ipynb', new_source: 's', agentId: 'a1' } as never)
  expect(await action()).toBe('NotebookEdit /repo/n.ipynb')
  await $.tool.call({ tool: 'WebFetch', url: 'https://example.com', prompt: 'p', agentId: 'a1' } as never)
  expect(await action()).toBe('WebFetch')
})

test('a press on a card\'s first row unfolds it into its summary, task, folder and transcript button, a second press folds it', async ($, on) => {
  const label = Array.from({ length: 8 }, (_, n) => `line ${n + 1}`).join('\n')
  setup(on, {
    agents: [
      agentInfo({ id: 'a1', type: 'Explore', status: 'waiting', label, description: 'look around', cwd: '/repo/.claude/worktrees/w' }),
      agentInfo({ id: 'a2', type: 'Plan', status: 'waiting', label: 'plan it', description: 'plan it', startTime: NOW + 1 }),
    ],
  })
  await start($)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await rows(ui, 'card:a1')).toEqual(['… Explore · held · 0s', 'line 1'])
    expect(await ui.find({ type: 'Button', key: 'agent:a1/view' })).toBeUndefined()
    await ui.press({ key: 'agent:a1' })
    expect(await rows(ui, 'card:a1')).toEqual([
      '… Explore · held · 0s',
      'line 1',
      'line 2',
      'line 3',
      'line 4',
      'line 5',
      'line 6',
      'task: look around',
      'in /repo/.claude/worktrees/w',
      'Show transcript',
    ])
    await ui.press({ key: 'agent:a2' })
    // Same task as summary and the session's folder: neither is repeated.
    expect(await rows(ui, 'card:a2')).toEqual(['… Plan · held · 0s', 'plan it', 'Show transcript'])
    await ui.press({ key: 'agent:a1' })
    await ui.press({ key: 'agent:a2' })
    expect(await ui.find({ type: 'Button', key: 'agent:a1/view' })).toBeUndefined()
    expect(await rows(ui, 'card:a1')).toEqual(['… Explore · held · 0s', 'line 1'])
    await ui.unmount()
  }
})

test('the transcript button shows the agent, a refusal is a toast, and while it shows the button goes back', async ($, on) => {
  const views: unknown[] = []
  let answer: { deny?: string } = {}
  on('ui.view', (_, e) => {
    views.push(e)
    return { value: answer }
  })
  const { seen } = setup(on, { agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'waiting' })] })
  await start($)
  for (const surface of SURFACES) {
    views.length = 0
    seen.toasts.length = 0
    answer = {}
    const ui = await $.ui.mount({ ...PANE, surface })
    await ui.press({ key: 'agent:a1' })
    await ui.press({ key: 'agent:a1/view' })
    expect(views).toEqual([{ agentId: 'a1' }])
    expect(seen.toasts).toEqual([])
    answer = { deny: 'x' }
    const before = await rows(ui, 'card:a1')
    await ui.press({ key: 'agent:a1/view' })
    expect(seen.toasts).toHaveLength(1)
    expect(seen.toasts[0]).toContain('x')
    expect(await rows(ui, 'card:a1')).toEqual(before)
    await ui.press({ key: 'agent:a1' })
    await ui.unmount()

    answer = {}
    const viewing = await $.ui.mount({ ...PANE, surface, props: { ...PANE.props, view: { agentId: 'a1' } } })
    await viewing.press({ key: 'agent:a1' })
    expect((await viewing.find({ type: 'Button', key: 'agent:a1/view' }))?.text).toBe('Back to the main conversation')
    views.length = 0
    await viewing.press({ key: 'agent:a1/view' })
    expect(views).toEqual([{}])
    await viewing.press({ key: 'agent:a1' })
    await viewing.unmount()
  }
})

test('during a run the denials box holds the last five denials with an error border, and it goes with the run', async ($, on) => {
  const world: World = { file: BUILD_RUN }
  const { clock } = setup(on, world)
  await start($)
  world.agents = [agentInfo({ id: 'a1', type: 'kitsune:builder', status: 'running' })]
  await $.tool.call({ tool: 'Agent', description: 'build it', prompt: 'p', subagent_type: 'kitsune:builder' })
  world.deny = 'Review gate: no /code-review has run'
  for (const n of ['one', 'two', 'three', 'four', 'five', 'six']) await $.tool.call({ tool: 'Bash', command: `git commit -m ${n}` })
  world.deny = undefined
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await rows(ui, 'denials')).toEqual([
      'Denials',
      'Bash git commit -m two: Review gate: no /code-review has run',
      'Bash git commit -m three: Review gate: no /code-review has run',
      'Bash git commit -m four: Review gate: no /code-review has run',
      'Bash git commit -m five: Review gate: no /code-review has run',
      'Bash git commit -m six: Review gate: no /code-review has run',
    ])
    expect((await ui.find({ key: 'denials' }))?.props).toMatchObject({ borderStyle: 'round', borderColor: 'error' })
    expect(await agentTexts(ui)).toEqual([expect.stringMatching(new RegExp(`^${GLYPH} builder · build · 0s$`))])
    await ui.unmount()
  }
  world.file = { ...BUILD_RUN, stage: 'done' }
  await clock.advance(5000)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await ui.find({ key: 'denials' })).toBeUndefined()
    await ui.unmount()
  }
})

test('an active run without a denial has no denials box', async ($, on) => {
  setup(on, { file: BUILD_RUN })
  await start($)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await runTitle(ui)).toMatch(/^alpha  running /)
    expect(await ui.find({ key: 'denials' })).toBeUndefined()
    await ui.unmount()
  }
})

test('a foreground agent\'s history row holds its last tool once its turn ended', async ($, on) => {
  const world: World = { file: REVIEW_RUN, agentIds: ['r1'] }
  world.foreground = async toolUseId => {
    await $.agent.spawn({ ...SPAWN, tool_use_id: toolUseId, subagentType: 'kitsune:reviewer' })
    await $.tool.call({ tool: 'Read', file_path: '/x', agentId: 'r1' } as never)
    await $.turn.complete({ ...TURN_END, agentId: 'r1' })
  }
  on('agent.spawn', () => ({ model: 'claude-sonnet-4-5', agentId: 'r1' }))
  setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'review', prompt: 'p', subagent_type: 'kitsune:reviewer', model: 'sonnet' })
  expect(history()).toEqual(['reviewer · sonnet · review · 0m · Read · done'])
})

test('a foreground agent with no turn end still has its last tool in its history row', async ($, on) => {
  const world: World = { file: REVIEW_RUN, agentIds: ['r1'] }
  world.foreground = async toolUseId => {
    await $.agent.spawn({ ...SPAWN, tool_use_id: toolUseId, subagentType: 'kitsune:reviewer' })
    await $.tool.call({ tool: 'Read', file_path: '/x', agentId: 'r1' } as never)
  }
  on('agent.spawn', () => ({ model: 'claude-sonnet-4-5', agentId: 'r1' }))
  setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'review', prompt: 'p', subagent_type: 'kitsune:reviewer', model: 'sonnet' })
  expect(history()).toEqual(['reviewer · sonnet · review · 0m · Read · done'])
})

const startOn = ($: Engine, surface: (typeof SURFACES)[number]) => $.session.start({ cwd: '/repo', surface, isInteractive: true })

for (const surface of SURFACES) {
  test(`on ${surface}, the status line names one working agent and its minutes, and clears when it ends`, async ($, on) => {
    const world: World = { agents: [agentInfo({ id: 'a1', type: 'kitsune:builder', status: 'running', startTime: NOW - 120000 })] }
    const { seen } = setup(on, world)
    await startOn($, surface)
    expect(seen.status).toEqual(['kitsune · builder 2m'])
    world.agents = [agentInfo({ id: 'a1', type: 'kitsune:builder', status: 'completed', taskStatus: 'completed' })]
    await $.turn.complete({ ...TURN_END, agentId: 'a1' })
    expect(seen.status).toEqual(['kitsune · builder 2m', undefined])
  })

  test(`on ${surface}, the status line counts several working agents and leaves out an idle one`, async ($, on) => {
    const { seen } = setup(on, {
      agents: [
        agentInfo({ id: 'a1', status: 'running' }),
        agentInfo({ id: 'a2', status: 'waiting' }),
        agentInfo({ id: 'a3', status: 'pending' }),
        agentInfo({ id: 't1', status: 'idle' }),
      ],
    })
    await startOn($, surface)
    expect(seen.status).toEqual(['kitsune · 3 agents'])
  })

  test(`on ${surface}, a run's status line starts with the feature and the stage, then the agent`, async ($, on) => {
    const { seen } = setup(on, { file: BUILD_RUN, agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'running', startTime: NOW - 120000 })] })
    await startOn($, surface)
    expect(seen.status).toEqual(['kitsune alpha · build · Explore 2m'])
  })

  test(`on ${surface}, an idle teammate alone or a quiet session clears the status line`, async ($, on) => {
    const world: World = { agents: [agentInfo({ id: 't1', status: 'idle' })] }
    const { seen, clock } = setup(on, world)
    await startOn($, surface)
    world.agents = []
    await clock.advance(5000)
    expect(seen.status).toEqual([undefined])
  })

  test(`on ${surface}, ten heartbeats inside one minute set the status line once`, async ($, on) => {
    const { seen, clock } = setup(on, { agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'running' })] })
    await startOn($, surface)
    for (let i = 0; i < 10; i++) await clock.advance(1000)
    expect(seen.status).toEqual(['kitsune · Explore 0m'])
  })
}

test('an agents-only session makes no model call and writes no file', async ($, on) => {
  let modelCalls = 0
  on('model.complete', () => {
    modelCalls += 1
    return { text: '' } as never
  })
  const world: World = {}
  const { clock, seen } = setup(on, world)
  await start($)
  world.agents = [agentInfo({ id: 'a1', type: 'Explore', status: 'running', label: 'looking' })]
  await $.tool.call({ tool: 'Agent', description: 'look', prompt: 'p', subagent_type: 'Explore' })
  await $.tool.call({ tool: 'Grep', pattern: 'x', agentId: 'a1' } as never)
  await clock.advance(3000)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    await ui.press({ key: 'agent:a1' })
    await ui.press({ key: 'agent:a1' })
    await ui.unmount()
  }
  world.agents = []
  await $.turn.complete({ ...TURN_END, agentId: 'a1' })
  await clock.advance(10000)
  expect(modelCalls).toBe(0)
  expect(seen.writes).toEqual([])
  // Agent start, agent end and the unasked open submitted no prompt.
  expect(seen.opened).toEqual(['kitsune'])
  expect(seen.submitted).toEqual([])
})

const EXPLORE = agentInfo({ id: 'a1', type: 'Explore', status: 'running' })
const SECOND = agentInfo({ id: 'a2', type: 'Plan', status: 'running' })

// R55: the terminal's band draws a run, not a working agent, so with no run the toast stays.
test('on a session drawn on the terminal alone, a pane the engine leaves undrawn gets one toast while an agent works and no run is live', async ($, on) => {
  const world: World = { unplaced: UNDRAWN, surfaces: ['terminal'] }
  const { seen } = setup(on, world)
  await startOn($, 'terminal')
  world.agents = [EXPLORE]
  await $.tool.call({ tool: 'Agent', description: 'look', prompt: 'p', subagent_type: 'Explore' })
  expect(seen.opened).toEqual(['kitsune'])
  expect(seen.toasts).toEqual([`Kitsune: the pane waits undrawn (${UNDRAWN}). /kitsune opens it.`])
})

for (const surface of SURFACES) {
  test(`on ${surface}, an agent that starts in a quiet session opens the pane once, without the keyboard`, async ($, on) => {
    const world: World = {}
    const { seen } = setup(on, world)
    await startOn($, surface)
    expect(seen.opened).toEqual([])
    world.agents = [EXPLORE]
    await $.tool.call({ tool: 'Agent', description: 'look', prompt: 'p', subagent_type: 'Explore' })
    world.agents = [EXPLORE, SECOND]
    await $.turn.start({ turnId: 's', agentId: 'a2' } as never)
    expect(seen.openArgs).toEqual([{ id: 'kitsune', title: 'Kitsune' }])
  })

  test(`on ${surface}, each busy stretch outside a run opens the pane once, and a foreground agent's start counts`, async ($, on) => {
    const world: World = {}
    const { seen, clock } = setup(on, world)
    await startOn($, surface)
    world.agents = [EXPLORE]
    await $.turn.start(AGENT_START)
    world.agents = []
    await $.turn.complete({ ...TURN_END, agentId: 'a1' })
    await clock.advance(1000)
    world.agents = [SECOND]
    await $.turn.start({ turnId: 's', agentId: 'a2' } as never)
    expect(seen.opened).toEqual(['kitsune', 'kitsune'])
  })

  test(`on ${surface}, within one run the pane opens once, though all agents end and another starts`, async ($, on) => {
    const world: World = {}
    const { seen, clock } = setup(on, world)
    await startOn($, surface)
    world.file = BUILD_RUN
    world.agents = [agentInfo({ id: 'a1', type: 'kitsune:builder', status: 'running' })]
    await $.tool.call({ tool: 'Agent', description: 'build it', prompt: 'p', subagent_type: 'kitsune:builder' })
    expect(seen.opened).toEqual(['kitsune'])
    world.agents = []
    await $.turn.complete({ ...TURN_END, agentId: 'a1' })
    await clock.advance(5000)
    world.agents = [agentInfo({ id: 'a2', type: 'kitsune:reviewer', status: 'running' })]
    await $.tool.call({ tool: 'Agent', description: 'review', prompt: 'p', subagent_type: 'kitsune:reviewer' })
    await clock.advance(5000)
    expect(seen.opened).toEqual(['kitsune'])
  })

  test(`on ${surface}, a pane the engine leaves undrawn gets one toast naming /kitsune while the session stays busy`, async ($, on) => {
    const reason = 'unasked panes need 144 columns, the terminal has 100'
    const world: World = { unplaced: reason }
    const { seen } = setup(on, world)
    await startOn($, surface)
    world.agents = [EXPLORE]
    await $.tool.call({ tool: 'Agent', description: 'look', prompt: 'p', subagent_type: 'Explore' })
    world.agents = [EXPLORE, SECOND]
    await $.tool.call({ tool: 'Agent', description: 'plan', prompt: 'p', subagent_type: 'Plan' })
    expect(seen.toasts).toEqual([`Kitsune: the pane waits undrawn (${reason}). /kitsune opens it.`])
  })

  test(`on ${surface}, the status line ends with the hint while the pane is not drawn`, async ($, on) => {
    const world: World = { panes: [], agents: [EXPLORE] }
    const { seen, clock } = setup(on, world)
    await startOn($, surface)
    expect(seen.status).toEqual(['kitsune · Explore 0m · /kitsune opens the pane'])
    world.panes = [{ id: 'kitsune', title: 'Kitsune', isShown: true, isFocused: false, isPlaced: false }]
    await clock.advance(1000)
    expect(seen.status).toEqual(['kitsune · Explore 0m · /kitsune opens the pane'])
    world.panes = [{ id: 'kitsune', title: 'Kitsune', isShown: true, isFocused: false, isPlaced: true }]
    await clock.advance(1000)
    expect(seen.status).toEqual(['kitsune · Explore 0m · /kitsune opens the pane', 'kitsune · Explore 0m'])
  })

  test(`on ${surface}, during a run with no agent the status line keeps the hint, and a quiet session has none`, async ($, on) => {
    const world: World = { panes: [], file: BUILD_RUN }
    const { seen, clock } = setup(on, world)
    await startOn($, surface)
    expect(seen.status).toEqual(['kitsune alpha · build · /kitsune opens the pane'])
    world.file = undefined
    await clock.advance(5000)
    expect(seen.status).toEqual(['kitsune alpha · build · /kitsune opens the pane', undefined])
  })

  test(`on ${surface}, /kitsune opens the pane at any time`, async ($, on) => {
    const { seen } = setup(on, {})
    await startOn($, surface)
    const answer = await $.command.run({ command: 'kitsune', args: '', origin: { kind: 'composer' }, presentation: { isFullscreen: false, columns: 80 } })
    expect(answer.text).toBe('Kitsune pane opened.')
    expect(seen.opened).toEqual(['kitsune'])
  })
}

test('a foreground agent that spawns and then throws is failed in the history', async ($, on) => {
  const world: World = { file: REVIEW_RUN, agentIds: ['r1'] }
  world.foreground = async toolUseId => {
    await $.agent.spawn({ ...SPAWN, tool_use_id: toolUseId, subagentType: 'kitsune:reviewer' })
    throw new Error('interrupted')
  }
  on('agent.spawn', () => ({ model: 'claude-sonnet-4-5', agentId: 'r1' }))
  setup(on, world)
  await start($)
  await expect($.tool.call({ tool: 'Agent', description: 'review', prompt: 'p', subagent_type: 'kitsune:reviewer', model: 'sonnet' })).rejects.toThrow()
  expect(history()).toEqual(['reviewer · sonnet · review · 0m · failed'])
})

test('two Agent calls at one mocked time each end with their own status', async ($, on) => {
  const world: World = { file: REVIEW_RUN, agentIds: ['r1', 'r2'] }
  const { clock } = setup(on, world)
  await start($)
  const call = (description: string, tool_use_id: string) =>
    $.tool.call({ tool: 'Agent', description, prompt: 'p', subagent_type: 'kitsune:reviewer', model: 'sonnet', tool_use_id } as never)
  await Promise.all([call('one', 'c1'), call('two', 'c2')])
  await $.turn.complete({ ...TURN_END, agentId: 'r2', reason: 'error' } as never)
  await $.turn.complete({ ...TURN_END, agentId: 'r1' })
  await clock.advance(0)
  expect(history()).toEqual(['reviewer · sonnet · review · 0m · done', 'reviewer · sonnet · review · 0m · failed'])
})

for (const surface of SURFACES) {
  test(`on ${surface}, an agent the list still calls running after its turn completed stays drawn until the list says it ended`, async ($, on) => {
    const draws = countDraws(on)
    const world: World = {}
    const { clock } = setup(on, world)
    await start($)
    const ui = await $.ui.mount({ ...PANE, surface })
    world.agents = [EXPLORE]
    await $.turn.start(AGENT_START)
    await header(ui)
    await $.turn.complete({ ...TURN_END, agentId: 'a1' })
    expect(await header(ui)).toBe('Working now · 1')
    expect(await agentTexts(ui)).toEqual([expect.stringMatching(new RegExp(`^${GLYPH} Explore · \\ds$`))])
    // The list catches up: the next tick draws the header with no working agent, and no tick draws after it.
    world.agents = [agentInfo({ id: 'a1', type: 'Explore', status: 'completed', taskStatus: 'completed' })]
    draws.n = 0
    await clock.advance(1000)
    expect(await header(ui)).toBeUndefined()
    expect(await agentTexts(ui)).toEqual([])
    expect(draws.n).toBe(1)
    draws.n = 0
    for (let i = 0; i < 6; i++) {
      await clock.advance(1000)
      await header(ui)
    }
    expect(draws.n).toBe(0)
    await ui.unmount()
  })

  test(`on ${surface}, a teammate whose next turn starts while the list still calls it running is counted and keeps the heartbeat`, async ($, on) => {
    const draws = countDraws(on)
    const world: World = {}
    const { clock } = setup(on, world)
    await start($)
    const ui = await $.ui.mount({ ...PANE, surface })
    world.agents = [EXPLORE]
    await $.turn.start(AGENT_START)
    await $.turn.complete({ ...TURN_END, agentId: 'a1' })
    await $.turn.start(AGENT_START)
    expect(await header(ui)).toBe('Working now · 1')
    draws.n = 0
    await clock.advance(1000)
    await header(ui)
    expect(draws.n).toBe(1)
    await ui.unmount()
  })

  test(`on ${surface}, the status line holds one text across heartbeats during a run with one working agent`, async ($, on) => {
    const world: World = { file: BUILD_RUN, agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'running', startTime: NOW })] }
    const { seen, clock } = setup(on, world)
    await startOn($, surface)
    await $.turn.start(AGENT_START)
    for (let i = 0; i < 12; i++) await clock.advance(1000)
    expect(seen.status).toEqual(['kitsune alpha · build · Explore 0m'])
  })

  test(`on ${surface}, an idle teammate that turns running after one failed list read does not bring a closed pane back`, async ($, on) => {
    const world: World = { agents: [agentInfo({ id: 't1', type: 'teammate', status: 'idle' })] }
    const { seen, clock } = setup(on, world)
    await startOn($, surface)
    world.agents = 'fail'
    await clock.advance(5000)
    world.agents = [agentInfo({ id: 't1', type: 'teammate', status: 'running' })]
    await clock.advance(5000)
    await $.turn.start({ turnId: 's', agentId: 't1' } as never)
    expect(seen.opened).toEqual([])
  })

  test(`on ${surface}, a run that starts in a stretch whose open threw opens the pane`, async ($, on) => {
    const world: World = { openFails: 1 }
    const { seen, clock } = setup(on, world)
    await startOn($, surface)
    world.agents = [EXPLORE]
    await $.tool.call({ tool: 'Agent', description: 'look', prompt: 'p', subagent_type: 'Explore' })
    expect(seen.opened).toEqual(['kitsune'])
    world.file = BUILD_RUN
    await clock.advance(5000)
    expect(seen.opened).toEqual(['kitsune', 'kitsune'])
  })
}

for (const surface of SURFACES) {
  test(`on ${surface}, a run that starts inside a busy stretch that opened the pane opens nothing more`, async ($, on) => {
    const world: World = {}
    const { seen, clock } = setup(on, world)
    await startOn($, surface)
    world.agents = [EXPLORE]
    await $.tool.call({ tool: 'Agent', description: 'look', prompt: 'p', subagent_type: 'Explore' })
    expect(seen.opened).toEqual(['kitsune'])
    world.file = BUILD_RUN
    await clock.advance(5000)
    await $.tool.call({ tool: 'Read', file_path: '/x' } as never)
    expect(seen.opened).toEqual(['kitsune'])
  })

  test(`on ${surface}, an idle teammate that turns running does not bring a closed pane back`, async ($, on) => {
    const world: World = { agents: [agentInfo({ id: 't1', type: 'teammate', status: 'idle' })] }
    const { seen, clock } = setup(on, world)
    await startOn($, surface)
    world.agents = [agentInfo({ id: 't1', type: 'teammate', status: 'running' })]
    await clock.advance(5000)
    await $.turn.start({ turnId: 's', agentId: 't1' } as never)
    expect(seen.opened).toEqual([])
    expect(seen.toasts).toEqual([])
  })

  test(`on ${surface}, a run that starts in a stretch it did not open the pane for opens it once, whatever key an earlier stretch left`, async ($, on) => {
    const world: World = {}
    const { seen, clock } = setup(on, world)
    await startOn($, surface)
    world.agents = [EXPLORE]
    await $.turn.start(AGENT_START)
    expect(seen.opened).toEqual(['kitsune'])
    world.agents = []
    await $.turn.complete({ ...TURN_END, agentId: 'a1' })
    await clock.advance(5000)
    // A reload while agents run: the session start reads the list and opens nothing.
    world.agents = [SECOND]
    await startOn($, surface)
    expect(seen.opened).toEqual(['kitsune'])
    world.file = BUILD_RUN
    await clock.advance(5000)
    expect(seen.opened).toEqual(['kitsune', 'kitsune'])
    await clock.advance(5000)
    expect(seen.opened).toEqual(['kitsune', 'kitsune'])
  })

  test(`on ${surface}, one failed agent-list read leaves the status line and the heartbeat as they were`, async ($, on) => {
    const world: World = { agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'running', startTime: NOW })] }
    const { seen, clock } = setup(on, world)
    await startOn($, surface)
    expect(seen.status).toEqual(['kitsune · Explore 0m'])
    world.agents = 'fail'
    await clock.advance(5000)
    expect(seen.status).toEqual(['kitsune · Explore 0m'])
    world.agents = [agentInfo({ id: 'a1', type: 'Explore', status: 'running', startTime: NOW })]
    await clock.advance(5000)
    expect(seen.status).toEqual(['kitsune · Explore 0m'])
  })

  test(`on ${surface}, an agent's minutes in the status line truncate`, async ($, on) => {
    const world: World = { agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'running', startTime: NOW - 59000 })] }
    const { seen, clock } = setup(on, world)
    await startOn($, surface)
    expect(seen.status).toEqual(['kitsune · Explore 0m'])
    await clock.advance(31000)
    expect(seen.status.at(-1)).toBe('kitsune · Explore 1m')
  })
}

// --- what the last review of the Agents section left open

for (const surface of SURFACES) {
  test(`on ${surface}, a run's status line still shows on an engine without the agent list`, async ($, on) => {
    const { seen } = setup(on, { file: BUILD_RUN, agents: 'fail' })
    await startOn($, surface)
    expect(seen.status).toEqual(['kitsune alpha · build'])
  })

  test(`on ${surface}, an agent-list answer that arrives after a newer one changes nothing`, async ($, on) => {
    const world: World = {}
    const { seen, clock } = setup(on, world)
    await startOn($, surface)
    // The first read answers late and still names the agent. The reads asked after it answer at once: it has ended.
    let reads = 0
    world.agents = async () => {
      reads += 1
      if (reads > 1) return []
      await clock.sleep(500)
      return [EXPLORE]
    }
    const first = $.turn.start(AGENT_START)
    await clock.settle()
    await $.turn.complete({ ...TURN_END, agentId: 'a1' })
    await clock.advance(500)
    await first
    expect(seen.opened).toEqual([])
    expect(seen.status).toEqual([undefined])
  })

  test(`on ${surface}, a status read that answers late does not overwrite the status of a newer read`, async ($, on) => {
    const world: World = {}
    const { seen, clock } = setup(on, world)
    await startOn($, surface)
    // The main turn's end reads the list for the status and gets its answer late: no agent. An agent starts meanwhile.
    let reads = 0
    world.agents = async () => {
      reads += 1
      if (reads > 1) return [EXPLORE]
      await clock.sleep(500)
      return []
    }
    const ended = $.turn.complete(TURN_END)
    await clock.settle()
    await $.turn.start(AGENT_START)
    await clock.advance(500)
    await ended
    expect(seen.status).toEqual([undefined, 'kitsune · Explore 0m'])
  })

  test(`on ${surface}, a heartbeat that finds the last one still reading the agent list starts no second read`, async ($, on) => {
    const world: World = { agents: [EXPLORE] }
    const { clock } = setup(on, world)
    await startOn($, surface)
    // The first tick's read takes a second and a half, so the second tick finds it under way.
    let reads = 0
    world.agents = async () => {
      reads += 1
      if (reads === 1) await clock.sleep(1500)
      return [EXPLORE]
    }
    await clock.advance(1000)
    await clock.advance(1000)
    expect(reads).toBe(1)
    await clock.advance(1000)
    expect(reads).toBe(2)
  })

  test(`on ${surface}, a heartbeat read that never answers is given up after ten ticks`, async ($, on) => {
    const world: World = { agents: [EXPLORE] }
    const { clock } = setup(on, world)
    await startOn($, surface)
    // The first tick's read stays out for the whole test. The polls at 5 and 10 seconds read too, so the count is relative.
    let reads = 0
    world.agents = async () => {
      reads += 1
      if (reads === 1) await clock.sleep(3600000)
      return [EXPLORE]
    }
    for (let i = 0; i < 10; i++) await clock.advance(1000)
    const before = reads
    await clock.advance(1000)
    expect(reads).toBe(before + 1)
  })

  test(`on ${surface}, a status whose pane answer comes late does not overwrite a newer status`, async ($, on) => {
    const world: World = {}
    const { seen, clock } = setup(on, world)
    // The first question about the pane answers late: not drawn.
    let asks = 0
    on('ui.panes', async () => {
      asks += 1
      if (asks === 1) await clock.sleep(500)
      return { value: [] }
    })
    await startOn($, surface)
    world.agents = [EXPLORE]
    const first = $.turn.start(AGENT_START)
    await clock.settle()
    // The agent has ended before that answer arrives: the newer status is the empty one.
    world.agents = []
    await $.turn.complete({ ...TURN_END, agentId: 'a1' })
    await clock.advance(500)
    await first
    expect(seen.status).toEqual([undefined])
  })

  test(`on ${surface}, a pane row without the shown field counts as drawn, so there is no hint`, async ($, on) => {
    const { seen } = setup(on, {
      panes: [{ id: 'kitsune', title: 'Kitsune', isFocused: false, isPlaced: true } as never],
      agents: [EXPLORE],
    })
    await startOn($, surface)
    expect(seen.status).toEqual(['kitsune · Explore 0m'])
  })

  test(`on ${surface}, the status line keeps the hint while the pane is a tab behind another pane`, async ($, on) => {
    const { seen } = setup(on, {
      panes: [{ id: 'kitsune', title: 'Kitsune', isShown: false, isFocused: false, isPlaced: true }],
      agents: [EXPLORE],
    })
    await startOn($, surface)
    expect(seen.status).toEqual(['kitsune · Explore 0m · /kitsune opens the pane'])
  })
}

test('a character that is no letter, mark, number, punctuation, symbol or space becomes a space in a summary', async ($, on) => {
  // An Arabic letter mark, a word joiner, an invisible plus, a Mongolian vowel separator, a soft hyphen,
  // a private-use character and an unassigned one.
  setup(on, { agents: [agentInfo({ id: 'b1', type: 'Explore', status: 'waiting', label: 'a\u061cb\u2060c\u2064d\u180ee\u00adf\ue000g\u0378h' })] })
  await start($)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect((await rows(ui, 'card:b1'))?.[1]).toBe('a b c d e f g h')
    await ui.unmount()
  }
})

test('letters of any script, combining marks, numbers, punctuation and emoji in a summary stay as they are', async ($, on) => {
  setup(on, { agents: [agentInfo({ id: 'b1', type: 'Explore', status: 'waiting', label: 'Grüße, 日本語 №5 (ok) 👍🏽 e\u0301' })] })
  await start($)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect((await rows(ui, 'card:b1'))?.[1]).toBe('Grüße, 日本語 №5 (ok) 👍🏽 e\u0301')
    await ui.unmount()
  }
})

test('a long denial is cut by characters, so an emoji at the cut is not split', async ($, on) => {
  const world: World = { file: BUILD_RUN }
  setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'build it', prompt: 'p', subagent_type: 'kitsune:builder' })
  // 80 columns leave 76 in the box: 75 characters and the ellipsis, the emoji the 76th.
  world.deny = `${'x'.repeat(66)}😀 and more`
  await $.tool.call({ tool: 'Bash', command: 'ls' })
  world.deny = undefined
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    const texts = (await ui.findAll({ type: 'Text' })).map(element => element.text)
    expect(texts.filter(text => text.startsWith('Bash ls: '))).toEqual([`Bash ls: ${'x'.repeat(66)}…`])
    await ui.unmount()
  }
})

test('a denial with a line break and a bidi control draws as one plain line in the box', async ($, on) => {
  const world: World = { file: BUILD_RUN }
  setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'build it', prompt: 'p', subagent_type: 'kitsune:builder' })
  world.deny = 'Review gate:\u202e no\n/code-review'
  await $.tool.call({ tool: 'Bash', command: 'git commit\n-m one' })
  world.deny = undefined
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    const texts = (await ui.findAll({ type: 'Text' })).map(element => element.text)
    expect(texts.filter(text => text.includes('Review gate'))).toEqual(['Bash git commit -m one: Review gate:  no /code-review'])
    await ui.unmount()
  }
})

test('the transcript button\'s label is cut at the card\'s edge', async ($, on) => {
  setup(on, { agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'waiting' })] })
  await start($)
  for (const surface of SURFACES) {
    // 20 columns leave 12 inside a card.
    const ui = await $.ui.mount({ ...PANE, surface, props: { ...PANE.props, bodyColumns: 20 } })
    await ui.press({ key: 'agent:a1' })
    expect((await ui.find({ type: 'Button', key: 'agent:a1/view' }))?.text).toBe('Show transc…')
    await ui.press({ key: 'agent:a1' })
    await ui.unmount()
  }
})


// --- pane-dashboard: the run card

test('an active run\'s title row has the feature with emphasis, a running badge in the success colour, and its time, tokens, fix rounds, blockers and PR', async ($, on) => {
  const file = { feature: 'alpha', stage: 'review', started: at('11:00'), fixRounds: 2, blockers: 1, prNumber: 12, stages: [entry('build', '11:00', '11:30'), entry('review', '11:30')] }
  setup(on, { file })
  await start($)
  // The session owns the run, so its turn counts for it.
  await $.tool.call({ tool: 'Agent', description: 'review', prompt: 'p', subagent_type: 'kitsune:reviewer' })
  await $.turn.complete({ ...TURN_END, usage: { input_tokens: 600000, output_tokens: 10000 } } as never)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await runTitle(ui)).toBe('alpha  running   1h00m · 610K tokens · fix 2/3 · 1 blocker · PR 12')
    expect(((await firstText(ui, 'run'))!.children![0] as Node)).toMatchObject({ props: { weight: 'bold' }, children: ['alpha'] })
    expect(await badge(ui)).toMatchObject({ props: { backgroundColor: 'success', color: 'inverseText' }, children: [' running '] })
    expect(await ui.find({ key: 'tiles' })).toBeUndefined()
    expect(await ui.find({ key: 'split' })).toBeUndefined()
    await ui.unmount()
  }
})

test('an active run\'s title row leaves out a time, tokens, fix rounds and blockers at zero, and a PR it has none of', async ($, on) => {
  setup(on, { file: { feature: 'beta', stage: 'build', started: at('11:59'), stages: [{ name: 'build', status: 'todo' }] } })
  await start($)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await runTitle(ui)).toBe('beta  running ')
    await ui.unmount()
  }
})

test('a time under one minute is shown in seconds', async ($, on) => {
  setup(on, { file: { feature: 'beta', stage: 'build', started: '2026-10-30T11:59:30.000Z', stages: [{ name: 'build', status: 'running', started: '2026-10-30T11:59:30.000Z' }] } })
  await start($)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await runTitle(ui)).toBe('beta  running   30s')
  await ui.unmount()
})

for (const [stage, tone] of [['done', 'success'], ['merged', 'merged'], ['stopped', 'warning']] as const) {
  test(`a ${stage} run has a ${stage} badge in the ${tone} colour, and its title row holds only its blockers and PR`, async ($, on) => {
    const file = { ...DONE, stage, fixRounds: 2, blockers: 3, stages: [entry('build', '11:00', '11:30')] }
    setup(on, { file })
    await start($)
    for (const surface of SURFACES) {
      const ui = await $.ui.mount({ ...PANE, surface })
      expect(await runTitle(ui)).toBe(`alpha  ${stage}   3 blockers · PR 7  ${ran(at('11:00'), at('11:30'))}`)
      expect(await badge(ui)).toMatchObject({ props: { backgroundColor: tone }, children: [` ${stage} `] })
      expect(await tiles(ui)).toEqual(['Pipeline | 30m', 'Tokens | not recorded', 'Agents | not recorded', 'Fix rounds | 2 | the limit is 3'])
      await ui.unmount()
    }
  })
}

test('a merged run whose entry started a day ago and never ended shows the time of its ended entries, and the same an hour later', async ($, on) => {
  // The review entry has run without an end since the day before: counted to now, it would add a day.
  const { clock } = setup(on, { file: { ...DONE, stage: 'merged', stages: [entry('build', '11:00', '11:30'), { name: 'review', status: 'running', started: '2026-10-29T11:30:00.000Z' }] } })
  await start($)
  const read = async (): Promise<string> => {
    const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
    const [time] = await tiles(ui)
    await ui.unmount()
    return time ?? ''
  }
  expect(await read()).toBe('Pipeline | 30m')
  await clock.advance(60 * 60 * 1000)
  expect(await read()).toBe('Pipeline | 30m')
})

test('stage entries that cannot be read add no time, never a negative one or NaN, and the split counts only the readable time', async ($, on) => {
  const odd = [
    entry('build', '11:00', '11:30'),
    { name: 'build', status: 'done' },
    { name: 'review', status: 'done', started: at('11:30'), ended: at('11:20') },
    { name: 'verify', status: 'done', started: 'not a date', ended: at('11:40') },
  ]
  setup(on, { file: { ...DONE, stages: odd } })
  await start($)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    // Only the one readable entry counts: an end before its start or a date that does not parse adds nothing.
    expect((await tiles(ui))[0]).toBe('Pipeline | 30m')
    expect(((await ui.find({ key: 'split' }))?.children as Node[]).map(part => [part.props?.key, part.props?.width])).toEqual([['build', '100%']])
    const all = [...(await ui.findAll({ type: 'Text' })), ...(await ui.findAll({ type: 'Button' }))].map(element => element.text)
    expect(all.filter(text => /NaN|-\d|undefined/.test(text))).toEqual([])
    await ui.unmount()
  }
})

test('the stage bar fills a done step in the success colour with a check, the running step in the highlight colour with emphasis, and leaves a step to come empty and dim', async ($, on) => {
  setup(on, { file: LOOP })
  await start($)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    const stages = (await ui.find({ key: 'stages' }))!
    const [shape, build, review, verify, ship] = stages.children as Node[]
    expect(barsOf(stages)).toEqual([
      { width: '100%', tone: 'success', track: 'inactive' },
      { width: '100%', tone: 'success', track: 'inactive' },
      { width: '100%', tone: 'claude', track: 'inactive' },
      { width: '0%', tone: 'claude', track: 'inactive' },
      { width: '0%', tone: 'claude', track: 'inactive' },
    ])
    const label = (segment: Node) => segment.children![0] as Node
    const styledParts = (segment: Node) => (label(segment).children as Node[]).filter(part => typeof part === 'object')
    for (const done of [shape!, build!]) expect(styledParts(done)).toMatchObject([{ props: { color: 'success' }, children: ['✔'] }])
    expect(styledParts(review!).map(part => part.props?.color ?? part.props?.weight)).toEqual(['claude', 'bold'])
    for (const later of [verify!, ship!]) {
      expect(label(later).props).toMatchObject({ dimColor: true })
      expect((label(later).children ?? []).filter(part => typeof part === 'object')).toEqual([])
    }
    // Segments are not pressable.
    expect(await ui.findAll({ type: 'Button' })).toEqual([])
    await ui.unmount()
  }
})

test('a run with an entry the runbook drops shows the time of its steps, so the tile and the split agree', async ($, on) => {
  setup(on, { file: { ...DONE, stages: [entry('build', '11:00', '11:30'), entry('deploy', '11:30', '11:40'), entry('ship', '11:40', '11:45')] } })
  await start($)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await tiles(ui))[0]).toBe('Pipeline | 35m')
  expect(await legendOf(ui)).toBe('build 30m   ship 5m')
  await ui.unmount()
})

test('a stopped run\'s step that never ended shows a stopped mark in the warning colour and does not move', async ($, on) => {
  const { clock } = setup(on, { file: { ...DONE, stage: 'stopped', stages: [entry('build', '11:00', '11:30'), entry('review', '11:30')] } })
  await start($)
  const read = async () => {
    const ui = await $.ui.mount({ ...PANE, surface: 'terminal' })
    const review = (((await ui.find({ key: 'stages' }))!.children as Node[])[2])!
    await ui.unmount()
    return review
  }
  const first = await read()
  expect(rowsOf(first)).toEqual(['■ review'])
  expect(first.children![0]).toMatchObject({ children: [{ props: { color: 'warning' }, children: ['■'] }, ' ', 'review'] })
  expect(barsOf(first)).toEqual([{ width: '100%', tone: 'warning', track: 'inactive' }])
  await clock.advance(1000)
  expect(await read()).toEqual(first)
})

test('a finished run\'s tiles show its time, tokens, agents and fix rounds, wrap when they do not fit, and its split leaves out a step without time', async ($, on) => {
  const world: World = { file: BUILD_RUN }
  const { clock } = setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'build it', prompt: 'p', subagent_type: 'kitsune:builder' })
  await $.turn.complete({ ...TURN_END, agentId: 'a1', usage: { input_tokens: 12000, output_tokens: 3000 } } as never)
  world.file = { ...BUILD_RUN, stage: 'done', stages: [entry('build', '11:40', '11:50')] }
  await clock.advance(5000)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    // No cached tokens and no shaping: neither the tokens tile nor the agents tile has a second line.
    expect(await tiles(ui)).toEqual(['Pipeline | 10m', 'Tokens | 15K', 'Agents | 1', 'Fix rounds | 0 | the limit is 3'])
    expect((await ui.find({ key: 'tiles' }))?.props).toMatchObject({ flexDirection: 'row', flexWrap: 'wrap' })
    expect(((await ui.find({ key: 'split' }))?.children as Node[]).map(part => [part.props?.key, part.props?.width])).toEqual([['build', '100%']])
    expect(await legendOf(ui)).toBe('build 10m')
    await ui.unmount()
  }
})

// --- pane-dashboard: waits for you

// Agent calls the check puts to a person: the request below holds each for as long as `held` says, then nobody answers.
const asked = (on: On, clock: { sleep: (ms: number) => Promise<void> }, held: (input: Record<string, unknown>) => number) => {
  on('tool.check', () => ({ decision: 'ask', reason: 'a person decides' }))
  on('classic.PermissionRequest', async (_, e) => {
    await clock.sleep(held(e.tool_input as Record<string, unknown>))
    return {}
  })
}

test('an agent whose call has waited for Max for two seconds says waits for you, with a warning border, in the title and in the status line, until the call ends', async ($, on) => {
  const world: World = { agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'running' })] }
  const { clock, seen } = setup(on, world)
  asked(on, clock, () => 3000)
  await start($)
  const call = $.tool.call({ tool: 'Bash', command: 'npm test', agentId: 'a1' } as never)
  await clock.advance(1000)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    // The action line is there from the moment the call starts.
    expect(await rows(ui, 'card:a1')).toEqual([expect.stringMatching(new RegExp(`^${GLYPH} Explore · 1s$`)), 'Bash npm test'])
    expect(await header(ui)).toBe('Working now · 1')
    await ui.unmount()
  }
  expect(seen.status.at(-1)).toBe('kitsune · Explore 0m')

  await clock.advance(1000)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await agentTexts(ui)).toEqual(['! Explore · waits for you · 2s'])
    expect((await ui.find({ key: 'card:a1' }))?.props).toMatchObject({ borderStyle: 'round', borderColor: 'warning' })
    expect(await header(ui)).toBe('Working now · 1 · 1 waits for you')
    await ui.unmount()
  }
  expect(seen.status.at(-1)).toBe('kitsune · Explore 0m · 1 waits for you')

  await clock.advance(1000)
  await call
  await clock.advance(1000)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await agentTexts(ui)).toEqual([expect.stringMatching(new RegExp(`^${GLYPH} Explore · 4s$`))])
    expect((await ui.find({ key: 'card:a1' }))?.props.borderColor).toBeUndefined()
    expect(await header(ui)).toBe('Working now · 1')
    await ui.unmount()
  }
  expect(seen.status.at(-1)).toBe('kitsune · Explore 0m')
})

test('a permission request a hook answers within two seconds marks nothing, though the call runs on', async ($, on) => {
  let release = (): void => {}
  const world: World = { agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'running' })], hold: () => new Promise<void>(resolve => (release = resolve)) }
  const { clock, seen } = setup(on, world)
  on('tool.check', () => ({ decision: 'ask', reason: 'a hook decides' }))
  on('classic.PermissionRequest', async () => {
    await clock.sleep(1000)
    return { decision: { behavior: 'allow' } }
  })
  await start($)
  const call = $.tool.call({ tool: 'Bash', command: 'npm test', agentId: 'a1' } as never)
  for (let i = 0; i < 4; i++) {
    await clock.advance(1000)
    const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
    expect(await agentTexts(ui)).toEqual([expect.stringMatching(new RegExp(`^${GLYPH} Explore · ${i + 1}s$`))])
    await ui.unmount()
  }
  expect(seen.status.filter(text => text?.includes('for you'))).toEqual([])
  release()
  await call
})

test('a call whose check takes five seconds and raises no permission request to a person marks nothing', async ($, on) => {
  const world: World = { agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'running' })] }
  const { clock, seen } = setup(on, world)
  // A classifier or a rule settles the ask without Max, however long it takes.
  on('tool.check', async () => {
    await clock.sleep(5000)
    return { decision: 'allow' }
  })
  await start($)
  const call = $.tool.call({ tool: 'Bash', command: 'sleep 5', agentId: 'a1' } as never)
  await clock.advance(4000)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await agentTexts(ui)).toEqual([expect.stringMatching(new RegExp(`^${GLYPH} Explore · 4s$`))])
    expect(await header(ui)).toBe('Working now · 1')
    await ui.unmount()
  }
  expect(seen.status.filter(text => text?.includes('for you'))).toEqual([])
  await clock.advance(1000)
  await call
})

test('two held calls of one agent are two waits: the end of one leaves the other, and two waiting agents read wait for you', async ($, on) => {
  const world: World = { agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'running' }), agentInfo({ id: 'a2', type: 'Plan', status: 'running' })] }
  const { clock, seen } = setup(on, world)
  asked(on, clock, input => (input.command === 'one' ? 3000 : 6000))
  await start($)
  const calls = [
    $.tool.call({ tool: 'Bash', command: 'one', agentId: 'a1' } as never),
    $.tool.call({ tool: 'Bash', command: 'two', agentId: 'a1' } as never),
    $.tool.call({ tool: 'Bash', command: 'three', agentId: 'a2' } as never),
  ]
  await clock.advance(2000)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await header(ui)).toBe('Working now · 2 · 2 wait for you')
  expect(seen.status.at(-1)).toBe('kitsune · 2 agents · 2 wait for you')
  await ui.unmount()
  // Call one has ended: a1 still waits on call two.
  await clock.advance(2000)
  const later = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await agentTexts(later)).toEqual(['! Explore · waits for you · 4s', '! Plan · waits for you · 4s'])
  await later.unmount()
  await clock.advance(3000)
  await Promise.all(calls)
  await clock.advance(1000)
  const done = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await header(done)).toBe('Working now · 2')
  await done.unmount()
  expect(seen.status.at(-1)).toBe('kitsune · 2 agents')
})

test('the permission observer passes on what the hooks beneath answer, and a failure beneath stays a failure', async ($, on) => {
  const world: World = { agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'running' })] }
  setup(on, world)
  let answer: () => unknown = () => ({ decision: { behavior: 'deny', message: 'no' } })
  on('classic.PermissionRequest', async () => answer() as never)
  await start($)
  const request = { tool_name: 'Bash', tool_input: { command: 'rm -rf /' }, agent_id: 'a1' } as never
  expect(await $.classic.PermissionRequest(request)).toEqual({ decision: { behavior: 'deny', message: 'no' } })
  answer = () => ({ decision: { behavior: 'allow', updatedInput: { command: 'ls' } } })
  expect(await $.classic.PermissionRequest(request)).toEqual({ decision: { behavior: 'allow', updatedInput: { command: 'ls' } } })
  answer = () => ({})
  expect(await $.classic.PermissionRequest(request)).toEqual({})
  answer = () => {
    throw new Error('beneath')
  }
  // The engine skips a hook that throws, so the request fails as it would with nothing beneath: no answer is made up.
  await expect($.classic.PermissionRequest(request)).rejects.toThrow()
})

test('of 14 agents 12 have cards, and the line for the rest says how many of them wait for you', async ($, on) => {
  const agents = Array.from({ length: 14 }, (_, n) => agentInfo({ id: `a${String(n).padStart(2, '0')}`, status: 'running', startTime: NOW + n }))
  const world: World = { agents }
  const { clock } = setup(on, world)
  asked(on, clock, () => 10000)
  await start($)
  const calls = ['a12', 'a13'].map(id => $.tool.call({ tool: 'Bash', command: 'npm test', agentId: id } as never))
  await clock.advance(2000)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await agentTexts(ui)).toHaveLength(12)
    expect((await rows(ui, 'working'))?.at(-1)).toBe('2 more · 2 wait for you')
    expect(await header(ui)).toBe('Working now · 14 · 2 wait for you')
    await ui.unmount()
  }
  await clock.advance(9000)
  await Promise.all(calls)
})

// --- pane-dashboard: finished

test('a finished row holds a result mark in its colour, the type, the model, the step, the time it ran and its tokens, and is not pressable', async ($, on) => {
  const world: World = { file: BUILD_RUN, agentIds: ['a1', 'a2', 'a3'] }
  const { clock } = setup(on, world)
  await start($)
  const builder = agentInfo({ id: 'a1', type: 'kitsune:builder', model: 'claude-opus-4-1', status: 'running', startTime: NOW - 90000, tokenCount: 21000 })
  const explore = agentInfo({ id: 'x2', type: 'Explore', model: 'claude-haiku-4-5', status: 'running', startTime: NOW - 20000, tokenCount: 3000 })
  const plan = agentInfo({ id: 'x3', type: 'Plan', status: 'running', startTime: NOW - 5000 })
  world.agents = [builder, explore, plan]
  await $.tool.call({ tool: 'Agent', description: 'build it', prompt: 'p', subagent_type: 'kitsune:builder' })
  world.agents = [
    { ...builder, status: 'completed', taskStatus: 'completed' },
    agentInfo({ id: 'x2', type: 'Explore', model: 'claude-haiku-4-5', status: 'failed', taskStatus: 'failed', startTime: NOW - 20000, tokenCount: 3000 }),
    agentInfo({ id: 'x3', type: 'Plan', status: 'killed', taskStatus: 'killed', startTime: NOW - 5000 }),
  ]
  await clock.advance(1000)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await rows(ui, 'finished')).toEqual(['Finished · 3', '■ Plan · stopped · 6s', '✘ Explore · haiku · failed · 21s · 3k', '✔ builder · opus · build · 1m · 21k'])
    const marks = ((await ui.find({ key: 'finished' }))!.children as Node[]).slice(1).map(row => (row.children![0] as Node).props?.color)
    expect(marks).toEqual(['warning', 'error', 'success'])
    expect(await ui.findAll({ type: 'Button' })).toEqual([])
    expect((await ui.find({ key: 'finished' }))?.props).toMatchObject({ borderStyle: 'round' })
    await ui.unmount()
  }
})

test('an agent that leaves the list takes its result from its turn end, else from its Agent call, else has a neutral mark', async ($, on) => {
  const world: World = { agentIds: ['f1'] }
  const { clock } = setup(on, world)
  await start($)
  world.agents = [agentInfo({ id: 't1', type: 'Turned', status: 'running' }), agentInfo({ id: 'n1', type: 'Nothing', status: 'running' })]
  await clock.advance(1000)
  await $.turn.complete({ ...TURN_END, agentId: 't1', reason: 'error' } as never)
  // The foreground agent shows in the list while its Agent call runs, and its call answers completed.
  world.foreground = async () => {
    world.agents = [agentInfo({ id: 'f1', type: 'Fore', status: 'running' })]
    await clock.advance(1000)
  }
  await $.tool.call({ tool: 'Agent', description: 'fore', prompt: 'p', subagent_type: 'Fore' })
  world.agents = []
  await clock.advance(1000)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await rows(ui, 'finished'))?.slice(1).map(row => row.split(' · ')[0])).toEqual(['✔ Fore', '· Nothing', '✘ Turned'])
  await ui.unmount()
})

test('the ended status in the list wins over a turn end that said otherwise', async ($, on) => {
  const world: World = { agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'running' })] }
  const { clock } = setup(on, world)
  await start($)
  await $.turn.complete({ ...TURN_END, agentId: 'a1', reason: 'error' } as never)
  world.agents = [agentInfo({ id: 'a1', type: 'Explore', status: 'completed', taskStatus: 'completed' })]
  await clock.advance(1000)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await rows(ui, 'finished')).toEqual(['Finished · 1', '✔ Explore · 1s'])
  await ui.unmount()
})

test('at most 8 finished rows show, then one line counts the earlier ones, and the session keeps the 30 newest', async ($, on) => {
  const world: World = {}
  const { clock } = setup(on, world)
  await start($)
  const ended = (n: number) => agentInfo({ id: `e${String(n).padStart(2, '0')}`, type: `T${n}`, status: 'completed', taskStatus: 'completed', startTime: NOW + 5000 })
  // Nothing works, so the next read of the list is the poll at 5 s.
  world.agents = Array.from({ length: 10 }, (_, n) => ended(n))
  await clock.advance(5000)
  const ten = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await rows(ten, 'finished')).toEqual(['Finished · 10', '✔ T9', '✔ T8', '✔ T7', '✔ T6', '✔ T5', '✔ T4', '✔ T3', '✔ T2', '2 earlier'])
  await ten.unmount()
  world.agents = Array.from({ length: 31 }, (_, n) => ended(n))
  await clock.advance(5000)
  const many = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await rows(many, 'finished'))?.[0]).toBe('Finished · 30')
  expect((await rows(many, 'finished'))?.at(-1)).toBe('22 earlier')
  await many.unmount()
})

test('after a reload, agents the 30-row cap had dropped do not come back as the newest rows', async ($, on) => {
  const world: World = {}
  const { clock } = setup(on, world)
  await start($)
  world.agents = Array.from({ length: 31 }, (_, n) => agentInfo({ id: `e${String(n).padStart(2, '0')}`, type: `T${n}`, status: 'completed', taskStatus: 'completed', startTime: NOW + n * 1000 }))
  await clock.advance(5000)
  // The reload forgets which ends were recorded and keeps the rows.
  await start($)
  await clock.advance(5000)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await rows(ui, 'finished'))?.slice(0, 3)).toEqual(['Finished · 30', '✔ T30', '✔ T29'])
  await ui.unmount()
})

test('an agent that ended while it asked for Max does not wait for him when it is woken again', async ($, on) => {
  const world: World = { agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'running' })] }
  const { clock } = setup(on, world)
  let requests = 0
  asked(on, clock, () => (++requests === 1 ? 30000 : 3000))
  await start($)
  const call = $.tool.call({ tool: 'Bash', command: 'npm test', agentId: 'a1' } as never)
  await clock.advance(3000)
  const waiting = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await agentTexts(waiting)).toEqual([expect.stringContaining('waits for you')])
  await waiting.unmount()
  world.agents = [agentInfo({ id: 'a1', type: 'Explore', status: 'completed', taskStatus: 'completed' })]
  await clock.advance(5000)
  world.agents = [agentInfo({ id: 'a1', type: 'Explore', status: 'running' })]
  await clock.advance(5000)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await agentTexts(ui)).join('\n')).not.toContain('waits for you')
  await ui.unmount()
  // Its next request for the same command is its own: when that call ends, nothing waits any more.
  const second = $.tool.call({ tool: 'Bash', command: 'npm test', agentId: 'a1' } as never)
  await clock.advance(4000)
  await second
  const after = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await agentTexts(after)).join('\n')).not.toContain('waits for you')
  await after.unmount()
  await clock.advance(30000)
  await call
})

test('an ended agent that works again under its id leaves the finished list and is a card again', async ($, on) => {
  const world: World = { agents: [agentInfo({ id: 't1', type: 'teammate', status: 'completed', taskStatus: 'completed' })] }
  const { clock } = setup(on, world)
  await start($)
  const before = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await rows(before, 'finished')).toEqual(['Finished · 1', '✔ teammate'])
  await before.unmount()
  world.agents = [agentInfo({ id: 't1', type: 'teammate', status: 'running' })]
  await clock.advance(5000)
  const after = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await rows(after, 'finished')).toBeUndefined()
  expect(await agentTexts(after)).toEqual([expect.stringMatching(new RegExp(`^${GLYPH} teammate · 5s$`))])
  await after.unmount()
})

test('an ended agent that is woken is a card and no finished row at once, before the next poll', async ($, on) => {
  const world: World = { agents: [agentInfo({ id: 't1', type: 'teammate', status: 'completed', taskStatus: 'completed' })] }
  const { clock } = setup(on, world)
  await start($)
  world.agents = [agentInfo({ id: 't1', type: 'teammate', status: 'running' })]
  await clock.advance(1000)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await agentTexts(ui)).toEqual([expect.stringMatching(new RegExp(`^${GLYPH} teammate · 1s$`))])
  expect(await ui.find({ key: 'finished' })).toBeUndefined()
  await ui.unmount()
})

test('a new session starts with no memory of the old session\'s agents', async ($, on) => {
  const world: World = { agents: [agentInfo({ id: 'o1', type: 'Old', status: 'running' })] }
  const { clock } = setup(on, world)
  await start($)
  await clock.advance(5000)
  // /clear: the old agent is gone from the list, and nothing of it belongs in the new session's list.
  world.agents = []
  await start($)
  await clock.advance(5000)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await ui.find({ key: 'finished' })).toBeUndefined()
  await ui.unmount()
})

test('a teammate that answered, went on and then left the list has no result, not the one of its first turn', async ($, on) => {
  const world: World = { agents: [agentInfo({ id: 'm1', type: 'Mate', status: 'running' })] }
  const { clock } = setup(on, world)
  await start($)
  await $.turn.complete({ ...TURN_END, agentId: 'm1', reason: 'answer' } as never)
  await $.turn.start({ turnId: 's', agentId: 'm1' } as never)
  world.agents = []
  await clock.advance(5000)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await rows(ui, 'finished')).toEqual(['Finished · 1', expect.stringMatching(/^· Mate/)])
  await ui.unmount()
})

test('a teammate spawned through the Agent call that leaves the list without a result has the neutral mark', async ($, on) => {
  const world: World = { agentIds: ['m1'], spawnStatus: 'teammate_spawned' }
  const { clock } = setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'mate', prompt: 'p', subagent_type: 'Mate' })
  world.agents = [agentInfo({ id: 'm1', type: 'Mate', status: 'running' })]
  await clock.advance(5000)
  world.agents = []
  await clock.advance(5000)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await rows(ui, 'finished'))?.slice(1).map(row => row.split(' · ')[0])).toEqual(['· Mate'])
  await ui.unmount()
})

test('an idle teammate keeps the action line of its latest call after its turn ended', async ($, on) => {
  const world: World = { agents: [agentInfo({ id: 't1', type: 'teammate', status: 'running' })] }
  setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Grep', pattern: 'x', agentId: 't1' } as never)
  await $.turn.complete({ ...TURN_END, agentId: 't1' })
  world.agents = [agentInfo({ id: 't1', type: 'teammate', status: 'idle' })]
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await rows(ui, 'card:t1')).toEqual(['○ teammate · idle · 0s', 'Grep x'])
  await ui.unmount()
})

test('a foreground agent shows the result of its Agent call in the finished row as soon as the call returns', async ($, on) => {
  const world: World = { agentIds: ['f1'] }
  const { clock } = setup(on, world)
  await start($)
  world.foreground = async () => {
    world.agents = [agentInfo({ id: 'f1', type: 'Fore', status: 'running' })]
    await $.turn.start({ turnId: 's', agentId: 'f1' } as never)
    world.agents = []
  }
  await $.tool.call({ tool: 'Agent', description: 'fore', prompt: 'p', subagent_type: 'Fore' })
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await rows(ui, 'finished'))?.slice(1).map(row => row.split(' · ')[0])).toEqual(['✔ Fore'])
  await ui.unmount()
})

test('the finished section stays while the agent list cannot be read, and is absent while no agent ended', async ($, on) => {
  const world: World = { agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'running' })] }
  const { clock } = setup(on, world)
  await start($)
  const none = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await none.find({ key: 'finished' })).toBeUndefined()
  await none.unmount()
  world.agents = [agentInfo({ id: 'a1', type: 'Explore', status: 'completed', taskStatus: 'completed' })]
  await clock.advance(1000)
  world.agents = 'fail'
  await clock.advance(5000)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await rows(ui, 'working')).toEqual(['Agents · list unavailable'])
  expect(await rows(ui, 'finished')).toEqual(['Finished · 1', '✔ Explore · 1s'])
  await ui.unmount()
})

// --- pane-dashboard: queue and the empty pane

test('an agent list that cannot be read shows no empty-pane hint above the unavailable line', async ($, on) => {
  setup(on, { agents: 'fail' })
  await start($)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await rows(ui, 'working')).toEqual(['Agents · list unavailable'])
  expect(await ui.find({ key: 'hint' })).toBeUndefined()
  await ui.unmount()
})

test('the queue is one row in the earlier runs box, its title when there is no earlier run, and an empty queue draws nothing', async ($, on) => {
  const world: World = { file: BUILD_RUN }
  setup(on, world)
  await start($)
  const empty = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await empty.find({ key: 'earlier' })).toBeUndefined()
  expect(await empty.find({ key: 'hint' })).toBeUndefined()
  await empty.unmount()
  const args = { origin: { kind: 'composer' }, presentation: { isFullscreen: false, columns: 80 } } as const
  await $.command.run({ ...args, command: 'kitsune:queue', args: 'beta' })
  await $.command.run({ ...args, command: 'kitsune:queue', args: 'gamma' })
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await rows(ui, 'earlier')).toEqual(['Queue beta, gamma'])
    expect(((await firstText(ui, 'earlier'))!.children![0] as Node)).toMatchObject({ props: { weight: 'bold' }, children: ['Queue'] })
    await ui.unmount()
  }
})

// --- pane-dashboard: the form, walked over the whole tree

const THEME_KEYS = new Set([
  'text', 'inverseText', 'inactive', 'subtle', 'suggestion', 'remember', 'success', 'error', 'warning', 'merged', 'claude', 'permission', 'planMode',
  'autoAccept', 'promptBorder', 'bashBorder', 'ide', 'diffAdded', 'diffRemoved', 'diffAddedDimmed', 'diffRemovedDimmed', 'diffAddedWord', 'diffRemovedWord',
])

const nodes = (node: unknown): Node[] =>
  node && typeof node === 'object' ? [node as Node, ...((node as Node).children ?? []).flatMap(nodes)] : []

// Every row whose text is longer than the box it sits in leaves: borders, padding, a fixed or percent width, and the
// rows of a row Box together. A picture counts four columns. Tiles that wrap are checked one by one.
const overflows = (node: unknown, width: number): string[] => {
  if (!node || typeof node !== 'object') return []
  const element = node as Node
  if (element.type === 'Text' || element.type === 'Button') {
    const text = textOf(element)
    return [...text].length > width ? [`${text} (${[...text].length} > ${width})`] : []
  }
  if (element.type !== 'Box') return []
  const props = element.props ?? {}
  let inside = width
  if (typeof props.width === 'number') inside = Math.min(inside, props.width)
  else if (typeof props.width === 'string') inside = Math.floor((inside * parseInt(props.width, 10)) / 100)
  if (props.borderStyle) inside -= 2
  inside -= 2 * Number(props.paddingX ?? 0)
  const kids = (element.children ?? []).filter((child): child is Node => typeof child === 'object' && child !== null)
  const found = kids.flatMap(kid => overflows(kid, inside))
  if (props.flexDirection === 'row' && props.flexWrap !== 'wrap' && kids.length > 1) {
    const need = (kid: Node): number =>
      kid.type === 'Text' || kid.type === 'Button' ? [...textOf(kid)].length : kid.type === 'Image' || kid.type === 'Svg' ? 4 : typeof kid.props?.width === 'number' ? kid.props.width : 0
    const total = kids.reduce((n, kid) => n + need(kid), 0) + Number(props.gap ?? 0) * (kids.length - 1)
    if (total > inside) found.push(`a row of ${total} columns in ${inside}`)
  }
  return found
}

// A pane with every section: an active run with a denial, cards in each state, a finished agent, an earlier run, a queue and the brain.
const fullPane = async ($: Engine, on: On, hostile = { command: 'npm test', label: '' }) => {
  const world: World = { file: { ...DONE, feature: 'old', stages: [entry('build', '10:00', '10:30')] }, brain: JSON.stringify(BRAIN), agentIds: ['a1'] }
  const { clock } = setup(on, world)
  // Only w1's command is put to a person, and nobody answers it within the test.
  on('tool.check', (_, e) => (e.tool === 'Bash' && (e.input as { command?: string }).command === hostile.command ? { decision: 'ask', reason: 'a person decides' } : { decision: 'allow' }))
  on('classic.PermissionRequest', async () => {
    await clock.sleep(60000)
    return {}
  })
  await start($)
  world.file = { ...LOOP, started: at('11:00') }
  await clock.advance(5000)
  world.agents = [
    agentInfo({ id: 'a1', type: 'kitsune:builder', model: 'claude-opus-4-1', effort: 'high', status: 'running', startTime: NOW - 600000, tokenCount: 96000, contextWindowSize: 200000, label: 'Writing the ledger' }),
    agentInfo({ id: 'c1', type: 'Explore', model: 'claude-haiku-4-5', status: 'running', parentId: 'a1', startTime: NOW - 40000 }),
    agentInfo({ id: 'w1', type: 'general-purpose', model: 'claude-sonnet-4-5', status: 'running', startTime: NOW - 120000, label: hostile.label }),
    agentInfo({ id: 'h1', type: 'Plan', status: 'waiting', startTime: NOW - 60000, tokenCount: 5000 }),
    agentInfo({ id: 'p1', type: 'Pending', status: 'pending', startTime: NOW - 1000, label: 'queued', tokenCount: 10 }),
    agentInfo({ id: 'i1', type: 'teammate', status: 'idle', startTime: NOW - 300000 }),
    agentInfo({ id: 'x1', type: 'Explore', status: 'completed', taskStatus: 'completed', startTime: NOW - 30000, tokenCount: 3000 }),
  ]
  await $.tool.call({ tool: 'Agent', description: 'build', prompt: 'p', subagent_type: 'kitsune:builder' })
  await $.tool.call({ tool: 'Edit', file_path: '/repo/src/Ledger.cs', agentId: 'a1' } as never)
  await $.tool.call({ tool: 'Grep', pattern: 'ClubSeeding', agentId: 'c1' } as never)
  await $.tool.call({ tool: 'Read', file_path: '/repo/x', agentId: 'p1' } as never)
  const held = $.tool.call({ tool: 'Bash', command: hostile.command, agentId: 'w1' } as never)
  world.deny = 'Review gate: no /code-review has run'
  await $.tool.call({ tool: 'Bash', command: 'git commit -m x' })
  world.deny = undefined
  const args = { origin: { kind: 'composer' }, presentation: { isFullscreen: false, columns: 80 } } as const
  await $.command.run({ ...args, command: 'kitsune:queue', args: 'next' })
  await clock.advance(2000)
  // Nobody awaits `held`. The mock clock lets go of its 60 s wait after ten seconds of real time and the call rejects,
  // which the desktop engine's test run reports as a rejection nothing handled once the file runs that long.
  held.catch(() => undefined)
  return { clock, held }
}

for (const columns of [80, 24]) {
  test(`at ${columns} columns every section is a box with a title row, emphasis and dim sit where they belong, colours are theme names, bars are boxes, and no text runs past its box`, async ($, on) => {
    await fullPane($, on)
    for (const surface of SURFACES) {
      const ui = await $.ui.mount({ ...PANE, surface, props: { ...PANE.props, bodyColumns: columns } })
      const tree = await ui.drawn()
      const all = nodes(tree)

      // Each section a box with a border and a title row with emphasis.
      for (const key of ['run', 'working', 'finished', 'denials', 'earlier', 'brain']) {
        const box = all.find(node => node.type === 'Box' && node.props?.key === key)
        expect(box?.props?.borderStyle).toBe('round')
        const title = (box!.children as Node[])[0]!
        expect(title.type).toBe('Text')
        expect((title.children as Node[]).some(part => typeof part === 'object' && part.props?.weight === 'bold')).toBe(true)
      }

      // Emphasis on every card that is not dim.
      for (const id of ['a1', 'c1', 'w1', 'h1']) {
        const button = all.find(node => node.props?.key === `agent:${id}`)!
        expect(nodes(button).some(part => part.props?.weight === 'bold')).toBe(true)
      }

      // Only these are dim: steps to come, pending and idle agents, hints, ages and earlier runs. A dim row has no emphasis.
      const dim = all.filter(node => node.props?.dimColor)
      for (const node of dim) expect(nodes(node).filter(part => part.props?.weight)).toEqual([])
      const box = (key: string) => all.find(node => node.props?.key === key)!.children as Node[]
      const card = (id: string) => nodes(all.find(node => node.props?.key === `card:${id}`))
      const brainRows = box('brain')
      const allowed = new Set([
        // The steps to come: verify and ship.
        ...box('stages').slice(3).map(segment => (segment.children as Node[])[0]),
        // The pending and the idle agent.
        ...card('p1'),
        ...card('i1'),
        // The ages: the last retain's, then each write's.
        (brainRows[2]!.children as Node[])[1],
        ...brainRows.slice(3).map(row => (row.children as Node[])[0]),
        // The earlier run.
        box('earlier')[1],
      ])
      for (const node of dim) expect(allowed.has(node)).toBe(true)
      for (const id of ['a1', 'c1', 'w1', 'h1']) {
        const rowsOfCard = (all.find(node => node.props?.key === `card:${id}`)!.children as Node[]).slice(0, 2)
        for (const row of rowsOfCard) expect(nodes(row).filter(part => part.props?.dimColor)).toEqual([])
      }

      // Colours are theme names, never a literal value.
      for (const node of all) {
        for (const prop of ['color', 'backgroundColor', 'borderColor']) {
          const value = node.props?.[prop]
          if (value !== undefined) expect(THEME_KEYS.has(String(value))).toBe(true)
        }
      }

      // Bars are boxes with a background inside a box, never text characters.
      expect(barsOf(tree).length).toBe(5 + 1)
      for (const bar of barsOf(tree)) expect(String(bar.width)).toMatch(/^\d{1,3}%$/)
      expect(all.flatMap(node => (node.children ?? []).filter(child => typeof child === 'string')).join('')).not.toMatch(/[█▓▒░▉▊▋▌▍▎▏]/)

      // Every text cut at its box.
      expect(overflows(tree, columns)).toEqual([])
      await ui.unmount()
    }
  })
}

test('a Bash command with a line break, a bidi control and 300 characters, and a summary like it, draw filtered and cut on one row', async ($, on) => {
  await fullPane($, on, { command: `echo ok\n\u202e${'q'.repeat(300)}`, label: `\u202e${'s'.repeat(300)}\u0007x\nsecond` })
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    const [, action, summary] = (await rows(ui, 'card:w1'))!
    // 80 columns leave 72 in a card: 71 characters and the ellipsis.
    expect(action).toBe(`Bash ${`echo ok  ${'q'.repeat(300)}`.slice(0, 66)}…`)
    expect(summary).toBe(`${'s'.repeat(71)}…`)
    expect(action).not.toMatch(/[\u0000-\u001f\u202e]/)
    for (const text of (await ui.findAll({ type: 'Text' })).map(element => element.text)) expect(text).not.toMatch(/[\u0000-\u001f\u202a-\u202e\u2066-\u2069]/)
    await ui.unmount()
  }
})

// --- pane-dashboard: motion

// The tree with every elapsed time and every moving mark replaced, so two draws compare on everything else.
const still = (tree: unknown): string =>
  JSON.stringify(tree, (key, value) =>
    // A Button's press handle is the engine's, new at each draw.
    key === 'handle' ? 'H' : typeof value === 'string' ? value.replace(new RegExp(GLYPH, 'g'), 'G').replace(/\b\d+(h\d+)?[smh]\b/g, 'T') : value,
  )

test('two draws a second apart with nothing changed differ only in elapsed times and the moving marks, and only running things move', async ($, on) => {
  const { clock } = await fullPane($, on)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    const first = await ui.drawn()
    await clock.advance(1000)
    const second = await ui.drawn()
    expect(still(second)).toBe(still(first))
    expect(JSON.stringify(second)).not.toBe(JSON.stringify(first))
    // The marks that move: the two running agents' that wait for no one, and the running stage.
    const marks = (tree: unknown) => nodes(tree).flatMap(node => (node.children ?? []).filter((child): child is string => typeof child === 'string' && new RegExp(`^${GLYPH}$`).test(child)))
    expect(marks(first)).toHaveLength(3)
    expect(marks(second)).toHaveLength(3)
    await ui.unmount()
  }
})

// --- pane-dashboard send-back: the run's numbers are true

// A shaping, then a first run with a builder and a reviewer, in one session. The main turn that starts the pipeline
// began during the shaping and ends after the run is done.
const shapeAndRun = async ($: Engine, world: World, clock: { advance: (ms: number) => Promise<void> }) => {
  await $.prompt.submit(FEATURE)
  await $.turn.start({ turnId: 'm1' } as never)
  await turn($, 's', usage(100, 200, 500000, 0), 's1')
  await writeSpec($)
  await $.turn.complete({ ...TURN_END, turnId: 'm1', usage: usage(1000, 2000, 3000000, 400000) } as never)
  // The pipeline: its file says the first pass started 30 minutes after the shaping did.
  await $.turn.start({ turnId: 'm2' } as never)
  world.file = { feature: 'alpha', stage: 'build', started: at('12:30'), stages: [entry('build', '12:30')] }
  world.agentIds = ['b1', 'r1']
  await $.tool.call({ tool: 'Agent', description: 'build', prompt: 'p', subagent_type: 'kitsune:builder' })
  await turn($, 'b', usage(10000, 20000, 40000000, 1000000), 'b1')
  // The shaping's agent works again during the run: it still counts once, as shaping.
  await turn($, 's2', usage(0, 0, 0, 0), 's1')
  world.file = { feature: 'alpha', stage: 'review', started: at('12:30'), stages: [entry('build', '12:30', '12:50'), entry('review', '12:50')] }
  await clock.advance(5000)
  await $.tool.call({ tool: 'Agent', description: 'review', prompt: 'p', subagent_type: 'kitsune:reviewer' })
  await turn($, 'r', usage(1000, 2000, 5000000, 0), 'r1')
  world.file = {
    feature: 'alpha',
    stage: 'done',
    started: at('12:30'),
    prNumber: 7,
    stages: [entry('build', '12:30', '12:50'), entry('review', '12:50', '13:00'), entry('ship', '13:00', '13:05')],
  }
  await clock.advance(5000)
  // The turn that ends the run, after the file says done.
  await $.turn.complete({ ...TURN_END, turnId: 'm2', usage: usage(5000, 6000, 10000000, 600000) } as never)
}

// 30 minutes of shaping and 35 of stages. Input and output 47,300, cache 60.5M.
const SHAPED_TILES = ['Start to PR | 1h05m | pipeline 35m', 'Tokens | 60M | 47K new, rest cached', 'Agents | 3 | 1 shaping, 2 pipeline', 'Fix rounds | 0 | the limit is 3']

test('a shaping and a run in one session show the time from the start of shaping, every token kind and every agent, and a second session shows the same', async ($, on) => {
  const world: World = {}
  const stores = sessionStores(on, world)
  const { clock, seen } = setup(on, world)
  await start($)
  await shapeAndRun($, world, clock)
  const card = async (): Promise<string[]> => {
    const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
    const shown = [(await runTitle(ui)) ?? '', ...(await tiles(ui))]
    await ui.unmount()
    return shown
  }
  const first = await card()
  expect(first).toEqual([`alpha  done   PR 7  ${ran(new Date(NOW).toISOString(), at('13:05'))}`, ...SHAPED_TILES])

  // Another session on the same folder, after the first one ended: it reads the record the first one wrote.
  stores.second()
  const written = seen.writes.length
  await start($)
  expect(await card()).toEqual(first)
  // It only reads: the run is not its own.
  await clock.advance(5000)
  expect(seen.writes.slice(written)).toEqual([])
})

test('the feature skill started again while the shaping is for no feature yet keeps the shaping\'s first start', async ($, on) => {
  const world: World = {}
  const { clock } = setup(on, world)
  await start($)
  await $.prompt.submit(FEATURE)
  await clock.advance(10 * 60 * 1000)
  await $.tool.call({ tool: 'Skill', skill: 'kitsune:feature' } as never)
  await writeSpec($)
  world.file = { feature: 'alpha', stage: 'build', started: at('12:30'), stages: [entry('build', '12:30')] }
  await $.tool.call({ tool: 'Agent', description: 'build', prompt: 'p', subagent_type: 'kitsune:builder' })
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await segments(ui))[0]).toBe('shape ✔ 30m')
  await ui.unmount()
})

test('a feature skill call the engine refuses opens no shaping, so the next one starts the shaping', async ($, on) => {
  const world: World = { deny: 'no skill today' }
  const { clock } = setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Skill', skill: 'kitsune:feature' } as never)
  await clock.advance(10 * 60 * 1000)
  delete world.deny
  await $.tool.call({ tool: 'Skill', skill: 'kitsune:feature' } as never)
  await writeSpec($)
  world.file = { feature: 'alpha', stage: 'build', started: at('12:30'), stages: [entry('build', '12:30')] }
  await $.tool.call({ tool: 'Agent', description: 'build', prompt: 'p', subagent_type: 'kitsune:builder' })
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  // Started at 12:10, the call that was not refused, and not at 12:00.
  expect((await segments(ui))[0]).toBe('shape ✔ 20m')
  await ui.unmount()
})

test('an entry of an earlier pass that never ended adds nothing while a later pass runs', async ($, on) => {
  const first = { started: at('10:00'), stages: [entry('build', '10:00', '10:30'), entry('review', '10:30')] }
  const world: World = {
    file: { feature: 'alpha', stage: 'fix', started: at('11:50'), stages: [entry('fix', '11:50')] },
    disk: { [RECORD]: JSON.stringify({ feature: 'alpha', passes: [first], usage: {}, agents: [] }) },
  }
  setup(on, world)
  await start($)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  // 30 minutes of the first pass's build and 10 of the running fix: the first pass's review stopped with it.
  expect(await runTitle(ui)).toBe('alpha  running   40m')
  await ui.unmount()
})

test('the shape segment of an active run takes the shaping time, and a run without shaping has a shape segment without time', async ($, on) => {
  const world: World = {}
  const { clock } = setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Skill', skill: 'kitsune:feature' } as never)
  await writeSpec($)
  await clock.advance(5000)
  world.file = { feature: 'alpha', stage: 'build', started: at('12:20'), stages: [entry('build', '12:20')] }
  await $.tool.call({ tool: 'Agent', description: 'build', prompt: 'p', subagent_type: 'kitsune:builder' })
  const segment = async (): Promise<string | undefined> => {
    const ui = await $.ui.mount({ ...PANE, surface: 'terminal' })
    const [shape] = await segments(ui)
    await ui.unmount()
    return shape
  }
  // The skill started at 12:00, the first pass at 12:20.
  expect(await segment()).toBe('shape ✔ 20m')
  expect((await recordOf(world)).shapingStarted).toBe(new Date(NOW).toISOString())

  world.file = { feature: 'beta', stage: 'build', started: at('12:20'), stages: [entry('build', '12:20')] }
  await $.tool.call({ tool: 'Agent', description: 'build', prompt: 'p', subagent_type: 'kitsune:builder' })
  expect(await segment()).toBe('shape ✔')
})

test('a pipeline without the feature skill has no shaping time, and its main turn begun before the run counts once the run is the session\'s', async ($, on) => {
  const world: World = {}
  const { clock } = setup(on, world)
  await start($)
  await $.turn.start({ turnId: 'm' } as never)
  world.file = { feature: 'alpha', stage: 'build', started: at('12:00'), stages: [entry('build', '12:00')] }
  await $.tool.call({ tool: 'Agent', description: 'build', prompt: 'p', subagent_type: 'kitsune:builder' })
  await turn($, 'b', usage(1000, 0, 0, 0), 'a1')
  world.file = { feature: 'alpha', stage: 'done', started: at('12:00'), prNumber: 7, stages: [entry('build', '12:00', '12:10')] }
  await clock.advance(5000)
  await $.turn.complete({ ...TURN_END, turnId: 'm', usage: usage(500, 500, 0, 0) } as never)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  // No second line on the time tile, the tokens tile or the agents tile.
  expect(await tiles(ui)).toEqual(['Pipeline | 10m', 'Tokens | 2K', 'Agents | 1', 'Fix rounds | 0 | the limit is 3'])
  expect(await runTitle(ui)).toBe(`alpha  done   PR 7  ${ran(at('12:00'), at('12:10'))}`)
  await ui.unmount()
})

test('a send-back adds its pass to the first one: the time, the split and the passes count both', async ($, on) => {
  const world: World = {}
  const { clock } = setup(on, world)
  await start($)
  await shapeAndRun($, world, clock)
  world.file = { feature: 'alpha', stage: 'fix', started: at('14:00'), prNumber: 7, fixRounds: 1, stages: [entry('fix', '14:00')] }
  world.agentIds = ['f1']
  await clock.advance(5000)
  await $.tool.call({ tool: 'Agent', description: 'fix', prompt: 'p', subagent_type: 'kitsune:builder' })
  await turn($, 'f', usage(300, 0, 0, 0), 'f1')
  world.file = {
    feature: 'alpha',
    stage: 'done',
    started: at('14:00'),
    prNumber: 7,
    fixRounds: 1,
    stages: [entry('fix', '14:00', '14:10'), entry('review', '14:10', '14:20'), entry('ship', '14:20', '14:25')],
  }
  await clock.advance(5000)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  // 30 of shaping, 35 of the first pass and 25 of the send-back.
  expect((await tiles(ui))[0]).toBe('Start to PR | 1h30m | pipeline 1h00m')
  expect((await tiles(ui))[2]).toBe('Agents | 4 | 1 shaping, 3 pipeline')
  expect(await legendOf(ui)).toBe('shape 30m   build 20m   review 20m in 2 passes   fix 10m   ship 10m in 2 passes')
  expect(await runTitle(ui)).toBe(`alpha  done   PR 7  ${ran(new Date(NOW).toISOString(), at('14:25'))}`)
  await ui.unmount()
})

test('a send-back of a run from before the record counts the send-back alone and is labelled so', async ($, on) => {
  const world: World = { file: { feature: 'alpha', stage: 'fix', started: at('11:00'), fixRounds: 1, stages: [entry('fix', '11:00')] } }
  const { clock } = setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'fix', prompt: 'p', subagent_type: 'kitsune:builder' })
  world.file = { ...world.file, stage: 'done', stages: [entry('fix', '11:00', '11:10'), entry('review', '11:10', '11:15')] }
  await clock.advance(5000)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await tiles(ui)).toEqual(['Send-back | 15m', 'Tokens | 0', 'Agents | 0', 'Fix rounds | 1 | the limit is 3'])
  expect((await recordOf(world)).passes.map((pass: { started: string }) => pass.started)).toEqual([at('11:00')])
  await ui.unmount()
})

for (const pr of [7, undefined]) {
  test(`the time tile of a run whose first known pass is a send-back says Send-back ${pr ? 'with' : 'without'} a PR`, async ($, on) => {
    setup(on, { file: { ...DONE, prNumber: pr, pr: undefined, stages: [entry('fix', '11:00', '11:10'), entry('review', '11:10', '11:20')] } })
    await start($)
    const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
    expect((await tiles(ui))[0]).toBe('Send-back | 20m')
    await ui.unmount()
  })
}

test('the time tile of a first run without a PR and without a known shaping start says Pipeline', async ($, on) => {
  setup(on, { file: { feature: 'alpha', stage: 'stopped', started: at('11:00'), stages: [entry('build', '11:00', '11:20'), entry('review', '11:20')] } })
  await start($)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await tiles(ui))[0]).toBe('Pipeline | 20m')
  await ui.unmount()
})

// A record with no shaping start says Pipeline, with a PR and without one. A shaping start keeps Start to PR and
// Start to stop.
const labelOf = async ($: Engine, on: On, file: Record<string, unknown>, record: Record<string, unknown>): Promise<string> => {
  setup(on, { file, disk: { [RECORD]: JSON.stringify(record) } })
  await start($)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  const [time] = await tiles(ui)
  await ui.unmount()
  return time ?? ''
}
const firstPass = { started: at('11:00'), stages: [entry('build', '11:00', '11:30')] }
const recordWith = (extra: Record<string, unknown>) => ({ feature: 'alpha', ...extra, passes: [firstPass], usage: {}, agents: [] })
const doneFile = { feature: 'alpha', started: at('11:00'), stages: [entry('build', '11:00', '11:30')] }

test('a run with a record and no shaping start and a PR says Pipeline', async ($, on) => {
  expect(await labelOf($, on, { ...doneFile, stage: 'done', prNumber: 7 }, recordWith({}))).toBe('Pipeline | 30m')
})

test('a run with a record, no shaping start and no PR says Pipeline', async ($, on) => {
  expect(await labelOf($, on, { ...doneFile, stage: 'stopped' }, recordWith({}))).toBe('Pipeline | 30m')
})

test('a run with a shaping start keeps Start to PR with a PR', async ($, on) => {
  expect(await labelOf($, on, { ...doneFile, stage: 'done', prNumber: 7 }, recordWith({ shapingStarted: at('10:30') }))).toBe('Start to PR | 1h00m | pipeline 30m')
})

test('a run with a shaping start keeps Start to stop without a PR', async ($, on) => {
  expect(await labelOf($, on, { ...doneFile, stage: 'stopped' }, recordWith({ shapingStarted: at('10:30') }))).toBe('Start to stop | 1h00m | pipeline 30m')
})

test('a record whose shaping start is at or after its first pass says Pipeline and a range from the first pass', async ($, on) => {
  setup(on, { file: { ...doneFile, stage: 'done', prNumber: 7 }, disk: { [RECORD]: JSON.stringify(recordWith({ shapingStarted: at('11:10') })) } })
  await start($)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await tiles(ui))[0]).toBe('Pipeline | 30m')
  expect(await runTitle(ui)).toBe(`alpha  done   PR 7  ${ran(at('11:00'), at('11:30'))}`)
  await ui.unmount()
})

test('a run without a record says not recorded for tokens and agents, and so does a record that does not parse', async ($, on) => {
  const world: World = { file: { ...DONE, stages: [entry('build', '11:00', '11:30')] }, disk: {} }
  const { clock } = setup(on, world)
  await start($)
  const read = async (): Promise<string[]> => {
    const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
    const shown = (await tiles(ui)).slice(1, 3)
    await ui.unmount()
    return shown
  }
  expect(await read()).toEqual(['Tokens | not recorded', 'Agents | not recorded'])
  world.disk![RECORD] = '{"feature":"alpha","passes":[{"start'
  await clock.advance(5000)
  expect(await read()).toEqual(['Tokens | not recorded', 'Agents | not recorded'])
  // Another feature's record under this name, or one without passes, counts as none too.
  world.disk![RECORD] = JSON.stringify({ feature: 'beta', passes: [], usage: { input: 5 }, agents: [] })
  await clock.advance(5000)
  expect(await read()).toEqual(['Tokens | not recorded', 'Agents | not recorded'])
  // A record with nothing counted shows its zeros, and a count that is no finite number is zero.
  world.disk![RECORD] = JSON.stringify({ feature: 'alpha', passes: [], usage: { input: 'many', output: null, cacheRead: -4 }, agents: [{ id: 7 }] })
  await clock.advance(5000)
  expect(await read()).toEqual(['Tokens | 0', 'Agents | 0'])
})

for (const [count, text] of [[999, '999'], [640000, '640K'], [1250000, '1.2M'], [98700000, '98M']] as const) {
  test(`${count} tokens read ${text} in the tile, in the earlier runs row and in an active run's title row`, async ($, on) => {
    const record = (feature: string) => JSON.stringify({ feature, passes: [], usage: { input: count, output: 0, cacheRead: 0, cacheWrite: 0 }, agents: [] })
    const world: World = { file: { ...DONE, stages: [entry('build', '11:00', '11:30')] }, disk: { [RECORD]: record('alpha'), '/repo/.git/ranger/run-logs/beta.json': record('beta') } }
    const { clock } = setup(on, world)
    await start($)
    const done = await $.ui.mount({ ...PANE, surface: 'desktop' })
    // Input alone, no cache: no second line.
    expect((await tiles(done))[1]).toBe(`Tokens | ${text}`)
    await done.unmount()
    world.file = { feature: 'beta', stage: 'build', started: at('11:59'), stages: [{ name: 'build', status: 'todo' }] }
    await clock.advance(5000)
    const active = await $.ui.mount({ ...PANE, surface: 'desktop' })
    expect(await runTitle(active)).toBe(`beta  running   ${text} tokens`)
    expect(await rows(active, 'earlier')).toEqual(['Earlier runs', `alpha · done · 30m · ${text} tokens · PR 7`])
    await active.unmount()
  })
}

test('a feature name with a slash or a dot pair reads and writes no record', async ($, on) => {
  const world: World = {}
  const { seen, clock } = setup(on, world)
  await start($)
  for (const feature of ['../alpha', 'a/b', 'x..y']) {
    // A record at the path the name would build: another session never reads it.
    world.disk = { [`/repo/.git/ranger/run-logs/${feature}.json`]: JSON.stringify({ feature, passes: [], usage: { input: 9 }, agents: [] }) }
    world.file = { feature, stage: 'done', started: at('11:00'), stages: [entry('build', '11:00', '11:10')] }
    await clock.advance(5000)
    const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
    expect((await tiles(ui)).slice(1, 3)).toEqual(['Tokens | not recorded', 'Agents | not recorded'])
    await ui.unmount()
    // And the session that owns such a run writes none.
    world.file = { feature, stage: 'build', started: at('11:59'), stages: [entry('build', '11:59')] }
    await clock.advance(5000)
    await $.tool.call({ tool: 'Agent', description: 'build', prompt: 'p', subagent_type: 'kitsune:builder' })
    await turn($, `m${feature}`, usage(5, 5, 5, 5))
  }
  await writerDone()
  expect(seen.writes.filter(path => path.endsWith('.json'))).toEqual([])
})

test('a session that does not own the run writes no record, though its turns end during the run', async ($, on) => {
  const world: World = { file: { feature: 'alpha', stage: 'build', started: at('11:59'), stages: [entry('build', '11:59')] } }
  const { seen } = setup(on, world)
  await start($)
  await turn($, 'm', usage(5, 5, 5, 5))
  await $.tool.call({ tool: 'Agent', description: 'look', prompt: 'p', subagent_type: 'Explore' })
  await turn($, 'x', usage(5, 5, 5, 5), 'a1')
  await writerDone()
  expect(seen.writes.filter(path => path.endsWith('.json'))).toEqual([])
})

test('a turn counts once: an agent\'s turn and the main turn around it add their own tokens', async ($, on) => {
  const world: World = { file: { feature: 'alpha', stage: 'build', started: at('11:00'), stages: [entry('build', '11:00')] } }
  setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'build', prompt: 'p', subagent_type: 'kitsune:builder' })
  await $.turn.start({ turnId: 'm' } as never)
  await turn($, 'b', usage(100, 0, 0, 0), 'a1')
  await $.turn.complete({ ...TURN_END, turnId: 'm', usage: usage(10, 0, 0, 0) } as never)
  expect((await recordOf(world)).usage).toEqual({ input: 110, output: 0, cacheRead: 0, cacheWrite: 0 })
})

test('the time split lists each part once with how many passes or rounds gave it time, and leaves out a part without time', async ($, on) => {
  const stages = [
    entry('build', '10:00', '10:20'),
    entry('review', '10:20', '10:30'),
    entry('fix', '10:30', '10:40'),
    entry('review', '10:40', '10:50'),
    entry('fix', '10:50', '11:00'),
    entry('review', '11:00', '11:10'),
    entry('fix', '11:10', '11:20'),
    entry('review', '11:20', '11:31'),
    entry('ship', '11:31', '11:33'),
  ]
  setup(on, { file: { ...DONE, fixRounds: 3, stages } })
  await start($)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await legendOf(ui)).toBe('build 20m   review 41m in 4 passes   fix 30m in 3 rounds   ship 2m')
  expect(((await ui.find({ key: 'split' }))?.children as Node[]).map(part => part.props?.key)).toEqual(['build', 'review', 'fix', 'ship'])
  await ui.unmount()
})

test('a run whose end is on another day names both days, and a run without an ended entry names no times', async ($, on) => {
  const world: World = { file: { ...DONE, stages: [entry('build', '11:00', '11:30'), { name: 'ship', status: 'done', started: at('11:30'), ended: '2026-10-31T11:40:00.000Z' }] } }
  const { clock } = setup(on, world)
  await start($)
  const title = async (): Promise<string | undefined> => {
    const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
    const shown = await runTitle(ui)
    await ui.unmount()
    return shown
  }
  expect(await title()).toBe(`alpha  done   PR 7  ${ran(at('11:00'), '2026-10-31T11:40:00.000Z')}`)
  expect(await title()).toMatch(/^alpha {2}done {3}PR 7 {2}\w{3} \d+ \d\d:\d\d to \w{3} \d+ \d\d:\d\d$/)
  world.file = { ...DONE, stage: 'stopped', stages: [entry('build', '11:00')] }
  await clock.advance(5000)
  expect(await title()).toBe('alpha  stopped   PR 7')
})

// --- the open nits of the last review

test('an agent first seen already ended has a finished row without a time', async ($, on) => {
  const world: World = { agents: [agentInfo({ id: 'o1', type: 'Explore', status: 'completed', taskStatus: 'completed', startTime: NOW - 600000 })] }
  const { clock } = setup(on, world)
  await start($)
  await clock.advance(5000)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await rows(ui, 'finished')).toEqual(['Finished · 1', '✔ Explore'])
  await ui.unmount()
})

test('a context past its window reads 100 percent and fills its bar', async ($, on) => {
  setup(on, { agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'running', tokenCount: 250000, contextWindowSize: 200000 })] })
  await start($)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await rows(ui, 'card:a1')).toContain('250k · 100% of context')
  expect(barsOf((await ui.find({ key: 'card:a1' }))!)).toEqual([{ width: '100%', tone: 'warning', track: 'inactive' }])
  await ui.unmount()
})

test('an Agent call that errors or throws ends its agent as failed', async ($, on) => {
  const world: World = { agentIds: ['e1', 't1'], agentError: true }
  let spawned = 'e1'
  on('agent.spawn', () => ({ model: 'claude-sonnet-4-5', agentId: spawned }))
  world.foreground = async toolUseId => {
    await $.agent.spawn({ ...SPAWN, tool_use_id: toolUseId })
  }
  const { clock } = setup(on, world)
  await start($)
  world.agents = [agentInfo({ id: 'e1', type: 'Err', status: 'running' }), agentInfo({ id: 't1', type: 'Thrown', status: 'running', startTime: NOW + 1 })]
  await clock.advance(5000)
  await $.tool.call({ tool: 'Agent', description: 'err', prompt: 'p', subagent_type: 'Err' })
  // The second call's agent is spawned, then the call throws: its result names no agent.
  spawned = 't1'
  world.foreground = async toolUseId => {
    await $.agent.spawn({ ...SPAWN, tool_use_id: toolUseId })
    throw new Error('interrupted')
  }
  await expect($.tool.call({ tool: 'Agent', description: 'thrown', prompt: 'p', subagent_type: 'Thrown' })).rejects.toThrow()
  // Both leave the list without a turn end the mod heard: the call alone says how they ended.
  world.agents = []
  await clock.advance(5000)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await rows(ui, 'finished'))?.slice(1).map(row => row.split(' · ')[0])).toEqual(['✘ Thrown', '✘ Err'])
  await ui.unmount()
})

test('an agent\'s latest call is forgotten when its Agent call returns, also while the agent list cannot be read', async ($, on) => {
  const world: World = { agentIds: ['f1'], agents: 'fail' }
  setup(on, world)
  await start($)
  world.foreground = async () => {
    await $.tool.call({ tool: 'Bash', command: 'ls', agentId: 'f1' } as never)
  }
  await $.tool.call({ tool: 'Agent', description: 'fore', prompt: 'p', subagent_type: 'Fore' })
  // The same id works again later and has made no call yet.
  world.agents = [agentInfo({ id: 'f1', type: 'Fore', status: 'running' })]
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await rows(ui, 'card:f1')).toEqual([expect.stringMatching(/^. Fore · /)])
  await ui.unmount()
})

test('an agent-list read that records ends after a newer one did changes nothing', async ($, on) => {
  // Read A is held once it has read the finished list, at its next state read.
  let stage = 0
  let release = (): void => {}
  const hold = new Promise<void>(resolve => (release = resolve))
  on('state.get', async ($, e, next) => {
    const key = (e as { key?: string }).key
    if (stage === 1 && key === 'finished') stage = 2
    else if (stage === 2 && key === 'runs') {
      stage = 3
      await hold
    }
    return next(e)
  })
  const world: World = { agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'running' })] }
  const { clock } = setup(on, world)
  await start($)
  // Read A still lists a1 as running, and a2 as ended.
  world.agents = [agentInfo({ id: 'a1', type: 'Explore', status: 'running' }), agentInfo({ id: 'a2', type: 'Plan', status: 'completed', taskStatus: 'completed' })]
  stage = 1
  const older = $.turn.complete({ ...TURN_END, agentId: 'zz' } as never)
  await clock.settle()
  expect(stage).toBe(3)
  // Read B finds both gone and records a1's end.
  world.agents = []
  await $.turn.complete({ ...TURN_END, agentId: 'zz' } as never)
  release()
  await older
  // A's older list would take a1 off as live again and add a2.
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await rows(ui, 'finished'))?.slice(1).map(row => row.split(' · ')[0])).toEqual(['· Explore'])
  await ui.unmount()
})

// --- the send-back of 2026-11-25, fix round 1

const QUEUE = { command: 'kitsune:queue', origin: { kind: 'composer' }, presentation: { isFullscreen: false, columns: 80 } } as const

test('a session that once claimed a run lets go of its record when another session claims a send-back, and never overwrites it', async ($, on) => {
  const world: World = {}
  const stores = sessionStores(on, world)
  const { clock } = setup(on, world)
  await start($)
  world.file = { feature: 'alpha', stage: 'build', started: at('11:00'), stages: [entry('build', '11:00')] }
  world.agentIds = ['b1']
  await $.tool.call({ tool: 'Agent', description: 'build', prompt: 'p', subagent_type: 'kitsune:builder' })
  await turn($, 'b', usage(100, 0, 0, 0), 'b1')
  world.file = { ...DONE, started: at('11:00'), stages: [entry('build', '11:00', '11:30')] }
  await clock.advance(5000)

  // Another session runs the send-back while the first one stays open.
  stores.second()
  await start($)
  world.file = { feature: 'alpha', stage: 'fix', started: at('12:00'), prNumber: 7, fixRounds: 1, stages: [entry('fix', '12:00')] }
  world.agentIds = ['f1']
  await $.tool.call({ tool: 'Agent', description: 'fix', prompt: 'p', subagent_type: 'kitsune:builder' })
  await turn($, 'f', usage(7, 0, 0, 0), 'f1')
  const mine = async () => {
    const record = await recordOf(world)
    return { input: record.usage.input, agents: record.agents.map((agent: { id: string }) => agent.id), passes: record.passes.length }
  }
  expect(await mine()).toEqual({ input: 107, agents: ['b1', 'f1'], passes: 2 })

  // The first session polls through two stage changes of the other session's pass.
  stores.first()
  world.file = { feature: 'alpha', stage: 'review', started: at('12:00'), prNumber: 7, fixRounds: 1, stages: [entry('fix', '12:00', '12:10'), entry('review', '12:10')] }
  await clock.advance(5000)
  world.file = { ...DONE, started: at('12:00'), fixRounds: 1, stages: [entry('fix', '12:00', '12:10'), entry('review', '12:10', '12:20')] }
  await clock.advance(5000)
  expect(await mine()).toEqual({ input: 107, agents: ['b1', 'f1'], passes: 2 })
})

test('a send-back of a run without a record takes none of a shaping, and the shaping stays for its own feature', async ($, on) => {
  const world: World = {}
  const { clock } = setup(on, world)
  await start($)
  await $.prompt.submit(FEATURE)
  await turn($, 's', usage(100, 0, 0, 0), 's1')
  // The shaping is for beta, and it started before alpha's send-back.
  await writeSpec($, 'beta')
  world.file = { feature: 'alpha', stage: 'fix', started: at('12:10'), fixRounds: 1, stages: [entry('fix', '12:10')] }
  await $.tool.call({ tool: 'Agent', description: 'fix', prompt: 'p', subagent_type: 'kitsune:builder' })
  world.file = { ...world.file, stage: 'done', stages: [entry('fix', '12:10', '12:20'), entry('review', '12:20', '12:25')] }
  await clock.advance(5000)
  const read = async (): Promise<string[]> => {
    const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
    const shown = await tiles(ui)
    await ui.unmount()
    return shown
  }
  expect(await read()).toEqual(['Send-back | 15m', 'Tokens | 0', 'Agents | 0', 'Fix rounds | 1 | the limit is 3'])
  // The shaping is still there for beta's first run. It began at 12:00 and the pass at 12:30.
  world.file = { feature: 'beta', stage: 'build', started: at('12:30'), stages: [entry('build', '12:30')] }
  await $.tool.call({ tool: 'Agent', description: 'build', prompt: 'p', subagent_type: 'kitsune:builder' })
  world.file = { feature: 'beta', stage: 'done', started: at('12:30'), prNumber: 8, stages: [entry('build', '12:30', '12:40')] }
  await clock.advance(5000)
  expect(await read()).toEqual(['Start to PR | 40m | pipeline 10m', 'Tokens | 100', 'Agents | 1', 'Fix rounds | 0 | the limit is 3'])
})

test('a feature the queue starts takes no shaping of another feature, and the queue\'s run of the feature the shaping is for takes it', async ($, on) => {
  const world: World = {}
  const { clock, seen } = setup(on, world)
  await start($)
  await $.prompt.submit(FEATURE)
  await turn($, 's', usage(100, 0, 0, 0), 's1')
  await writeSpec($)
  await $.command.run({ ...QUEUE, args: 'beta' })
  await clock.advance(10)
  expect(seen.submitted.at(-1)).toBe('Run the kitsune pipeline skill for the feature beta.')
  world.file = { feature: 'beta', stage: 'build', started: at('12:20'), stages: [entry('build', '12:20')] }
  await $.tool.call({ tool: 'Agent', description: 'build', prompt: 'p', subagent_type: 'kitsune:builder' })
  world.file = { feature: 'beta', stage: 'done', started: at('12:20'), prNumber: 8, stages: [entry('build', '12:20', '12:30')] }
  await clock.advance(5000)
  const read = async (): Promise<string[]> => {
    const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
    const shown = await tiles(ui)
    await ui.unmount()
    return shown
  }
  expect(await read()).toEqual(['Pipeline | 10m', 'Tokens | 0', 'Agents | 0', 'Fix rounds | 0 | the limit is 3'])
  // The queue starts alpha too: its first run takes the shaping that is for it.
  await $.command.run({ ...QUEUE, args: 'alpha' })
  await clock.advance(10)
  expect(seen.submitted.at(-1)).toBe('Run the kitsune pipeline skill for the feature alpha.')
  world.file = { feature: 'alpha', stage: 'build', started: at('12:40'), stages: [entry('build', '12:40')] }
  await $.tool.call({ tool: 'Agent', description: 'build', prompt: 'p', subagent_type: 'kitsune:builder' })
  world.file = { feature: 'alpha', stage: 'done', started: at('12:40'), prNumber: 7, stages: [entry('build', '12:40', '12:50')] }
  await clock.advance(5000)
  expect(await read()).toEqual(['Start to PR | 50m | pipeline 10m', 'Tokens | 100', 'Agents | 1', 'Fix rounds | 0 | the limit is 3'])
})

test('a turn that ends while the run takes the shaping keeps its tokens in the run', async ($, on) => {
  let injected = false
  const world: World = {
    // Just before the claim drops the shaping, a shaping turn ends.
    beforeSet: async set => {
      if (set.key === 'shapings' && Array.isArray(set.value.value) && !set.value.value.length && !injected) {
        injected = true
        await $.turn.complete({ ...TURN_END, turnId: 'm1', usage: usage(7, 0, 0, 0) } as never)
      }
    },
  }
  setup(on, world)
  await start($)
  await $.prompt.submit(FEATURE)
  await writeSpec($)
  await $.turn.start({ turnId: 'm1' } as never)
  world.file = { feature: 'alpha', stage: 'build', started: at('12:30'), stages: [entry('build', '12:30')] }
  await $.tool.call({ tool: 'Agent', description: 'build', prompt: 'p', subagent_type: 'kitsune:builder' })
  expect(injected).toBe(true)
  expect((await recordOf(world)).usage).toEqual({ input: 7, output: 0, cacheRead: 0, cacheWrite: 0 })
})

test('a write that never returns holds no hook: not the one that caused it, nor three turn ends after it', async ($, on) => {
  let hang = false
  const world: World = {
    beforeWrite: async path => {
      if (hang && path === RECORD) await new Promise<void>(() => {})
    },
  }
  const { clock } = setup(on, world)
  await start($)
  await $.turn.start({ turnId: 'm1' } as never)
  world.file = { feature: 'alpha', stage: 'build', started: at('12:30'), stages: [entry('build', '12:30')] }
  // Armed before the call that claims the run, so a claim that waited on the write would never return.
  hang = true
  await spawn($, 'builder')
  const ids = ['m1', 'm2', 'm3', 'm4']
  const returned: string[] = []
  for (const [n, id] of ids.entries()) {
    if (n) await $.turn.start({ turnId: id } as never)
    void $.turn.complete({ ...TURN_END, turnId: id, usage: usage(1, 0, 0, 0) } as never).then(() => returned.push(id))
    // No time passes: the hook returns without the write.
    await clock.settle()
    expect(returned).toEqual(ids.slice(0, n + 1))
  }
})

// The first write of the record after the test armed `hold` waits there, its text already chosen, until `release`.
const heldOnce = (key: 'beforeWrite' | 'beforeRead') => {
  const gate = { hold: null as Promise<void> | null, release: (): void => {} }
  const world: World = {
    [key]: async (path: string) => {
      const held = gate.hold
      if (held && path === RECORD) {
        gate.hold = null
        await held
      }
    },
  }
  const arm = (): void => {
    gate.hold = new Promise<void>(resolve => (gate.release = resolve))
  }
  return { world, arm, release: () => gate.release() }
}

test('changes that arrive while a write is under way end with the newest record on disk', async ($, on) => {
  const { world, arm, release } = heldOnce('beforeWrite')
  const { clock } = setup(on, world)
  await start($)
  await $.turn.start({ turnId: 'm1' } as never)
  world.file = { feature: 'alpha', stage: 'build', started: at('12:30'), stages: [entry('build', '12:30')] }
  await spawn($, 'builder')
  arm()
  // The first turn's write stops before it lands. Two more turns end meanwhile.
  await $.turn.complete({ ...TURN_END, turnId: 'm1', usage: usage(1, 0, 0, 0) } as never)
  await clock.settle()
  await $.turn.start({ turnId: 'm2' } as never)
  await $.turn.complete({ ...TURN_END, turnId: 'm2', usage: usage(2, 0, 0, 0) } as never)
  await $.turn.start({ turnId: 'm3' } as never)
  await $.turn.complete({ ...TURN_END, turnId: 'm3', usage: usage(4, 0, 0, 0) } as never)
  release()
  expect((await recordOf(world)).usage.input).toBe(7)
})

test('a write that waited on a held read writes the run as it is after the read', async ($, on) => {
  const { world, arm, release } = heldOnce('beforeRead')
  const { clock, seen } = setup(on, world)
  await start($)
  await $.turn.start({ turnId: 'm1' } as never)
  world.file = { feature: 'alpha', stage: 'build', started: at('12:30'), stages: [entry('build', '12:30')] }
  await spawn($, 'builder')
  await writerDone()
  const writes = (): number => seen.writes.filter(path => path === RECORD).length
  const before = writes()
  arm()
  // The write for the first turn waits on its read of the disk. The second turn ends meanwhile.
  await $.turn.complete({ ...TURN_END, turnId: 'm1', usage: usage(1, 0, 0, 0) } as never)
  await clock.settle()
  await $.turn.start({ turnId: 'm2' } as never)
  await $.turn.complete({ ...TURN_END, turnId: 'm2', usage: usage(2, 0, 0, 0) } as never)
  release()
  expect((await recordOf(world)).usage.input).toBe(3)
  // One write, of the run after both turns: never the older record first.
  expect(writes()).toBe(before + 1)
})

test('a write that finds the record half written leaves it alone, and the same record lands on the next change once it reads again', async ($, on) => {
  const world: World = {}
  const { clock } = setup(on, world)
  await start($)
  await $.turn.start({ turnId: 'm1' } as never)
  world.file = { feature: 'alpha', stage: 'build', started: at('12:30'), stages: [entry('build', '12:30')] }
  await spawn($, 'builder')
  await writerDone()
  const whole = world.disk![RECORD]!
  const half = whole.slice(0, 40)
  world.disk![RECORD] = half
  await $.turn.complete({ ...TURN_END, turnId: 'm1', usage: usage(1, 0, 0, 0) } as never)
  await writerDone()
  expect(world.disk![RECORD]).toBe(half)
  world.disk![RECORD] = whole
  await clock.advance(5000)
  await $.turn.start({ turnId: 'm2' } as never)
  await $.turn.complete({ ...TURN_END, turnId: 'm2', usage: usage(2, 0, 0, 0) } as never)
  expect((await recordOf(world)).usage.input).toBe(3)
})

test('the last change meets a half written record and no change follows: polls alone land it once the file reads again', async ($, on) => {
  const world: World = {}
  const { clock } = setup(on, world)
  await start($)
  await $.turn.start({ turnId: 'm1' } as never)
  world.file = { feature: 'alpha', stage: 'build', started: at('12:30'), stages: [entry('build', '12:30')] }
  await spawn($, 'builder')
  await writerDone()
  const whole = world.disk![RECORD]!
  world.disk![RECORD] = whole.slice(0, 40)
  await $.turn.complete({ ...TURN_END, turnId: 'm1', usage: usage(1, 0, 0, 0) } as never)
  await writerDone()
  expect(world.disk![RECORD]).toBe(whole.slice(0, 40))
  world.disk![RECORD] = whole
  await clock.advance(5000)
  await writerDone()
  expect((await recordOf(world)).usage.input).toBe(1)
})

test('the last change meets a record that stays half written and no change follows: polls alone replace it after the cap', async ($, on) => {
  const world: World = {}
  const { clock } = setup(on, world)
  await start($)
  await $.turn.start({ turnId: 'm1' } as never)
  world.file = { feature: 'alpha', stage: 'build', started: at('12:30'), stages: [entry('build', '12:30')] }
  await spawn($, 'builder')
  await writerDone()
  world.disk![RECORD] = world.disk![RECORD]!.slice(0, 40)
  await $.turn.complete({ ...TURN_END, turnId: 'm1', usage: usage(1, 0, 0, 0) } as never)
  await writerDone()
  for (let i = 0; i < 5; i++) await clock.advance(5000)
  await writerDone()
  expect((await recordOf(world)).usage.input).toBe(1)
})

test('the last change meets a write that fails and no change follows: one poll lands it', async ($, on) => {
  let fail = false
  const world: World = {
    beforeWrite: async path => {
      if (fail && path === RECORD) throw new Error('EIO: write failed')
    },
  }
  const { clock } = setup(on, world)
  await start($)
  await $.turn.start({ turnId: 'm1' } as never)
  world.file = { feature: 'alpha', stage: 'build', started: at('12:30'), stages: [entry('build', '12:30')] }
  await spawn($, 'builder')
  await writerDone()
  fail = true
  await $.turn.complete({ ...TURN_END, turnId: 'm1', usage: usage(1, 0, 0, 0) } as never)
  await writerDone()
  expect((await recordOf(world)).usage.input).toBe(0)
  fail = false
  await clock.advance(5000)
  await writerDone()
  expect((await recordOf(world)).usage.input).toBe(1)
})

test('a run the state file no longer names is not asked for again on every poll while its record stays half written', async ($, on) => {
  const reads: string[] = []
  const world: World = { beforeRead: async path => void reads.push(path) }
  const { clock } = setup(on, world)
  await start($)
  await $.turn.start({ turnId: 'm1' } as never)
  world.file = { feature: 'alpha', stage: 'build', started: at('12:30'), stages: [entry('build', '12:30')] }
  await spawn($, 'builder')
  await writerDone()
  // Alpha's last change meets its record half written, so its text stays unwritten, and then the state file moves to beta.
  const half = world.disk![RECORD]!.slice(0, 40)
  world.disk![RECORD] = half
  await $.turn.complete({ ...TURN_END, turnId: 'm1', usage: usage(1, 0, 0, 0) } as never)
  await writerDone()
  world.file = { feature: 'beta', stage: 'build', started: at('13:30'), stages: [entry('build', '13:30')] }
  await spawn($, 'builder')
  await clock.advance(5000)
  await writerDone()
  const before = reads.filter(path => path === RECORD).length
  for (let i = 0; i < 4; i++) await clock.advance(5000)
  await writerDone()
  expect(reads.filter(path => path === RECORD).length).toBe(before)
  expect(world.disk![RECORD]).toBe(half)
})

test('a session that ran the first pass shows what is on disk once another worktree ran a send-back, and writes nothing over it', async ($, on) => {
  const world: World = { file: { feature: 'alpha', stage: 'build', started: at('12:30'), stages: [entry('build', '12:30')] } }
  const { clock, seen } = setup(on, world)
  await start($)
  await spawn($, 'builder')
  const first = { started: at('12:30'), stages: [entry('build', '12:30', '12:50')] }
  world.file = { feature: 'alpha', stage: 'done', started: at('12:30'), prNumber: 7, stages: first.stages }
  await clock.advance(5000)
  const read = async (): Promise<string[]> => {
    const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
    const shown = (await tiles(ui)).slice(1, 2)
    await ui.unmount()
    return shown
  }
  expect(await read()).toEqual(['Tokens | 0'])
  // The other worktree's session ran a send-back: its record holds a second pass and more tokens. This session's
  // own state file still names the first pass.
  const sendBack = { started: at('13:00'), stages: [entry('fix', '13:00', '13:10')] }
  world.disk![RECORD] = JSON.stringify({ feature: 'alpha', passes: [first, sendBack], usage: { input: 50, output: 0, cacheRead: 0, cacheWrite: 0 }, agents: [] })
  const written = seen.writes.length
  await clock.advance(5000)
  expect(await read()).toEqual(['Tokens | 50'])
  await $.turn.complete({ ...TURN_END, usage: usage(1, 0, 0, 0) } as never)
  await clock.advance(5000)
  expect(await read()).toEqual(['Tokens | 50'])
  expect(seen.writes.slice(written)).toEqual([])
})

test('a record caught half written leaves the counts a session that does not own the run already had', async ($, on) => {
  const record = JSON.stringify({ feature: 'alpha', passes: [], usage: { input: 5, output: 0, cacheRead: 0, cacheWrite: 0 }, agents: [{ id: 'a', part: 'build' }] })
  const world: World = { file: { ...DONE, stages: [entry('build', '11:00', '11:30')] }, disk: { [RECORD]: record } }
  const { clock } = setup(on, world)
  await start($)
  const read = async (): Promise<string[]> => {
    const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
    const shown = (await tiles(ui)).slice(1, 3)
    await ui.unmount()
    return shown
  }
  expect(await read()).toEqual(['Tokens | 5', 'Agents | 1'])
  world.disk![RECORD] = record.slice(0, 40)
  await clock.advance(5000)
  expect(await read()).toEqual(['Tokens | 5', 'Agents | 1'])
  // A file that is gone is no record.
  delete world.disk![RECORD]
  await clock.advance(5000)
  expect(await read()).toEqual(['Tokens | not recorded', 'Agents | not recorded'])
})

test('a denial during a run named with a slash or a dot pair writes no log file', async ($, on) => {
  const world: World = { file: { feature: '../x', stage: 'build', started: at('11:59'), stages: [entry('build', '11:59')] }, deny: 'Review gate: nothing reviewed' }
  const { seen } = setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Bash', command: 'git commit -m x' })
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  // The pane still has the line.
  expect((await ui.find({ type: 'Text', text: /Review gate/ }))?.text).toContain('git commit -m x')
  await ui.unmount()
  await writerDone()
  expect(seen.writes).toEqual([])
})

test('an agent turn reaches the engine before the mod counts it', async ($, on) => {
  let hold: Promise<void> | null = null
  const world: World = {
    turnStarts: [],
    beforeSet: async set => {
      if (set.key === 'shapings' && hold) await hold
    },
  }
  const { clock } = setup(on, world)
  await start($)
  await $.prompt.submit(FEATURE)
  await writeSpec($)
  // The count waits on the state: the engine already has the turn.
  let release = (): void => {}
  hold = new Promise<void>(resolve => (release = resolve))
  const starting = $.turn.start({ turnId: 's', agentId: 's1' } as never)
  await clock.settle()
  expect(world.turnStarts).toEqual(['s'])
  release()
  await starting
  hold = null
  await $.turn.complete({ ...TURN_END, turnId: 's', agentId: 's1', usage: usage(1, 2, 3, 4) } as never)
  world.file = { feature: 'alpha', stage: 'build', started: at('12:30'), stages: [entry('build', '12:30')] }
  await $.tool.call({ tool: 'Agent', description: 'build', prompt: 'p', subagent_type: 'kitsune:builder' })
  expect((await recordOf(world)).usage).toEqual({ input: 1, output: 2, cacheRead: 3, cacheWrite: 4 })
})

test('an agent that left the list in an older read that a newer one superseded is still recorded as ended', async ($, on) => {
  let stage = 0
  let release = (): void => {}
  const hold = new Promise<void>(resolve => (release = resolve))
  on('state.get', async ($, e, next) => {
    const key = (e as { key?: string }).key
    if (stage === 1 && key === 'finished') stage = 2
    else if (stage === 2 && key === 'runs') {
      stage = 3
      await hold
    }
    return next(e)
  })
  const world: World = { agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'running' })] }
  const { clock } = setup(on, world)
  await start($)
  // Read A already finds a1 gone and is held. Read B finds it gone too and runs through.
  world.agents = []
  stage = 1
  const older = $.turn.complete({ ...TURN_END, agentId: 'zz' } as never)
  await clock.settle()
  expect(stage).toBe(3)
  await $.turn.complete({ ...TURN_END, agentId: 'zz' } as never)
  release()
  await older
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await rows(ui, 'finished'))?.slice(1).map(row => row.split(' · ')[0])).toEqual(['· Explore'])
  await ui.unmount()
})

// --- which run takes a shaping, and which feature a turn counts for

const SHAPE_BETA = { text: '/kitsune:feature beta', command: { name: 'kitsune:feature', args: 'beta' } } as never
const BETA_RECORD = '/repo/.git/ranger/run-logs/beta.json'
// The record on disk once the mod's writer, which no hook waits on, has written.
const recordOf = async (world: World, path = RECORD) => {
  await writerDone()
  return JSON.parse(world.disk![path]!)
}
const spawn = ($: Engine, type: string) => $.tool.call({ tool: 'Agent', description: type, prompt: 'p', subagent_type: `kitsune:${type}` })

// Beta's first run, which Max starts: it takes the shaping that stayed open, and its record shows what that held.
const runBeta = async ($: Engine, world: World, from: string): Promise<void> => {
  world.file = { feature: 'beta', stage: 'build', started: at(from), stages: [entry('build', from)] }
  await spawn($, 'builder')
}

test('a send-back Max starts while another feature is shaped counts its main turn for its own run, not for the shaping', async ($, on) => {
  const world: World = { file: DONE, pr: { state: 'OPEN' } }
  const { clock, own } = setup(on, world)
  await own($)
  await $.prompt.submit(SHAPE_BETA)
  await turn($, 'm0', usage(100, 0, 0, 0))
  await writeSpec($, 'beta')
  // The send-back's main turn begins while beta's shaping is open, so it begins as the shaping's.
  await $.turn.start({ turnId: 'm1' } as never)
  world.file = { feature: 'alpha', stage: 'fix', started: at('12:05'), prNumber: 7, fixRounds: 1, stages: [entry('fix', '12:05')] }
  world.agentIds = ['f1']
  await spawn($, 'builder')
  await turn($, 'f', usage(10, 0, 0, 0), 'f1')
  world.file = { ...world.file, stage: 'done', stages: [entry('fix', '12:05', '12:10')] }
  await clock.advance(5000)
  await $.turn.complete({ ...TURN_END, turnId: 'm1', usage: usage(5000, 0, 0, 0) } as never)
  expect((await recordOf(world)).usage.input).toBe(5010)
  await runBeta($, world, '12:20')
  expect((await recordOf(world, BETA_RECORD)).usage.input).toBe(100)
})

test('a retro the mod submits while another feature is shaped counts for no shaping, and neither does its agent', async ($, on) => {
  const world: World = { file: DONE, pr: MERGED }
  const { clock, seen, own } = setup(on, world)
  await own($)
  await $.prompt.submit(SHAPE_BETA)
  await turn($, 'm0', usage(100, 0, 0, 0))
  await writeSpec($, 'beta')
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted.at(-1)).toBe(RETRO)
  await $.turn.start({ turnId: 'rt' } as never)
  world.agentIds = ['r1']
  await $.tool.call({ tool: 'Agent', description: 'retro', prompt: 'the feature alpha', subagent_type: 'kitsune:retro' })
  await turn($, 'r', usage(7, 0, 0, 0), 'r1')
  await $.turn.complete({ ...TURN_END, turnId: 'rt', usage: usage(5000, 0, 0, 0) } as never)
  await runBeta($, world, '12:20')
  expect((await recordOf(world, BETA_RECORD))).toMatchObject({ usage: { input: 100 }, agents: [] })
})

test('a shaping that starts while a run without one is on is not that run\'s, and its own feature\'s first run takes it', async ($, on) => {
  const world: World = { file: { feature: 'alpha', stage: 'build', started: at('12:00'), stages: [entry('build', '12:00')] } }
  const { clock } = setup(on, world)
  await start($)
  await spawn($, 'builder')
  await clock.advance(5 * 60 * 1000)
  await $.prompt.submit(SHAPE_BETA)
  await writeSpec($, 'beta')
  world.file = { feature: 'alpha', stage: 'review', started: at('12:00'), stages: [entry('build', '12:00', '12:05'), entry('review', '12:05')] }
  await spawn($, 'reviewer')
  expect((await recordOf(world)).shapingStarted).toBeUndefined()
  world.file = { feature: 'alpha', stage: 'done', started: at('12:00'), prNumber: 7, stages: [entry('build', '12:00', '12:05'), entry('review', '12:05', '12:10')] }
  await clock.advance(5000)
  await runBeta($, world, '12:20')
  expect((await recordOf(world, BETA_RECORD)).shapingStarted).toBe(at('12:05'))
})

test('a run whose first claim comes after a shaping for its feature that started during its pass takes none of it', async ($, on) => {
  const world: World = { file: { feature: 'alpha', stage: 'build', started: at('12:00'), stages: [entry('build', '12:00')] } }
  const { clock } = setup(on, world)
  await start($)
  await clock.advance(5 * 60 * 1000)
  await $.prompt.submit(FEATURE)
  await writeSpec($)
  await spawn($, 'builder')
  expect((await recordOf(world)).shapingStarted).toBeUndefined()
})

test('a run the queue starts takes the shaping that is for its feature, also when a reload comes between the submit and its first claim, and a later claim takes none', async ($, on) => {
  const world: World = {}
  const { clock, seen } = setup(on, world)
  await start($)
  await $.prompt.submit(SHAPE_BETA)
  await turn($, 'm0', usage(100, 0, 0, 0))
  await writeSpec($, 'beta')
  await $.command.run({ ...QUEUE, args: 'beta' })
  await clock.advance(10)
  expect(seen.submitted.at(-1)).toBe('Run the kitsune pipeline skill for the feature beta.')
  // The reload forgets the module's memory, not the session's state.
  await start($)
  await runBeta($, world, '12:20')
  expect((await recordOf(world, BETA_RECORD))).toMatchObject({ shapingStarted: new Date(NOW).toISOString(), usage: { input: 100 } })
  // A second shaping for beta opens, before beta's pass started, and a later claim of that pass takes none of it.
  await clock.advance(10 * 60 * 1000)
  await $.prompt.submit(SHAPE_BETA)
  await writeSpec($, 'beta')
  await start($)
  world.file = { feature: 'beta', stage: 'review', started: at('12:20'), stages: [entry('build', '12:20', '12:30'), entry('review', '12:30')] }
  await spawn($, 'reviewer')
  expect((await recordOf(world, BETA_RECORD))).toMatchObject({ shapingStarted: new Date(NOW).toISOString(), usage: { input: 100 } })
})

test('a send-back the watcher submits takes no shaping of another feature, also before its file names a stage entry', async ($, on) => {
  const world: World = { file: DONE, pr: { state: 'OPEN', comments: [OWNER_COMMENT] } }
  const { clock, seen, own } = setup(on, world)
  await own($)
  // A run from before the record: no file to add the send-back to.
  delete world.disk![RECORD]
  await $.prompt.submit(SHAPE_BETA)
  await writeSpec($, 'beta')
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted.at(-1)).toBe(SEND_BACK)
  world.file = { feature: 'alpha', stage: 'fix', started: at('12:05'), prNumber: 7, fixRounds: 1, stages: [] }
  await spawn($, 'builder')
  expect((await recordOf(world))).toMatchObject({ passes: [{ started: at('12:05') }] })
  expect((await recordOf(world)).shapingStarted).toBeUndefined()
})

test('a shaping agent\'s turn that ends while the run takes the shaping lands in the run, once', async ($, on) => {
  const world: World = {}
  let armed = false
  // The run takes the shaping between the turn end's read of the shaping and its update.
  on('state.get', async (_, e, next) => {
    const value = await next(e)
    if (armed && (e as { key?: string }).key === 'shapings') {
      armed = false
      world.file = { feature: 'alpha', stage: 'build', started: at('12:30'), stages: [entry('build', '12:30')] }
      await spawn($, 'builder')
    }
    return value
  })
  setup(on, world)
  await start($)
  await $.prompt.submit(FEATURE)
  await writeSpec($)
  await $.turn.start({ turnId: 's', agentId: 's1' } as never)
  armed = true
  await $.turn.complete({ ...TURN_END, turnId: 's', agentId: 's1', usage: usage(7, 0, 0, 0) } as never)
  expect(armed).toBe(false)
  expect((await recordOf(world))).toMatchObject({ usage: { input: 7 }, agents: [{ id: 's1', part: 'shape' }] })
})

test('an agent turn that ends while a later agent claims the run keeps its tokens', async ($, on) => {
  const world: World = { file: { feature: 'alpha', stage: 'build', started: at('12:00'), stages: [entry('build', '12:00')] }, agentIds: ['b1', 'r1'] }
  let armed = false
  // The claim reads the shaping after it read the run: the builder's turn ends right there.
  on('state.get', async (_, e, next) => {
    if (armed && (e as { key?: string }).key === 'shapings') {
      armed = false
      await $.turn.complete({ ...TURN_END, turnId: 'b', agentId: 'b1', usage: usage(9, 0, 0, 0) } as never)
    }
    return next(e)
  })
  setup(on, world)
  await start($)
  await spawn($, 'builder')
  await $.turn.start({ turnId: 'b', agentId: 'b1' } as never)
  world.file = { feature: 'alpha', stage: 'review', started: at('12:00'), stages: [entry('build', '12:00', '12:10'), entry('review', '12:10')] }
  armed = true
  await spawn($, 'reviewer')
  expect(armed).toBe(false)
  expect((await recordOf(world)).usage.input).toBe(9)
})

test('a stale state file of an older pass is ordered by its start, so the first pass and the shaping time stay right', async ($, on) => {
  const record = {
    feature: 'alpha',
    shapingStarted: at('10:30'),
    passes: [
      { started: at('11:00'), stages: [entry('build', '11:00', '11:30')] },
      { started: at('13:00'), stages: [entry('fix', '13:00', '13:10')] },
    ],
    usage: {},
    agents: [],
  }
  setup(on, { file: { ...DONE, stages: [entry('build', '11:00', '11:30')] }, disk: { [RECORD]: JSON.stringify(record) } })
  await start($)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  // 30 of shaping, 30 of the first pass and 10 of the send-back.
  expect((await tiles(ui))[0]).toBe('Start to PR | 1h10m | pipeline 40m')
  await ui.unmount()
})

test('an agent turn whose agent-list bookkeeping throws at its start still counts for what was on at that start', async ($, on) => {
  const world: World = { turnStarts: [] }
  setup(on, world)
  await start($)
  await $.prompt.submit(FEATURE)
  await writeSpec($)
  // The next read of the agent list answers an entry that is no agent, so the mod's own code throws on it.
  let broken = true
  world.agents = () => {
    if (!broken) return []
    broken = false
    return [null as never]
  }
  await $.turn.start({ turnId: 's', agentId: 's1' } as never)
  expect(broken).toBe(false)
  expect(world.turnStarts).toEqual(['s'])
  // The run starts and takes the shaping before the turn ends: the turn began as the shaping's, so its agent is a shaping one.
  world.file = { feature: 'alpha', stage: 'build', started: at('12:30'), stages: [entry('build', '12:30')] }
  await spawn($, 'builder')
  await $.turn.complete({ ...TURN_END, turnId: 's', agentId: 's1', usage: usage(7, 0, 0, 0) } as never)
  expect((await recordOf(world))).toMatchObject({ usage: { input: 7 }, agents: [{ id: 's1', part: 'shape' }] })
})

// --- the send-back of 2026-11-25, fix round 3

test('the main turn in which the model starts the feature skill counts for the shaping', async ($, on) => {
  const world: World = {}
  setup(on, world)
  await start($)
  await $.turn.start({ turnId: 'm1' } as never)
  await $.tool.call({ tool: 'Skill', skill: 'kitsune:feature' } as never)
  await writeSpec($)
  await $.turn.complete({ ...TURN_END, turnId: 'm1', usage: usage(100, 0, 0, 0) } as never)
  await $.turn.start({ turnId: 'm2' } as never)
  world.file = { feature: 'alpha', stage: 'build', started: at('12:30'), stages: [entry('build', '12:30')] }
  await spawn($, 'builder')
  await $.turn.complete({ ...TURN_END, turnId: 'm2', usage: usage(1, 0, 0, 0) } as never)
  expect((await recordOf(world)).usage.input).toBe(101)
})

test('the main turn of a typed feature skill counts for the shaping, though the engine starts it before the prompt hook returns', async ($, on) => {
  const world: World = {}
  setup(on, world)
  await start($)
  // The engine starts the prompt's turn inside the prompt hook's `next`, so the turn begins before the shaping does.
  await $.turn.start({ turnId: 'm1' } as never)
  await $.prompt.submit(FEATURE)
  await writeSpec($)
  await $.turn.complete({ ...TURN_END, turnId: 'm1', usage: usage(100, 0, 0, 0) } as never)
  await $.turn.start({ turnId: 'm2' } as never)
  world.file = { feature: 'alpha', stage: 'build', started: at('12:30'), stages: [entry('build', '12:30')] }
  await spawn($, 'builder')
  await $.turn.complete({ ...TURN_END, turnId: 'm2', usage: usage(1, 0, 0, 0) } as never)
  expect((await recordOf(world))).toMatchObject({ shapingStarted: new Date(NOW).toISOString(), usage: { input: 101 } })
})

test('a typed feature skill that a hook beneath drops starts no shaping', async ($, on) => {
  const world: World = { drops: 1 }
  setup(on, world)
  await start($)
  await $.prompt.submit(FEATURE)
  await writeSpec($)
  world.file = { feature: 'alpha', stage: 'build', started: at('12:20'), stages: [entry('build', '12:20')] }
  await spawn($, 'builder')
  expect((await recordOf(world)).shapingStarted).toBeUndefined()
})

test('a retro the mod submits counts for no shaping, also after a reload in the middle of its turn', async ($, on) => {
  const world: World = { file: DONE, pr: MERGED }
  const { clock, seen, own } = setup(on, world)
  await own($)
  await $.prompt.submit(SHAPE_BETA)
  await turn($, 'm0', usage(100, 0, 0, 0))
  await writeSpec($, 'beta')
  await clock.advance(TWO_MINUTES)
  expect(seen.submitted.at(-1)).toBe(RETRO)
  await $.turn.start({ turnId: 'rt' } as never)
  await start($)
  world.agentIds = ['r1']
  await $.tool.call({ tool: 'Agent', description: 'retro', prompt: 'the feature alpha', subagent_type: 'kitsune:retro' })
  await turn($, 'r', usage(7, 0, 0, 0), 'r1')
  await $.turn.complete({ ...TURN_END, turnId: 'rt', usage: usage(5000, 0, 0, 0) } as never)
  await runBeta($, world, '12:20')
  expect((await recordOf(world, BETA_RECORD))).toMatchObject({ usage: { input: 100 }, agents: [] })
})

test('a queued run that stops before any claim leaves its feature free to take a shaping when Max starts it later', async ($, on) => {
  const world: World = {}
  const { clock, seen } = setup(on, world)
  await start($)
  await $.command.run({ ...QUEUE, args: 'alpha' })
  await clock.advance(10)
  expect(seen.submitted.at(-1)).toBe('Run the kitsune pipeline skill for the feature alpha.')
  await $.turn.start({ turnId: 'q' } as never)
  world.file = { feature: 'alpha', stage: 'build', started: at('12:01'), stages: [entry('build', '12:01')] }
  await clock.advance(5000)
  world.file = { feature: 'alpha', stage: 'stopped', started: at('12:01'), stages: [entry('build', '12:01', '12:02')] }
  await clock.advance(5000)
  await $.turn.complete({ ...TURN_END, turnId: 'q' } as never)
  // Max shapes alpha and starts its first run himself.
  await $.prompt.submit(FEATURE)
  await writeSpec($)
  world.file = { feature: 'alpha', stage: 'build', started: at('12:30'), stages: [entry('build', '12:30')] }
  await spawn($, 'builder')
  expect((await recordOf(world)).shapingStarted).toBeDefined()
})

test('a session whose state file moved to another feature never writes its older record over a pass another session wrote', async ($, on) => {
  const world: World = {}
  const stores = sessionStores(on, world)
  setup(on, world)
  await start($)
  world.file = { feature: 'alpha', stage: 'build', started: at('11:00'), stages: [entry('build', '11:00')] }
  world.agentIds = ['b1']
  await spawn($, 'builder')
  await turn($, 'b', usage(100, 0, 0, 0), 'b1')
  // Another session runs alpha's send-back.
  stores.second()
  await start($)
  world.file = { feature: 'alpha', stage: 'fix', started: at('12:00'), prNumber: 7, fixRounds: 1, stages: [entry('fix', '12:00')] }
  world.agentIds = ['f1']
  await spawn($, 'builder')
  await writerDone()
  const sent = world.disk![RECORD]
  expect((await recordOf(world)).passes).toHaveLength(2)
  // The first session restarts while the state file names another feature, so it never sees alpha's send-back,
  // and claims that feature's run.
  world.file = { feature: 'beta', stage: 'build', started: at('12:30'), stages: [entry('build', '12:30')] }
  stores.first()
  await start($)
  await spawn($, 'builder')
  await writerDone()
  expect(world.disk![RECORD]).toBe(sent)
})

test('a claim that finds the record unreadable, with no copy of its own, writes nothing, and the next claim reads it again', async ($, on) => {
  const record = JSON.stringify({
    feature: 'alpha',
    passes: [{ started: at('11:00'), stages: [entry('build', '11:00', '11:30')] }],
    usage: { input: 5, output: 0, cacheRead: 0, cacheWrite: 0 },
    agents: [{ id: 'a', part: 'build' }],
  })
  const half = record.slice(0, 40)
  const world: World = { file: { feature: 'alpha', stage: 'fix', started: at('12:00'), fixRounds: 1, stages: [entry('fix', '12:00')] }, disk: { [RECORD]: half } }
  setup(on, world)
  await start($)
  await spawn($, 'builder')
  await writerDone()
  expect(world.disk![RECORD]).toBe(half)
  // The other session's write is whole now.
  world.disk![RECORD] = record
  world.file = { ...world.file, stage: 'review', stages: [entry('fix', '12:00', '12:10'), entry('review', '12:10')] }
  await spawn($, 'reviewer')
  expect((await recordOf(world))).toMatchObject({ usage: { input: 5 }, passes: [{ started: at('11:00') }, { started: at('12:00') }] })
})

test('an older agent-list read that a newer one superseded does not bring back an agent the 30-row cap dropped', async ($, on) => {
  let stage = 0
  let release = (): void => {}
  const hold = new Promise<void>(resolve => (release = resolve))
  // Read A is held at its read of the finished list.
  on('state.get', async ($, e, next) => {
    if (stage === 1 && (e as { key?: string }).key === 'finished') {
      stage = 2
      await hold
    }
    return next(e)
  })
  const agent = (n: number, status: AgentInfo['status'] = 'completed') =>
    agentInfo({ id: `e${String(n).padStart(2, '0')}`, type: `T${n}`, status, taskStatus: status === 'completed' ? 'completed' : 'running', startTime: NOW + n * 1000 })
  const rest = Array.from({ length: 30 }, (_, n) => agent(n + 1))
  const world: World = {}
  const { clock } = setup(on, world)
  await start($)
  // e40 is listed first, so the cap drops it, though it started after every row the cap keeps.
  world.agents = [agent(40), ...rest]
  await clock.advance(5000)
  // Read A still lists e40 as running. Read B, asked after it, lists it ended, as it is.
  world.agents = [agent(40, 'running'), ...rest]
  stage = 1
  const older = $.turn.complete({ ...TURN_END, agentId: 'zz' } as never)
  await clock.settle()
  expect(stage).toBe(2)
  world.agents = [agent(40), ...rest]
  await $.turn.complete({ ...TURN_END, agentId: 'zz' } as never)
  release()
  await older
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await rows(ui, 'finished'))?.slice(0, 2)).toEqual(['Finished · 30', '✔ T30'])
  await ui.unmount()
})

// --- a shaping is bound to its feature by name

const TEN_MINUTES = 10 * 60 * 1000
const startAlpha = async ($: Engine, world: World, from: string): Promise<void> => {
  world.file = { feature: 'alpha', stage: 'build', started: at(from), stages: [entry('build', from)] }
  await spawn($, 'builder')
}

for (const path of [
  '/repo/docs/specs/alpha/spec.md',
  'docs/specs/alpha/spec.md',
  `${WORKTREE}/docs/specs/alpha/plan.md`,
  '/repo/docs/specs/alpha/intent.md',
]) {
  test(`a shaping whose main conversation writes ${path} is for alpha`, async ($, on) => {
    const world: World = {}
    setup(on, world)
    await start($)
    await $.prompt.submit(FEATURE)
    await writeSpec($, 'alpha', path)
    await startAlpha($, world, '12:30')
    expect((await recordOf(world)).shapingStarted).toBe(new Date(NOW).toISOString())
  })
}

// Each write must leave the shaping for no feature: then the feature skill started again keeps it and its start,
// where a shaping that is for a feature would give way to a new one ten minutes later.
const unbound: Array<[string, Record<string, unknown>]> = [
  ['a write by an agent', { tool: 'Write', file_path: '/repo/docs/specs/beta/spec.md', content: 'x', agentId: 'a1' }],
  ['an edit by an agent', { tool: 'Edit', file_path: 'docs/specs/beta/spec.md', old_string: 'a', new_string: 'b', agentId: 'a1' }],
  ['a shell command', { tool: 'Bash', command: 'echo x > docs/specs/beta/spec.md' }],
  ['a read', { tool: 'Read', file_path: '/repo/docs/specs/beta/spec.md' }],
  ['a write outside docs/specs', { tool: 'Write', file_path: '/repo/docs/beta/spec.md', content: 'x' }],
  ['a write into the specs folder itself', { tool: 'Write', file_path: '/repo/docs/specs/beta', content: 'x' }],
  ['a write into _template', { tool: 'Write', file_path: '/repo/docs/specs/_template/spec.md', content: 'x' }],
  ['a write into a folder whose name fails the name check', { tool: 'Write', file_path: 'docs/specs/.beta/spec.md', content: 'x' }],
  ['a write into a folder with a space in its name', { tool: 'Write', file_path: 'docs/specs/be ta/spec.md', content: 'x' }],
  // only the three files of the feature skill bind
  ['an edit of rulings.md', { tool: 'Edit', file_path: '/repo/docs/specs/beta/rulings.md', old_string: 'a', new_string: 'b\n\n## Blockers\n' }],
  ['a write of another file name in the folder', { tool: 'Write', file_path: '/repo/docs/specs/beta/notes.md', content: 'x' }],
  ['a write of a file that only ends like spec.md', { tool: 'Write', file_path: '/repo/docs/specs/beta/old-spec.md', content: 'x' }],
  // a path with a .. part binds nothing
  ['a write whose path holds a .. part', { tool: 'Write', file_path: '/repo/docs/specs/x/../beta/spec.md', content: 'x' }],
  ['a write whose .. parts lead back into a spec file', { tool: 'Write', file_path: '/repo/docs/specs/x/../../docs/specs/beta/spec.md', content: 'x' }],
]
for (const [what, call] of unbound) {
  test(`${what} binds the shaping to no feature`, async ($, on) => {
    const world: World = {}
    const { clock } = setup(on, world)
    await start($)
    await $.prompt.submit(FEATURE)
    await $.tool.call(call as never)
    await clock.advance(TEN_MINUTES)
    await $.prompt.submit(FEATURE)
    await writeSpec($)
    await startAlpha($, world, '12:30')
    expect((await recordOf(world)).shapingStarted).toBe(new Date(NOW).toISOString())
  })
}

// A later write into another feature's folder does not move the shaping.
test('a shaping that wrote alpha\'s spec and then beta\'s is for alpha only', async ($, on) => {
  const world: World = {}
  setup(on, world)
  await start($)
  await $.prompt.submit(FEATURE)
  await turn($, 's', usage(100, 0, 0, 0))
  await writeSpec($)
  await writeSpec($, 'beta')
  await runBeta($, world, '12:20')
  expect((await recordOf(world, BETA_RECORD))).toMatchObject({ usage: { input: 0 }, agents: [] })
  expect((await recordOf(world, BETA_RECORD)).shapingStarted).toBeUndefined()
  world.file = { feature: 'beta', stage: 'done', started: at('12:20'), prNumber: 8, stages: [entry('build', '12:20', '12:30')] }
  await startAlpha($, world, '12:40')
  expect((await recordOf(world))).toMatchObject({ shapingStarted: new Date(NOW).toISOString(), usage: { input: 100 } })
})

// The pipeline's first step adds `## Blockers` to rulings.md of the feature it runs, while the newest open shaping is
// another feature's. Each shaping stays with its own feature.
test('the pipeline of alpha adding ## Blockers to alpha\'s rulings.md leaves beta\'s shaping to beta', async ($, on) => {
  const world: World = {}
  const { clock } = setup(on, world)
  await start($)
  await $.prompt.submit(FEATURE)
  await turn($, 'a1', usage(100, 0, 0, 0))
  await writeSpec($)
  await clock.advance(TEN_MINUTES)
  await $.prompt.submit(SHAPE_BETA)
  await turn($, 'b1', usage(20, 0, 0, 0))
  await writeSpec($, 'beta')
  await clock.advance(TEN_MINUTES)
  await $.tool.call({ tool: 'Edit', file_path: '/repo/docs/specs/alpha/rulings.md', old_string: 'x', new_string: 'x\n\n## Blockers\n' } as never)
  await startAlpha($, world, '12:30')
  expect((await recordOf(world))).toMatchObject({ shapingStarted: new Date(NOW).toISOString(), usage: { input: 100 } })
  world.file = { feature: 'alpha', stage: 'done', started: at('12:30'), stages: [entry('build', '12:30', '12:40')] }
  await clock.advance(5000)
  await runBeta($, world, '12:50')
  expect((await recordOf(world, BETA_RECORD))).toMatchObject({ shapingStarted: at('12:10'), usage: { input: 20 } })
})

test('a write the engine refuses binds the shaping to no feature', async ($, on) => {
  const world: World = {}
  const { clock } = setup(on, world)
  await start($)
  await $.prompt.submit(FEATURE)
  world.deny = 'refused'
  await writeSpec($, 'beta')
  world.deny = undefined
  await clock.advance(TEN_MINUTES)
  await $.prompt.submit(FEATURE)
  await writeSpec($)
  await startAlpha($, world, '12:30')
  expect((await recordOf(world)).shapingStarted).toBe(new Date(NOW).toISOString())
})

test('a first pass of another feature takes none of a shaping for alpha, and alpha\'s later first pass takes it', async ($, on) => {
  const world: World = {}
  const { clock } = setup(on, world)
  await start($)
  await $.prompt.submit(FEATURE)
  await turn($, 's', usage(100, 0, 0, 0))
  await writeSpec($)
  await runBeta($, world, '12:20')
  expect((await recordOf(world, BETA_RECORD))).toMatchObject({ usage: { input: 0 }, agents: [] })
  expect((await recordOf(world, BETA_RECORD)).shapingStarted).toBeUndefined()
  world.file = { feature: 'beta', stage: 'done', started: at('12:20'), prNumber: 8, stages: [entry('build', '12:20', '12:30')] }
  await clock.advance(5000)
  await startAlpha($, world, '12:40')
  expect((await recordOf(world))).toMatchObject({ shapingStarted: new Date(NOW).toISOString(), usage: { input: 100 } })
})

test('a queued run that stops before writing a state file leaves the shaping Max then writes alpha\'s spec in to alpha, and a later first run of beta takes none', async ($, on) => {
  const world: World = {}
  const { clock, seen } = setup(on, world)
  await start($)
  await $.command.run({ ...QUEUE, args: 'alpha' })
  await clock.advance(10)
  expect(seen.submitted.at(-1)).toBe('Run the kitsune pipeline skill for the feature alpha.')
  // The pipeline stops at "spec not approved": no state file.
  await $.turn.start({ turnId: 'q' } as never)
  await clock.advance(5000)
  await $.turn.complete({ ...TURN_END, turnId: 'q' } as never)
  await clock.advance(60000)
  // Max shapes alpha as the skill told him, then starts it himself.
  await $.prompt.submit(FEATURE)
  await turn($, 's1', usage(500, 0, 0, 0))
  await writeSpec($)
  await clock.advance(60000)
  await startAlpha($, world, '12:03')
  // The skill started 10 ms, 5 s and a minute after noon.
  expect((await recordOf(world))).toMatchObject({ shapingStarted: '2026-10-30T12:01:05.010Z', usage: { input: 500 } })
  world.file = { feature: 'alpha', stage: 'done', started: at('12:03'), stages: [entry('build', '12:03', '12:04')] }
  await clock.advance(65000)
  await runBeta($, world, '12:06')
  expect((await recordOf(world, BETA_RECORD))).toMatchObject({ usage: { input: 0 } })
  expect((await recordOf(world, BETA_RECORD)).shapingStarted).toBeUndefined()
})

test('a feature skill started while the open shaping is for a feature opens a second shaping, turns from then count for it, and each feature takes its own', async ($, on) => {
  const world: World = {}
  const { clock } = setup(on, world)
  await start($)
  await $.prompt.submit(FEATURE)
  await turn($, 'm0', usage(100, 0, 0, 0))
  await writeSpec($)
  await clock.advance(TEN_MINUTES)
  // The typed skill's turn begins before the prompt hook returns, while alpha's shaping is the open one.
  await $.turn.start({ turnId: 'm1' } as never)
  await $.prompt.submit(SHAPE_BETA)
  await writeSpec($, 'beta')
  await $.turn.complete({ ...TURN_END, turnId: 'm1', usage: usage(20, 0, 0, 0) } as never)
  await turn($, 'm2', usage(3, 0, 0, 0))
  await startAlpha($, world, '12:30')
  expect((await recordOf(world))).toMatchObject({ shapingStarted: new Date(NOW).toISOString(), usage: { input: 100 } })
  world.file = { feature: 'alpha', stage: 'done', started: at('12:30'), stages: [entry('build', '12:30', '12:40')] }
  await clock.advance(5000)
  await runBeta($, world, '12:50')
  expect((await recordOf(world, BETA_RECORD))).toMatchObject({ shapingStarted: at('12:10'), usage: { input: 23 } })
})

test('a stored state of the older version loads: its single shaping and the features its mod value marked are ignored', async ($, on) => {
  const world: World = {}
  const stores = sessionStores(on, world)
  stores.second()
  const store = world.stores!.maps[1]!
  store.set('kitsune/mod/', { value: { shape: 'mod-1', value: { started: [{ feature: 'alpha', at: NOW - 1000 }], owed: false, turn: null } }, version: 1 })
  store.set('kitsune/shaping/', { value: { shape: 'shaping-1', value: { started: at('11:00'), usage: { input: 9, output: 0, cacheRead: 0, cacheWrite: 0 }, agents: [] } }, version: 1 })
  setup(on, world)
  await start($)
  await $.prompt.submit(FEATURE)
  await turn($, 'm0', usage(100, 0, 0, 0))
  await writeSpec($)
  await startAlpha($, world, '12:30')
  expect((await recordOf(world))).toMatchObject({ shapingStarted: new Date(NOW).toISOString(), usage: { input: 100 } })
})

test('a stored shaping with a list of features reads as its first feature', async ($, on) => {
  const world: World = {}
  const stores = sessionStores(on, world)
  stores.second()
  const store = world.stores!.maps[1]!
  // The shape an older build of this branch stored: `features` where `feature` is now.
  const old = { started: at('10:30'), features: ['alpha', 'beta'], usage: { input: 9, output: 0, cacheRead: 0, cacheWrite: 0 }, agents: [] }
  store.set('kitsune/shapings/', { value: { shape: 'shapings-1', value: [old] }, version: 1 })
  setup(on, world)
  await start($)
  await startAlpha($, world, '11:00')
  expect((await recordOf(world))).toMatchObject({ shapingStarted: at('10:30'), usage: { input: 9 } })
})

test('a record that stays unreadable counts as none after a few reads, and a claim writes over it', async ($, on) => {
  const half = '{"feature":"alpha","pas'
  const world: World = { file: { feature: 'alpha', stage: 'build', started: at('12:00'), stages: [entry('build', '12:00')] }, disk: { [RECORD]: half } }
  const { clock } = setup(on, world)
  await start($)
  await spawn($, 'builder')
  await writerDone()
  expect(world.disk![RECORD]).toBe(half)
  // Only a poll counts a read that found it broken: three of them leave it unreadable, the fourth makes it count as none.
  for (let i = 0; i < 3; i++) await clock.advance(5000)
  await writerDone()
  expect(world.disk![RECORD]).toBe(half)
  await clock.advance(5000)
  world.file = { ...world.file, stage: 'review', stages: [entry('build', '12:00', '12:10'), entry('review', '12:10')] }
  await spawn($, 'reviewer')
  expect((await recordOf(world))).toMatchObject({ passes: [{ started: at('12:00') }] })
})

test('a session start adds nothing to the count of unreadable reads of a record, so only polls decide it counts as none', async ($, on) => {
  const half = '{"feature":"alpha","pas'
  const world: World = { file: { feature: 'alpha', stage: 'build', started: at('12:00'), stages: [entry('build', '12:00')] }, disk: { [RECORD]: half } }
  const { clock } = setup(on, world)
  await start($)
  await spawn($, 'builder')
  // Three polls leave it unreadable. With the session start counted, they would be the fourth read.
  for (let i = 0; i < 3; i++) await clock.advance(5000)
  await spawn($, 'builder')
  await writerDone()
  expect(world.disk![RECORD]).toBe(half)
})

test('syncs that are no poll (turn ends, claims) add nothing to the count of unreadable reads of a record', async ($, on) => {
  const half = '{"feature":"alpha","pas'
  const world: World = { file: { feature: 'alpha', stage: 'build', started: at('12:00'), stages: [entry('build', '12:00')] }, disk: { [RECORD]: half } }
  setup(on, world)
  await start($)
  // More rounds than the cap allows reads: a claim or a turn end that counted would decide it.
  for (const id of ['m1', 'm2', 'm3', 'm4', 'm5']) {
    await $.turn.start({ turnId: id } as never)
    await spawn($, 'builder')
    await $.turn.complete({ ...TURN_END, turnId: id, usage: usage(1, 0, 0, 0) } as never)
  }
  await writerDone()
  expect(world.disk![RECORD]).toBe(half)
})

test('the writer\'s own read of a record cut in half counts nothing toward the cap, so turn ends alone never write over it', async ($, on) => {
  const world: World = { file: { feature: 'alpha', stage: 'build', started: at('12:00'), stages: [entry('build', '12:00')] } }
  setup(on, world)
  await start($)
  await spawn($, 'builder')
  await writerDone()
  const whole = world.disk![RECORD]!
  const half = whole.slice(0, Math.floor(whole.length / 2))
  world.disk![RECORD] = half
  // More turn ends than the cap allows reads, with no poll: each change makes the writer read the half file.
  for (const id of ['m1', 'm2', 'm3', 'm4', 'm5']) {
    await $.turn.start({ turnId: id } as never)
    await $.turn.complete({ ...TURN_END, turnId: id, usage: usage(1, 0, 0, 0) } as never)
    await writerDone()
  }
  expect(world.disk![RECORD]).toBe(half)
})

test('a run whose name gets no file keeps its first pass in the session\'s own record through a send-back', async ($, on) => {
  const world: World = { file: { feature: '.alpha', stage: 'build', started: at('11:00'), stages: [entry('build', '11:00')] }, agentIds: ['b1', 'f1'] }
  const { clock } = setup(on, world)
  await start($)
  await spawn($, 'builder')
  await turn($, 'b', usage(100, 0, 0, 0), 'b1')
  world.file = { feature: '.alpha', stage: 'done', started: at('11:00'), prNumber: 7, stages: [entry('build', '11:00', '11:30')] }
  await clock.advance(5000)
  world.file = { feature: '.alpha', stage: 'fix', started: at('12:00'), prNumber: 7, fixRounds: 1, stages: [entry('fix', '12:00')] }
  await clock.advance(5000)
  await spawn($, 'builder')
  world.file = { ...world.file, stage: 'done', stages: [entry('fix', '12:00', '12:10')] }
  await clock.advance(5000)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await tiles(ui)).slice(0, 2)).toEqual(['Pipeline | 40m', 'Tokens | 100'])
  await ui.unmount()
  expect(Object.keys(world.disk!)).toEqual([])
})

test('a reload in the middle of a shaping turn after the run took the shaping keeps the turn\'s tokens in the run', async ($, on) => {
  const world: World = {}
  const { clock } = setup(on, world)
  await start($)
  await $.prompt.submit(FEATURE)
  await writeSpec($)
  await $.turn.start({ turnId: 'm1' } as never)
  await startAlpha($, world, '12:30')
  world.file = { feature: 'alpha', stage: 'done', started: at('12:30'), prNumber: 7, stages: [entry('build', '12:30', '12:40')] }
  await clock.advance(5000)
  await start($)
  await $.turn.complete({ ...TURN_END, turnId: 'm1', usage: usage(50, 0, 0, 0) } as never)
  expect((await recordOf(world)).usage.input).toBe(50)
})

// --- terminal-band: the run in a band above the terminal prompt

// The rows the mod drew in the band, as text, top to bottom. Empty when it drew none.
const bandRows = async (ui: Drawn): Promise<string[]> => {
  const band = await ui.find({ key: 'band' })
  return band ? rowsOf(band) : []
}

// The band's rows on screen: a Text is one row, a bar is one row, a column stacks its children and a row of columns
// is as tall as its tallest.
const heightOf = (node: unknown): number => {
  if (!node || typeof node !== 'object') return 0
  const element = node as Node
  if (element.type === 'Text' || element.type === 'Button') return 1
  const kids = (element.children ?? []).filter((child): child is Node => typeof child === 'object' && child !== null)
  if (element.props?.height === 1) return 1
  const heights = kids.map(heightOf)
  return element.props?.flexDirection === 'row' ? Math.max(0, ...heights) : heights.reduce((sum, n) => sum + n, 0)
}
const bandHeight = async (ui: Drawn): Promise<number> => heightOf(await ui.find({ key: 'band' }))

// The band's bars, each as its fill's width and tone.
const bandBars = async (ui: Drawn): Promise<Array<[unknown, unknown]>> => barsOf(await ui.find({ key: 'band' })).map(bar => [bar.width, bar.tone])

// The band's first row as drawn: its parts, each a string or a Text with its style.
const bandTitle = async (ui: Drawn): Promise<Node | undefined> =>
  ((await ui.find({ key: 'band' }))?.children ?? []).find((child): child is Node => typeof child === 'object' && (child as Node).type === 'Text')

const mountBand = ($: Engine, props: { hasSurvey?: boolean; bodyColumns?: number } = {}, surface: 'terminal' | 'desktop' | 'vscode' | 'mobile' = 'terminal') =>
  $.ui.mount({ ...BAND, surface, props: { ...BAND.props, ...props } } as never) as Promise<Drawn & { unmount: () => Promise<void> }>

test('the band mounts, and with no run it draws no row', async ($, on) => {
  setup(on, {})
  await start($)
  const ui = await $.ui.mount(BAND)
  expect(await bandRows(ui)).toEqual([])
  await ui.unmount()
})

test('a live run draws three rows in the band: the feature, its badge and time, then the stage bar without a spinner', async ($, on) => {
  setup(on, { file: REVIEW_RUN })
  await start($)
  const ui = await mountBand($)
  expect(await bandRows(ui)).toEqual(['alpha  running   20m', 'shape ✔', 'build ✔ 10m', 'review 10m', 'verify', 'ship'])
  expect(await bandHeight(ui)).toBe(3)
  expect(await bandBars(ui)).toEqual([['100%', 'success'], ['100%', 'success'], ['100%', 'claude'], ['0%', 'claude'], ['0%', 'claude']])
  const title = (await bandTitle(ui))!.children as Node[]
  expect(title.find(part => part.props?.backgroundColor)?.props).toMatchObject({ backgroundColor: 'success', color: 'inverseText' })
  // The running step is bold, a step still to come is dim, a done one has its check in the success colour.
  const labels = rowsOf(await ui.find({ key: 'stages' }))
  expect(labels).toEqual(['shape ✔', 'build ✔ 10m', 'review 10m', 'verify', 'ship'])
  const columns = ((await ui.find({ key: 'stages' }))?.children ?? []) as Node[]
  const labelOf = (step: string) => (columns.find(column => (column.key ?? column.props?.key) === step)?.children as Node[])[0]!
  expect((labelOf('review').children as Node[]).find(part => typeof part === 'object')?.props).toMatchObject({ weight: 'bold' })
  expect(labelOf('verify').props?.dimColor).toBe(true)
  expect((labelOf('build').children as Node[]).find(part => typeof part === 'object')?.props).toMatchObject({ color: 'success' })
  await ui.unmount()
})

test('a live send-back draws four steps in the band', async ($, on) => {
  setup(on, { file: { feature: 'alpha', stage: 'review', started: at('11:30'), stages: [entry('fix', '11:30', '11:40'), entry('review', '11:40')] } })
  await start($)
  const ui = await mountBand($)
  expect(await bandRows(ui)).toEqual(['alpha  running   30m', 'fix ✔ 10m', 'review 20m', 'verify', 'ship'])
  await ui.unmount()
})

const OWN_LIVE = { feature: 'alpha', stage: 'review', started: at('11:30'), ownSendBack: true, stages: [entry('fix', '11:30', '11:40'), entry('review', '11:40')] }
const OWN_DONE = { ...DONE, started: at('11:30'), ownSendBack: true, stages: [entry('fix', '11:30', '11:40')] }
const cardTitle = async ($: Engine, surface: 'terminal' | 'desktop'): Promise<string | undefined> => {
  const ui = await $.ui.mount({ ...PANE, surface })
  const title = await runTitle(ui)
  await ui.unmount()
  return title
}
const bandTitleRow = async ($: Engine): Promise<string | undefined> => {
  const ui = await mountBand($)
  const [title] = await bandRows(ui)
  await ui.unmount()
  return title
}

test('a send-back the run started itself says own send-back in the title row of the band and of the card, live and ended', async ($, on) => {
  const world: World = { file: OWN_LIVE }
  const { clock } = setup(on, world)
  await start($)
  for (const surface of SURFACES) expect(await cardTitle($, surface)).toBe('alpha  running   own send-back · 30m')
  expect(await bandTitleRow($)).toBe('alpha  running   own send-back · 30m')

  world.file = OWN_DONE
  await clock.advance(5000)
  for (const surface of SURFACES) expect(await cardTitle($, surface)).toBe(`alpha  done   own send-back · PR 7  ${ran(at('11:30'), at('11:40'))}`)
  expect(await bandTitleRow($)).toContain('  done   own send-back · ')
})

test('a run whose file has no ownSendBack does not say own send-back, also when the file had it before', async ($, on) => {
  const { ownSendBack: _live, ...live } = OWN_LIVE
  const { ownSendBack: _done, ...done } = OWN_DONE
  const world: World = { file: OWN_LIVE }
  const { clock } = setup(on, world)
  await start($)
  for (const [file, card] of [[live, 'alpha  running   30m'], [done, `alpha  done   PR 7  ${ran(at('11:30'), at('11:40'))}`]] as const) {
    world.file = file
    await clock.advance(5000)
    for (const surface of SURFACES) expect(await cardTitle($, surface)).toBe(card)
    expect(await bandTitleRow($)).not.toContain('own send-back')
  }
})

for (const surface of ['desktop', 'vscode', 'mobile'] as const) {
  test(`on ${surface} the band draws nothing of the mod during a live run`, async ($, on) => {
    setup(on, { file: REVIEW_RUN })
    await start($)
    const ui = await mountBand($, {}, surface)
    expect(await bandRows(ui)).toEqual([])
    await ui.unmount()
  })
}

test('while a survey holds the band, the mod draws nothing in it', async ($, on) => {
  setup(on, { file: REVIEW_RUN })
  await start($)
  const ui = await mountBand($, { hasSurvey: true })
  expect(await bandRows(ui)).toEqual([])
  await ui.unmount()
})

test('agents that work outside a pipeline run draw no band', async ($, on) => {
  setup(on, { agents: [EXPLORE] })
  await start($)
  const ui = await mountBand($)
  expect(await bandRows(ui)).toEqual([])
  await ui.unmount()
})

test('row one holds the tokens once the record counts some, fix n/2 after a fix round and the blockers above zero', async ($, on) => {
  const world: World = { file: { ...REVIEW_RUN, fixRounds: 0, blockers: 0 } }
  const { clock } = setup(on, world)
  await start($)
  const before = await mountBand($)
  expect((await bandRows(before))[0]).toBe('alpha  running   20m')
  await before.unmount()
  // A record of another session with no count yet: still no token text.
  world.disk = { [RECORD]: JSON.stringify({ feature: 'alpha', passes: [{ started: at('11:40'), stages: [] }], usage: {}, agents: [] }) }
  await clock.advance(5000)
  const empty = await mountBand($)
  expect((await bandRows(empty))[0]).toBe('alpha  running   20m')
  await empty.unmount()
  world.disk = { [RECORD]: JSON.stringify({ feature: 'alpha', passes: [{ started: at('11:40'), stages: [] }], usage: { input: 600000, output: 40000 }, agents: [] }) }
  world.file = { ...REVIEW_RUN, fixRounds: 1, blockers: 2 }
  await clock.advance(5000)
  const after = await mountBand($)
  expect((await bandRows(after))[0]).toBe('alpha  running   20m · 640K tokens · fix 1/3 · 2 blockers')
  await after.unmount()
})

// The session claims the live run, as its own Agent call of a kitsune agent does. The band names this session's agents
// only for a run it owns. The claimed agent's id is `k1`, an id no agent list of these tests holds.
const claimRun = ($: Engine) => $.tool.call({ tool: 'Agent', description: 'review', prompt: 'p', subagent_type: 'kitsune:reviewer' } as never)

test('row one says who works in the status line\'s words: none, one with its minutes, several as a count', async ($, on) => {
  const world: World = { file: REVIEW_RUN, agentIds: ['k1'] }
  const { clock } = setup(on, world)
  await start($)
  await claimRun($)
  const title = async () => {
    const ui = await mountBand($)
    const row = (await bandRows(ui))[0]
    await ui.unmount()
    return row
  }
  expect(await title()).toBe('alpha  running   20m')
  world.agents = [agentInfo({ id: 'r1', type: 'kitsune:reviewer', status: 'running', startTime: NOW - 3 * 60000 })]
  await clock.advance(1000)
  expect(await title()).toBe('alpha  running   20m · reviewer 3m')
  world.agents = [EXPLORE, SECOND]
  await clock.advance(1000)
  expect(await title()).toBe('alpha  running   20m · 2 agents')
})

// Agent calls the check puts to a person, and a hook beneath allows each after `ms`. The kit refuses a call whose
// request gets no decision, and it cannot play a person allowing one. An Agent call, the session's claim, is allowed.
const allowedAfter = (on: On, clock: { sleep: (ms: number) => Promise<void> }, ms: number) => {
  on('tool.check', (_, e) => (e.tool === 'Agent' ? { decision: 'allow' } : { decision: 'ask', reason: 'a person decides' }))
  on('classic.PermissionRequest', async () => {
    await clock.sleep(ms)
    return { decision: { behavior: 'allow' } }
  })
}

test('row one says an agent waits for Max in the warning colour once its call was held two seconds', async ($, on) => {
  const world: World = { file: REVIEW_RUN, agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'running' })], agentIds: ['k1'] }
  const { clock, seen } = setup(on, world)
  allowedAfter(on, clock, 3000)
  await start($)
  await claimRun($)
  const call = $.tool.call({ tool: 'Bash', command: 'npm test', agentId: 'a1' } as never)
  await clock.advance(1000)
  const early = await mountBand($)
  expect((await bandRows(early))[0]).toBe('alpha  running   20m · Explore 0m')
  await early.unmount()
  await clock.advance(1000)
  const ui = await mountBand($)
  expect((await bandRows(ui))[0]).toBe('alpha  running   20m · Explore 0m · 1 waits for you')
  const parts = (await bandTitle(ui))!.children as Node[]
  expect(parts.find(part => typeof part === 'object' && textOf(part) === ' · 1 waits for you')?.props).toMatchObject({ color: 'warning' })
  expect(seen.status.at(-1)).toBe('kitsune alpha · review · Explore 0m · 1 waits for you')
  await ui.unmount()
  await clock.advance(1000)
  await call
})

test('the band has no seconds: a run twenty seconds old reads 0m, and two draws a second apart are the same tree', async ($, on) => {
  const started = new Date(NOW - 20000).toISOString()
  const { clock } = setup(on, { file: { feature: 'alpha', stage: 'build', started, stages: [{ name: 'build', status: 'running', started }] } })
  await start($)
  const first = await mountBand($)
  expect(await bandRows(first)).toEqual(['alpha  running   0m', 'shape ✔', 'build 0m', 'review', 'verify', 'ship'])
  const tree = await first.drawn()
  await first.unmount()
  await clock.advance(1000)
  const second = await mountBand($)
  expect(await second.drawn()).toEqual(tree)
  await second.unmount()
})

test('the feature name passes the pane\'s filter, and every row is cut at the band\'s width', async ($, on) => {
  const world: World = { file: { ...REVIEW_RUN, feature: 'al\u0007pha' } }
  const { clock } = setup(on, world)
  await start($)
  const ui = await mountBand($)
  expect((await bandRows(ui))[0]).toBe('al pha  running   20m')
  await ui.unmount()
  world.file = { ...REVIEW_RUN, feature: 'x'.repeat(200) }
  await clock.advance(5000)
  const narrow = await mountBand($, { bodyColumns: 40 })
  const rows = await bandRows(narrow)
  expect(rows[0]).toBe(`${'x'.repeat(39)}…`)
  // Five columns of seven: the labels are cut, none wraps into a fourth row.
  expect(rows.slice(1)).toEqual(['shape ✔', 'build …', 'review…', 'verify', 'ship'])
  expect(await bandHeight(narrow)).toBe(3)
  await narrow.unmount()
  const wide = await mountBand($, { bodyColumns: 200 })
  expect(await bandHeight(wide)).toBe(3)
  await wide.unmount()
})

const KITSUNE_PANE = (fields: Partial<UiPane> = {}): UiPane => ({ id: 'kitsune', title: 'Kitsune', isShown: true, isFocused: false, isPlaced: true, ...fields })

// The rows of a band mounted now, unmounted again.
const bandNow = async ($: Engine): Promise<string[]> => {
  const ui = await mountBand($)
  const rows = await bandRows(ui)
  await ui.unmount()
  return rows
}

test('while the pane is shown the band is empty, and it is back within five seconds once the pane goes behind another or closes', async ($, on) => {
  const world: World = { file: REVIEW_RUN, panes: [KITSUNE_PANE()] }
  const { clock } = setup(on, world)
  await start($)
  expect(await bandNow($)).toEqual([])
  world.panes = [KITSUNE_PANE({ isShown: false })]
  await clock.advance(5000)
  expect(await bandNow($)).toHaveLength(6)
  world.panes = [KITSUNE_PANE()]
  await clock.advance(5000)
  expect(await bandNow($)).toEqual([])
  world.panes = []
  await clock.advance(5000)
  expect(await bandNow($)).toHaveLength(6)
})

test('on an engine that cannot say whether the pane is shown the band draws, and the status line has no hint', async ($, on) => {
  const world: World = { file: REVIEW_RUN, panes: [KITSUNE_PANE({ isShown: undefined }) as never] }
  const { seen } = setup(on, world)
  await start($)
  expect(await bandNow($)).toHaveLength(6)
  expect(seen.status.at(-1)).toBe('kitsune alpha · review')
})

test('when the engine\'s pane list throws, the band draws', async ($, on) => {
  setup(on, { file: REVIEW_RUN })
  on('ui.panes', () => {
    throw new Error('no pane list')
  })
  await start($)
  expect(await bandNow($)).toHaveLength(6)
})

test('when /kitsune opened the pane and the next pane read throws, the band stays hidden', async ($, on) => {
  const { clock } = setup(on, { file: REVIEW_RUN })
  let broken = false
  on('ui.panes', () => {
    if (broken) throw new Error('no pane list')
    return { value: [] }
  })
  await start($)
  await $.command.run({ command: 'kitsune', args: '', origin: { kind: 'composer' }, presentation: { isFullscreen: false, columns: 80 } })
  expect(await bandNow($)).toEqual([])
  broken = true
  await clock.advance(5000)
  expect(await bandNow($)).toEqual([])
})

test('/kitsune hides the band at once', async ($, on) => {
  const world: World = { file: REVIEW_RUN, panes: [] }
  setup(on, world)
  await start($)
  expect(await bandNow($)).toHaveLength(6)
  await $.command.run({ command: 'kitsune', args: '', origin: { kind: 'composer' }, presentation: { isFullscreen: false, columns: 80 } })
  expect(await bandNow($)).toEqual([])
})

// A finished run: 30, 10, 10 and 5 minutes, live in this session first while it ships.
const FINISHED_STAGES = [entry('build', '11:00', '11:30'), entry('review', '11:30', '11:40'), entry('verify', '11:40', '11:50'), entry('ship', '11:50', '11:55')]
const SHIPPING = { feature: 'alpha', stage: 'ship', started: at('11:00'), stages: [...FINISHED_STAGES.slice(0, 3), entry('ship', '11:50')] }
const endRun = async (world: World, clock: { advance: (ms: number) => Promise<void> }, file: Record<string, unknown>): Promise<void> => {
  world.file = file
  await clock.advance(5000)
}
const prompt = ($: Engine, kind: string) => $.prompt.submit({ text: 'next', origin: { kind }, wait: false } as never)

test('a run that ended shows its totals in the band until Max enters his next prompt, and a dropped prompt, a notification or a mod\'s own prompt leaves them', async ($, on) => {
  const world: World = { file: SHIPPING }
  const { clock } = setup(on, world)
  await start($)
  expect((await bandNow($))[0]).toBe('alpha  running   1h00m')
  await endRun(world, clock, { feature: 'alpha', stage: 'done', started: at('11:00'), stages: FINISHED_STAGES })
  const totals = ['alpha  done   55m · tokens not recorded', 'build 30m   review 10m   verify 10m   ship 5m']
  expect(await bandNow($)).toEqual(totals)
  world.drops = 1
  await prompt($, 'composer')
  expect(await bandNow($)).toEqual(totals)
  // A mod's own prompt (a retro or a send-back) leaves them too.
  for (const kind of ['task-notification', 'scheduled-trigger', 'unclassified', 'peer', 'plugin']) await prompt($, kind)
  expect(await bandNow($)).toEqual(totals)
  await prompt($, 'composer')
  expect(await bandNow($)).toEqual([])
})

for (const kind of ['bridge', 'sdk'] as const) {
  test(`a prompt of origin ${kind} clears the totals`, async ($, on) => {
    const world: World = { file: SHIPPING }
    const { clock } = setup(on, world)
    await start($)
    await endRun(world, clock, { feature: 'alpha', stage: 'done', started: at('11:00'), stages: FINISHED_STAGES })
    expect(await bandNow($)).toHaveLength(2)
    await prompt($, kind)
    expect(await bandNow($)).toEqual([])
  })
}

test('a prompt entered while the run is live leaves its totals to come', async ($, on) => {
  const world: World = { file: SHIPPING }
  const { clock } = setup(on, world)
  await start($)
  await prompt($, 'composer')
  // The clearing the prompt started has read the live run by now, as it would in the seconds after a real prompt.
  await writerDone()
  await endRun(world, clock, { feature: 'alpha', stage: 'done', started: at('11:00'), stages: FINISHED_STAGES })
  expect(await bandNow($)).toHaveLength(2)
})

test('a prompt of Max entered after a new run went live and before the poll opens no pane, and the next poll opens it', async ($, on) => {
  const world: World = { file: SHIPPING }
  const { clock, seen } = setup(on, world)
  await start($)
  await endRun(world, clock, { feature: 'alpha', stage: 'done', started: at('11:00'), stages: FINISHED_STAGES })
  expect(seen.opened).toEqual(['kitsune'])
  world.file = { feature: 'beta', stage: 'build', started: at('11:58'), stages: [entry('build', '11:58')] }
  await prompt($, 'composer')
  // The prompt's sync has read the new run by now: the band draws it. An open from a prompt's hook counts as asked for
  // with the engine, which then places the pane at any width, so the open is left to the poll.
  await writerDone()
  expect((await bandNow($))[0]).toBe('beta  running   2m')
  expect(seen.opened).toEqual(['kitsune'])
  await clock.advance(5000)
  expect(seen.opened).toEqual(['kitsune', 'kitsune'])
})

test('a new live run takes the band from the totals of an earlier one', async ($, on) => {
  const world: World = { file: SHIPPING }
  const { clock } = setup(on, world)
  await start($)
  await endRun(world, clock, { feature: 'alpha', stage: 'done', started: at('11:00'), stages: FINISHED_STAGES })
  await endRun(world, clock, { feature: 'beta', stage: 'build', started: at('11:58'), stages: [entry('build', '11:58')] })
  expect((await bandNow($))[0]).toBe('beta  running   2m')
})

test('a run that had ended before the session started or the mod reloaded shows no totals', async ($, on) => {
  const world: World = { file: SHIPPING }
  const { clock } = setup(on, world)
  await start($)
  await endRun(world, clock, { feature: 'alpha', stage: 'done', started: at('11:00'), stages: FINISHED_STAGES })
  expect(await bandNow($)).toHaveLength(2)
  await start($)
  expect(await bandNow($)).toEqual([])
})

test('a done run\'s totals: tokens from its record, fix rounds and blockers, the split in the run card\'s colours', async ($, on) => {
  const world: World = { file: { ...SHIPPING, fixRounds: 1, blockers: 1 } }
  const { clock } = setup(on, world)
  await start($)
  world.disk = { [RECORD]: JSON.stringify({ feature: 'alpha', passes: [{ started: at('11:00'), stages: [] }], usage: { input: 98000000 }, agents: [] }) }
  await endRun(world, clock, { feature: 'alpha', stage: 'done', started: at('11:00'), fixRounds: 1, blockers: 1, stages: FINISHED_STAGES })
  const ui = await mountBand($)
  expect(await bandRows(ui)).toEqual(['alpha  done   55m · 98M tokens · fix 1/3 · 1 blocker', 'build 30m   review 10m   verify 10m   ship 5m'])
  expect(await bandHeight(ui)).toBe(3)
  const split = await ui.find({ key: 'split' })
  expect(((split?.children ?? []) as Node[]).map(part => [part.props?.width, part.props?.backgroundColor])).toEqual([
    ['54%', 'claude'],
    ['18%', 'suggestion'],
    ['18%', 'success'],
    ['9%', 'merged'],
  ])
  // The legend names each part in its colour, as the run card's does.
  const legendParts = ((await ui.find({ type: 'Text', text: /^build 30m/ }))?.children ?? []) as Node[]
  expect(legendParts.filter(part => typeof part === 'object').map(part => [textOf(part), part.props?.color])).toEqual([
    ['build', 'claude'],
    ['review', 'suggestion'],
    ['verify', 'success'],
    ['ship', 'merged'],
  ])
  const pane = await $.ui.mount({ ...PANE, surface: 'terminal' })
  expect(await legendOf(pane)).toBe('build 30m   review 10m   verify 10m   ship 5m')
  await pane.unmount()
  await ui.unmount()
})

test('a done run whose time is zero shows row one alone', async ($, on) => {
  const world: World = { file: SHIPPING }
  const { clock } = setup(on, world)
  await start($)
  await endRun(world, clock, { feature: 'alpha', stage: 'done', started: at('11:00'), stages: [] })
  const ui = await mountBand($)
  expect(await bandRows(ui)).toEqual(['alpha  done   0m · tokens not recorded'])
  expect(await bandHeight(ui)).toBe(1)
  await ui.unmount()
})

test('a run merged while its totals show is drawn as a done run with the badge merged', async ($, on) => {
  const world: World = { file: SHIPPING }
  const { clock } = setup(on, world)
  await start($)
  await endRun(world, clock, { feature: 'alpha', stage: 'merged', started: at('11:00'), stages: FINISHED_STAGES })
  const ui = await mountBand($)
  expect(await bandRows(ui)).toEqual(['alpha  merged   55m · tokens not recorded', 'build 30m   review 10m   verify 10m   ship 5m'])
  expect(((await bandTitle(ui))!.children as Node[]).find(part => part.props?.backgroundColor)?.props?.backgroundColor).toBe('merged')
  await ui.unmount()
})

test('a stopped run shows its badge in the warning tone and the stage bar with the interrupted step marked', async ($, on) => {
  const world: World = { file: SHIPPING }
  const { clock } = setup(on, world)
  await start($)
  await endRun(world, clock, { feature: 'alpha', stage: 'stopped', started: at('11:00'), stages: [FINISHED_STAGES[0], entry('review', '11:30')] })
  const ui = await mountBand($)
  expect(await bandRows(ui)).toEqual(['alpha  stopped   30m · tokens not recorded', 'shape ✔', 'build ✔ 30m', '■ review', 'verify', 'ship'])
  expect(((await bandTitle(ui))!.children as Node[]).find(part => part.props?.backgroundColor)?.props?.backgroundColor).toBe('warning')
  expect(await bandBars(ui)).toEqual([['100%', 'success'], ['100%', 'success'], ['100%', 'warning'], ['0%', 'warning'], ['0%', 'warning']])
  await ui.unmount()
})

test('while the totals show and nothing works, the band follows the pane within five seconds', async ($, on) => {
  const world: World = { file: SHIPPING, panes: [KITSUNE_PANE()] }
  const { clock } = setup(on, world)
  await start($)
  await endRun(world, clock, { feature: 'alpha', stage: 'done', started: at('11:00'), stages: FINISHED_STAGES })
  expect(await bandNow($)).toEqual([])
  world.panes = [KITSUNE_PANE({ isShown: false })]
  await clock.advance(5000)
  expect(await bandNow($)).toHaveLength(2)
  world.panes = [KITSUNE_PANE()]
  await clock.advance(5000)
  expect(await bandNow($)).toEqual([])
})

test('when the run state cannot be read the band draws nothing, and the prompt and the pane go on', async ($, on) => {
  let broken = false
  on('state.get', ($, e, next) => {
    // The engine refuses the read, so the mod's read of its runs fails.
    if (broken && (e as { key?: string }).key === 'runs') return { deny: 'state unreadable' } as never
    return next(e)
  })
  const { seen } = setup(on, { file: REVIEW_RUN })
  await start($)
  broken = true
  expect(await bandNow($)).toEqual([])
  expect(await prompt($, 'composer')).toEqual({ text: 'next' })
  expect(seen.submitted).toEqual(['next'])
  broken = false
  const pane = await $.ui.mount({ ...PANE, surface: 'terminal' })
  expect(await runTitle(pane)).toBe('alpha  running   20m')
  await pane.unmount()
})

// The call Max allowed: the engine starts it at `tool.run` with the held call's id. The kit cannot play a person's
// allow, so the test raises that event itself while the request is still open.
const START_U1 = { tool: 'Bash', command: 'npm test', agentId: 'a1', tool_use_id: 'u1' } as never

test('an approved call that starts to run no longer marks its agent as waiting, in the pane, the status line and the band', async ($, on) => {
  let release = (): void => {}
  const world: World = { file: REVIEW_RUN, agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'running' })], agentIds: ['k1'] }
  const { clock, seen } = setup(on, world)
  allowedAfter(on, clock, 10000)
  // The tool runs until the test releases it. The claim's Agent call runs at once.
  on('tool.run', (_, e, next) => (e.tool === 'Agent' ? next(e) : new Promise(resolve => (release = () => resolve({ result: 'ok', text: 'ok' })))))
  await start($)
  await claimRun($)
  const call = $.tool.call(START_U1)
  await clock.advance(2000)
  expect((await bandNow($))[0]).toBe('alpha  running   20m · Explore 0m · 1 waits for you')
  expect(seen.status.at(-1)).toBe('kitsune alpha · review · Explore 0m · 1 waits for you')
  const running = $.tool.run(START_U1)
  await clock.settle()
  expect((await bandNow($))[0]).toBe('alpha  running   20m · Explore 0m')
  expect(seen.status.at(-1)).toBe('kitsune alpha · review · Explore 0m')
  const pane = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await agentTexts(pane)).toEqual([expect.stringMatching(new RegExp(`^${GLYPH} Explore · 2s$`))])
  expect(await header(pane)).toBe('Working now · 1')
  await pane.unmount()
  release()
  await running
  // The open request ends as the hook beneath allows it, and its own run is released too.
  await clock.advance(8000)
  release()
  await call
})

test('the hook on the start of a call passes the call on unchanged and returns what the tool returned', async ($, on) => {
  const seen: unknown[] = []
  setup(on, { file: REVIEW_RUN })
  on('tool.run', (_, e) => {
    seen.push(e)
    return { result: 'pong', text: 'pong' }
  })
  await start($)
  const input = { tool: 'Bash', command: 'ls', tool_use_id: 'u1' } as never
  expect(await $.tool.run(input)).toMatchObject({ result: 'pong', text: 'pong' })
  expect(seen).toEqual([expect.objectContaining({ tool: 'Bash', command: 'ls', tool_use_id: 'u1' })])
})

test('when the hook\'s own bookkeeping fails, the tool still runs exactly once', async ($, on) => {
  let runs = 0
  let broken = false
  // The status refresh inside the hook reads the runs: refused, the bookkeeping fails.
  on('state.get', ($, e, next) => (broken && (e as { key?: string }).key === 'runs' ? ({ deny: 'state unreadable' } as never) : next(e)))
  const world: World = { file: REVIEW_RUN, agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'running' })] }
  const { clock } = setup(on, world)
  allowedAfter(on, clock, 10000)
  on('tool.run', () => {
    runs += 1
    return { result: 'ok', text: 'ok' }
  })
  await start($)
  // A call put to Max: its mark is the one the hook takes off, and the status refresh after it fails.
  const call = $.tool.call(START_U1)
  await clock.advance(2000)
  broken = true
  expect(await $.tool.run(START_U1)).toMatchObject({ result: 'ok' })
  expect(runs).toBe(1)
  broken = false
  await clock.advance(8000)
  await call
})

test('when the agent list never answers after a permission request, the approved call still runs exactly once and returns the tool\'s answer', async ($, on) => {
  let runs = 0
  const lost: Array<(list: never[]) => void> = []
  const world: World = { file: REVIEW_RUN, agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'running' })] }
  const { clock } = setup(on, world)
  allowedAfter(on, clock, 10000)
  on('tool.run', () => {
    runs += 1
    return { result: 'ok', text: 'ok' }
  })
  await start($)
  const call = $.tool.call(START_U1)
  await clock.advance(2000)
  // From here a read of the agent list is lost.
  world.agents = () => new Promise<never[]>(resolve => lost.push(resolve))
  expect(await $.tool.run(START_U1)).toMatchObject({ result: 'ok', text: 'ok' })
  expect(runs).toBe(1)
  world.agents = []
  for (const answer of lost) answer([])
  await clock.advance(8000)
  await call
})

test('a pane read asked before /kitsune that answers "not shown" after it leaves the band hidden', async ($, on) => {
  // The totals of an ended run show, so nothing else asks about the pane after the late answer.
  const world: World = { file: SHIPPING }
  const { clock } = setup(on, world)
  let opened = false
  let slow = false
  on('ui.panes', async () => {
    // The first read after `slow` is set answers late and says what was true before the command.
    if (slow) {
      slow = false
      await clock.sleep(3000)
      return { value: [] }
    }
    return { value: opened ? [KITSUNE_PANE()] : [] }
  })
  await start($)
  await endRun(world, clock, { feature: 'alpha', stage: 'done', started: at('11:00'), stages: FINISHED_STAGES })
  expect(await bandNow($)).toHaveLength(2)
  slow = true
  await clock.advance(5000)
  await $.command.run({ command: 'kitsune', args: '', origin: { kind: 'composer' }, presentation: { isFullscreen: false, columns: 80 } })
  opened = true
  expect(await bandNow($)).toEqual([])
  await clock.advance(3000)
  expect(await bandNow($)).toEqual([])
})

test('with the poll\'s run sync failing, the band still follows the pane within five seconds', async ($, on) => {
  let broken = false
  on('state.get', ($, e, next) => {
    if (broken && (e as { key?: string }).key === 'runs') return { deny: 'state unreadable' } as never
    return next(e)
  })
  const world: World = { file: REVIEW_RUN, panes: [KITSUNE_PANE({ isShown: false })] }
  const { clock } = setup(on, world)
  await start($)
  expect(await bandNow($)).toHaveLength(6)
  world.panes = [KITSUNE_PANE()]
  broken = true
  await clock.advance(5000)
  broken = false
  expect(await bandNow($)).toEqual([])
})

test('band, pane and status line agree on one state: tokens, fix rounds, blockers, steps, times and agent words', async ($, on) => {
  const world: World = {
    file: { ...LOOP, blockers: 1 },
    // The idle teammate works for nobody: neither the status line nor the band counts it.
    agents: [agentInfo({ id: 'a1', type: 'kitsune:builder', status: 'running', startTime: NOW - 4 * 60000 }), agentInfo({ id: 't1', type: 'teammate', status: 'idle' })],
    disk: { [RECORD]: JSON.stringify({ feature: 'alpha', passes: [{ started: at('10:00'), stages: [] }], usage: { input: 2500000 }, agents: [] }) },
    agentIds: ['k1'],
  }
  const { seen } = setup(on, world)
  await start($)
  await claimRun($)
  const band = await mountBand($)
  const pane = await $.ui.mount({ ...PANE, surface: 'terminal' })
  const [title, ...labels] = await bandRows(band)
  expect(title).toBe('alpha  running   2h00m · 2.5M tokens · fix 2/3 · 1 blocker · builder 4m')
  expect(await runTitle(pane)).toBe('alpha  running   2h00m · 2.5M tokens · fix 2/3 · 1 blocker')
  expect(seen.status.at(-1)).toBe('kitsune alpha · fix · builder 4m')
  // The pane's labels carry a spinner on the running step and the fix row under review: the rest is the same.
  expect(labels).toEqual(['shape ✔', 'build ✔ 40m', 'review 1h05m', 'verify', 'ship'])
  expect(await segments(pane)).toEqual(['shape ✔', 'build ✔ 40m', expect.stringMatching(new RegExp(`^${GLYPH} review 1h05m \\| fix 2/3$`)), 'verify', 'ship'])
  await band.unmount()
  await pane.unmount()
})

test('a prompt of Max within five seconds of a run\'s end clears the totals, before any poll has read the file', async ($, on) => {
  const world: World = { file: SHIPPING }
  setup(on, world)
  await start($)
  expect(await bandNow($)).toHaveLength(6)
  // The file flips to done and no poll runs: the session's own state still says the run is live.
  world.file = { feature: 'alpha', stage: 'done', started: at('11:00'), stages: FINISHED_STAGES }
  await prompt($, 'composer')
  // The clearing runs after the prompt's answer, so the clock settles before the band is read.
  await writerDone()
  expect(await bandNow($)).toEqual([])
})

test('a prompt of Max returns its answer at once while the agent list never answers', async ($, on) => {
  let lost = false
  let asked = 0
  const world: World = {
    file: SHIPPING,
    agents: () => {
      if (!lost) return []
      asked += 1
      return new Promise<AgentInfo[]>(() => undefined)
    },
  }
  const { clock } = setup(on, world)
  await start($)
  await endRun(world, clock, { feature: 'alpha', stage: 'done', started: at('11:00'), stages: FINISHED_STAGES })
  expect(await bandNow($)).toHaveLength(2)
  // From here on a read of the agent list is lost: the sync the prompt starts waits on it for good. The answer must
  // come without it, so a hook that waited would leave this await open until the test kit's own limit.
  lost = true
  expect(await prompt($, 'composer')).toEqual({ text: 'next' })
  // The clearing did start, and its read is still unanswered.
  await writerDone()
  expect(asked).toBeGreaterThan(0)
})

test('a prompt of Max adds nothing to the count of unreadable reads of a record, so polls alone decide it counts as none', async ($, on) => {
  const half = '{"feature":"alpha","pas'
  const world: World = { file: SHIPPING, disk: { [RECORD]: half } }
  const { clock } = setup(on, world)
  await start($)
  await spawn($, 'builder')
  // The run ends, so its totals show. This poll and the next two are the three that leave the record unreadable.
  await endRun(world, clock, { feature: 'alpha', stage: 'done', started: at('11:00'), stages: FINISHED_STAGES })
  expect(await bandNow($)).toHaveLength(2)
  for (let i = 0; i < 2; i++) await clock.advance(5000)
  // A prompt that counted would be the fourth read, and the next claim would write over the record.
  await prompt($, 'composer')
  await writerDone()
  world.file = { feature: 'alpha', stage: 'fix', started: at('11:00'), stages: [entry('fix', '12:00')] }
  await spawn($, 'builder')
  await writerDone()
  expect(world.disk![RECORD]).toBe(half)
})

// The test's `$` cannot raise `ui.close`, and a person's close is not one it can play. A command of another plugin
// opens a pane under the id and closes it through `$.ui.close`, so the event runs the chain with origin `plugin`. The
// mod does not read the origin. The mod's own module calls no `$.ui.close`, which the kit's host rule requires of a caller.
const CLOSER = {
  name: 'closer',
  register(on: On) {
    on('command.run', { command: 'closer' }, async ($, e) => {
      await $.ui.open({ id: e.args, title: 'closer' })
      await $.ui.close({ id: e.args })
      return { text: 'closed' }
    })
  },
}
const closer = (on: On) => on('ui.close', () => ({ value: undefined }))
const closePane = ($: Engine, id: string) => $.command.run({ command: 'closer', args: id, origin: { kind: 'composer' }, presentation: { isFullscreen: false, columns: 80 } })

test('the band is back at once when the Kitsune pane is closed, with no clock step', { plugins: [CLOSER] }, async ($, on) => {
  const world: World = { file: REVIEW_RUN, panes: [KITSUNE_PANE()] }
  setup(on, world)
  closer(on)
  await start($)
  expect(await bandNow($)).toEqual([])
  world.panes = []
  await closePane($, 'kitsune')
  expect(await bandNow($)).toHaveLength(6)
})

test('the close of another pane changes nothing', { plugins: [CLOSER] }, async ($, on) => {
  const world: World = { file: REVIEW_RUN, panes: [KITSUNE_PANE()] }
  setup(on, world)
  closer(on)
  await start($)
  await closePane($, 'other')
  expect(await bandNow($)).toEqual([])
})

// A slash command as the engine raises its prompt: the command's name without the slash, and Max's origin.
const typed = ($: Engine, name: string) => $.prompt.submit({ text: `/${name}`, command: { name, args: '' }, origin: { kind: 'composer' }, wait: false } as never)
const TOTALS = ['alpha  done   55m · tokens not recorded', 'build 30m   review 10m   verify 10m   ship 5m']

test('/kitsune typed while a run\'s totals show clears nothing: once the pane closes, the band shows the totals again', { plugins: [CLOSER] }, async ($, on) => {
  const world: World = { file: SHIPPING }
  const { clock } = setup(on, world)
  closer(on)
  await start($)
  await endRun(world, clock, { feature: 'alpha', stage: 'done', started: at('11:00'), stages: FINISHED_STAGES })
  expect(await bandNow($)).toEqual(TOTALS)
  // The engine runs the typed command and raises its prompt.
  await $.command.run({ command: 'kitsune', args: '', origin: { kind: 'composer' }, presentation: { isFullscreen: false, columns: 80 } })
  await typed($, 'kitsune')
  // A clearing would have run by now.
  await writerDone()
  expect(await bandNow($)).toEqual([])
  await closePane($, 'kitsune')
  expect(await bandNow($)).toEqual(TOTALS)
})

test('/kitsune:queue typed while a run\'s totals show leaves them', async ($, on) => {
  const world: World = { file: SHIPPING }
  const { clock } = setup(on, world)
  await start($)
  await endRun(world, clock, { feature: 'alpha', stage: 'done', started: at('11:00'), stages: FINISHED_STAGES })
  await typed($, 'kitsune:queue')
  await writerDone()
  expect(await bandNow($)).toEqual(TOTALS)
})

test('a pane read asked before the close that answers "shown" after it leaves the band drawn', { plugins: [CLOSER] }, async ($, on) => {
  const world: World = { file: SHIPPING }
  const { clock } = setup(on, world)
  let slow = false
  closer(on)
  on('ui.panes', async () => {
    // The first read after `slow` is set answers late and says what was true before the close.
    if (slow) {
      slow = false
      await clock.sleep(3000)
      return { value: [KITSUNE_PANE()] }
    }
    return { value: [] }
  })
  await start($)
  await endRun(world, clock, { feature: 'alpha', stage: 'done', started: at('11:00'), stages: FINISHED_STAGES })
  expect(await bandNow($)).toHaveLength(2)
  slow = true
  await clock.advance(5000)
  await closePane($, 'kitsune')
  await clock.advance(3000)
  expect(await bandNow($)).toHaveLength(2)
})

test('a tool that fails when it runs is run once, and the engine\'s failure reaches the caller as it is', async ($, on) => {
  let runs = 0
  setup(on, { file: REVIEW_RUN })
  on('tool.run', () => {
    runs += 1
    throw new Error('the tool failed')
  })
  await start($)
  // The hook that threw is skipped, so nothing answers beneath the mod: the engine's own error is what the caller gets.
  await expect($.tool.run({ tool: 'Bash', command: 'ls', tool_use_id: 'u1' } as never)).rejects.toThrow('no implementation for tool.run')
  expect(runs).toBe(1)
})

test('a second call of one agent to the same tool and target is marked as waiting on its own, while the first still runs', async ($, on) => {
  const releases: Array<() => void> = []
  const world: World = { file: REVIEW_RUN, agents: [agentInfo({ id: 'a1', type: 'Explore', status: 'running' })], agentIds: ['k1'] }
  const { clock } = setup(on, world)
  allowedAfter(on, clock, 20000)
  // Each tool runs until the test releases it. The claim's Agent call runs at once.
  on('tool.run', (_, e, next) => (e.tool === 'Agent' ? next(e) : new Promise(resolve => releases.push(() => resolve({ result: 'ok', text: 'ok' })))))
  await start($)
  await claimRun($)
  const START_U2 = { tool: 'Bash', command: 'npm test', agentId: 'a1', tool_use_id: 'u2' } as never
  const first = $.tool.call(START_U1)
  await clock.advance(2000)
  expect((await bandNow($))[0]).toBe('alpha  running   20m · Explore 0m · 1 waits for you')
  // The first call is allowed and starts, and goes on running.
  const firstRuns = $.tool.run(START_U1)
  await clock.settle()
  expect((await bandNow($))[0]).toBe('alpha  running   20m · Explore 0m')
  // The same agent puts a second call, same tool and same target, to Max.
  const second = $.tool.call(START_U2)
  await clock.advance(2000)
  expect((await bandNow($))[0]).toBe('alpha  running   20m · Explore 0m · 1 waits for you')
  // The second is allowed and starts: its mark goes, though the first call still runs.
  const secondRuns = $.tool.run(START_U2)
  await clock.settle()
  expect((await bandNow($))[0]).toBe('alpha  running   20m · Explore 0m')
  for (const release of releases) release()
  await firstRuns
  await secondRuns
  await clock.advance(20000)
  for (const release of releases) release()
  await first
  await second
})

test('a run that goes live and ends while the prompt\'s clearing waits on a read keeps the band: it shows that run, then its totals', async ($, on) => {
  const world: World = { file: SHIPPING }
  const { clock } = setup(on, world)
  // The clearing waits on its sync's read of the agent list: the first one after the prompt, since no poll or heartbeat
  // runs before the test moves the clock. That read answers only when the test lets it go. Its runs read comes after it,
  // so when it is let go it finds no live run while the band shows a run the prompt never saw.
  let armed = false
  let holding = false
  let letGo = (): void => {}
  const held = new Promise<AgentInfo[]>(resolve => (letGo = () => resolve([])))
  world.agents = () => {
    if (!armed) return []
    armed = false
    holding = true
    return held
  }
  await start($)
  await endRun(world, clock, { feature: 'alpha', stage: 'done', started: at('11:00'), stages: FINISHED_STAGES })
  expect(await bandNow($)).toHaveLength(2)
  await writerDone()
  armed = true
  await prompt($, 'composer')
  await writerDone()
  expect(holding).toBe(true)
  expect((await bandNow($))[0]).toMatch(/^alpha  done /)
  // A new run goes live and a poll sees it while the clearing still waits.
  world.file = { feature: 'gamma', stage: 'build', started: at('11:58'), stages: [entry('build', '11:58')] }
  await clock.advance(5000)
  expect((await bandNow($))[0]).toMatch(/^gamma  running /)
  // It ends before the clearing goes on: its totals show.
  await endRun(world, clock, { feature: 'gamma', stage: 'done', started: at('11:58'), stages: [entry('build', '11:58', '12:00')] })
  expect((await bandNow($))[0]).toMatch(/^gamma  done /)
  // The clearing goes on and finds no live run. It set out to clear alpha's totals, so gamma's stay.
  letGo()
  await writerDone()
  expect((await bandNow($))[0]).toMatch(/^gamma  done /)
})

test('a session that never saw a run asks the engine for the pane list in no poll', async ($, on) => {
  let asked = 0
  const { clock } = setup(on, {})
  on('ui.panes', () => {
    asked += 1
    return { value: [] }
  })
  await start($)
  for (let i = 0; i < 3; i++) await clock.advance(5000)
  expect(asked).toBe(0)
})

test('a pane list that never answers while a run\'s totals show leaves the poll free: a new run still reaches the band', async ($, on) => {
  const world: World = { file: SHIPPING }
  const { clock } = setup(on, world)
  let lost = false
  // From `lost` on, a read of the pane list never answers.
  on('ui.panes', () => (lost ? new Promise<never>(() => undefined) : { value: [] }))
  await start($)
  await endRun(world, clock, { feature: 'alpha', stage: 'done', started: at('11:00'), stages: FINISHED_STAGES })
  expect((await bandNow($))[0]).toMatch(/^alpha  done /)
  lost = true
  // This poll's pane read is lost. The next poll still reads the file and takes the new run.
  await clock.advance(5000)
  world.file = { feature: 'gamma', stage: 'build', started: at('11:58'), stages: [entry('build', '11:58')] }
  await clock.advance(5000)
  expect((await bandNow($))[0]).toMatch(/^gamma  running /)
})

test('a pane list that never answers during a live run leaves the poll and the band free: a new agent still reaches row one', async ($, on) => {
  const world: World = { file: REVIEW_RUN, agentIds: ['k1'] }
  const { clock } = setup(on, world)
  let lost = false
  // From `lost` on, a read of the pane list never answers.
  on('ui.panes', () => (lost ? new Promise<never>(() => undefined) : { value: [] }))
  await start($)
  await claimRun($)
  expect((await bandNow($))[0]).toBe('alpha  running   20m')
  lost = true
  await clock.advance(5000)
  world.agents = [agentInfo({ id: 'r1', type: 'kitsune:reviewer', status: 'running', startTime: NOW - 3 * 60000 })]
  // The heartbeat is free too: its next read of the agent list puts the agent in row one within a second, before the next poll.
  await clock.advance(1000)
  expect((await bandNow($))[0]).toBe('alpha  running   20m · reviewer 3m')
  await clock.advance(4000)
  expect((await bandNow($))[0]).toBe('alpha  running   20m · reviewer 3m')
  // The poll's `syncAgents` runs after `sync` returns: an agent that left the list as ended still reaches Finished.
  world.agents = [agentInfo({ id: 'r1', type: 'kitsune:reviewer', status: 'completed', taskStatus: 'completed', startTime: NOW - 3 * 60000 })]
  await clock.advance(5000)
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal' })
  expect(await rows(ui, 'finished')).toEqual(['Finished · 1', '✔ reviewer · 3m'])
  await ui.unmount()
})

// The pane list answers with `panes` when the test says: each read waits in the round it was asked in.
const heldPanes = (on: On, panes: UiPane[]) => {
  const rounds: Array<Array<() => void>> = [[]]
  on('ui.panes', () => new Promise<{ value: UiPane[] }>(resolve => void rounds.at(-1)!.push(() => resolve({ value: panes }))))
  return {
    next: (): void => void rounds.push([]),
    release: (round: number): void => rounds[round]!.forEach(answer => answer()),
  }
}
const VERIFY_RUN = { ...REVIEW_RUN, stage: 'verify', stages: [entry('build', '11:40', '11:50'), entry('review', '11:50', '11:55'), entry('verify', '11:55')] }

test('a pane list that never answers during a live run still lets the status line follow the stage, with few reads of the list in a minute', async ($, on) => {
  const world: World = { file: REVIEW_RUN, agentIds: ['k1'] }
  const { clock, seen } = setup(on, world)
  let lost = false
  let asked = 0
  // From `lost` on, a read of the pane list never answers.
  on('ui.panes', () => {
    if (!lost) return { value: [] }
    asked += 1
    return new Promise<never>(() => undefined)
  })
  await start($)
  await claimRun($)
  lost = true
  world.file = VERIFY_RUN
  // The poll at five seconds reads the new stage. The status line follows at once, with the pane state last known.
  for (let i = 0; i < 5; i++) await clock.advance(1000)
  expect(seen.status.at(-1)).toBe('kitsune alpha · verify · /kitsune opens the pane')
  for (let i = 0; i < 55; i++) await clock.advance(1000)
  // Over 60 ticks: the status line's read once per BEAT_READ_TICKS ticks (6) and the band's own poll read every 5 seconds (12).
  expect(asked).toBeLessThanOrEqual(18)
})

test('a pane answer for an older refresh that arrives after a newer one set the status text changes nothing', async ($, on) => {
  const world: World = { file: REVIEW_RUN }
  const { clock, seen } = setup(on, world)
  const pane = heldPanes(on, [KITSUNE_PANE()])
  await start($)
  pane.next()
  world.file = VERIFY_RUN
  await clock.advance(5000)
  expect(seen.status.at(-1)).toBe('kitsune alpha · verify')
  const before = [...seen.status]
  // The start's read says review, the stage when it was asked.
  pane.release(0)
  await writerDone()
  expect(seen.status).toEqual(before)
})

test('a pane answer for an older refresh sets the status text when the one newer refresh asked its own pane read and has set none', async ($, on) => {
  const world: World = {}
  const { clock, seen } = setup(on, world)
  const pane = heldPanes(on, [KITSUNE_PANE({ isShown: false })])
  await start($)
  world.agents = [EXPLORE]
  // This refresh asks the pane list and sets no text yet.
  await $.turn.start(AGENT_START)
  // From here a read of the agent list never answers, so for ten ticks no refresh gets as far as the status text.
  let lost = true
  world.agents = () => (lost ? new Promise<AgentInfo[]>(() => undefined) : [EXPLORE])
  for (let i = 0; i < 10; i++) await clock.advance(1000)
  // The eleventh tick gives the lost read up, and its own read answers. The pane read of eleven ticks ago is too old to
  // wait on, so this refresh asks its own, which stays out: it is newer and has set no text.
  lost = false
  pane.next()
  await clock.advance(1000)
  expect(seen.status).toEqual([undefined])
  // The older answer comes. No newer refresh set text, so it sets its own.
  pane.release(0)
  await writerDone()
  expect(seen.status).toEqual([undefined, 'kitsune · Explore 0m · /kitsune opens the pane'])
})

test('a "not placed" pane answer asked before /kitsune and released after it leaves the status line without the hint', async ($, on) => {
  const world: World = {}
  const { seen } = setup(on, world)
  const pane = heldPanes(on, [])
  await start($)
  world.agents = [EXPLORE]
  // This refresh asks the pane list and sets no text yet.
  await $.turn.start(AGENT_START)
  await $.command.run({ command: 'kitsune', args: '', origin: { kind: 'composer' }, presentation: { isFullscreen: false, columns: 80 } })
  pane.release(0)
  await writerDone()
  expect(seen.status.at(-1)).toBe('kitsune · Explore 0m')
})

test('a status read answered after a newer pane note took the pane state still sets the text, from the state known', { plugins: [CLOSER] }, async ($, on) => {
  const world: World = {}
  const { seen } = setup(on, world)
  const pane = heldPanes(on, [KITSUNE_PANE()])
  closer(on)
  await start($)
  world.agents = [EXPLORE]
  // This refresh asks the pane list and sets no text yet. The close then takes a newer pane number than the read has.
  await $.turn.start(AGENT_START)
  await closePane($, 'kitsune')
  expect(seen.status).toEqual([undefined])
  pane.release(0)
  await writerDone()
  expect(seen.status.at(-1)).toBe('kitsune · Explore 0m · /kitsune opens the pane')
})

test('a status read asked before a session start sets no text after it', async ($, on) => {
  const world: World = {}
  const { seen } = setup(on, world)
  const pane = heldPanes(on, [KITSUNE_PANE({ isShown: false })])
  await start($)
  world.agents = [EXPLORE]
  // This refresh asks the pane list and sets no text yet.
  await $.turn.start(AGENT_START)
  // The new session starts on a half-written state file, so its `sync` returns before its refresh. Its agent refresh then
  // asks its own pane read, which stays out while the old session's read answers.
  pane.next()
  world.file = REVIEW_RUN
  world.garbled = true
  await start($)
  pane.release(0)
  await writerDone()
  expect(seen.status.filter(text => text !== undefined)).toEqual([])
})

test('a status read still out at a session start does not keep the new session from asking its own', async ($, on) => {
  const world: World = {}
  const { seen, clock } = setup(on, world)
  const pane = heldPanes(on, [])
  await start($)
  world.agents = [EXPLORE]
  // This refresh's read stays out through the restart.
  await $.turn.start(AGENT_START)
  pane.next()
  await start($)
  pane.release(1)
  await writerDone()
  // The next tick's refresh reads the pane list again and says the pane is not placed.
  pane.next()
  await clock.advance(1000)
  pane.release(2)
  await writerDone()
  expect(seen.status.at(-1)).toBe('kitsune · Explore 0m · /kitsune opens the pane')
})

test('on a session drawn on the desktop alone, no poll asks the engine for the pane list while a run\'s totals show', async ($, on) => {
  let asked = 0
  const world: World = { file: SHIPPING, surfaces: ['desktop'] }
  const { clock } = setup(on, world)
  on('ui.panes', () => {
    asked += 1
    return { value: [] }
  })
  await startOn($, 'desktop')
  await endRun(world, clock, { feature: 'alpha', stage: 'done', started: at('11:00'), stages: FINISHED_STAGES })
  asked = 0
  for (let i = 0; i < 3; i++) await clock.advance(5000)
  expect(asked).toBe(0)
})

test('on a terminal with a phone attached, the band still follows the pane within five seconds while a run\'s totals show', async ($, on) => {
  const world: World = { file: SHIPPING, panes: [KITSUNE_PANE()], surfaces: ['terminal', 'mobile'] }
  const { clock } = setup(on, world)
  await start($)
  await endRun(world, clock, { feature: 'alpha', stage: 'done', started: at('11:00'), stages: FINISHED_STAGES })
  expect(await bandNow($)).toEqual([])
  world.panes = [KITSUNE_PANE({ isShown: false })]
  await clock.advance(5000)
  expect(await bandNow($)).toHaveLength(2)
})

test('a live run of another session names none of this session\'s agents in row one, while the status line still does', async ($, on) => {
  const { seen } = setup(on, { file: REVIEW_RUN, agents: [agentInfo({ id: 'r1', type: 'kitsune:reviewer', status: 'running', startTime: NOW - 3 * 60000 })] })
  await start($)
  expect((await bandNow($))[0]).toBe('alpha  running   20m')
  expect(seen.status.at(-1)).toBe('kitsune alpha · review · reviewer 3m')
})

test('a pane read asked before a session start that answers "shown" after it changes nothing: the band draws', async ($, on) => {
  setup(on, { file: REVIEW_RUN })
  const before: Array<(panes: UiPane[]) => void> = []
  let restarted = false
  // Each read of the pane list waits. Those asked before the second start answer when the test says, later ones never.
  on('ui.panes', () => new Promise<{ value: UiPane[] }>(resolve => void (restarted || before.push(panes => resolve({ value: panes })))))
  await start($)
  // The first start asked about the pane, and the read is held.
  expect(before).not.toHaveLength(0)
  restarted = true
  await start($)
  for (const answer of before) answer([KITSUNE_PANE()])
  await writerDone()
  expect(await bandNow($)).toHaveLength(6)
})

