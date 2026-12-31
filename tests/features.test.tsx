import { expect, mock, test } from 'claude-code/testing'

const HOME = '/Users/tester'
const SETTINGS = `${HOME}/.claude/state/machine-load-settings.json`
const row = (key: string, label: string, cpu: number) => ({ key, pid: 1, label, folder: null, cpu, memMb: 10, ageSec: 60, containers: [] })
const SNAP = {
  at: 60_000, load1: 18.4, load5: 10, load15: 8, cores: 10, cpuPct: 50, cpuSystemPct: 20, gpuPct: 10, memFreePct: 60, runnable: 20,
  history: [{ at: 0, load: 5 }, { at: 60_000, load: 18.4 }],
  sections: [
    { key: 'sessions', title: 'Claude sessions', cpu: 90, groups: [
      { key: 's1', title: 'Billing API', cpu: 60, procs: [row('p1', 'Jest test worker', 60)], containers: [] },
      { key: 's2', title: 'Mobile release', cpu: 30, procs: [row('p2', 'Next.js dev server', 30)], containers: [] },
    ] },
  ],
}
const PANE = {
  plugin: 'machine-load', component: 'Pane', requestId: 'machine-load',
  props: { title: 'Machine load', isFocused: false, bodyColumns: 80, placement: 'dock', scroll: { offset: 0, bodyRows: 60 }, view: {} },
} as const

function seed(on: any, snap: object = SNAP) {
  on('state.get', { plugin: 'machine-load', key: 'snapshot' }, () => ({ value: { value: { shape: 'snapshot-2', value: snap }, version: 1 } }))
}
const ran = (stdout: string) => ({ value: { exitCode: 0, stdout, stderr: '', isStdoutTruncated: false, isStderrTruncated: false } })
const texts = async (ui: any) => (await ui.findAll({ type: 'Text' })).map((t: any) => t.text).join('\n')
const charts = async (ui: any) => (await ui.findAll({ type: 'Svg' } as any)).filter((s: any) => s.props.alt.startsWith('Load over'))
const bars = async (ui: any): Promise<any[]> => (await ui.findAll({ type: 'Svg' } as any)).filter((s: any) => /^(Processor|Memory|Graphics) /.test(s.props.alt))
const meterBox = async (ui: any) => (await ui.findAll({ type: 'Box' } as any)).filter((b: any) => b.props.borderStyle === 'round' && b.key !== 'diagnosis' && b.key !== 'idle-sessions')
function store(on: any, entries: Record<string, unknown> = {}) {
  on('store.get', (_: unknown, e: { key: string }) => ({ value: entries[e.key] }))
  on('store.set', (_: unknown, e: { key: string; value: unknown }) => {
    entries[e.key] = e.value
    return { value: undefined }
  })
  return entries
}
const buttons = async (ui: any) => (await ui.findAll({ type: 'Button' })).map((b: any) => String(b.props.label).replace(/\u00a0+$/, ''))

test('the header shows the load, its verdict, the slowdown and the 5 and 15 minute averages', async ($, on) => {
  seed(on)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' } as any)
  const all = await texts(ui)
  expect(all.includes('18.4')).toBe(true)
  expect(all.includes('Overloaded')).toBe(true)
  expect(all.includes('84% slower')).toBe(true)
  expect(all.includes('(a 5-min job takes 9 min)')).toBe(true)
  expect(all.includes('5 min 10.0 · 15 min 8.0')).toBe(true)
  expect((await charts(ui)).length).toBe(1)
  await ui.unmount()
})

test('a calm Mac says No slowdown and has no example line', async ($, on) => {
  seed(on, { ...SNAP, load1: 3 })
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' } as any)
  const all = await texts(ui)
  expect(all.includes('No slowdown')).toBe(true)
  expect(all.includes('5-min job')).toBe(false)
  await ui.unmount()
})

test('the chart waits for a second point of history', async ($, on) => {
  seed(on, { ...SNAP, history: [{ at: 0, load: 5 }] })
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' } as any)
  expect((await charts(ui)).length).toBe(0)
  await ui.unmount()
})

test('the widget shows only the number and the word', async ($, on) => {
  seed(on)
  const ui = await $.ui.mount({ ...PANE, props: { ...PANE.props, placement: 'widget' }, surface: 'desktop' } as any)
  expect(await texts(ui)).toBe('18.4\nload · Overloaded')
  await ui.unmount()
})

test('the chip opens the pane', async ($, on) => {
  seed(on)
  const opened: string[] = []
  on('ui.open', (_: unknown, e: { id: string }) => {
    opened.push(e.id)
    return { value: { isPlaced: true } }
  })
  const ui = await $.ui.mount({ plugin: 'machine-load', component: 'AbovePrompt', surface: 'desktop', props: { hasSurvey: false } } as any)
  expect((await buttons(ui)).includes('Load 18.4')).toBe(true)
  await ui.press({ key: 'machine-load-open' } as any)
  expect(opened).toEqual(['machine-load'])
  await ui.unmount()
})

