import type { On } from 'claude-code'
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
  on('session.start', (_, e) => ({ cwd: e.cwd }))

  await $.session.start({ cwd: '/repo', surface: 'terminal', isInteractive: true })

  for (const surface of ['terminal', 'desktop'] as const) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect((await ui.find({ type: 'Text', text: /No pipeline/ }))?.text).toContain('No pipeline has run')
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
    const row = await ui.find({ type: 'Text', text: /client-update-nudges/ })
    expect(row?.text).toContain('client-update-nudges · review')
    expect(row?.text).toContain('fix 1/3')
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

// Everything beneath the mod: git and gh answer from `world`, the rest is recorded.
function setup(on: On, world: World) {
  const seen = {
    submitted: [] as string[],
    toasts: [] as string[],
    commands: [] as string[],
    opened: [] as string[],
    status: [] as Array<string | undefined>,
    views: [] as string[],
  }
  const gate = { releaseGh: (): void => {} }
  const clock = mock.clock(on, { now: NOW })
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
  on('fs.write', () => ({ value: undefined }))
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('turn.start', (_, e) => ({ turnId: e.turnId }))
  on('turn.complete', () => ({ text: '' }))
  // The engine launches every subagent in the background: the Agent call answers at once.
  on('tool.call', (_, e) =>
    e.tool === 'Agent' && e.agentId === undefined
      ? { result: { status: 'async_launched', agentId: world.agentIds?.shift() ?? 'a1' }, text: 'Async agent launched successfully' }
      : { result: 'ok', text: 'ok' },
  )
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
  expect((await ui.find({ type: 'Text', text: /alpha/ }))?.text).toContain('✔ alpha · merged')
  await ui.unmount()

  // The file still says done. The retro's turn ends, so the session is idle and a poll that
  // still watched would see MERGED and clean up again.
  const cleanup = seen.commands.length
  await $.turn.complete({ answer: '', durationMs: 1, isAborted: false, turnId: 't', reason: 'answer' })
  await clock.advance(2 * TWO_MINUTES)
  expect(seen.commands.length).toBe(cleanup)
  expect(seen.submitted).toEqual([RETRO])
  const after = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await after.find({ type: 'Text', text: /alpha/ }))?.text).toContain('alpha · merged')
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
  expect(await before.find({ type: 'Text', text: /alpha/ })).toBeUndefined()
  await before.unmount()

  world.cwd = '/repo/.claude/worktrees/w1'
  world.toplevel = '/repo/.claude/worktrees/w1'
  world.absoluteGitDir = '/repo/.git/worktrees/w1'
  await clock.advance(10000)
  const after = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await after.find({ type: 'Text', text: /alpha/ }))?.text).toContain('alpha · done')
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
  expect((await ui.find({ type: 'Text', text: /alpha/ }))?.text).toContain('✔ alpha · merged')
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

test('the first row is the icon on every surface, with a word beside it that says whether a run is on', async ($, on) => {
  const world: World = { file: DONE }
  const { clock } = setup(on, world)
  await start($)

  const terminal = await $.ui.mount({ ...PANE, surface: 'terminal' })
  const image = await terminal.find({ type: 'Image' })
  expect(image?.props).toMatchObject({ source: { png: ICON }, rows: 2, alt: 'Kitsune' })
  const idle = await terminal.find({ type: 'Text', text: 'idle' })
  expect(idle?.text).toBe('idle')
  expect(idle?.props.dimColor).toBe(true)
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
    const running = await ui.find({ type: 'Text', text: 'running' })
    expect(running?.text).toBe('running')
    expect(running?.props.dimColor).toBeFalsy()
    expect(await ui.find({ type: 'Text', text: 'idle' })).toBeUndefined()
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
    expect((await ui.find({ type: 'Text', text: 'idle' }))?.props.dimColor).toBe(true)
    await ui.unmount()
  }
})

