export type LogLine = { ts: number; tool: string; what: string; text: string }

export type Stage = { name: string; status: 'done' | 'running' | 'todo'; started?: string; ended?: string }

export type AgentNow = { type: string; model: string; description: string; startedAt: number; lastTool: string; agentId?: string }

export type Run = {
  feature: string
  stage: string
  started: string
  fixRounds: number
  blockers: number
  pr?: string
  prNumber?: number
  stages: Stage[]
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

declare module 'claude-code' {
  interface PluginState {
    kitsune: { runs: Shaped<Run[]>; queue: Shaped<string[]>; agent: Shaped<AgentNow | null>; opened: Shaped<string> }
  }
}