test('the details button opens and hides the table and its footer note', async ($, on) => {
  seed(on)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' } as any)
  expect((await buttons(ui)).includes('What is using it?')).toBe(true)
  expect((await texts(ui)).includes('share of one core')).toBe(false)
  await ui.press({ key: 'details' } as any)
  expect((await buttons(ui)).includes('Hide details')).toBe(true)
  expect((await texts(ui)).includes('share of one core')).toBe(true)
  await ui.press({ key: 'details:open' } as any)
  expect((await buttons(ui)).includes('▾ Billing API')).toBe(false)
  await ui.unmount()
})

test('before the first per-program sample the details say they are measuring', async ($, on) => {
  seed(on, { ...SNAP, cpuPct: null })
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' } as any)
  await ui.press({ key: 'details' } as any)
  expect((await texts(ui)).includes('Measuring per-program use; ready after the next sample.')).toBe(true)
  expect((await ui.find({ type: 'Input', key: 'search' } as any)) === undefined).toBe(true)
  await ui.unmount()
})

test('each column header sorts by it, and a second press reverses it', async ($, on) => {
  seed(on)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' } as any)
  await ui.press({ key: 'details' } as any)
  const order = async () => (await buttons(ui)).filter((l: string) => l === '▾ Billing API' || l === '▾ Mobile release')
  await ui.press({ key: 'sort-name' } as any)
  expect((await buttons(ui)).includes('Name ↑')).toBe(true)
  expect(await order()).toEqual(['▾ Billing API', '▾ Mobile release'])
  await ui.press({ key: 'sort-name:asc' } as any)
  expect((await buttons(ui)).includes('Name ↓')).toBe(true)
  expect(await order()).toEqual(['▾ Mobile release', '▾ Billing API'])
  for (const [key, label] of [['sort-age', 'Running ↓'], ['sort-mem', 'Memory ↓'], ['sort-cpu', 'CPU ↓']]) {
    await ui.press({ key } as any)
    expect((await buttons(ui)).includes(label!)).toBe(true)
  }
  await ui.unmount()
})

test('a search with no hits says so', async ($, on) => {
  seed(on)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' } as any)
  await ui.press({ key: 'details' } as any)
  expect(/^1m$/m.test(await texts(ui))).toBe(true)
  expect(/^10 MB$/m.test(await texts(ui))).toBe(true)
  await ui.input({ key: 'search', text: 'zzz', kind: 'change' } as any)
  expect((await texts(ui)).includes('Nothing running matches')).toBe(true)
  await ui.unmount()
})

test('picking a refresh interval saves it to the file the Mac app reads', async ($, on) => {
  seed(on)
  mock.clock(on, { now: 123 })
  const files: Record<string, string> = {}
  on('process.run', (_: unknown, e: { readonly argv: readonly string[] }) => {
    if (e.argv[0] === 'sh') return ran(HOME)
    if (e.argv[0] === 'mv') {
      files[e.argv[3]!] = files[e.argv[2]!]!
      delete files[e.argv[2]!]
    }
    return ran('')
  })
  on('fs.write', (_: unknown, e: { path: string; text: string }) => {
    files[e.path] = e.text
    return { value: undefined }
  })
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' } as any)
  const picker = (await ui.find({ type: 'Select', key: 'refresh' } as any)) as any
  expect(picker.props.options.map((o: any) => o.value)).toEqual(['5', '10', '30', '60'])
  expect(picker.props.value).toBe('10')
  await ui.select({ key: 'refresh', value: '30' } as any)
  expect(JSON.parse(files[SETTINGS]!)).toEqual({ refreshSeconds: 30 })
  expect(Object.keys(files)).toEqual([SETTINGS])
  expect(((await ui.find({ type: 'Select', key: 'refresh' } as any)) as any).props.value).toBe('30')
  await ui.unmount()
})

test('/load opens the pane with the table showing, sorted by CPU', async ($, on) => {
  seed(on)
  const opened: string[] = []
  on('command.register', () => ({ value: { command: 'load' } }))
  on('ui.open', (_: unknown, e: { id: string }) => {
    opened.push(e.id)
    return { value: { isPlaced: true } }
  })
  const result = await $.command.run({ command: 'load', args: '' } as any)
  expect((result as any)?.text).toBe('Machine load pane opened.')
  expect(opened).toEqual(['machine-load'])
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' } as any)
  const labels = await buttons(ui)
  expect(labels.includes('Hide details')).toBe(true)
  expect(labels.includes('CPU ↓')).toBe(true)
  await ui.unmount()
})

