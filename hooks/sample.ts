import type { CodexChat, ContainerRow, Group, IdleSession, ProcRow, Section, Snapshot } from '../types'

export type PsRow = {
  pid: number
  ppid: number
  cpuSec: number
  rssKb: number
  isRunnable: boolean
  comm: string
}

export type SessionInfo = {
  pid: number
  name: string
  cwd: string
  procStart: string
  /** 'idle' or 'busy', and when that last changed (ms); absent in old registry files. */
  status?: string
  statusAt?: number
}

export type RawInput = {
  at: number
  ps: string
  loadavg: string
  gpu: string
  memory: string
  cpuBusy?: string
  vmStat?: string
  codexIndex?: string
  prevCpuSec: Record<string, number>
  prevAt: number | null
  sessions: SessionInfo[]
  argsByPid: Record<number, string>
  cwdByPid: Record<number, string>
  ageByPid: Record<number, number>
  claudePidByPid: Record<number, number>
  docker: DockerInput | null
  history: { at: number; load: number }[]
}

export type DockerInput = {
  ps: string
  stats: string
  inspect: string
  topById: Record<string, string>
}

const HISTORY_MS = 30 * 60 * 1000
const MAX_HOPS = 64

export const IDLE_AFTER_SEC = 30 * 60

export function idleSessions(sessions: SessionInfo[], rows: PsRow[], nowMs: number): IdleSession[] {
  const rss = new Map(rows.map(r => [r.pid, r.rssKb]))
  return sessions
    .flatMap(s => {
      const idleSec = s.status === 'idle' && s.statusAt ? Math.round((nowMs - s.statusAt) / 1000) : 0
      return idleSec >= IDLE_AFTER_SEC ? [{ pid: s.pid, name: s.name || basename(s.cwd), folder: basename(s.cwd), idleSec, memMb: Math.round((rss.get(s.pid) ?? 0) / 1024) }] : []
    })
    .sort((a, b) => b.idleSec - a.idleSec)
}