test('the running step and the box carry a spinner that moves once a second, and nothing redraws while no run is on', async ($, on) => {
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
  const glyphs = async (): Promise<[string, string]> => {
    const ui = await $.ui.mount({ ...PANE, surface: 'terminal' })
    const row = (await ui.find({ type: 'Button', key: 'alpha/review' }))?.text ?? ''
    const box = (await ui.find({ type: 'Text', text: /orchestrator/ }))?.text ?? ''
    await ui.unmount()
    expect(row).toMatch(new RegExp(`^${GLYPH} review \\dm · fix 1/3$`))
    expect(box).toMatch(new RegExp(`^${GLYPH} fix · orchestrator$`))
    expect(box[0]).toBe(row[0])
    return [row[0]!, box[0]!]
  }
  const first = await glyphs()
  redraws = 0
  await clock.advance(1000)
  expect(redraws).toBe(1)
  const second = await glyphs()
  expect(second[0]).not.toBe(first[0])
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

test('agents land under the step of the entry running at their call, every row starts folded, and a click stays toggled', async ($, on) => {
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
    expect(await steps(ui)).toEqual([
      '✔ shape',
      '✔ build 12m',
      expect.stringMatching(new RegExp(`^${GLYPH} review 12m · reviewer, builder, reviewer$`)),
      '· verify',
      '· ship',
    ])
    expect(await ui.findAll({ type: 'Text', text: / · (running|done|failed)$/ })).toEqual([])
    for (const button of await ui.findAll({ type: 'Button' })) {
      expect(button.props.hotkey).toBeUndefined()
      expect(button.props.autoFocus).toBeUndefined()
    }
    await ui.unmount()
  }

  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  await ui.press({ key: 'alpha/review' })
  await ui.unmount()

  const again = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await again.findAll({ type: 'Text', text: / · (running|done|failed)$/ })).map(row => row.text)).toEqual([
    'reviewer · sonnet · 2m · Bash · done',
    'builder · opus · 1m · failed',
    'reviewer · sonnet · 1m · Read · running',
  ])
  expect((await again.find({ type: 'Button', key: 'alpha/review' }))?.text).toMatch(new RegExp(`^${GLYPH} review 12m$`))
  expect((await again.find({ type: 'Text', text: 'review again' }))?.props.dimColor).toBe(true)
  await again.press({ key: 'alpha/review' })
  expect(await again.findAll({ type: 'Text', text: / · (running|done|failed)$/ })).toEqual([])
  await again.unmount()
})

test('a send-back is a new run: it starts folded after an earlier toggle and lists only its own agents', async ($, on) => {
  const world: World = {
    file: { feature: 'alpha', stage: 'review', started: '2026-10-30T11:40:00.000Z', stages: [BUILD_DONE, { ...REVIEW_DONE, status: 'running', ended: undefined }] },
    agentIds: ['a1', 'a2'],
  }
  const { clock } = setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'first review', prompt: 'p', subagent_type: 'kitsune:reviewer', model: 'sonnet' })
  await clock.advance(60000)
  const first = await $.ui.mount({ ...PANE, surface: 'desktop' })
  await first.press({ key: 'alpha/review' })
  expect((await first.findAll({ type: 'Text', text: / · (running|done|failed)$/ })).map(row => row.text)).toEqual(['reviewer · sonnet · 1m · running'])
  await first.unmount()

  world.file = { feature: 'alpha', stage: 'review', started: '2026-10-30T12:00:00.000Z', stages: [entry('fix', '12:00', '12:01'), entry('review', '12:01')] }
  await clock.advance(5000)
  await $.tool.call({ tool: 'Agent', description: 'fix it', prompt: 'p', subagent_type: 'kitsune:builder' })

  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await ui.findAll({ type: 'Text', text: / · (running|done|failed)$/ })).toEqual([])
  expect((await ui.find({ type: 'Button', key: 'alpha/review' }))?.text).toMatch(/ · builder$/)
  await ui.press({ key: 'alpha/review' })
  expect((await ui.findAll({ type: 'Text', text: / · (running|done|failed)$/ })).map(row => row.text)).toEqual(['builder · opus · 0m · running'])
  await ui.unmount()
})