test('the meters show processor, memory and graphics with bars colored by how stretched each is', async ($, on) => {
  seed(on)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' } as any)
  const all = await texts(ui)
  for (const line of ['Processor', '30% programs, 20% macOS itself', 'Memory', '60% free', 'Graphics', '10 cores, 20 programs running right now']) {
    expect(all.includes(line)).toBe(true)
  }

  expect((await bars(ui)).map((s: any) => s.props.alt)).toEqual(['Processor 50%', 'Memory 40%', 'Graphics 10%'])
  expect((await bars(ui)).every((s: any) => s.props.source.includes('#2f9e5b'))).toBe(true)
  expect((await meterBox(ui)).map((b: any) => b.props.borderColor)).toEqual([undefined])
  await ui.unmount()
})

test('a stretched meter turns amber or red and the box border takes the worst color', async ($, on) => {
  seed(on, { ...SNAP, cpuPct: 97, cpuSystemPct: 50, memFreePct: 20 })
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' } as any)
  const all = await texts(ui)
  expect(all.includes('47% programs, 50% macOS itself')).toBe(true)
  const [cpu, mem] = await bars(ui)
  expect(cpu.props.source.includes('#d64545') && cpu.props.source.includes('opacity="0.45"')).toBe(true)
  expect(mem.props.source.includes('#c98a12')).toBe(true)
  expect((await meterBox(ui)).map((b: any) => b.props.borderColor)).toEqual(['error'])
  await ui.unmount()
})

test('the meter box collapses to one line of colored figures and back, and remembers it', async ($, on) => {
  const saved = store(on)
  seed(on, { ...SNAP, cpuPct: 97, cpuSystemPct: 50 })
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' } as any)
  expect((await bars(ui)).length).toBe(3)
  await ui.press({ key: 'meters-toggle' } as any)

  expect((await bars(ui)).length).toBe(0)
  const summary = (await ui.find({ type: 'Button', key: 'meters-toggle:shut' } as any)) as any
  // The desktop draws a Button's label; with no label of our own it is the figures themselves.
  expect(summary.props.label).toBe('▸ Processor 97%   Memory 40%   Graphics 10%\u00a0\u00a0\u00a0\u00a0')
  const figures = (await ui.findAll({ type: 'Text' })).filter((t: any) => /^\d+%$/.test(t.text)).map((t: any) => [t.text, t.props.color])
  expect(figures).toEqual([['97%', 'error'], ['40%', undefined], ['10%', undefined]])
  expect((await meterBox(ui)).map((b: any) => b.props.borderColor)).toEqual(['error'])
  expect(saved.isMetersCollapsed).toBe(true)

  await ui.press({ key: 'meters-toggle:shut' } as any)
  expect((await bars(ui)).length).toBe(3)
  expect(saved.isMetersCollapsed).toBe(false)
  await ui.unmount()
})

test('a new session opens the meter box the way it was last left', async ($, on) => {
  store(on, { isMetersCollapsed: true })
  mock.clock(on, { now: 123 })
  on('session.start', (_: unknown, e: { cwd: string }) => ({ cwd: e.cwd }))
  seed(on)
  on('command.register', () => ({ value: { command: 'load' } }))
  on('ui.open', () => ({ value: { isPlaced: true } }))
  on('process.run', () => ran(''))
  await $.session.start({ cwd: '/repo', surface: 'desktop', isInteractive: true })
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' } as any)
  expect((await bars(ui)).length).toBe(0)
  expect((await ui.find({ type: 'Button', key: 'meters-toggle:shut' } as any)) !== undefined).toBe(true)
  await ui.unmount()
})

