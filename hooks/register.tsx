import { atom, read, update } from 'claude-code'
import type { EngineInterface as Engine, Register } from 'claude-code'

import type { Money, Snapshot } from '../types'
import { DEFAULT_REFRESH_SECONDS, REFRESH_CHOICES, ageOf, buildSnapshot, claudePids, diagnoseSystem, explain, slowdown, isUsableSample, isSessionReadFailed, liveSessions, parsePs, parseRefreshSeconds, severity, verdict } from './sample'
import type { DockerInput, SessionInfo, Tone } from './sample'
import { DEMO_SNAPSHOT } from './demo'
import { details } from './details'
import { DEFAULT_VIEW, openSorted } from './state'

const PLUGIN = 'machine-load'
const PANE = 'machine-load'
// Ticks are cheap reads of the shared file; a full sample runs only once it is older than the chosen refresh interval.
const TICK_MS = 5_000
// The tag declines a snapshot an earlier version stored in another shape; change it when Snapshot changes.
const snapshot = atom({ plugin: 'machine-load', key: 'snapshot' } as const, null, { shape: 'snapshot-2' })
const view = atom({ plugin: 'machine-load', key: 'view' } as const, DEFAULT_VIEW)
const isDemo = atom({ plugin: 'machine-load', key: 'isDemo' } as const, false)
const isDetailsOpen = atom({ plugin: 'machine-load', key: 'isDetailsOpen' } as const, false)
const refreshSeconds = atom({ plugin: 'machine-load', key: 'refreshSeconds' } as const, DEFAULT_REFRESH_SECONDS)
// The process the person pressed Stop on once; a second press on the same one ends it.
const pendingStop = atom({ plugin: 'machine-load', key: 'pendingStop' } as const, null as number | null)
// Idle sessions ticked for a bulk stop; like a single Stop, the bulk one takes a second press.
const checkedPids = atom({ plugin: 'machine-load', key: 'checkedPids' } as const, [] as number[])
const isBulkStopPending = atom({ plugin: 'machine-load', key: 'isBulkStopPending' } as const, false)
// A button press carries no Shift key, so a range is picked with a toggle and two ticks.
const range = atom({ plugin: 'machine-load', key: 'range' } as const, { isOn: false, anchor: null as number | null })
const isMetersCollapsed = atom({ plugin: 'machine-load', key: 'isMetersCollapsed' } as const, false)
// $.store outlives the session, so the meter box opens the way the person last left it.
const METERS_COLLAPSED_KEY = 'isMetersCollapsed'
const isDiagnosisCollapsed = atom({ plugin: 'machine-load', key: 'isDiagnosisCollapsed' } as const, false)
const isIdleCollapsed = atom({ plugin: 'machine-load', key: 'isIdleCollapsed' } as const, false)
const DIAGNOSIS_COLLAPSED_KEY = 'isDiagnosisCollapsed'

// The session's cost so far and the last turn's share of it.
const money = atom({ plugin: 'machine-load', key: 'money' } as const, null as Money | null)

type Shared = { snapshot: Snapshot; cpuSec: Record<string, number> }

const formatLoad = (load: number) => (load >= 100 ? load.toFixed(0) : load.toFixed(1))
const pct = (value: number | null) => (value === null ? '…' : `${Math.round(value)}%`)

let home = ''
let isTicking = false

async function run($: Engine, argv: string[]) {
  try {
    return (await $.process.run(argv, { timeoutMs: 8000 })).stdout
  } catch {
    return ''
  }
}

// Ticks outnumber samples; an unchanged sample is not written back, to spare a redraw.
async function publish($: Engine, next: Snapshot) {
  if ((await read($, snapshot))?.at !== next.at) await update($, snapshot, () => next)
}