test('up to five earlier runs show as one line each under the latest run, and only the latest run has step rows', async ($, on) => {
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
  expect((await finished.findAll({ type: 'Text', text: / min · / })).map(line => line.text.slice(0, 4))).toEqual(['✔ r6', '✔ r5', '✔ r4', '✔ r3', '✔ r2', '✔ r1'])
  expect((await finished.findAll({ type: 'Button' })).map(button => button.key)).toEqual(['r6/shape', 'r6/build', 'r6/review', 'r6/verify', 'r6/ship'])
  await finished.unmount()

  world.file = ACTIVE_FIX
  await clock.advance(5000)
  for (const surface of ['terminal', 'desktop'] as const) {
    const ui = await $.ui.mount({ ...PANE, surface })
    // Document order: the latest run's line first, then the five newest earlier runs.
    const lines = await ui.findAll({ type: 'Text', text: / min · / })
    expect(lines.map(line => line.text.slice(0, 7))).toEqual(['▶ alpha', '✔ r6 · ', '✔ r5 · ', '✔ r4 · ', '✔ r3 · ', '✔ r2 · '])
    expect((await ui.findAll({ type: 'Button' })).map(button => button.key)).toEqual(['alpha/shape', 'alpha/build', 'alpha/review', 'alpha/verify', 'alpha/ship'])
    await ui.unmount()
  }
})

// A run state file's entry, at whole minutes of the test day. No end means it runs.
const at = (time: string) => `2026-10-30T${time}:00.000Z`
const entry = (name: string, from: string, to?: string) => ({ name, status: to ? 'done' : 'running', started: at(from), ...(to ? { ended: at(to) } : {}) })
const GLYPH = '[⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏]'
const steps = async (ui: { findAll: (q: { type: string }) => Promise<Array<{ text: string }>> }): Promise<string[]> =>
  (await ui.findAll({ type: 'Button' })).map(button => button.text)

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

test('the runbook shows the five steps, fix rounds fill review, and the box shows the agent working now', async ($, on) => {
  const { clock, seen } = setup(on, { file: LOOP })
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'fix findings', prompt: 'p', subagent_type: 'kitsune:builder' })
  await clock.advance(60000)
  await $.tool.call({ tool: 'Bash', command: 'ls', agentId: 'a1' } as never)
  // The orchestrator's own tool is not the agent's.
  await $.tool.call({ tool: 'Read', file_path: '/x' })

  for (const surface of ['terminal', 'desktop'] as const) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect(await ui.find({ type: surface === 'terminal' ? 'Image' : 'Svg' })).toBeDefined()
    // Review is 15 + 15 + 15 minutes of done entries and 21 of the running fix, every row folded.
    expect(await steps(ui)).toEqual([
      '✔ shape',
      '✔ build 40m',
      expect.stringMatching(new RegExp(`^${GLYPH} review 1h06m · fix 2/3 · builder$`)),
      '· verify',
      '· ship',
    ])
    expect((await ui.findAll({ type: 'Button' })).map(button => button.key)).toEqual(['alpha/shape', 'alpha/build', 'alpha/review', 'alpha/verify', 'alpha/ship'])
    expect((await ui.find({ type: 'Button', key: 'alpha/verify' }))?.props.dimColor).toBe(true)
    expect((await ui.find({ key: 'now' }))?.props).toMatchObject({ borderStyle: 'round', borderDimColor: true, paddingX: 1 })
    expect((await ui.find({ type: 'Text', text: /opus/ }))?.text).toMatch(new RegExp(`^${GLYPH} builder · opus · 1m · Bash$`))
    expect((await ui.find({ type: 'Text', text: 'fix findings' }))?.props.dimColor).toBe(true)
    expect(await ui.findAll({ type: 'Text', text: / · (running|done|failed)$/ })).toEqual([])
    expect(await ui.find({ type: 'Text', text: /orchestrator/ })).toBeUndefined()
    await ui.unmount()
  }
  expect(seen.status).toContain('kitsune alpha · fix · builder 1m')
  expect(seen.opened).toEqual(['kitsune'])

  await $.turn.complete({ ...TURN_END, agentId: 'a1' })
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await ui.find({ type: 'Text', text: /orchestrator/ }))?.text).toMatch(new RegExp(`^${GLYPH} fix · orchestrator$`))
  expect(await ui.find({ type: 'Text', text: /opus/ })).toBeUndefined()
  await ui.press({ key: 'alpha/review' })
  expect((await ui.find({ type: 'Button', key: 'alpha/review' }))?.text).toMatch(new RegExp(`^${GLYPH} review 1h06m · fix 2/3$`))
  expect((await ui.findAll({ type: 'Text', text: / · (running|done|failed)$/ })).map(row => row.text)).toEqual(['builder · opus · 1m · Bash · done'])
  await ui.unmount()
})