test('system CPU above program CPU explains itself, and Stop needs a second press', async ($, on) => {
  const saved = store(on)
  const base = { at: 1, load1: 18, load5: 10, load15: 8, cores: 10, cpuPct: 90, cpuSystemPct: 70, gpuPct: 5, memFreePct: 50, runnable: 20, history: [], compressedGb: 25, memTotalGb: 64 }
  const row = { key: 'p9', pid: 9, label: 'Jest test worker', folder: null, cpu: 5, memMb: 4096, ageSec: 60, containers: [] }
  const snap = { ...base, sections: [{ key: 'sessions', title: 'Claude sessions', cpu: 5, groups: [{ key: 's1', title: 'Billing API', cpu: 5, procs: [row], containers: [] }] }] }
  on('state.get', { plugin: 'machine-load', key: 'snapshot' }, () => ({ value: { value: { shape: 'snapshot-2', value: snap }, version: 1 } }))
  const ui = await $.ui.mount({ plugin: 'machine-load', component: 'Pane', requestId: 'machine-load', surface: 'desktop', props: { title: 'Machine load', isFocused: false, bodyColumns: 80, placement: 'dock', scroll: { offset: 0, bodyRows: 60 }, view: {} } } as any)
  const labels = async () => (await ui.findAll({ type: 'Button' } as any)).map((b: any) => String(b.props.label).replace(/\u00a0+$/, ''))
  expect((await labels()).includes('▾ macOS is busy squeezing memory')).toBe(true)
  expect((await labels()).includes('Stop')).toBe(true)
  await ui.press({ key: 'stop-9' } as any)
  expect((await labels()).includes('Press again to stop')).toBe(true)
  await ui.press({ key: 'diagnosis-toggle' } as any)
  expect((await labels()).includes('▸ macOS is busy squeezing memory')).toBe(true)
  expect((await labels()).some((l: string) => l.includes('stop') || l === 'Stop')).toBe(false)
  await ui.press({ key: 'diagnosis-toggle:shut' } as any)
  expect((await labels()).includes('▾ macOS is busy squeezing memory')).toBe(true)
  expect((await labels()).includes('Collapse')).toBe(false)

  await ui.press({ key: 'meters-toggle' } as any)
  expect(await ui.find({ type: 'Text', text: '⚠' } as any)).toBeDefined()
  await ui.unmount()
})

test('idle sessions are listed with how long they have been idle, and Stop needs a second press', async ($, on) => {
  store(on)
  const snap = { ...SNAP, idleSessions: [{ pid: 77, name: 'Old plan', folder: 'pepper', idleSec: 13 * 3600, memMb: 400 }] }
  seed(on, snap)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' } as any)
  const labels = async () => (await ui.findAll({ type: 'Button' } as any)).map((b: any) => String(b.props.label).replace(/\u00a0+$/, ''))
  expect((await labels()).includes('▾ 1 idle Claude sessions hold 0.4 GB')).toBe(true)
  expect(await ui.find({ type: 'Text', text: /pepper · idle 13 h 0 min · 400 MB/ } as any)).toBeDefined()
  await ui.press({ key: 'stop-session-77' } as any)
  expect((await labels()).includes('Press again to stop')).toBe(true)
  await ui.press({ key: 'idle-toggle' } as any)
  expect((await labels()).includes('▸ 1 idle Claude sessions hold 0.4 GB')).toBe(true)
  await ui.unmount()
})

test('recent Codex chats are listed with when they were last used, with no Stop', async ($, on) => {
  store(on)
  seed(on, { ...SNAP, codexChats: [{ id: 'a', name: 'Recipe ideas', idleSec: 2 * 86400 }] })
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' } as any)
  expect(await ui.find({ type: 'Text', text: /Recipe ideas · last used 2 d 0 h ago/ } as any)).toBeDefined()
  const labels = (await ui.findAll({ type: 'Button' } as any)).map((b: any) => String(b.props.label))
  expect(labels.includes('Stop')).toBe(false)
  await ui.unmount()
})

test('ticked idle sessions stop together after a second press', async ($, on) => {
  store(on)
  const session = (pid: number, name: string) => ({ pid, name, folder: 'pepper', idleSec: 3600, memMb: 100 })
  seed(on, { ...SNAP, idleSessions: [session(77, 'Old plan'), session(78, 'Older plan')] })
  const killed: string[] = []
  on('process.run', (_: unknown, e: { readonly argv: readonly string[] }) => {
    if (e.argv[0] === 'kill') killed.push(e.argv[2]!)
    return ran('')
  })
  on('ui.toast', () => ({ value: undefined }))
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' } as any)
  await ui.press({ key: 'check-all' } as any)
  expect((await buttons(ui)).includes('Stop checked (2)')).toBe(true)
  await ui.press({ key: 'check-78' } as any)
  expect((await buttons(ui)).includes('Stop checked (1)')).toBe(true)
  await ui.press({ key: 'check-all' } as any)
  await ui.press({ key: 'stop-checked' } as any)
  expect(killed).toEqual([])
  await ui.press({ key: 'stop-checked' } as any)
  expect(killed).toEqual(['77', '78'])
  await ui.unmount()
})

test('with Range on, two ticks fill every box between them', async ($, on) => {
  store(on)
  const session = (pid: number) => ({ pid, name: `Plan ${pid}`, folder: 'pepper', idleSec: 3600, memMb: 100 })
  seed(on, { ...SNAP, idleSessions: [1, 2, 3, 4].map(session) })
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' } as any)
  await ui.press({ key: 'check-range' } as any)
  await ui.press({ key: 'check-1' } as any)
  await ui.press({ key: 'check-3' } as any)
  expect((await buttons(ui)).includes('Stop checked (3)')).toBe(true)
  await ui.press({ key: 'check-4' } as any)
  expect((await buttons(ui)).includes('Stop checked (4)')).toBe(true)
  await ui.unmount()
})
