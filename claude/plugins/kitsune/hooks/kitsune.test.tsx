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
  // The local branch feat/alpha does not exist: Max deleted it by hand.
  noBranch?: boolean
  // `gh pr view` stays out until the test calls gate.releaseGh.
  holdGh?: boolean
  // `ui.open` answers { isPlaced: false } with this reason, as the engine does for an unasked pane on a narrow terminal.
  unplaced?: string
}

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
    value: e.path.endsWith('pipeline.json') ? !!world.file && (!world.filePath || e.path === world.filePath) : (e.path === WORKTREE && !world.vanished) || e.path === '/repo',
  }))
  on('fs.read', (_, e) =>
    e.path.endsWith('builder.md')
      ? { value: '---\nname: builder\nmodel: opus\n---\nbody' }
      : { value: JSON.stringify(world.file ?? {}) },
  )
  on('fs.write', () => ({ value: undefined }))
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('turn.start', (_, e) => ({ turnId: e.turnId }))
  on('turn.complete', () => ({ text: '' }))
  // The engine launches every subagent in the background: the Agent call answers at once.
  on('tool.call', (_, e) =>
    e.tool === 'Agent' && e.agentId === undefined
      ? { result: { status: 'async_launched', agentId: 'a1' }, text: 'Async agent launched successfully' }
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
    if (line.startsWith('git rev-parse --verify')) return world.noBranch || line !== 'git rev-parse --verify --quiet refs/heads/feat/alpha' ? run('', 1) : run('tip7\n')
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

test('the pane draws the mascot row, the stages and the agent line on both surfaces', async ($, on) => {
  const file = {
    feature: 'alpha',
    stage: 'fix',
    started: '2026-10-30T11:40:00.000Z',
    fixRounds: 1,
    stages: [
      { name: 'build', status: 'done', started: '2026-10-30T11:40:00.000Z', ended: '2026-10-30T11:52:00.000Z' },
      { name: 'fix', status: 'running', started: '2026-10-30T11:56:00.000Z' },
      { name: 'verify', status: 'todo' },
    ],
  }
  const { clock, seen } = setup(on, { file })
  await start($)
  await $.tool.call({ tool: 'Agent', description: 'fix findings', prompt: 'p', subagent_type: 'kitsune:builder' })
  await clock.advance(60000)
  await $.tool.call({ tool: 'Bash', command: 'ls', agentId: 'a1' } as never)
  // The orchestrator's own tool is not the agent's.
  await $.tool.call({ tool: 'Read', file_path: '/x' })

  for (const surface of ['terminal', 'desktop'] as const) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect((await ui.find({ type: 'Text', text: /\^\.\^/ }))?.text).toBe('=^.^=')
    expect((await ui.find({ type: 'Text', text: /build/ }))?.text).toBe('✔ build 12m')
    expect((await ui.find({ type: 'Text', text: /▶ fix/ }))?.text).toBe('▶ fix 1/3 5m')
    expect((await ui.find({ type: 'Text', text: /verify/ }))?.text).toBe('· verify')
    const agent = await ui.find({ type: 'Text', text: /opus/ })
    expect(agent?.text).toBe('builder · opus · 1m · Bash · fix findings')
    await ui.unmount()
  }
  expect(seen.status).toContain('kitsune alpha · fix · builder 1m')
  expect(seen.opened).toEqual(['kitsune'])

  await $.turn.complete({ answer: '', durationMs: 1, isAborted: false, turnId: 's', reason: 'answer', agentId: 'a1' })
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await ui.find({ type: 'Text', text: /opus/ })).toBeFalsy()
  await ui.unmount()
})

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

const MERGED = { state: 'MERGED', baseRefName: 'develop', headRefOid: 'head7' }

test('a merge in the primary checkout moves to the base, deletes the branch, marks it and starts the retro', async ($, on) => {
  const { clock, seen, own } = setup(on, { file: DONE, pr: MERGED })
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).toEqual(['git worktree prune', 'git fetch', 'git fetch origin refs/pull/7/head', 'git merge-base --is-ancestor tip7 head7', 'git switch develop', 'git merge --ff-only origin/develop', 'git branch -D feat/alpha'])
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
  expect(seen.commands).toEqual(['git worktree prune', 'git fetch', 'git fetch origin refs/pull/7/head', 'git merge-base --is-ancestor tip7 head7', 'git switch --detach origin/develop', 'git branch -D feat/alpha'])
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
  expect(seen.commands).toEqual(['git worktree prune', 'git fetch', 'git fetch origin refs/pull/7/head', 'git merge-base --is-ancestor tip7 head7'])
  expect(seen.submitted).toEqual([])
  expect(seen.toasts[0]).toContain('stays')
})

test('a PR head git does not know is a failure that retries, not local commits', async ($, on) => {
  const world: World = { file: DONE, pr: MERGED, exitCodes: { 'git merge-base': 128 } }
  const { clock, seen, own } = setup(on, world)
  await own($)
  await clock.advance(TWO_MINUTES)
  expect(seen.commands).toEqual(['git worktree prune', 'git fetch', 'git fetch origin refs/pull/7/head', 'git merge-base --is-ancestor tip7 head7'])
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
    'git fetch',
    'git fetch origin refs/pull/7/head',
    'git merge-base --is-ancestor tip7 head7',
    `git worktree remove ${WORKTREE}`,
    'git branch -D feat/alpha',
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
    'git fetch',
    'git fetch origin refs/pull/7/head',
    'git merge-base --is-ancestor tip7 head7',
    'git branch -D feat/alpha',
  ])
  expect(seen.toasts[0]).toContain('stays')
  expect(seen.submitted).toEqual([RETRO])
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
  expect(seen.commands).toEqual(['git worktree prune', 'git fetch'])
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