// Every open session runs this mod, so one shared file lets a single session sample for all of them.
async function tick($: Engine) {
  if (isTicking) return
  isTicking = true
  try {
    home ||= await run($, ['sh', '-c', 'printf %s "$HOME"'])
    const file = `${home}/.claude/state/machine-load-v2.json`
    const at = await $.clock.now()
    const seconds = parseRefreshSeconds(await $.fs.read(settingsFile()).catch(() => ''))
    if (seconds !== (await read($, refreshSeconds))) await update($, refreshSeconds, () => seconds)
    let shared: Shared | null = null
    try {
      shared = JSON.parse(await $.fs.read(file)) as Shared
    } catch {
      shared = null
    }
    if (shared && !Array.isArray(shared.snapshot?.sections)) shared = null
    if (shared && at - shared.snapshot.at < seconds * 1000 - 1000) {
      await publish($, shared!.snapshot)
      return
    }

    const [ps, loadavg, gpu, memory, cpuBusy, vmStat, sessionText, codexIndex] = await Promise.all([
      run($, ['ps', '-Ao', 'pid=,ppid=,time=,rss=,state=,comm=']),
      run($, ['sysctl', '-n', 'vm.loadavg', 'hw.ncpu', 'hw.memsize']),
      run($, ['ioreg', '-r', '-d', '1', '-c', 'IOAccelerator']),
      run($, ['memory_pressure', '-Q']),
      run($, ['iostat', '-n', '0', '-c', '2', '-w', '1']),
      run($, ['vm_stat']),
      run($, ['sh', '-c', 'for f in "$HOME"/.claude/sessions/*.json; do tr -d "\\n" < "$f"; echo; done']),
      run($, ['sh', '-c', 'tail -n 200 "$HOME/.codex/session_index.jsonl" 2>/dev/null; true']),
    ])

    if (!isUsableSample(ps, loadavg)) {
      if (shared) await publish($, shared!.snapshot)
      return
    }

    const sessions: SessionInfo[] = sessionText
      .split('\n')
      .flatMap(line => {
        try {
          const s = JSON.parse(line)
          return typeof s.pid === 'number' ? [{ pid: s.pid, name: s.name ?? '', cwd: s.cwd ?? '', procStart: s.procStart ?? '', status: s.status, statusAt: s.statusUpdatedAt }] : []
        } catch {
          return []
        }
      })
    const lstartByPid: Record<number, string> = {}
    if (sessions.length > 0) {
      const lstart = await run($, ['env', 'TZ=UTC', 'ps', '-o', 'pid=,lstart=', '-p', sessions.map(s => s.pid).join(',')])
      for (const line of lstart.split('\n')) {
        const m = line.trim().match(/^(\d+)\s+(.+)$/)
        if (m) lstartByPid[Number(m[1])] = m[2]!
      }
    }

    if (isSessionReadFailed(sessions, lstartByPid)) {
      if (shared) await publish($, shared!.snapshot)
      return
    }

    const base = {
      at,
      ps,
      loadavg,
      gpu,
      memory,
      cpuBusy,
      vmStat,
      codexIndex,
      prevCpuSec: shared?.cpuSec ?? {},
      prevAt: shared?.snapshot.at ?? null,
      sessions: liveSessions(sessions, lstartByPid),
      argsByPid: {} as Record<number, string>,
      cwdByPid: {} as Record<number, string>,
      ageByPid: {} as Record<number, number>,
      claudePidByPid: {} as Record<number, number>,
      docker: await readDocker($),
      history: shared?.snapshot.history ?? [],
    }
    // The host's `docker run` clients tie each container back to the session that started it.
    const dockerClients = base.docker ? parsePs(ps).filter(r => /(^|\/)(docker|com\.docker\.cli)$/.test(r.comm)).map(r => r.pid) : []
    const topPids = buildSnapshot(base).snapshot.sections.flatMap(s => s.groups.flatMap(g => g.procs.map(p => p.pid)))
    if (topPids.length + dockerClients.length > 0) {
      const list = [...topPids, ...dockerClients].join(',')
      const [args, cwds, envs] = await Promise.all([
        run($, ['ps', '-o', 'pid=,etime=,args=', '-p', list]),
        run($, ['lsof', '-a', '-d', 'cwd', '-Fn', '-p', list]),
        run($, ['ps', '-E', '-ww', '-o', 'pid=,command=', '-p', list]),
      ])
      // The environment can hold secrets: only CLAUDE_PID is taken from it, and the rest is dropped here.
      base.claudePidByPid = claudePids(envs)
      for (const line of args.split('\n')) {
        const m = line.trim().match(/^(\d+)\s+(\S+)\s+(.*)$/)
        if (!m) continue
        base.argsByPid[Number(m[1])] = m[3]!
        const age = ageOf(m[2]!)
        if (age !== null) base.ageByPid[Number(m[1])] = age
      }
      let pid = 0
      for (const line of cwds.split('\n')) {
        if (line.startsWith('p')) pid = Number(line.slice(1))
        if (line.startsWith('n') && pid) base.cwdByPid[pid] = line.slice(1)
      }
    }

    const next = buildSnapshot(base)
    // Write then rename, so a session reading mid-write never sees half a file and drops the history.
    const temp = `${file}.${at}.tmp`
    await $.fs.write(temp, JSON.stringify(next))
    await run($, ['mv', '-f', temp, file])
    await publish($, next.snapshot)
  } finally {
    isTicking = false
  }
}

const settingsFile = () => `${home}/.claude/state/machine-load-settings.json`

async function saveRefreshSeconds($: Engine, seconds: number) {
  await update($, refreshSeconds, () => seconds)
  home ||= await run($, ['sh', '-c', 'printf %s "$HOME"'])
  const file = settingsFile()
  const temp = `${file}.${await $.clock.now()}.tmp`
  await $.fs.write(temp, JSON.stringify({ refreshSeconds: seconds }))
  await run($, ['mv', '-f', temp, file])
}

