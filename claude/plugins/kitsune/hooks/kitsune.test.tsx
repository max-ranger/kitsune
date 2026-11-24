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

const STATE = JSON.stringify({
  feature: 'client-update-nudges',
  stage: 'review',
  started: '2026-10-29T20:00:00.000Z',
  fixRounds: 1,
  blockers: 0,
})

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
    written.push({ path: e.path, text: e.text })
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

// --- the panel (R18) and the watcher (R15, R16)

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
  // `gh pr view` stays out until the test calls gate.releaseGh.
  holdGh?: boolean
  // `ui.open` answers { isPlaced: false } with this reason, as the engine does for an unasked pane on a narrow terminal.
  unplaced?: string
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
  spawnStatus?: string
  // Set, an agent's own tool call runs this before it answers, so the test can hold it.
  hold?: (input: Record<string, unknown>) => Promise<void>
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
  stateWrites = 0
  on('state.set', ($, e, next) => {
    stateWrites += 1
    // A shaped value is written as its shape and the value.
    if ((e as { key?: string }).key === 'runs') lastRuns = (e as { value: { value: unknown[] } }).value.value
    return next(e)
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
  on('command.register', (_, e) => ({ value: { command: e.name } }))
  on('fs.exists', (_, e) => ({
    value: e.path.endsWith('pipeline.json')
      ? !!world.file && (!world.filePath || e.path === world.filePath)
      : (e.path === WORKTREE && !world.vanished) || e.path === '/repo' || e.path === BM_CONFIG || (e.path === BRAIN_FILE && world.brain !== undefined),
  }))
  on('fs.read', (_, e) => {
    if (e.path === BM_CONFIG) return { value: JSON.stringify({ projects: { main: { path: `${HOME}/basic-memory` }, brain: { path: '/home/max/notes/brain/' } } }) }
    if (e.path === BRAIN_FILE) return { value: world.brain ?? '' }
    if (e.path.endsWith('/.claude-plugin/icon-64.png')) {
      if (world.noIcon || e.as !== 'bytes') throw new Error(`ENOENT: ${e.path}`)
      return { value: { base64: ICON } }
    }
    return e.path.endsWith('builder.md')
      ? { value: '---\nname: builder\nmodel: opus\n---\nbody' }
      : { value: world.garbled ? '{"feature":"al' : JSON.stringify(world.file ?? {}) }
  })
  on('fs.write', (_, e) => {
    seen.writes.push(e.path)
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
  on('turn.start', (_, e) => ({ turnId: e.turnId }))
  on('turn.complete', () => ({ text: '' }))
  // The engine launches every subagent in the background: the Agent call answers at once.
  on('tool.call', async (_, e) => {
    if (world.deny && e.tool !== 'Agent') return { deny: world.deny }
    if (world.hold && e.agentId !== undefined) await world.hold(e as Record<string, unknown>)
    if (e.tool !== 'Agent' || e.agentId !== undefined) return { result: 'ok', text: 'ok' }
    const agentId = world.agentIds?.shift() ?? 'a1'
    if (!world.foreground) return { result: { status: world.spawnStatus ?? 'async_launched', agentId }, text: 'Async agent launched successfully' }
    await world.foreground(e.tool_use_id)
    return { result: { status: 'completed', agentId }, text: 'done' }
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
    if (e.argv[0] === 'gh' && e.argv[1] === 'repo') return run('{"owner":{"login":"max-ranger"},"name":"app"}')
    if (line === 'gh api repos/max-ranger/app/pulls/7/comments?per_page=100&sort=created&direction=desc') return run(JSON.stringify(world.inline ?? []))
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
      return run(world.removed ?? '', world.failing?.includes('cleanup-containers') ? 1 : 0)
    }
    if (line === 'git branch --show-current') return run(`${world.head ?? 'feat/alpha'}\n`)
    seen.commands.push(line)
    if (world.vanished && !pruned && line === 'git branch -D feat/alpha') return run('', 1)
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
  expect(seen.commands).toEqual(['git worktree prune', 'git fetch --prune', 'git fetch origin refs/pull/7/head', 'git merge-base --is-ancestor tip7 head7', 'git switch develop', 'git merge --ff-only origin/develop', 'git branch -D feat/alpha', 'cleanup-containers repo feat/alpha'])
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
  expect(seen.commands).toEqual(['git worktree prune', 'git fetch --prune', 'git fetch origin refs/pull/7/head', 'git merge-base --is-ancestor tip7 head7', 'git switch develop', 'git merge --ff-only origin/develop', `git branch -D ${STEP}`, `cleanup-containers repo ${STEP}`])
  expect(seen.commands).not.toContain('git branch -D feat/alpha')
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
  expect(seen.commands).toContain('git branch -D feat/alpha')
  expect(seen.toasts.at(-1)).toContain('feat/alpha is deleted')
  expect(seen.submitted).toEqual([RETRO])
})

test('a merge deletes the branch on origin too, once origin\'s tip is in the PR', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: MERGED, remote: true })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).toEqual(['git worktree prune', 'git fetch --prune', 'git fetch origin refs/pull/7/head', 'git merge-base --is-ancestor tip7 head7', 'git switch develop', 'git merge --ff-only origin/develop', 'git branch -D feat/alpha', 'git merge-base --is-ancestor rtip7 head7', 'git push origin --delete feat/alpha', 'cleanup-containers repo feat/alpha'])
  expect(seen.toasts.at(-1)).toContain('origin/feat/alpha is deleted too')
  expect(seen.submitted).toEqual([RETRO])
})

