export type LogLine = { ts: number; tool: string; what: string; text: string }

export type Stage = { name: string; status: 'done' | 'running' | 'todo'; started?: string; ended?: string }

// One agent of a run. `entry` is the index in `stages` of the entry running when its Agent call started, -1 for none.
export type AgentRun = {
  type: string
  model: string
  description: string
  entry: number
  startedAt: number
  endedAt?: number
  lastTool: string
  status: 'running' | 'done' | 'failed'
  agentId?: string
  // The Agent call's tool_use_id, so one call finds its own entry. Absent on entries an older version stored.
  callId?: string
}

export type Run = {
  feature: string
  stage: string
  started: string
  fixRounds: number
  blockers: number
  pr?: string
  prNumber?: number
  stages: Stage[]
  agents: AgentRun[]
  watch?: 'on' | 'off'
  lastSeenAt?: string
  sendBacks: number
  // The pass under way, or the last one, is a send-back the run started itself. Absent for every other.
  ownSendBack?: true
  // This session's own Agent call spawned a kitsune: agent for the run. Only then is it watched.
  owned?: boolean
  // This session claimed the pass under way and keeps the record: only then does it write the record file.
  // Released when the state file's `started` moves to a pass this session did not claim.
  writes?: boolean
  // The git common dir and checkout root the run was watched from.
  repo?: string
  worktree?: string
  merged?: boolean
  // The cleanup is done and the retro has not been accepted yet.
  retroPending?: boolean
  // The feature's record: absent for a run without one, which the pane shows as `not recorded`.
  // The owner session keeps it here and writes it to the run-logs folder; every other session reads it from there.
  record?: RunRecord
  log: LogLine[]
  updated: number
}

// Tokens of every kind the engine reports for a turn.
export type Usage = { input: number; output: number; cacheRead: number; cacheWrite: number }

// One pass of a feature, the first run or a send-back: the state file's `started` and its stage entries.
export type Pass = { started: string; stages: Stage[] }

// What the mod keeps about a feature across sessions and passes, as <git common dir>/ranger/run-logs/<feature>.json.
export type RunRecord = {
  // When the feature skill started in the session that then ran the pipeline, as an ISO date.
  shapingStarted?: string
  passes: Pass[]
  usage: Usage
  // Every agent that worked for the feature, once, with the part it worked in: `shape` or a stage name.
  agents: Array<{ id: string; part: string }>
}

// An open shaping of this session: when the feature skill started, its tokens and agents so far, and the one feature it
// is for, once the main conversation wrote that feature's intent, spec or plan while it was the newest open shaping.
export type Shaping = { started: string; usage: Usage; agents: string[]; feature?: string }

// What a turn's tokens and agent count for: the run of `feature` this session writes, or the open shaping that
// started at `shape`.
export type Target = { feature: string } | { shape: string }

// The main turn under way, `/<turn id>`: whether the mod submitted it, and what it counts for.
export type MainTurn = { key: string; mod: boolean; target: Target | null }

// The mod's own main turn and the main turn under way. `owed`: the next main turn is the mod's own.
// A value an older version stored has `started` and `turn` instead of `main`: both are ignored.
export type ModWork = { owed: boolean; main: MainTurn | null }

// An agent of the session that ended, as the pane's Finished section lists it. Newest last, at most 30.
// `result` comes from the first source that gave one: the engine's list, the agent's turn end, its Agent call.
export type EndedAgent = {
  id: string
  type: string
  model?: string
  // The runbook step of the run it worked for, when it was a run's agent.
  step?: string
  startedAt: number
  endedAt: number
  result?: 'completed' | 'failed' | 'killed'
  // Its token count when it was last seen in the list.
  tokens: number
}

// The brain's state file, brain/.kitsune/state.json, as the retain writes it and the pane reads it.
export type BrainWrite = { at: string; op: string; path: string }

export type BrainState = {
  at: string
  facts: number
  ops: number
  errors: number
  // Notes per space, in the order the retain wrote them.
  notes: Record<string, number>
  // Newest first, at most five.
  recent: BrainWrite[]
}

declare module 'claude-code' {
  interface PluginState {
    kitsune: {
      runs: Shaped<Run[]>
      queue: Shaped<string[]>
      opened: Shaped<string>
      // Agent cards Max unfolded or folded again, keyed `agent:<id>`. Absent is folded.
      // Step keys an older version stored (`<feature>@<started>/<step>`) are ignored.
      expanded: Shaped<Record<string, boolean>>
      finished: Shaped<EndedAgent[]>
      // The open shapings no run has taken yet, oldest first. The single `shaping` an older version stored is ignored.
      shapings: Shaped<Shaping[]>
      // The mod's own main turn, owed or under way, and the main turn under way with what it counts for.
      mod: Shaped<ModWork>
    }
  }
}