test('a send-back\'s runbook is fix, review, verify and ship, and an entry of another name fills nothing', async ($, on) => {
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
  expect(await steps(ui)).toEqual(['✔ fix 10m', expect.stringMatching(new RegExp(`^${GLYPH} review 15m · fix 1/3$`)), '· verify', '· ship'])
  expect(await ui.find({ type: 'Button', key: 'alpha/shape' })).toBeUndefined()
  await ui.unmount()

  // Between two entries nothing runs: an entry still to come and one of another name fill no step.
  world.file = { ...file, stage: 'review', fixRounds: 0, stages: [entry('fix', '11:30', '11:40'), entry('lint', '11:40', '11:45'), { name: 'review', status: 'todo' }] }
  await clock.advance(5000)
  const between = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await steps(between)).toEqual(['✔ fix 10m', '· review', '· verify', '· ship'])
  await between.unmount()
})

test('a run that ended keeps its runbook with its final marks and has no box, a stopped one stops its running step', async ($, on) => {
  const stages = [entry('build', '11:00', '11:30'), entry('review', '11:30', '11:40'), entry('verify', '11:40', '11:50'), entry('ship', '11:50', '11:55')]
  const world: World = { file: { ...DONE, stages } }
  const { clock } = setup(on, world)
  await start($)
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal' })
  expect(await steps(ui)).toEqual(['✔ shape', '✔ build 30m', '✔ review 10m', '✔ verify 10m', '✔ ship 5m'])
  expect(await ui.find({ key: 'now' })).toBeUndefined()
  await ui.unmount()

  world.file = { ...DONE, stage: 'stopped', stages: [stages[0], entry('review', '11:30')] }
  await clock.advance(5000)
  const stopped = await $.ui.mount({ ...PANE, surface: 'terminal' })
  expect(await steps(stopped)).toEqual(['✔ shape', '✔ build 30m', '■ review', '· verify', '· ship'])
  expect(await stopped.find({ key: 'now' })).toBeUndefined()
  await stopped.unmount()
})