const AI_APPS: [RegExp, string][] = [
  [/\/ChatGPT( Classic)?\.app\//, 'ChatGPT'],
  [/\/Codex\.app\/|(^|\/)codex$/, 'Codex'],
  [/\/Cursor\.app\//, 'Cursor'],
  [/\/Ollama\.app\/|(^|\/)ollama$/, 'Ollama'],
]
export const aiAppOf = (comm: string) => AI_APPS.find(([pattern]) => pattern.test(comm))?.[1] ?? null

const CODEX_RECENT_SEC = 30 * 86400
const CODEX_SHOWN = 5

// Codex appends a line each time a chat changes, so the last line for an id is the current one.
export function codexChats(index: string, nowMs: number): CodexChat[] {
  const byId = new Map<string, CodexChat>()
  for (const line of index.split('\n')) {
    try {
      const row = JSON.parse(line)
      const idleSec = Math.round((nowMs - Date.parse(row.updated_at)) / 1000)
      if (typeof row.id === 'string' && !Number.isNaN(idleSec)) byId.set(row.id, { id: row.id, name: row.thread_name || 'Untitled chat', idleSec })
    } catch {}
  }
  return [...byId.values()].filter(c => c.idleSec <= CODEX_RECENT_SEC).sort((a, b) => a.idleSec - b.idleSec).slice(0, CODEX_SHOWN)
}

export function parseCpuTime(text: string): number {
  const [first = '', second] = text.split('-')
  const days = second === undefined ? 0 : Number(first)
  const parts = (second ?? first).split(':').map(Number)
  if (parts.some(Number.isNaN)) return 0
  const seconds = parts.reverse().reduce((sum, part, i) => sum + part * 60 ** i, 0)

  return days * 86400 + seconds
}

export function parsePs(stdout: string): PsRow[] {
  return stdout
    .split('\n')
    .map(line => line.trim().match(/^(\d+)\s+(\d+)\s+(\S+)\s+(\d+)\s+(\S+)\s+(.+)$/))
    .filter(match => match !== null)
    .map(m => ({
      pid: Number(m[1]!),
      ppid: Number(m[2]!),
      cpuSec: parseCpuTime(m[3]!),
      rssKb: Number(m[4]!),
      isRunnable: m[5]!.startsWith('R'),
      comm: m[6]!,
    }))
}

export const REFRESH_CHOICES = [5, 10, 30, 60] as const
export const DEFAULT_REFRESH_SECONDS = 10

// Shared with the macOS app through ~/.claude/state/machine-load-settings.json; anything unreadable falls back to 10.
export function parseRefreshSeconds(text: string): number {
  try {
    const value = JSON.parse(text)?.refreshSeconds
    return (REFRESH_CHOICES as readonly number[]).includes(value) ? value : DEFAULT_REFRESH_SECONDS
  } catch {
    return DEFAULT_REFRESH_SECONDS
  }
}

// Under heavy load `sysctl` or `ps` can time out and answer nothing; a sample built from that would read as load 0.
export function isUsableSample(ps: string, loadavg: string): boolean {
  return parseLoad(loadavg).loads.length === 3 && parsePs(ps).length > 0
}

export function parseLoad(stdout: string): { loads: number[]; cores: number; memBytes: number | null } {
  const [loadLine = '', coreLine = '', memLine = ''] = stdout.trim().split('\n')
  const loads = (loadLine.match(/[\d.]+/g) ?? []).slice(0, 3).map(Number)

  return { loads, cores: Number(coreLine) || 1, memBytes: Number(memLine) || null }
}

// `vm_stat`: the compressor's own footprint, the memory macOS spends system CPU squeezing.
export function parseCompressedGb(vmStat: string): number | null {
  const pageSize = Number(vmStat.match(/page size of (\d+) bytes/)?.[1])
  const pages = Number(vmStat.match(/Pages occupied by compressor:\s+(\d+)/)?.[1])
  return pageSize > 0 && pages >= 0 && Number.isFinite(pages) ? (pages * pageSize) / 1024 ** 3 : null
}

// `iostat -n 0 -c 2 -w 1`: the first row is since boot, the last is the past second for the whole Mac,
// including kernel work (memory compression, swapping) that no process is charged for in `ps`.
export function parseCpuBusy(stdout: string): { user: number; system: number } | null {
  const rows = stdout.trim().split('\n').filter(line => /^\s*\d+\s+\d+\s+\d+/.test(line))
  const last = rows[rows.length - 1]?.trim().split(/\s+/).map(Number)
  return last && rows.length >= 2 ? { user: last[0]!, system: last[1]! } : null
}

export type Tone = 'success' | 'warning' | 'error'

export function severity(value: number | null, warnAt: number, badAt: number): Tone {
  if (value === null) return 'success'
  return value >= badAt ? 'error' : value >= warnAt ? 'warning' : 'success'
}

const basename = (path: string) => path.split('/').filter(Boolean).pop() ?? path

// Raw args can carry tokens, so only a fixed label or a script's basename ever leaves this function.
export function describe(comm: string, args: string): string {
  const all = `${comm} ${args}`
  const rules: [RegExp, string][] = [
    [/jest-worker|processChild\.js/, 'Jest test worker'],
    [/\bjest\b/, 'Jest test runner'],
    [/next-server|next\/dist|\bnext dev\b/, 'Next.js dev server'],
    [/ms-playwright|chrome-headless|Chromium/, 'Test browser (Playwright Chromium)'],
    [/playwright/, 'Playwright test runner'],
    [/uvicorn/, 'Python web server (uvicorn/FastAPI)'],
    [/pytest/, 'Python tests (pytest)'],
    [/semgrep/, 'Semgrep code scan'],
    [/\bmypy\b/, 'Python type check (mypy)'],
    [/\btsc\b|typescript\/lib/, 'TypeScript type check'],
    [/eslint/, 'ESLint lint'],
    [/turbopack|webpack/, 'Web bundler (webpack/Turbopack)'],
    [/esbuild/, 'esbuild bundler'],
    [/ffmpeg/, 'Video encoding (ffmpeg)'],
    [/Virtualization\.VirtualMachine|com\.docker/, 'Docker Linux VM (all containers)'],
    [/cloud-firestore-emulator|firestore.*emulator/i, 'Firestore emulator'],
    [/pubsub-emulator/, 'Pub/Sub emulator'],
    [/Google Chrome Helper/, 'Chrome tab or extension'],
    [/Google Chrome/, 'Chrome'],
    [/Claude Helper/, 'Claude app window'],
    [/\/rg$|\brg\b/, 'ripgrep search'],
    [/WindowServer/, 'macOS screen drawing (WindowServer)'],
    [/kernel_task/, 'macOS kernel (often heat throttling)'],
    [/mds_stores|mdworker/, 'Spotlight indexing'],
  ]
  const hit = rules.find(([pattern]) => pattern.test(all))
  if (hit) return hit[1]

  const name = basename(comm)
  if (name === 'claude' || /^\d+\.\d+\.\d+$/.test(name)) return 'Claude Code session'
  if (name === 'node') {
    const script = args.split(/\s+/).find(arg => /\.(c|m)?js$|\.ts$/.test(arg))
    return script ? `Node: ${basename(script)}` : 'Node.js'
  }
  if (/^python/.test(name)) {
    const words = args.split(/\s+/)
    const module = words[words.indexOf('-m') + 1]
    if (words.includes('-m') && module) return `Python: ${module}`
    const script = words.find(arg => arg.endsWith('.py'))
    return script ? `Python: ${basename(script)}` : 'Python'
  }

  return name
}

const squash = (text: string) => text.replace(/\s+/g, ' ').trim()

export function liveSessions(sessions: SessionInfo[], lstartByPid: Record<number, string>) {
  return sessions.filter(s => squash(lstartByPid[s.pid] ?? '') === squash(s.procStart) && s.procStart !== '')
}

// This mod runs inside a live session, so reading none means the read timed out, and publishing it would drop every session from the table.
export const isSessionReadFailed = (sessions: SessionInfo[], lstartByPid: Record<number, string>) => sessions.length === 0 || Object.keys(lstartByPid).length === 0

export function owningSession(pid: number, parentOf: Map<number, number>, sessionPids: Set<number>) {
  const seen = new Set<number>()
  let current = pid
  for (let hop = 0; hop < MAX_HOPS && current > 1 && !seen.has(current); hop++) {
    if (sessionPids.has(current)) return current
    seen.add(current)
    current = parentOf.get(current) ?? 0
  }

  return null
}

// From `ps -E`, whose lines carry each process's environment. Inside tmux CLAUDE_PID names whoever started the tmux server, so it is dropped.
export function claudePids(envs: string) {
  const byPid: Record<number, number> = {}
  for (const line of envs.split('\n')) {
    const m = line.trim().match(/^(\d+)\s.*\bCLAUDE_PID=(\d+)\b/)
    if (m && !/\sTMUX=/.test(line)) byPid[Number(m[1])] = Number(m[2])
  }

  return byPid
}

export const ageOf = (text: string) => (/^[\d:.-]+$/.test(text.trim()) ? parseCpuTime(text.trim()) : null)

function toMb(text: string): number {
  const m = text.trim().match(/^([\d.]+)\s*([KMGT]?i?B)/i)
  if (!m) return 0
  const scale: Record<string, number> = { b: 1 / 1048576, kib: 1 / 1024, kb: 1 / 1024, mib: 1, mb: 1, gib: 1024, gb: 1024, tib: 1048576 }

  return Math.round(Number(m[1]) * (scale[m[2]!.toLowerCase()] ?? 1))
}

function imageLabel(image: string): string {
  const name = basename(image.split(':')[0] ?? image)
  const known: Record<string, string> = {
    postgres: 'Postgres database',
    mysql: 'MySQL database',
    mariadb: 'MariaDB database',
    mongo: 'MongoDB database',
    redis: 'Redis cache',
  }
  const ci = name.match(/^(.+)-ci$/)

  return known[name] ?? (ci ? `CI gate (${ci[1]})` : name)
}

// Inside a container the busiest process says which step is running.
export function containerStep(top: string): string | null {
  const rows = top
    .split('\n')
    .slice(1)
    .map(line => line.trim().match(/^(\d+)\s+([\d.]+)\s+(\S+)\s+(.+)$/))
    .filter(m => m !== null)
    .map(m => ({ cpu: Number(m[2]), args: m[4]! }))
  const busiest = rows.sort((a, b) => b.cpu - a.cpu)[0]
  if (!busiest) return null
  const npm = busiest.args.match(/npm (?:run )?([\w:-]+)/)
  if (npm) return `npm ${npm[1]}`
  const [comm = '', ...rest] = busiest.args.split(/\s+/)

  return describe(comm, rest.join(' '))
}

export function parseContainers(docker: DockerInput, at: number) {
  const stats = new Map(
    docker.stats
      .split('\n')
      .map(line => line.split('|'))
      .filter(parts => parts.length >= 3)
      .map(([id, cpu, mem]) => [id!, { cpu: parseFloat(cpu!) || 0, memMb: toMb(mem!) }]),
  )
  const inspect = docker.inspect
    .split('\n')
    .map(line => line.split('|'))
    .filter(parts => parts.length >= 3)
    .map(([id, started, env]) => {
      const vars = Object.fromEntries((env ?? '').split(';').filter(Boolean).map(kv => [kv.split('=')[0], kv.slice(kv.indexOf('=') + 1)]))
      return { id: id!, startedAt: Date.parse(started!), sha: vars.CI_SHA || null, branch: vars.CI_BRANCH || null }
    })

  return docker.ps
    .split('\n')
    .map(line => line.split('|'))
    .filter(parts => parts.length >= 3)
    .map(([id, name, image, workdir]) => {
      const meta = inspect.find(x => x.id.startsWith(id!))
      const use = stats.get(id!) ?? { cpu: 0, memMb: 0 }
      return {
        id: id!,
        name: name!,
        image: image!,
        label: imageLabel(image!),
        workdir: workdir || null,
        sha: meta?.sha ?? null,
        branch: meta?.branch ?? null,
        ageSec: meta && !Number.isNaN(meta.startedAt) ? Math.max(0, Math.round((at - meta.startedAt) / 1000)) : null,
        step: containerStep(docker.topById[id!] ?? ''),
        ...use,
      }
    })
}

export function buildSnapshot(input: RawInput, topCount = 30): { snapshot: Snapshot; cpuSec: Record<string, number> } {
  const rows = parsePs(input.ps)
  const { loads, cores, memBytes } = parseLoad(input.loadavg)
  const dtSec = input.prevAt === null ? 0 : (input.at - input.prevAt) / 1000
  const cpuSec: Record<string, number> = {}
  for (const row of rows) cpuSec[row.pid] = row.cpuSec

  const cpuOf = (row: PsRow) => {
    const before = input.prevCpuSec[row.pid]
    if (dtSec <= 0 || before === undefined) return 0
    return Math.max(0, ((row.cpuSec - before) / dtSec) * 100)
  }

  const scored = rows.map(row => ({ row, cpu: cpuOf(row) }))
  const totalCpu = scored.reduce((sum, s) => sum + s.cpu, 0)
  const busiest = scored.filter(s => s.cpu >= 0.5).sort((a, b) => b.cpu - a.cpu).slice(0, topCount)
  // An AI app is listed even when quiet, so its group's memory total is the whole app.
  const top = [...busiest, ...scored.filter(s => aiAppOf(s.row.comm) && !busiest.includes(s))]

  const parentOf = new Map(rows.map(r => [r.pid, r.ppid]))
  const sessionByPid = new Map(input.sessions.map(s => [s.pid, s]))
  const sessionPids = new Set(sessionByPid.keys())
  const tmuxPids = new Set(rows.filter(r => /^tmux/.test(basename(r.comm))).map(r => r.pid))
  const groups = new Map<string, Group & { section: Section['key'] }>()
  const groupFor = (section: Section['key'], key: string, title: string) => {
    const group = groups.get(key) ?? { section, key, title, cpu: 0, procs: [], containers: [] }
    groups.set(key, group)
    return group
  }

  const ownerOf = (pid: number) => {
    const cwd = input.cwdByPid[pid] ?? null
    // A job whose shell was let go of is re-parented to launchd, but it still carries the CLAUDE_PID it was started under.
    const inherited = owningSession(pid, parentOf, tmuxPids) === null ? input.claudePidByPid[pid] : undefined
    const owner = owningSession(pid, parentOf, sessionPids) ?? inherited ?? null
    const session = owner !== null ? sessionByPid.get(owner) : undefined
    if (session) return { section: 'sessions' as const, key: `s${session.pid}`, title: session.name || basename(session.cwd) }
    const app = aiAppOf(rows.find(r => r.pid === pid)?.comm ?? '')
    if (app) return { section: 'ai' as const, key: `ai-${app}`, title: app }
    return ownerByFolder(cwd)
  }
  const ownerByFolder = (cwd: string | null) => {
    const byFolder = cwd ? input.sessions.filter(s => cwd === s.cwd || cwd.startsWith(`${s.cwd}/`)) : []
    const only = byFolder.length === 1 ? byFolder[0] : undefined
    if (only) return { section: 'sessions' as const, key: `s${only.pid}`, title: only.name || basename(only.cwd) }
    // Mac apps run from their sandbox folder under Library, which is not anyone's project work.
    if (cwd && cwd !== '/' && !cwd.includes('/Library/')) return { section: 'detached' as const, key: `f${cwd}`, title: basename(cwd) }
    return { section: 'system' as const, key: 'system', title: 'Mac apps and system' }
  }

  const containers = input.docker ? parseContainers(input.docker, input.at) : []
  const containerRows: ContainerRow[] = containers.map(c => {
    const clients = rows.filter(r => /docker|com\.docker\.cli/.test(basename(r.comm)) && (input.argsByPid[r.pid] ?? '').includes(' run '))
    // A CI_SHA passed to `docker run` pins the exact client; otherwise a client running the same image counts only when it is the one.
    const bySha = c.sha ? clients.find(r => (input.argsByPid[r.pid] ?? '').includes(`CI_SHA=${c.sha}`)) : undefined
    const byImage = clients.filter(r => (input.argsByPid[r.pid] ?? '').split(/\s+/).includes(c.image))
    const runner = bySha ?? (byImage.length === 1 ? byImage[0] : undefined)
    const owner = runner ? ownerOf(runner.pid) : c.workdir ? ownerByFolder(c.workdir) : null
    const row: ContainerRow = {
      key: `c${c.id}`,
      label: c.label,
      branch: c.branch,
      step: c.step,
      cpu: c.cpu,
      memMb: c.memMb,
      ageSec: c.ageSec,
      owner: owner && owner.section !== 'system' ? owner.title : null,
      folder: runner ? basename(input.cwdByPid[runner.pid] ?? '') || null : c.workdir ? basename(c.workdir) : null,
    }
    if (owner && owner.section !== 'system') {
      const group = groupFor(owner.section, owner.key, owner.title)
      group.containers.push(row)
      group.cpu += row.cpu
    }
    return row
  })

  for (const { row, cpu } of top) {
    const cwd = input.cwdByPid[row.pid] ?? null
    const label = describe(row.comm, input.argsByPid[row.pid] ?? '')
    const proc: ProcRow = {
      key: `p${row.pid}`,
      pid: row.pid,
      label,
      folder: cwd && cwd !== '/' ? basename(cwd) : null,
      cpu,
      memMb: Math.round(row.rssKb / 1024),
      ageSec: input.ageByPid[row.pid] ?? null,
      containers: label === 'Docker Linux VM (all containers)' ? containerRows : [],
    }
    const owner = ownerOf(row.pid)
    const group = groupFor(owner.section, owner.key, owner.title)
    group.procs.push(proc)
    group.cpu += cpu
  }

  const titles: Record<Section['key'], string> = {
    sessions: 'Claude sessions',
    ai: 'AI apps',
    detached: 'Detached jobs (their session ended or let go of them)',
    system: 'Mac apps and system',
  }
  const sections: Section[] = (['sessions', 'ai', 'detached', 'system'] as const)
    .map(key => {
      const inside = [...groups.values()].filter(g => g.section === key).map(({ section: _, ...g }) => g)
      return { key, title: titles[key], cpu: inside.reduce((sum, g) => sum + g.cpu, 0), groups: inside }
    })
    .filter(section => section.groups.length > 0)

  const gpu = input.gpu.match(/"Device Utilization %"\s*=\s*(\d+)/)
  const mem = input.memory.match(/free percentage:\s*(\d+)%/)
  const busy = parseCpuBusy(input.cpuBusy ?? '')
  const load1 = loads[0] ?? 0
  const history = [...input.history, { at: input.at, load: load1 }].filter(h => h.at > input.at - HISTORY_MS)

  return {
    cpuSec,
    snapshot: {
      at: input.at,
      load1,
      load5: loads[1] ?? 0,
      load15: loads[2] ?? 0,
      cores,
      cpuPct: dtSec > 0 ? Math.min(100, busy ? busy.user + busy.system : totalCpu / cores) : null,
      cpuSystemPct: dtSec > 0 && busy ? busy.system : null,
      gpuPct: gpu ? Number(gpu[1]) : null,
      memFreePct: mem ? Number(mem[1]) : null,
      compressedGb: parseCompressedGb(input.vmStat ?? ''),
      memTotalGb: memBytes ? memBytes / 1024 ** 3 : null,
      runnable: rows.filter(r => r.isRunnable).length,
      idleSessions: idleSessions(input.sessions, rows, input.at),
      codexChats: codexChats(input.codexIndex ?? '', input.at),
      sections,
      history,
    },
  }
}


export function formatAge(sec: number | null): string {
  if (sec === null) return ''
  if (sec < 60) return `${sec}s`
  const min = Math.floor(sec / 60)
  if (min < 60) return `${min}m`
  const hours = Math.floor(min / 60)
  if (hours < 24) return `${hours}h ${min % 60}m`

  return `${Math.floor(hours / 24)}d ${hours % 24}h`
}

const fold = (text: string) => text.toLowerCase().replace(/[^a-z0-9]+/g, '')

// "billing api" finds "billing-api-worktree": spaces, dashes and case are ignored.
export function matches(query: string, ...texts: (string | null)[]): boolean {
  const words = query.toLowerCase().split(/\s+/).map(fold).filter(Boolean)
  const hay = fold(texts.filter(Boolean).join(' '))

  return words.length === 0 || words.every(word => hay.includes(word)) || hay.includes(words.join(''))
}

export function verdict(load: number, cores: number): { word: string; tone: Tone } {
  const ratio = load / cores
  if (ratio < 0.7) return { word: 'Calm', tone: 'success' }
  if (ratio < 1.5) return { word: 'Busy', tone: 'warning' }
  return { word: 'Overloaded', tone: 'error' }
}

export function explain(cores: number): string {
  return `Load is how many tasks want the processor at once, averaged over the last minute. Your Mac has ${cores} cores: up to ${cores} runs at full speed, and ${cores * 2} means everything takes twice as long.`
}

// shortcut: assumes processor-bound work sharing the cores evenly; disk- or network-bound work slows less.
export function slowdown(load: number, cores: number): { headline: string; example?: string } {
  if (load <= cores) return { headline: 'No slowdown' }
  const factor = load / cores
  const percent = Math.round((factor - 1) * 100)

  return { headline: `${percent.toLocaleString('en-US')}% slower`, example: `(a 5-min job takes ${Math.round(5 * factor)} min)` }
}

export type Holder = { pid: number; label: string; memMb: number; session: string; isStoppable: boolean }
export type Diagnosis = { cause: 'memory' | 'other'; headline: string; detail: string; holders: Holder[] }

// Shown when macOS itself is what keeps the CPU busy, or when memory is compressed heavily enough to cause that.
export function diagnoseSystem(snap: Snapshot): Diagnosis | null {
  const system = snap.cpuSystemPct
  const isSystemBusy = system != null && snap.cpuPct !== null && system >= 35 && system > snap.cpuPct - system
  const isSqueezed = snap.compressedGb != null && !!snap.memTotalGb && snap.compressedGb / snap.memTotalGb >= 0.2
  if (!isSystemBusy && !isSqueezed) return null
  const holders = snap.sections
    .flatMap(section => section.groups.flatMap(g => g.procs.map(p => ({ pid: p.pid, label: p.label, memMb: p.memMb, session: g.title, isStoppable: section.key === 'sessions' || section.key === 'detached' }))))
    .sort((a, b) => b.memMb - a.memMb)
    .slice(0, 3)
  if (isSqueezed) {
    return {
      cause: 'memory',
      headline: isSystemBusy ? 'macOS is busy squeezing memory' : 'Memory is heavily compressed',
      detail: `${snap.compressedGb!.toFixed(0)} GB of ${snap.memTotalGb!.toFixed(0)} GB is compressed. Compressing and swapping count as system CPU. It eases only when the biggest holders below quit.`,
      holders,
    }
  }
  return {
    cause: 'other',
    headline: 'macOS itself is busy, and memory is not the cause',
    detail: 'Likely disk work (Spotlight indexing, backups) or many short programs starting. No single program is charged for it.',
    holders,
  }
}
