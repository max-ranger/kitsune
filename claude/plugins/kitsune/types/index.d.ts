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
  // This session's own Agent call spawned a kitsune: agent for the run. Only then is it watched.
  owned?: boolean
  // The git common dir and checkout root the run was watched from.
  repo?: string
  worktree?: string
  merged?: boolean
  // The cleanup is done and the retro has not been accepted yet.
  retroPending?: boolean
  usage: { input: number; output: number }
  log: LogLine[]
  updated: number
}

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
    }
  }
}
