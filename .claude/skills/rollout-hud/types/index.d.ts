export type Status = 'wait' | 'run' | 'done' | 'fail' | 'skip' | 'you'
export type Cell = { status: Status; since?: number; took?: number }
export type Hud = {
  title: string
  started: number
  updated: number
  ended: number | null
  say: string
  steps: (Cell & { id: string; label: string })[]
  hosts: { name: string; cells: Record<string, Cell> }[]
}
export type View = { hud: Hud | null; now: number }

declare module 'claude-code' {
  interface PluginState {
    'rollout-hud': { view: Shaped<View> }
  }
}