test('origin\'s branch with commits the merged PR lacks stays, and the cleanup still finishes', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: MERGED, remote: true, exitCodes: { 'git merge-base --is-ancestor rtip7': 1 } })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).not.toContain('git push origin --delete feat/alpha')
  expect(seen.commands).toContain('git branch -D feat/alpha')
  expect(seen.toasts.at(-1)).toContain('origin/feat/alpha has commits the merged PR does not')
  expect(seen.submitted).toEqual([RETRO])
})

test('origin\'s branch stays when the PR head is unknown, and the toast says it could not be checked', async ($, on) => {
  const { headRefOid: _, ...noHead } = MERGED
  const { clock, seen, own } = setup(on, { file: DONE, pr: noHead, remote: true, noBranch: true, head: 'develop' })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands.some(line => line.startsWith('git merge-base'))).toBe(false)
  expect(seen.commands).not.toContain('git push origin --delete feat/alpha')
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
  expect(seen.commands).toContain('git branch -D feat/alpha')
  expect(seen.toasts.at(-1)).toContain('could not be removed')
  expect(seen.submitted).toEqual([RETRO])
})

test('a base that cannot fast-forward says so in the toast and the cleanup finishes', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: MERGED, failing: ['git merge --ff-only'] })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).toContain('git branch -D feat/alpha')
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
  expect(seen.commands).toEqual(['git worktree prune', 'git fetch --prune', 'git fetch origin refs/pull/7/head', 'git merge-base --is-ancestor tip7 head7', 'git switch --detach origin/develop', 'git branch -D feat/alpha', 'cleanup-containers repo feat/alpha'])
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
  expect(seen.commands).not.toContain('git branch -D feat/alpha')
  expect(seen.submitted).toEqual([])
  world.failing = []
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).toContain('git branch -D feat/alpha')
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
  expect(seen.commands.filter(line => line === 'git branch -D feat/alpha')).toHaveLength(1)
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
    'git branch -D feat/alpha',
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
    'git branch -D feat/alpha',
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
  expect(seen.commands).toContain(`git branch -D ${STEP}`)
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
  expect(seen.commands).toContain('git branch -D feat/alpha')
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
  const world: World = { file: DONE, pr: MERGED, failing: ['git branch -D'] }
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
  expect(seen.commands).not.toContain('git branch -D feat/alpha')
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
  expect(seen.commands).toContain('git branch -D feat/alpha')
  expect(seen.commands.some(line => line.startsWith('git worktree remove'))).toBe(false)
})

test('a merged PR without a head commit keeps the branch and starts no retro', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: { state: 'MERGED', baseRefName: 'develop' } })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).not.toContain('git branch -D feat/alpha')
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

