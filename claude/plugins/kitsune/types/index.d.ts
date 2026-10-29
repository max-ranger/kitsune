export type LogLine = { ts: number; tool: string; what: string; text: string }

export type Run = {
  feature: string
  stage: string
  started: string
  fixRounds: number
  blockers: number
  pr?: string
  usage: { input: number; output: number }
  log: LogLine[]
  updated: number
}

declare module 'claude-code' {
  interface PluginState {
    kitsune: { runs: Shaped<Run[]>; queue: Shaped<string[]> }
  }
}