async function readDocker($: Engine): Promise<DockerInput | null> {
  const ps = await run($, ['docker', 'ps', '--format', '{{.ID}}|{{.Names}}|{{.Image}}|{{.Label "com.docker.compose.project.working_dir"}}'])
  const ids = ps.split('\n').map(line => line.split('|')[0]!).filter(Boolean)
  if (ids.length === 0) return null
  // Only these variables leave Docker: a container's other env may hold secrets.
  const env = '{{range .Config.Env}}{{$k := index (split . "=") 0}}{{if or (eq $k "CI_SHA") (eq $k "CI_BRANCH")}}{{.}};{{end}}{{end}}'
  const [stats, inspect, ...tops] = await Promise.all([
    run($, ['docker', 'stats', '--no-stream', '--format', '{{.ID}}|{{.CPUPerc}}|{{.MemUsage}}']),
    run($, ['docker', 'inspect', '--format', `{{.Id}}|{{.State.StartedAt}}|${env}`, ...ids]),
    ...ids.map(id => run($, ['docker', 'top', id, '-o', 'pid,pcpu,etime,args'])),
  ])

  return { ps, stats, inspect, topById: Object.fromEntries(ids.map((id, i) => [id, tops[i] ?? ''])) }
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    const wasCollapsed = (await $.store.get(METERS_COLLAPSED_KEY)) === true
    if (wasCollapsed !== (await read($, isMetersCollapsed))) await update($, isMetersCollapsed, () => wasCollapsed)
    const wasDiagnosisCollapsed = (await $.store.get(DIAGNOSIS_COLLAPSED_KEY)) === true
    if (wasDiagnosisCollapsed !== (await read($, isDiagnosisCollapsed))) await update($, isDiagnosisCollapsed, () => wasDiagnosisCollapsed)
    await $.command.register({ name: 'load', description: 'Show this Mac’s load and what is using it (`/load demo` toggles made-up data for screenshots)' })
    void $.ui.open({ id: PANE, title: 'Machine load' })
    const spent = (await $.session.usage().catch(() => undefined))?.cost?.usd
    if (spent !== undefined && (await read($, money)) === null) await update($, money, () => ({ total: spent, last: null }))
    void tick($)
    $.clock.every(TICK_MS, () => void tick($))

    return next(e)
  })

  on('turn.complete', async ($, e, next) => {
    // A subagent's cost is already in the session total the main turn reads.
    const total = e.agentId === undefined ? (await $.session.usage().catch(() => undefined))?.cost?.usd : undefined
    // A total below the last one means the engine started counting over.
    if (total !== undefined) await update($, money, m => ({ total, last: m && total >= m.total ? total - m.total : total }))
    return next(e)
  }).catch(($, e, next) => next(e))

  on('command.run', { command: 'load' }, async ($, e) => {
    if (e.args.trim() === 'demo') {
      const isOn = await update($, isDemo, wasOn => !wasOn)
      return { text: isOn ? 'Demo data on: made-up sessions, safe for screenshots. Run /load demo again to switch back.' : 'Demo data off: showing this Mac again.' }
    }
    await $.ui.open({ id: PANE, title: 'Machine load' })
    await update($, isDetailsOpen, () => true)
    await update($, view, openSorted)

    return { text: 'Machine load pane opened.' }
  })

  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    const snap = (await read($, isDemo)) ? DEMO_SNAPSHOT : await read($, snapshot)
    if (e.props.hasSurvey || !snap) return next(e)

    return loadBar($, $.ui.resolve(e), snap, await read($, money))
  })

  // The band stacks each mod's row; this re-lays it so the chip sits on the same line as the other rows.
  on('ui.render', { component: 'AbovePromptList' }, async ($, e, next) => {
    const others = e.props.rows.filter(row => row.plugin !== PLUGIN)
    const snap = (await read($, isDemo)) ? DEMO_SNAPSHOT : await read($, snapshot)
    if (!snap || others.length === e.props.rows.length || others.length === 0) return next(e)
    const elements = $.ui.resolve(e)
    const rest = await next({ ...e, props: { ...e.props, rows: others } })
    const { Box } = elements
    const { Svg } = elements as typeof elements & { Svg?: any }
    // Ponytail's expanded view is taller, which leaves room for a plot under the chip; any read failure means collapsed.
    const ponytail = (await (read as any)($, { plugin: 'ponytail', key: 'band' }).catch(() => undefined)) as
      | { details?: boolean }
      | undefined
    const hasPlot = ponytail?.details === true && Svg && snap.history.length > 1
    // Ponytail's row already shows the dollars.
    const mine = others.some(row => row.plugin === 'ponytail') ? chip($, elements, snap) : loadBar($, elements, snap, await read($, money))

    return (
      <Box flexDirection="row" alignItems="center" gap={1}>
        <Box flexDirection="column" alignItems="flex-start" flexShrink={0} gap={1}>
          {mine}
          {hasPlot && (
            <Svg source={chart(snap, 120, 32, false)} alt={`Load over the last half hour, now ${formatLoad(snap.load1)}`} width={120} height={32} />
          )}
        </Box>
        <Box flexGrow={1} flexShrink={1}>
          {rest}
        </Box>
      </Box>
    )
  })

  on('ui.render', { component: 'Pane', requestId: PANE }, async ($, e) => {
    const elements = $.ui.resolve(e)
    const { Box, Text, Button, Svg } = elements as typeof elements & { Svg?: any }
    const snap = (await read($, isDemo)) ? DEMO_SNAPSHOT : await read($, snapshot)
    if (!snap) return <Text dimColor>Measuring this Mac…</Text>

    const mood = verdict(snap.load1, snap.cores)
    const number = formatLoad(snap.load1)

    if (e.props.placement === 'widget') {
      return (
        <Box flexDirection="column" alignItems="center" padding={1}>
          <Text size="title" weight="semibold" tabular color={mood.tone}>
            {number}
          </Text>
          <Text size="caption" dimColor>
            load · {mood.word}
          </Text>
        </Box>
      )
    }

    const isOpen = await read($, isDetailsOpen)
    const slow = slowdown(snap.load1, snap.cores)
    const shape = await read($, view)
    // Keys the pane by what is open: without a remount the desktop app snapped scroll to the top after sections were closed and reopened.
    const layout = [isOpen, shape.isOpenByDefault, ...shape.flipped, await read($, isMetersCollapsed), await read($, isIdleCollapsed), await read($, isDiagnosisCollapsed)].join('|')
    const { Select } = elements as typeof elements & { Select?: any }

    return (
      <Box key={layout} flexDirection="column" gap={1}>
        <Box flexDirection="row" alignItems="flex-start" gap={1}>
          {/* The readout wraps inside its own box, so when it runs into the dropdown the slowdown drops under the number while the dropdown stays put. */}
          <Box flexDirection="row" flexWrap="wrap" alignItems="flex-end" columnGap={1} flexGrow={1} flexShrink={1} minWidth={0}>
            <Text size="title" weight="semibold" tabular color={mood.tone}>
              {number}
            </Text>
            <Text weight="medium" color={mood.tone}>
              {mood.word}
            </Text>
            <Text weight="medium" color={mood.tone} tabular>
              {slow.headline}
            </Text>
          </Box>
          {Select && (
            <Box flexShrink={0}>
              <Select
                key="refresh"
                label="Refresh"
                options={REFRESH_CHOICES.map(n => ({ value: String(n), label: `${n} s` }))}
                value={String(await read($, refreshSeconds))}
                onSelect={(value: string) => void saveRefreshSeconds($, Number(value))}
              />
            </Box>
          )}
        </Box>
        {slow.example && (
          <Text dimColor tabular>
            {slow.example}
          </Text>
        )}
        <Text dimColor tabular>
          5 min {formatLoad(snap.load5)} · 15 min {formatLoad(snap.load15)}
        </Text>
        <Text>{explain(snap.cores)}</Text>
        {meters($, elements, snap, await read($, isMetersCollapsed), await read($, pendingStop), await read($, isDiagnosisCollapsed))}
        {idleBox($, elements, snap, await read($, pendingStop), await read($, isIdleCollapsed), await read($, checkedPids), await read($, isBulkStopPending), (await read($, range)).isOn)}
        {Svg && snap.history.length > 1 && (
          <Svg
            source={chart(snap)}
            alt={`Load over the last ${Math.round((snap.at - snap.history[0]!.at) / 60000)} minutes, now ${number}, against ${snap.cores} cores`}
            width={340}
            height={96}
          />
        )}
        <Button
          key={isOpen ? 'details:open' : 'details'}
          label={isOpen ? 'Hide details' : 'What is using it?'}
          variant="secondary"
          onPress={async () => {
            const willOpen = !isOpen
            await update($, isDetailsOpen, () => willOpen)
            if (willOpen) await update($, view, openSorted)
          }}
        />
        {isOpen && snap.cpuPct === null && <Text dimColor>Measuring per-program use; ready after the next sample.</Text>}
        {isOpen && snap.cpuPct !== null && details($, elements, snap, await read($, view))}
        {isOpen && (
          <Text size="caption" dimColor>
            CPU % is a share of one core (100% = one core fully busy; {snap.cores * 100}% = the whole Mac). Docker rows
            show the CI containers and databases inside Docker&apos;s VM, so their CPU is also part of the Docker row. Fan speed needs
            admin rights on Apple Silicon, so it is not shown.
          </Text>
        )}
      </Box>
    )
  })
}