test('with no run on, a tool call of the session or of an untracked subagent redraws nothing, the retro\'s own call does', async ($, on) => {
  const { clock } = setup(on, { file: DONE })
  await start($)
  // The retro runs after the run, so the box is drawn for it, without a spinner.
  await $.tool.call({ tool: 'Agent', description: 'look back', prompt: 'p', subagent_type: 'kitsune:retro' })
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  const line = async (): Promise<string> => (await ui.find({ type: 'Text', text: /alpha/ }))?.text ?? ''
  expect(await line()).toContain('alpha · done · 60 min')
  expect((await ui.find({ type: 'Text', text: /^retro/ }))?.text).toBe('retro · inherit · 0m')

  // The minutes come from the clock at the moment of drawing: a pane drawn again would read 62.
  await clock.advance(90000)
  await $.tool.call({ tool: 'Bash', command: 'git status' })
  await $.tool.call({ tool: 'Read', file_path: '/x', agentId: 'zz' } as never)
  await $.turn.complete({ ...TURN_END, agentId: 'zz', usage: { input_tokens: 5, output_tokens: 5 } } as never)
  expect(await line()).toContain('alpha · done · 60 min')

  await $.tool.call({ tool: 'Bash', command: 'ls', agentId: 'a1' } as never)
  expect(await line()).toContain('alpha · done · 62 min')
  expect((await ui.find({ type: 'Text', text: /^retro/ }))?.text).toBe('retro · inherit · 2m · Bash')
  expect((await ui.find({ type: 'Text', text: 'look back' }))?.props.dimColor).toBe(true)
  await ui.unmount()
})

test('a finished run polled again with no change leaves a mounted pane as drawn, a new stage redraws it', async ($, on) => {
  const world: World = { file: DONE }
  const { clock } = setup(on, world)
  await start($)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  const line = async (): Promise<string> => (await ui.find({ type: 'Text', text: /alpha/ }))?.text ?? ''
  expect(await line()).toContain('alpha · done · 60 min')

  // The minutes come from the clock at the moment of drawing: a pane drawn again would read 62.
  await clock.advance(90000)
  expect(await line()).toContain('alpha · done · 60 min')

  world.file = { ...DONE, stage: 'stopped' }
  await clock.advance(5000)
  expect(await line()).toContain('alpha · stopped · 62 min')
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
  const line = async (): Promise<string> => (await ui.find({ type: 'Text', text: /alpha/ }))?.text ?? ''
  // The minutes come from the clock at the moment of drawing: a pane drawn again would read 62.
  await clock.advance(90000)
  expect(await line()).toContain('alpha · done · 60 min')

  redraws = 0
  seen.status.length = 0
  await $.tool.call({ tool: 'Agent', description: 'look', prompt: 'p', subagent_type: 'Explore' })
  await $.tool.call({ tool: 'Grep', agentId: 'x1' } as never)
  await $.turn.complete({ ...TURN_END, agentId: 'x1' })
  expect(redraws).toBe(0)
  expect(seen.status.filter(Boolean)).toEqual([])
  expect(await line()).toContain('alpha · done · 60 min')
  expect(await ui.find({ type: 'Text', text: /Explore/ })).toBeUndefined()
  await ui.unmount()
})

test('a session that did not claim the run lists no agent in it, though the file names the run as running', async ($, on) => {
  const stages = [entry('build', '11:40')]
  const { clock } = setup(on, { file: { feature: 'alpha', stage: 'build', started: at('11:40'), stages } })
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'look', prompt: 'p', subagent_type: 'Explore' })
  await clock.advance(5000)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await steps(ui)).toEqual(['✔ shape', expect.stringMatching(new RegExp(`^${GLYPH} build 20m$`)), '· review', '· verify', '· ship'])
  await ui.unmount()
})

test('a run that stops while an agent runs ends the agent as failed and stops its time', async ($, on) => {
  const stages = [entry('build', '11:40')]
  const world: World = { file: { feature: 'alpha', stage: 'build', started: at('11:40'), stages } }
  const { clock } = setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'build it', prompt: 'p', subagent_type: 'kitsune:builder' })
  world.file = { feature: 'alpha', stage: 'stopped', started: at('11:40'), stages }
  await clock.advance(5000)
  // Ten minutes later the row still reads the time of the stop.
  await clock.advance(600000)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  await ui.press({ key: 'alpha/build' })
  expect((await ui.findAll({ type: 'Text', text: / · (running|done|failed)$/ })).map(row => row.text)).toEqual(['builder · opus · 0m · failed'])
  await ui.unmount()
})

