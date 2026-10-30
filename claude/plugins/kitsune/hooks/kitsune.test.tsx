import { expect, mock, test } from 'claude-code/testing'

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

  await $.session.start({ cwd: '/repo', surface: 'desktop', isInteractive: true })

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

  await $.session.start({ cwd: '/repo', surface: 'desktop', isInteractive: true })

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

  await $.session.start({ cwd: '/repo', surface: 'desktop', isInteractive: true })
  await $.tool.call({ tool: 'Bash', command: 'git commit -m x' })

  expect(written.length).toBe(1)
  expect(written[0]?.path).toBe('/repo/docs/specs/client-update-nudges/run.log')
  expect(written[0]?.text).toContain('Bash git commit -m x')
  expect(written[0]?.text).toContain('Review gate')

  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await ui.find({ type: 'Text', text: /Review gate/ }))?.text).toContain('git commit -m x')
  await ui.unmount()
})

test('/kitsune-queue starts the pipeline when nothing runs', async ($, on) => {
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

  await $.session.start({ cwd: '/repo', surface: 'desktop', isInteractive: true })

  const first = await $.command.run({
    command: 'kitsune-queue',
    args: 'alpha',
    origin: { kind: 'composer' },
    presentation: { isFullscreen: false, columns: 80 },
  })
  expect(first.text).toContain('Starting the pipeline for alpha')
  await clock.advance(10)
  expect(submitted).toEqual(['Run the kitsune pipeline skill for the feature alpha.'])
})
