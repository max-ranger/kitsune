import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register } from 'claude-code'

import type { LogLine, Run } from '../types'

// The mod shows and logs the kitsune pipeline. It decides no permission:
// the classifier and the gates do that. State comes from the file the pipeline
// skill writes, .git/ranger/pipeline.json, so the pipeline never depends on the mod.

const PANE = 'kitsune'
const POLL_MS = 5000
const ACTIVE = new Set(['build', 'review', 'fix', 'verify', 'ship'])
// A run the file still calls active after this long was interrupted: it no longer blocks the queue.
const STALE_MS = 6 * 60 * 60 * 1000

const runs = atom({ plugin: 'kitsune', key: 'runs' } as const, [] as Run[], { shape: 'runs-1' })
const queue = atom({ plugin: 'kitsune', key: 'queue' } as const, [] as string[], { shape: 'queue-1' })

type PipelineFile = {
  feature?: string
  stage?: string
  started?: string
  fixRounds?: number
  blockers?: number
  pr?: string
}

// Module state: reset on reload, which is fine, every value below is re-derived.
let stateFile = '.git/ranger/pipeline.json'
let repoRoot = ''
let submitted: string | null = null
let stopPolling: (() => void) | null = null

const isActive = (run: Run, now: number): boolean => ACTIVE.has(run.stage) && now - Date.parse(run.started) < STALE_MS

const activeRun = (list: Run[], now: number): Run | null => list.find(run => isActive(run, now)) ?? null

async function findGitDir($: EngineInterface): Promise<void> {
  try {
    const dir = await $.process.run(['git', 'rev-parse', '--absolute-git-dir'])
    if (dir.exitCode === 0 && dir.stdout.trim()) stateFile = `${dir.stdout.trim()}/ranger/pipeline.json`
    const top = await $.process.run(['git', 'rev-parse', '--show-toplevel'])
    if (top.exitCode === 0 && top.stdout.trim()) repoRoot = top.stdout.trim()
  } catch {
    // not a repo: the default path simply never exists
  }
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

async function sync($: EngineInterface): Promise<void> {
  const file = await readPipelineFile($)
  const now = await $.clock.now()
  if (!file || !file.feature) {
    // No file, no run: whatever state still calls active was interrupted.
    await update($, runs, list => list.map(run => (ACTIVE.has(run.stage) ? { ...run, stage: 'stopped' } : run)))
    $.ui.status(undefined)
    return
  }
  const feature = file.feature
  await update($, runs, list => {
    const old = list.find(run => run.feature === feature)
    const next: Run = {
      feature,
      stage: file.stage ?? 'started',
      started: file.started ?? old?.started ?? new Date(now).toISOString(),
      fixRounds: file.fixRounds ?? old?.fixRounds ?? 0,
      blockers: file.blockers ?? old?.blockers ?? 0,
      pr: file.pr ?? old?.pr,
      usage: old?.usage ?? { input: 0, output: 0 },
      log: old?.log ?? [],
      updated: now,
    }
    return [...list.filter(run => run.feature !== feature), next].slice(-20)
  })
  const active = activeRun(await read($, runs), now)
  $.ui.status(active ? `kitsune ${active.feature} · ${active.stage}` : undefined)
  $.ui.invalidate('ui.render')
}

async function startNext($: EngineInterface): Promise<string | null> {
  const list = await read($, queue)
  const feature = list[0]
  if (!feature || submitted === feature) return null
  await update($, queue, rest => rest.slice(1))
  submitted = feature
  // A text that begins with a slash is refused here; the model runs the skill from the sentence.
  await $.prompt.submit({ text: `Run the kitsune pipeline skill for the feature ${feature}.` })
  return feature
}

async function appendLog($: EngineInterface, feature: string, line: LogLine): Promise<void> {
  await update($, runs, all =>
    all.map(run => (run.feature === feature ? { ...run, log: [...run.log, line].slice(-200) } : run)),
  )
  try {
    const path = `${repoRoot ? `${repoRoot}/` : ''}docs/specs/${feature}/run.log`
    const previous = (await $.fs.exists(path)) ? await $.fs.read(path) : ''
    const stamp = new Date(line.ts).toISOString()
    await $.fs.write(path, `${previous}${stamp} ${line.tool} ${line.what}\n  ${line.text.replace(/\n/g, ' ')}\n`)
  } catch {
    // the log file is best effort; the pane still has the line
  }
  $.ui.invalidate('ui.render')
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    await findGitDir($)
    await $.command.register({ name: 'kitsune', description: 'Open the Kitsune pane: pipelines, queue, run log' })
    await $.command.register({ name: 'kitsune-queue', description: 'Queue a feature for the pipeline: /kitsune-queue <feature>' })
    stopPolling?.()
    stopPolling = $.clock.every(POLL_MS, () => sync($)).cancel
    await sync($)
    return next(e)
  })

  on('command.run', { command: 'kitsune' }, async $ => {
    await $.ui.open({ id: PANE, title: 'Kitsune' })
    return { text: 'Kitsune pane opened.' }
  })

  on('command.run', { command: 'kitsune-queue' }, async ($, e) => {
    const feature = e.args.trim().split(/\s+/)[0] ?? ''
    if (!feature) {
      const list = await read($, queue)
      return { text: list.length ? `Queued: ${list.join(', ')}` : 'Queue is empty. /kitsune-queue <feature> adds one.' }
    }
    await update($, queue, list => (list.includes(feature) ? list : [...list, feature]))
    const active = activeRun(await read($, runs), await $.clock.now())
    if (active) return { text: `Queued ${feature} behind ${active.feature}.` }
    // A prompt cannot be submitted from inside a command's own hook: it would
    // wait on the turn this hook holds. A timer continuation after the hook is fine.
    $.clock.after(0, () => startNext($))
    return { text: `Starting the pipeline for ${feature}.` }
  })

  on('turn.complete', async ($, e, next) => {
    const done = await next(e)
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
    if (!activeRun(await read($, runs), now)) {
      submitted = null
      await startNext($)
    }
    return done
  })

  on('tool.call', async ($, e, next) => {
    const ran = await next(e)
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
    const k = (n: number) => (n >= 1000 ? `${Math.round(n / 1000)}k` : String(n))
    const active = activeRun(list, now)
    const recent = [...list].sort((a, b) => b.updated - a.updated).slice(0, 6)

    return (
      <Box flexDirection="column">
        {recent.length === 0 && (
          <Text dimColor>No pipeline has run in this session. /kitsune:feature or /kitsune:pipeline starts one, /kitsune-queue lines them up.</Text>
        )}
        {recent.map(run => (
          <Text dimColor={!isActive(run, now)}>
            {isActive(run, now) ? '▶' : run.stage === 'done' ? '✔' : '■'} {run.feature} · {run.stage} · {minutes(run)} min ·{' '}
            {k(run.usage.input + run.usage.output)} tokens
            {run.fixRounds ? ` · fix ${run.fixRounds}/3` : ''}
            {run.blockers ? ` · ${run.blockers} blocker${run.blockers === 1 ? '' : 's'}` : ''}
            {run.pr ? ` · ${run.pr}` : ''}
          </Text>
        ))}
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
