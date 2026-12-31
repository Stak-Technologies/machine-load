export type ContainerRow = {
  key: string
  label: string
  branch: string | null
  step: string | null
  cpu: number
  memMb: number
  ageSec: number | null
  owner: string | null
  folder: string | null
}

export type ProcRow = {
  key: string
  pid: number
  label: string
  folder: string | null
  cpu: number
  memMb: number
  ageSec: number | null
  containers: ContainerRow[]
}

export type Group = {
  key: string
  title: string
  cpu: number
  procs: ProcRow[]
  containers: ContainerRow[]
}

export type IdleSession = { pid: number; name: string; folder: string; idleSec: number; memMb: number }

export type CodexChat = { id: string; name: string; idleSec: number }

export type Section = {
  key: 'sessions' | 'ai' | 'detached' | 'system'
  title: string
  cpu: number
  groups: Group[]
}

export type Money = { total: number; last: number | null }

export type Snapshot = {
  at: number
  load1: number
  load5: number
  load15: number
  cores: number
  cpuPct: number | null
  /** Share of the whole Mac spent in macOS itself; absent in snapshots written before 0.1.16. */
  cpuSystemPct?: number | null
  gpuPct: number | null
  memFreePct: number | null
  /** Memory the compressor occupies, and the Mac's total; absent before 0.1.21. */
  compressedGb?: number | null
  memTotalGb?: number | null
  runnable: number
  /** Claude sessions that have sat idle for a while, longest first; absent before 0.1.28. */
  idleSessions?: IdleSession[]
  /** Recently used Codex chats, newest first; absent before 0.1.31. */
  codexChats?: CodexChat[]
  sections: Section[]
  history: { at: number; load: number }[]
}

export type SortColumn = 'name' | 'age' | 'cpu' | 'mem'

export type View = {
  sort: { column: SortColumn; isDescending: boolean }
  // Whether a section, session or program shows open when the person has not touched it; Expand all / Collapse all set it, so rows that appear later follow it.
  isOpenByDefault: boolean
  // Keys the person toggled away from that default.
  flipped: string[]
  query: string
  resorts: number
}

declare module 'claude-code' {
  interface PluginState {
    'machine-load': { snapshot: Shaped<Snapshot | null>; isDetailsOpen: boolean; isDemo: boolean; view: View; refreshSeconds: number; isMetersCollapsed: boolean; isDiagnosisCollapsed: boolean; isIdleCollapsed: boolean; pendingStop: number | null; checkedPids: number[]; isBulkStopPending: boolean; range: { isOn: boolean; anchor: number | null }; money: Money | null }
  }
}