test('an agent spawned during build stays under build when the file moves on to review', async ($, on) => {
  const world: World = { file: { feature: 'alpha', stage: 'build', started: at('11:40'), stages: [entry('build', '11:40')] } }
  const { clock } = setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'build it', prompt: 'p', subagent_type: 'kitsune:builder' })
  world.file = { feature: 'alpha', stage: 'review', started: at('11:40'), stages: [entry('build', '11:40', '11:50'), entry('review', '11:50')] }
  await clock.advance(5000)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await steps(ui)).toEqual([
    '✔ shape',
    expect.stringMatching(/^✔ build 10m · builder$/),
    expect.stringMatching(new RegExp(`^${GLYPH} review 10m$`)),
    '· verify',
    '· ship',
  ])
  await ui.press({ key: 'alpha/review' })
  expect(await ui.findAll({ type: 'Text', text: / · (running|done|failed)$/ })).toEqual([])
  await ui.press({ key: 'alpha/build' })
  expect((await ui.findAll({ type: 'Text', text: / · (running|done|failed)$/ })).map(row => row.text)).toHaveLength(1)
  await ui.unmount()
})

const AGENT_ROWS = { type: 'Text', text: / · (running|done|failed)$/ } as const
const BUILD_RUN = { feature: 'alpha', stage: 'build', started: at('11:40'), stages: [entry('build', '11:40')] }

test('a kitsune: agent spawned while no file names a running run shows in the box', async ($, on) => {
  setup(on, {})
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'build it', prompt: 'p', subagent_type: 'kitsune:builder' })
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await ui.find({ type: 'Text', text: /opus/ }))?.text).toBe('builder · opus · 0m')
  await ui.unmount()
})

test('an agent of another type spawned during a run this session owns shows in the box and under its step', async ($, on) => {
  const { seen } = setup(on, { file: BUILD_RUN, agentIds: ['a1', 'a2'] })
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'build it', prompt: 'p', subagent_type: 'kitsune:builder' })
  await $.tool.call({ tool: 'Agent', description: 'look around', prompt: 'p', subagent_type: 'Explore' })
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await ui.find({ type: 'Text', text: /Explore/ }))?.text).toMatch(new RegExp(`^${GLYPH} Explore · inherit · 0m$`))
  await ui.press({ key: 'alpha/build' })
  expect((await ui.findAll(AGENT_ROWS)).map(row => row.text)).toEqual(['builder · opus · 0m · running', 'Explore · inherit · 0m · running'])
  expect(seen.status).toContain('kitsune alpha · build · Explore 0m')
  await ui.unmount()
})

test('a poll that catches the file half written changes nothing, and the agent ends done later', async ($, on) => {
  const world: World = { file: BUILD_RUN }
  const { clock } = setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'build it', prompt: 'p', subagent_type: 'kitsune:builder' })
  world.garbled = true
  await clock.advance(5000)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await steps(ui))[1]).toMatch(new RegExp(`^${GLYPH} build 20m · builder$`))
  await ui.press({ key: 'alpha/build' })
  expect((await ui.findAll(AGENT_ROWS)).map(row => row.text)).toEqual(['builder · opus · 0m · running'])

  world.garbled = false
  await clock.advance(5000)
  await $.turn.complete({ ...TURN_END, agentId: 'a1' })
  expect((await ui.findAll(AGENT_ROWS)).map(row => row.text)).toEqual(['builder · opus · 0m · done'])
  await ui.unmount()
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
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  await ui.press({ key: 'alpha/build' })
  expect((await ui.findAll(AGENT_ROWS)).map(row => row.text)).toEqual(['builder · opus · 0m · running'])
  await clock.advance(5000)
  expect((await ui.findAll(AGENT_ROWS)).map(row => row.text)).toEqual(['builder · opus · 0m · failed'])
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
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  await ui.press({ key: 'alpha/build' })
  expect((await ui.findAll(AGENT_ROWS)).map(row => row.text)).toEqual([expect.stringMatching(/^builder · opus · \dm · running$/)])
  await ui.unmount()
})