const BAR_W = 110
const TONE_FILL: Record<Tone, [light: string, dark: string]> = {
  success: ['#2f9e5b', '#4cc38a'],
  warning: ['#c98a12', '#e5b341'],
  error: ['#d64545', '#f07070'],
}

// `system` is drawn as a lighter second segment so "busy" and "busy with macOS itself" read on one bar.
function bar(value: number | null, tone: Tone, system = 0): string {
  const [light, dark] = TONE_FILL[tone]
  const filled = Math.max(0, Math.min(100, value ?? 0))
  const own = Math.max(0, filled - system)
  const w = (share: number) => ((share / 100) * BAR_W).toFixed(1)
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${BAR_W} 6" width="${BAR_W}" height="6">
<style>.t{fill:#e3e5e8}.f{fill:${light}}@media (prefers-color-scheme: dark){.t{fill:#3a3f47}.f{fill:${dark}}}</style>
<rect class="t" width="${BAR_W}" height="6" rx="3"/>
<rect class="f" width="${w(own)}" height="6" rx="3"/>
${system > 0 ? `<rect class="f" opacity="0.45" x="${w(own)}" width="${w(Math.min(system, filled))}" height="6"/>` : ''}
</svg>`
}

// A tile cannot be pressed as a whole (only a Button is), so its header row is the one wide press target, at the top where a tall tile never hides it.
// The hover colors the whole tile's border, which reads the same way.
// Trailing no-break spaces stretch a header Button toward the tile's width, so more of the top row answers a click.
const HEADER_CHARS = 44
const wide = (label: string) => label + '\u00a0'.repeat(Math.max(0, HEADER_CHARS - label.length))
const HOVER_BORDER = { borderColor: 'suggestion' } as const

function meters($: Engine, elements: ReturnType<Engine['ui']['resolve']>, snap: Snapshot, isCollapsed: boolean, pending: number | null, isDiagnosisCollapsed: boolean) {
  const { Box, Text, Button, Svg } = elements as typeof elements & { Svg?: any }
  const toggle = async () => {
    await update($, isMetersCollapsed, () => !isCollapsed)
    await $.store.set(METERS_COLLAPSED_KEY, !isCollapsed)
  }
  const found = diagnoseSystem(snap)
  const system = snap.cpuSystemPct ?? null
  const used = snap.memFreePct === null ? null : 100 - snap.memFreePct
  const rows = [
    {
      key: 'cpu',
      label: 'Processor',
      value: snap.cpuPct,
      tone: severity(snap.cpuPct, 70, 90),
      system: system ?? 0,
      note: snap.cpuPct !== null && system !== null ? `${Math.round(snap.cpuPct - system)}% programs, ${Math.round(system)}% macOS itself` : 'busy across all cores',
    },
    { key: 'mem', label: 'Memory', value: used, tone: severity(used, 75, 90), system: 0, note: `${pct(snap.memFreePct)} free` },
    { key: 'gpu', label: 'Graphics', value: snap.gpuPct, tone: severity(snap.gpuPct, 70, 90), system: 0, note: 'graphics chip busy' },
  ]
  const worst = rows.find(r => r.tone === 'error')?.tone ?? rows.find(r => r.tone === 'warning')?.tone
  const figure = (r: (typeof rows)[number]) => (
    <Text key={`${r.key}-pct`} weight="semibold" tabular color={r.tone === 'success' ? undefined : r.tone}>
      {pct(r.value)}
    </Text>
  )
  // Shown at the right of the header, so a squeezed Mac is visible while the tile is closed.
  const alert = found && (
    <Text key="meters-alert" color="warning" weight="semibold">
      ⚠
    </Text>
  )

  // A Button holds only text, so the collapsed summary is one Button and the open box keeps its bars outside it.
  if (isCollapsed) {
    return (
      <Box key="meters" borderStyle="round" borderColor={worst} hover={HOVER_BORDER} paddingX={1} flexDirection="row" alignItems="center" justifyContent="space-between" columnGap={1}>
        {/* No label: a desktop draws the label, so an explicit one replaced the figures. */}
        <Button key={isCollapsed ? 'meters-toggle:shut' : 'meters-toggle'} plain onPress={toggle}>
          {['▸ ', ...rows.flatMap((r, i) => [i > 0 ? '   ' : '', `${r.label} `, figure(r)]), '\u00a0'.repeat(4)]}
        </Button>
        {alert}
      </Box>
    )
  }

  return (
    <Box key="meters" flexDirection="column" gap={1} borderStyle="round" borderColor={worst} hover={HOVER_BORDER} paddingX={1}>
      <Box flexDirection="row" alignItems="center" justifyContent="space-between" columnGap={1}>
        <Button key={isCollapsed ? 'meters-toggle:shut' : 'meters-toggle'} plain label={wide('▾ This Mac')} onPress={toggle} />
        {alert}
      </Box>
      {rows.map(r => (
        <Box key={r.key} flexDirection="row" alignItems="center" columnGap={1}>
          <Box flexDirection="column" flexGrow={1} flexShrink={1} minWidth={0}>
            <Text weight="medium">{r.label}</Text>
            <Text size="caption" dimColor tabular>
              {r.note}
            </Text>
          </Box>
          {figure(r)}
          {Svg && <Svg source={bar(r.value, r.tone, r.system)} alt={`${r.label} ${pct(r.value)}`} width={BAR_W} height={6} />}
        </Box>
      ))}
      <Text size="caption" dimColor tabular>
        {snap.cores} cores, {snap.runnable} programs running right now
      </Text>
      {found && memorySection($, elements, snap, found, pending, isDiagnosisCollapsed)}
    </Box>
  )
}

function chart(snap: Snapshot, w = 340, h = 96, hasLabel = true): string {
  const pad = 4
  const first = snap.history[0]!.at
  const span = Math.max(1, snap.at - first)
  const top = Math.max(snap.cores * 1.2, ...snap.history.map(p => p.load)) * 1.05
  const x = (at: number) => pad + ((at - first) / span) * (w - pad * 2)
  const y = (load: number) => h - pad - (load / top) * (h - pad * 2)
  const points = snap.history.map(p => `${x(p.at).toFixed(1)},${y(p.load).toFixed(1)}`).join(' ')
  const coreY = y(snap.cores).toFixed(1)

  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${w} ${h}" width="${w}" height="${h}">
<style>
.line{fill:none;stroke:#3b6fd4;stroke-width:1.5}
.cap{stroke:#8a8f98;stroke-dasharray:3 3;stroke-width:1}
.lab{fill:#6b7079;font:11px -apple-system,system-ui,sans-serif}
@media (prefers-color-scheme: dark){.line{stroke:#7aa2f7}.cap{stroke:#5c6270}.lab{fill:#9aa0aa}}
</style>
<line class="cap" x1="${pad}" x2="${w - pad}" y1="${coreY}" y2="${coreY}"/>
${hasLabel ? `<text class="lab" x="${w - pad}" y="${Number(coreY) - 4}" text-anchor="end">${snap.cores} cores = full</text>` : ''}
<polyline class="line" points="${points}"/>
</svg>`
}

function chip($: Engine, { Box, Text, Button }: ReturnType<Engine['ui']['resolve']>, snap: Snapshot) {
  return (
    <Box key="machine-load-chip" flexDirection="row" alignItems="center" flexShrink={0}>
      <Text color={verdict(snap.load1, snap.cores).tone}>●</Text>
      <Button
        key="machine-load-open"
        label={`Load ${formatLoad(snap.load1)}`}
        plain
        onPress={() => $.ui.open({ id: PANE, title: 'Machine load' })}
      />
    </Box>
  )
}

// A chip, a memory stick and a screen; a terminal has no Svg and keeps the words.
const ICONS = {
  Processor: '<rect x="4" y="4" width="8" height="8" rx="1"/><path d="M6 1.5V4M10 1.5V4M6 12v2.5M10 12v2.5M1.5 6H4M1.5 10H4M12 6h2.5M12 10h2.5"/>',
  Memory: '<rect x="1.5" y="4.5" width="13" height="6" rx="1"/><path d="M4.5 6.5v2M8 6.5v2M11.5 6.5v2M3.5 10.5V13M6.5 10.5V13M9.5 10.5V13M12.5 10.5V13"/>',
  Graphics: '<rect x="1.5" y="2.5" width="13" height="8.5" rx="1"/><path d="M8 11v2.5M5 13.5h6"/>',
}

const icon = (label: keyof typeof ICONS) => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16" width="14" height="14">
<style>g{fill:none;stroke:#6b7079;stroke-width:1.3;stroke-linecap:round}@media (prefers-color-scheme: dark){g{stroke:#9aa0aa}}</style>
<g>${ICONS[label]}</g>
</svg>`

function loadBar($: Engine, elements: ReturnType<Engine['ui']['resolve']>, snap: Snapshot, cost: Money | null) {
  const { Box, Text } = elements
  const { Svg } = elements as typeof elements & { Svg?: any }
  const used = snap.memFreePct === null ? null : 100 - snap.memFreePct
  const figures = [
    ['Processor', snap.cpuPct, severity(snap.cpuPct, 70, 90)],
    ['Memory', used, severity(used, 75, 90)],
    ['Graphics', snap.gpuPct, severity(snap.gpuPct, 70, 90)],
  ] as const
  return (
    <Box key="machine-load-bar" flexDirection="row" alignItems="center" gap={2}>
      {chip($, elements, snap)}
      {Svg && snap.history.length > 1 && (
        <Svg source={chart(snap, 90, 18, false)} alt={`Load over the last half hour, now ${formatLoad(snap.load1)}`} width={90} height={18} />
      )}
      {figures.map(([label, value, tone]) => (
        <Box key={label} flexDirection="row" alignItems="center" columnGap={1}>
          {Svg ? <Svg source={icon(label)} alt={label} width={14} height={14} /> : <Text dimColor>{label}</Text>}
          <Text tabular color={tone === 'success' ? undefined : tone}>{pct(value)}</Text>
        </Box>
      ))}
      {typeof cost?.total === 'number' && <Text>${cost.total.toFixed(2)}</Text>}
      {typeof cost?.last === 'number' && <Text dimColor>last ${cost.last.toFixed(2)}</Text>}
    </Box>
  )
}

// Ends one program, only on a second press, and only if it is still the one that was listed.
async function stopProcess($: Engine, snap: Snapshot, pid: number, label: string) {
  const stillListed = snap.sections.some(section => section.key !== 'system' && section.groups.some(g => g.procs.some(p => p.pid === pid && p.label === label)))
  await update($, pendingStop, () => null)
  if (!stillListed) return
  await run($, ['kill', '-TERM', String(pid)])
  $.ui.toast(`Asked ${label} to stop. The load meter updates on the next sample.`)
}

// Ends one idle session's program, only on a second press, and only if it is still the idle one that was listed.
async function stopSession($: Engine, snap: Snapshot, pid: number, name: string) {
  const stillIdle = (snap.idleSessions ?? []).some(s => s.pid === pid && s.name === name)
  await update($, pendingStop, () => null)
  if (!stillIdle) return
  await run($, ['kill', '-TERM', String(pid)])
  $.ui.toast(`Asked "${name}" to stop. Its history is kept; send it a message to pick it up again.`)
}

const formatIdle = (sec: number) => (sec >= 86400 ? `${Math.floor(sec / 86400)} d ${Math.floor((sec % 86400) / 3600)} h` : sec >= 3600 ? `${Math.floor(sec / 3600)} h ${Math.floor((sec % 3600) / 60)} min` : `${Math.floor(sec / 60)} min`)

async function setChecked($: Engine, pids: number[]) {
  await update($, checkedPids, () => pids)
  await update($, isBulkStopPending, () => false)
}

async function tickOne($: Engine, order: number[], ticked: number[], pid: number) {
  const { isOn, anchor } = await read($, range)
  const isTicking = !ticked.includes(pid)
  const from = anchor === null ? -1 : order.indexOf(anchor)
  const isRange = isOn && from >= 0 && anchor !== pid
  const to = order.indexOf(pid)
  const hit = isRange ? order.slice(Math.min(from, to), Math.max(from, to) + 1) : [pid]
  await setChecked($, order.filter(p => (hit.includes(p) ? isTicking : ticked.includes(p))))
  if (isOn) await update($, range, () => ({ isOn: !isRange, anchor: isRange ? null : pid }))
}

async function stopChecked($: Engine, snap: Snapshot, pids: number[]) {
  const sessions = (snap.idleSessions ?? []).filter(s => pids.includes(s.pid))
  await setChecked($, [])
  for (const s of sessions) await run($, ['kill', '-TERM', String(s.pid)])
  if (sessions.length) $.ui.toast(`Asked ${sessions.length} idle session${sessions.length === 1 ? '' : 's'} to stop. Their history is kept.`)
}

function idleBox($: Engine, elements: ReturnType<Engine['ui']['resolve']>, snap: Snapshot, pending: number | null, isCollapsed: boolean, checked: number[], isBulkPending: boolean, isRangeOn: boolean) {
  const idle = snap.idleSessions ?? []
  const chats = snap.codexChats ?? []
  const ticked = idle.filter(s => checked.includes(s.pid)).map(s => s.pid)
  const isAllTicked = idle.length > 0 && ticked.length === idle.length
  if (idle.length === 0 && chats.length === 0) return null
  const { Box, Text, Button } = elements
  const freeGb = idle.reduce((sum, s) => sum + s.memMb, 0) / 1024
  const headline = idle.length > 0 ? `${idle.length} idle Claude sessions hold ${freeGb.toFixed(1)} GB` : `${chats.length} recent Codex chats`
  const toggle = () => update($, isIdleCollapsed, () => !isCollapsed)
  return (
    <Box key="idle-sessions" flexDirection="column" gap={1} borderStyle="round" hover={HOVER_BORDER} paddingX={1}>
      <Button key={isCollapsed ? 'idle-toggle:shut' : 'idle-toggle'} plain label={wide(`${isCollapsed ? '▸' : '▾'} ${headline}`)} onPress={toggle} />
      {!isCollapsed && idle.length > 0 && (
        <Text size="caption" dimColor>
          Each open session keeps a program running. Stopping one frees its memory and keeps its history; sending it a message starts it again.
        </Text>
      )}
      {!isCollapsed && idle.length > 0 && (
        <Box key="idle-bulk" flexDirection="row" alignItems="center" justifyContent="space-between" columnGap={1}>
          <Box flexDirection="row" alignItems="center" columnGap={1}>
            <Button key="check-all" plain label={`${isAllTicked ? '☑' : '☐'} Select all`} onPress={() => setChecked($, isAllTicked ? [] : idle.map(s => s.pid))} />
            <Button key="check-range" variant={isRangeOn ? 'primary' : 'secondary'} label={isRangeOn ? 'Range: tick two' : 'Range'} onPress={() => update($, range, () => ({ isOn: !isRangeOn, anchor: null }))} />
          </Box>
          {ticked.length > 0 && (
            <Button
              key="stop-checked"
              variant="secondary"
              label={isBulkPending ? `Press again to stop ${ticked.length}` : `Stop checked (${ticked.length})`}
              onPress={async () => (isBulkPending ? stopChecked($, snap, ticked) : update($, isBulkStopPending, () => true))}
            />
          )}
        </Box>
      )}
      {!isCollapsed &&
        idle.map(session => (
          <Box key={`idle-${session.pid}`} flexDirection="row" alignItems="center" justifyContent="space-between" columnGap={1}>
            <Button
              key={`check-${session.pid}`}
              plain
              label={ticked.includes(session.pid) ? '☑' : '☐'}
              onPress={() => tickOne($, idle.map(s => s.pid), ticked, session.pid)}
            />
            <Box flexDirection="column" flexGrow={1} flexShrink={1} minWidth={0}>
              <Text>{session.name}</Text>
              <Text size="caption" dimColor tabular>
                {session.folder} · idle {formatIdle(session.idleSec)} · {session.memMb} MB
              </Text>
            </Box>
            <Button
              key={`stop-session-${session.pid}`}
              variant="secondary"
              label={pending === session.pid ? 'Press again to stop' : 'Stop'}
              onPress={async () => (pending === session.pid ? stopSession($, snap, session.pid, session.name) : update($, pendingStop, () => session.pid))}
            />
          </Box>
        ))}
      {!isCollapsed && chats.length > 0 && (
        <Box key="codex-chats" flexDirection="column">
          <Text weight="medium">Codex chats</Text>
          <Text size="caption" dimColor>
            Saved chats with no program of their own, so there is nothing to stop.
          </Text>
          {chats.map(chat => (
            <Text key={`codex-${chat.id}`} size="caption" tabular>
              {chat.name} · last used {formatIdle(chat.idleSec)} ago
            </Text>
          ))}
        </Box>
      )}
    </Box>
  )
}

function memorySection($: Engine, elements: ReturnType<Engine['ui']['resolve']>, snap: Snapshot, found: NonNullable<ReturnType<typeof diagnoseSystem>>, pending: number | null, isCollapsed: boolean) {
  const { Box, Text, Button } = elements
  const toggle = async () => {
    await update($, isDiagnosisCollapsed, () => !isCollapsed)
    await $.store.set(DIAGNOSIS_COLLAPSED_KEY, !isCollapsed)
  }
  return (
    <Box key="diagnosis" flexDirection="column" gap={1} borderStyle="round" paddingX={1} hover={HOVER_BORDER}>
      <Button key={isCollapsed ? 'diagnosis-toggle:shut' : 'diagnosis-toggle'} plain label={wide(`${isCollapsed ? '▸' : '▾'} ${found.headline}`)} onPress={toggle} />
      {!isCollapsed && (
        <Text size="caption" dimColor>
          {found.detail}
        </Text>
      )}
      {!isCollapsed &&
        found.holders.map(holder => (
          <Box key={`holder-${holder.pid}`} flexDirection="row" alignItems="center" justifyContent="space-between" columnGap={1}>
            <Box flexDirection="column" flexGrow={1} flexShrink={1} minWidth={0}>
              <Text>{holder.label}</Text>
              <Text size="caption" dimColor tabular>
                {holder.session} · {(holder.memMb / 1024).toFixed(1)} GB
              </Text>
            </Box>
            {holder.isStoppable && (
              <Button
                key={`stop-${holder.pid}`}
                variant="secondary"
                label={pending === holder.pid ? 'Press again to stop' : 'Stop'}
                onPress={async () => (pending === holder.pid ? stopProcess($, snap, holder.pid, holder.label) : update($, pendingStop, () => holder.pid))}
              />
            )}
          </Box>
        ))}
    </Box>
  )
}