test('a pane the engine leaves undrawn says once per run that /kitsune opens it', async ($, on) => {
  const reason = 'unasked panes need 144 columns, the terminal has 100'
  const { clock, seen } = setup(on, { file: { feature: 'alpha', stage: 'build', started: '2026-10-30T11:59:00.000Z' }, unplaced: reason })
  await start($)
  await clock.advance(20000)
  expect(seen.opened).toEqual(['kitsune'])
  expect(seen.toasts.filter(text => text.includes('/kitsune opens it'))).toHaveLength(1)
  expect(seen.toasts[0]).toContain(reason)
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

// --- the panel polish (R19 to R21)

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
  expect(await runTitle(finished)).toBe('r6  done   PR 7')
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

// The review loop of R18: two fix rounds, each a fix entry, and a fix running after verify.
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
    expect(await tiles(ui)).toEqual(['Agent time | 55m', 'Fix rounds | 0 of 3'])
    expect(await rows(ui, 'run')).toEqual(['alpha  done   PR 7', 'Agent time', '55m', 'Fix rounds', '0 of 3', 'Where the time went', 'build 30m   review 10m   verify 10m   ship 5m'])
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
    expect(await tiles(stopped)).toEqual(['Agent time | 30m', 'Fix rounds | 0 of 3'])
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
  on('fs.exists', (_, e) => ({ value: e.path === BM_CONFIG || e.path.endsWith('/brain/.kitsune/state.json') }))
  on('fs.read', (_, e) => {
    read.push(e.path)
    return { value: e.path === BM_CONFIG ? JSON.stringify({ projects: { main: { path: `${HOME}/basic-memory` } } }) : JSON.stringify(BRAIN) }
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
  await new Promise(resolve => setTimeout(resolve, 20))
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
  await $.turn.complete({ ...TURN_END, usage: { input_tokens: 600000, output_tokens: 10000 } } as never)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await runTitle(ui)).toBe('alpha  running   1h00m · 610k tokens · fix 2/3 · 1 blocker · PR 12')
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
      expect(await runTitle(ui)).toBe(`alpha  ${stage}   3 blockers · PR 7`)
      expect(await badge(ui)).toMatchObject({ props: { backgroundColor: tone }, children: [` ${stage} `] })
      expect(await tiles(ui)).toEqual(['Agent time | 30m', 'Fix rounds | 2 of 3'])
      await ui.unmount()
    }
  })
}

test('a merged run shows the same time a day later, since an entry without an end adds nothing once the run ended', async ($, on) => {
  const { clock } = setup(on, { file: { ...DONE, stage: 'merged', stages: [entry('build', '11:00', '11:30'), entry('review', '11:30')] } })
  await start($)
  const read = async (): Promise<string[]> => {
    const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
    const shown = await tiles(ui)
    await ui.unmount()
    return shown
  }
  expect(await read()).toEqual(['Agent time | 30m', 'Fix rounds | 0 of 3'])
  // A day, an hour at a time: the clock runs at most 10,000 timers in one advance.
  for (let hour = 0; hour < 24; hour++) await clock.advance(60 * 60 * 1000)
  expect(await read()).toEqual(['Agent time | 30m', 'Fix rounds | 0 of 3'])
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
    expect(await tiles(ui)).toEqual(['Agent time | 30m', 'Fix rounds | 0 of 3'])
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
  expect((await tiles(ui))[0]).toBe('Agent time | 35m')
  expect((await rows(ui, 'run'))?.at(-1)).toBe('build 30m   ship 5m')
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

test('a finished run\'s tiles show agent time, tokens, fix rounds and its agents, wrap when they do not fit, and its split leaves out a step without time', async ($, on) => {
  const world: World = { file: BUILD_RUN }
  const { clock } = setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'build it', prompt: 'p', subagent_type: 'kitsune:builder' })
  await $.turn.complete({ ...TURN_END, usage: { input_tokens: 12000, output_tokens: 3000 } } as never)
  world.file = { ...BUILD_RUN, stage: 'done', stages: [entry('build', '11:40', '11:50')] }
  await clock.advance(5000)
  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await tiles(ui)).toEqual(['Agent time | 10m', 'Tokens | 15k', 'Fix rounds | 0 of 3', 'Agents | 1'])
    expect((await ui.find({ key: 'tiles' }))?.props).toMatchObject({ flexDirection: 'row', flexWrap: 'wrap' })
    expect(((await ui.find({ key: 'split' }))?.children as Node[]).map(part => [part.props?.key, part.props?.width])).toEqual([['build', '100%']])
    expect((await rows(ui, 'run'))?.at(-1)).toBe('build 10m')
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
  world.agents = [builder]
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