test('a file that vanishes ends the running agent of the run as failed', async ($, on) => {
  const world: World = { file: BUILD_RUN }
  const { clock } = setup(on, world)
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'build it', prompt: 'p', subagent_type: 'kitsune:builder' })
  world.file = undefined
  await clock.advance(5000)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  await ui.press({ key: 'alpha/build' })
  expect((await ui.findAll(AGENT_ROWS)).map(row => row.text)).toEqual(['builder · opus · 0m · failed'])
  await ui.unmount()
})

test('a run that turns stale while an agent runs ends the agent as failed and stops its time', async ($, on) => {
  const { clock } = setup(on, { file: { feature: 'alpha', stage: 'build', started: at('06:01'), stages: [entry('build', '06:01')] } })
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'build it', prompt: 'p', subagent_type: 'kitsune:builder' })
  await clock.advance(120000)
  await clock.advance(600000)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  await ui.press({ key: 'alpha/build' })
  expect((await ui.findAll(AGENT_ROWS)).map(row => row.text)).toEqual(['builder · opus · 1m · failed'])
  await ui.unmount()
})

test('a run that ends while another type\'s agent is shown: its calls and turn end redraw nothing, and a later run does not inherit it', async ($, on) => {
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
  expect((await ui.find({ type: 'Text', text: /orchestrator/ }))?.text).toMatch(new RegExp(`^${GLYPH} build · orchestrator$`))
  expect(await ui.find({ type: 'Text', text: /Explore/ })).toBeUndefined()
  await ui.unmount()
})

test('two presses on a step row without a redraw between fold it again', async ($, on) => {
  setup(on, { file: BUILD_RUN })
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'build it', prompt: 'p', subagent_type: 'kitsune:builder' })
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  // Both presses reach the handler of the same draw.
  await Promise.all([ui.press({ key: 'alpha/build' }), ui.press({ key: 'alpha/build' })])
  expect(await ui.findAll(AGENT_ROWS)).toEqual([])
  await ui.unmount()
})

// --- the brain (R23 of the second-brain spec)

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

const brainLines = async (ui: { findAll: (q: { type: string }) => Promise<Array<{ text: string }>> }): Promise<string[]> => {
  const texts = (await ui.findAll({ type: 'Text' })).map(element => element.text)
  return texts.slice(texts.findIndex(text => text === 'Brain'))
}

test('the brain section under the runs shows notes per space, the last retain and five recent writes', async ($, on) => {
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
    expect((await ui.find({ type: 'Text', text: /No brain state/ }))).toBeFalsy()
    await ui.unmount()
  }
})

test('without the brain state file the section is one dim line', async ($, on) => {
  setup(on, { file: DONE })
  await start($)
  for (const surface of ['terminal', 'desktop'] as const) {
    const ui = await $.ui.mount({ ...PANE, surface })
    const texts = (await ui.findAll({ type: 'Text' })).map(element => element.text)
    expect(texts.at(-1)).toBe('No brain state yet')
    expect((await ui.find({ type: 'Text', text: 'No brain state yet' }))?.props.dimColor).toBe(true)
    expect(texts.filter(text => /Brain|last retain|notes:/.test(text))).toEqual([])
    await ui.unmount()
  }
})

test('a brain state file that is not a retain\'s state shows the one line too', async ($, on) => {
  setup(on, { file: DONE, brain: JSON.stringify({ feature: 'alpha' }) })
  await start($)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await ui.findAll({ type: 'Text' })).map(element => element.text).at(-1)).toBe('No brain state yet')
  await ui.unmount()
})

test('the brain section redraws when its file changes on the poll, the same file or one half written redraws nothing', async ($, on) => {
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
