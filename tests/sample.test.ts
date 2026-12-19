import { expect, test } from 'claude-code/testing'

import { aiAppOf, codexChats, idleSessions, buildSnapshot, claudePids, describe, diagnoseSystem, isSessionReadFailed, parseCompressedGb, parseLoad, explain, formatAge, slowdown, isUsableSample, liveSessions, matches, owningSession, parseCpuBusy, parseCpuTime, parseRefreshSeconds, severity } from '../hooks/sample'

test('cpu time parses minutes, hours and days', async () => {
  expect(parseCpuTime('1:30.50')).toBe(90.5)
  expect(parseCpuTime('2:00:00')).toBe(7200)
  expect(parseCpuTime('1-00:00:10')).toBe(86410)
})

test('labels never repeat raw arguments', async () => {
  const label = describe('/opt/homebrew/bin/node', 'node /x/serve.js --token=sk-SECRET123')
  expect(label).toBe('Node: serve.js')
  expect(label.includes('SECRET')).toBe(false)
  expect(describe('node', 'node /repo/node_modules/jest-worker/build/workers/processChild.js')).toBe('Jest test worker')
  expect(describe('python3.11', 'python -m pytest tests/unit')).toBe('Python tests (pytest)')
})

test('a session is only trusted when its process start time matches', async () => {
  const sessions = [
    { pid: 10, name: 'a', cwd: '/r', procStart: 'Thu Nov  6 17:16:16 2026' },
    { pid: 11, name: 'b', cwd: '/r', procStart: 'Thu Nov 26 17:16:16 2026' },
  ]
  const live = liveSessions(sessions, { 10: 'Thu Nov 6 17:16:16 2026', 11: 'Fri Nov 27 01:00:00 2026' })
  expect(live.map(s => s.pid)).toEqual([10])
})

test('the parent walk stops on a loop', async () => {
  const parentOf = new Map([
    [5, 6],
    [6, 5],
  ])
  expect(owningSession(5, parentOf, new Set([99]))).toBe(null)
  expect(owningSession(5, new Map([[5, 7], [7, 99]]), new Set([99]))).toBe(99)
})

test('cpu comes from the time delta and work is credited to its session', async () => {
  const ps = [
    '99 1 0:10.00 1000 S /Users/me/.local/bin/claude',
    '200 99 0:05.00 2048 R /opt/homebrew/bin/node',
    '300 1 0:20.00 4096 R /opt/homebrew/bin/node',
  ].join('\n')
  const { snapshot } = buildSnapshot({
    at: 20_000,
    ps,
    loadavg: '{ 25.00 12.00 6.00 }\n10',
    gpu: '"Device Utilization %"=18',
    memory: 'System-wide memory free percentage: 60%',
    prevCpuSec: { 99: 10, 200: 0, 300: 10 },
    prevAt: 10_000,
    sessions: [{ pid: 99, name: 'My session', cwd: '/repo', procStart: 'x' }],
    argsByPid: { 200: 'node /repo/node_modules/.bin/jest', 300: 'node /tmp/other/run.js' },
    cwdByPid: { 300: '/tmp/other' },
    ageByPid: { 200: 65 },
    claudePidByPid: {},
    docker: null,
    history: [],
  })

  expect(snapshot.load1).toBe(25)
  expect(snapshot.cores).toBe(10)
  expect(snapshot.gpuPct).toBe(18)
  expect(snapshot.memFreePct).toBe(60)
  expect(snapshot.runnable).toBe(2)
  expect(snapshot.sections.map(s => [s.key, s.groups.map(g => [g.title, Math.round(g.cpu)])])).toEqual([
    ['sessions', [['My session', 50]]],
    ['detached', [['other', 100]]],
  ])
  const jest = snapshot.sections[0]?.groups[0]?.procs[0]
  expect(jest?.label).toBe('Jest test runner')
  expect(jest?.ageSec).toBe(65)
  expect(explain(10).includes('20 means everything takes twice as long')).toBe(true)
  expect(slowdown(20, 10)).toEqual({ headline: '100% slower', example: '(a 5-min job takes 10 min)' })
  expect(slowdown(300, 10)).toEqual({ headline: '2,900% slower', example: '(a 5-min job takes 150 min)' })
  expect(slowdown(5, 10)).toEqual({ headline: 'No slowdown' })
})

test('a Docker gate is credited to the session that ran it', async () => {
  const ps = [
    '99 1 0:10.00 1000 S /Users/me/.local/bin/claude',
    '150 99 0:00.10 1000 S /bin/bash',
    '160 150 0:00.10 1000 S docker',
    '400 1 1:00.00 900000 R /System/Library/Frameworks/Virtualization.framework/XPCServices/com.apple.Virtualization.VirtualMachine.xpc/Contents/MacOS/com.apple.Virtualization.VirtualMachine',
  ].join('\n')
  const { snapshot } = buildSnapshot({
    at: Date.parse('2026-11-27T16:00:00Z'),
    ps,
    loadavg: '{ 5 5 5 }\n10',
    gpu: '',
    memory: '',
    prevCpuSec: { 400: 0 },
    prevAt: Date.parse('2026-11-27T15:59:50Z'),
    sessions: [{ pid: 99, name: 'Billing API', cwd: '/repo', procStart: 'x' }],
    argsByPid: { 160: 'docker run --rm -i -e CI_SHA=abc123 -e CI_BRANCH=feature/billing acme-backend-ci:1 bash -c ...' },
    cwdByPid: { 160: '/wt/acme-backend-billing' },
    ageByPid: {},
    claudePidByPid: {},
    docker: {
      ps: 'c1|eager|acme-backend-ci:1|',
      stats: 'c1|150.5%|2.5GiB / 23GiB',
      inspect: 'c1full|2026-11-27T15:00:00Z|CI_SHA=abc123;CI_BRANCH=feature/billing;',
      topById: { c1: 'PID %CPU ELAPSED COMMAND\n1 0.0 1:00 /sbin/docker-init\n2 99.0 59:00 python3 -m pytest tests/unit' },
    },
    history: [],
  })

  const session = snapshot.sections.find(s => s.key === 'sessions')?.groups[0]
  expect(session?.title).toBe('Billing API')
  expect(session?.containers.map(c => [c.label, c.branch, c.step, c.ageSec, c.memMb])).toEqual([
    ['CI gate (acme-backend)', 'feature/billing', 'Python tests (pytest)', 3600, 2560],
  ])
  const vm = snapshot.sections.find(s => s.key === 'system')?.groups[0]?.procs[0]
  expect(vm?.label).toBe('Docker Linux VM (all containers)')
  expect(vm?.containers[0]?.owner).toBe('Billing API')
  expect(vm?.containers[0]?.folder).toBe('acme-backend-billing')
})

test('search ignores case, spaces and dashes', async () => {
  expect(matches('mobile release', 'Jobs in', 'acme-mobile-release')).toBe(true)
  expect(matches('Billing api', 'Plan: Billing api auto-eval')).toBe(true)
  expect(matches('zebra', 'acme-web')).toBe(false)
  expect(matches('', 'anything')).toBe(true)
})

test('a job let go of by its shell is still credited through CLAUDE_PID', async () => {
  const { snapshot } = buildSnapshot({
    at: 20_000,
    ps: ['99 1 0:10.00 1000 S claude', '500 1 0:20.00 1000 R /opt/homebrew/bin/node'].join('\n'),
    loadavg: '{ 1 1 1 }\n10',
    gpu: '',
    memory: '',
    prevCpuSec: { 500: 10 },
    prevAt: 10_000,
    sessions: [{ pid: 99, name: 'Invoice export', cwd: '/repo', procStart: 'x' }],
    argsByPid: { 500: 'node /wt/node_modules/.bin/jest' },
    cwdByPid: { 500: '/wt/acme-web-invoices' },
    ageByPid: {},
    claudePidByPid: { 500: 99 },
    docker: null,
    history: [],
  })
  expect(snapshot.sections.map(s => [s.key, s.groups[0]?.title])).toEqual([['sessions', 'Invoice export']])
})

test('without CI_SHA a container links to the one docker run using its image', async () => {
  const { snapshot } = buildSnapshot({
    at: Date.parse('2026-11-27T16:00:00Z'),
    ps: ['99 1 0:10.00 1000 S claude', '160 99 0:00.10 1000 S docker'].join('\n'),
    loadavg: '{ 1 1 1 }\n10',
    gpu: '',
    memory: '',
    prevCpuSec: {},
    prevAt: null,
    sessions: [{ pid: 99, name: 'Search service', cwd: '/repo', procStart: 'x' }],
    argsByPid: { 160: 'docker run --rm redis:7' },
    cwdByPid: {},
    ageByPid: {},
    claudePidByPid: {},
    docker: { ps: 'r1|cache|redis:7|', stats: 'r1|1.0%|10MiB / 1GiB', inspect: 'r1full|2026-11-27T15:00:00Z|', topById: {} },
    history: [],
  })
  const session = snapshot.sections.find(s => s.key === 'sessions')?.groups[0]
  expect(session?.containers.map(c => [c.label, c.owner])).toEqual([['Redis cache', 'Search service']])
})

test('a timed-out sysctl or ps is not a sample, so load never drops to 0', async () => {
  const ps = '99 1 0:10.00 1000 S claude'
  expect(isUsableSample(ps, '{ 334.13 213.05 140.70 }\n10')).toBe(true)
  expect(isUsableSample(ps, '')).toBe(false)
  expect(isUsableSample('', '{ 1.0 1.0 1.0 }\n10')).toBe(false)
})

test('the shared refresh setting accepts only 5, 10, 30 or 60 seconds', async () => {
  expect(parseRefreshSeconds('{"refreshSeconds": 30}')).toBe(30)
  expect(parseRefreshSeconds('{"refreshSeconds": 60}')).toBe(60)
  expect(parseRefreshSeconds('{"refreshSeconds": 7}')).toBe(10)
  expect(parseRefreshSeconds('{"refreshSeconds": "30"}')).toBe(10)
  expect(parseRefreshSeconds('')).toBe(10)
  expect(parseRefreshSeconds('not json')).toBe(10)
})

test('running time reads in seconds, minutes, hours and days', async () => {
  expect(formatAge(null)).toBe('')
  expect(formatAge(42)).toBe('42s')
  expect(formatAge(600)).toBe('10m')
  expect(formatAge(3 * 3600 + 120)).toBe('3h 2m')
  expect(formatAge(2 * 86400 + 5 * 3600)).toBe('2d 5h')
})

test('CPU % is the whole Mac from iostat, including macOS itself, not the sum of programs', async () => {
  const iostat = '      cpu    load average\n us sy id   1m   5m   15m\n 41 23 36  43.98 32.06 34.97\n 63 35  2  43.98 32.06 34.97\n'
  expect(parseCpuBusy(iostat)).toEqual({ user: 63, system: 35 })
  expect(parseCpuBusy(' 41 23 36  43.98 32.06 34.97\n')).toBe(null)
  expect(parseCpuBusy('')).toBe(null)

  const input = {
    at: 20_000,
    ps: '300 1 0:20.00 4096 R /opt/homebrew/bin/node',
    loadavg: '{ 25.00 12.00 6.00 }\n10',
    gpu: '',
    memory: '',
    prevCpuSec: { 300: 10 },
    prevAt: 10_000,
    sessions: [],
    argsByPid: {},
    cwdByPid: {},
    ageByPid: {},
    claudePidByPid: {},
    docker: null,
    history: [],
  }
  const whole = buildSnapshot({ ...input, cpuBusy: iostat }).snapshot
  expect([whole.cpuPct, whole.cpuSystemPct]).toEqual([98, 35])
  const fallback = buildSnapshot(input).snapshot
  expect([fallback.cpuPct, fallback.cpuSystemPct]).toEqual([10, null])
  const first = buildSnapshot({ ...input, cpuBusy: iostat, prevAt: null }).snapshot
  expect([first.cpuPct, first.cpuSystemPct]).toEqual([null, null])
})

test('meter colors turn amber and red at their thresholds', async () => {
  expect([69, 70, 89, 90].map(v => severity(v, 70, 90))).toEqual(['success', 'warning', 'warning', 'error'])
  expect(severity(null, 70, 90)).toBe('success')
})

test('the diagnosis shows when macOS is the busy part or memory is heavily compressed', () => {
  const snap = (cpuPct: number, system: number, compressedGb: number) =>
    ({ at: 1, load1: 1, load5: 1, load15: 1, cores: 10, cpuPct, cpuSystemPct: system, gpuPct: null, memFreePct: null, runnable: 1, history: [], compressedGb, memTotalGb: 64, sections: [] }) as any
  expect(diagnoseSystem(snap(90, 20, 2))).toBeNull()
  expect(diagnoseSystem(snap(90, 20, 30))?.headline).toBe('Memory is heavily compressed')
  expect(diagnoseSystem(snap(90, 70, 25))?.cause).toBe('memory')
  expect(diagnoseSystem(snap(90, 70, 2))?.cause).toBe('other')
  expect(Math.round(parseCompressedGb('page size of 16384 bytes\nPages occupied by compressor:  1640057.')! * 10)).toBe(250)
  expect(parseLoad('{ 1.0 2.0 3.0 }\n10\n68719476736').memBytes).toBe(68719476736)
})

test('a timed-out session read is not published as a Mac with no sessions', () => {
  const session = { pid: 5, name: 'a', cwd: '/x', procStart: 'Mon' }
  expect(isSessionReadFailed([], {})).toBe(true)
  expect(isSessionReadFailed([session], {})).toBe(true)
  expect(isSessionReadFailed([session], { 5: 'Mon' })).toBe(false)
})

test('only sessions idle for 30 minutes or more are listed, longest first, with their memory', async () => {
  const now = 10_000_000_000
  const rows = [{ pid: 1, ppid: 0, cpuSec: 0, rssKb: 409600, isRunnable: false, comm: 'claude' }]
  const mk = (pid: number, status: string, agoMin: number) => ({ pid, name: `s${pid}`, cwd: '/a/b', procStart: 'x', status, statusAt: now - agoMin * 60_000 })
  const found = idleSessions([mk(1, 'idle', 120), mk(2, 'idle', 29), mk(3, 'busy', 600), mk(4, 'idle', 300), { pid: 5, name: 'old', cwd: '/c', procStart: 'x' }], rows, now)
  expect(found.map(s => s.pid)).toEqual([4, 1])
  expect(found[1]!.memMb).toBe(400)
})

test('AI apps are grouped by app, even when quiet, and are not offered a Stop', async () => {
  const { snapshot } = buildSnapshot({
    at: 20_000,
    ps: ['10 1 0:00.00 400000 S /Applications/ChatGPT.app/Contents/MacOS/ChatGPT', '11 1 0:00.00 800000 S /usr/local/bin/ollama'].join('\n'),
    loadavg: '{ 1 1 1 }\n10', gpu: '', memory: '', prevCpuSec: {}, prevAt: null, sessions: [], argsByPid: {}, cwdByPid: {}, ageByPid: {}, claudePidByPid: {}, docker: null, history: [],
  })
  const ai = snapshot.sections.find(s => s.key === 'ai')!
  expect(ai.title).toBe('AI apps')
  expect(ai.groups.map(g => g.title).sort()).toEqual(['ChatGPT', 'Ollama'])
  expect(aiAppOf('/System/Library/X/CursorUIViewService')).toBe(null)
  const holders = diagnoseSystem({ ...snapshot, compressedGb: 30, memTotalGb: 64 })!.holders
  expect(holders.length).toBe(2)
  expect(holders.some(h => h.isStoppable)).toBe(false)
})

test('Codex chats list the latest line per chat, newest first, within 30 days', async () => {
  const now = Date.parse('2026-12-10T00:00:00Z')
  const line = (id: string, name: string, at: string) => JSON.stringify({ id, thread_name: name, updated_at: at })
  const found = codexChats([line('a', 'Old name', '2026-12-01T00:00:00Z'), line('b', 'Beta', '2026-12-09T00:00:00Z'), line('a', 'Alpha', '2026-12-05T00:00:00Z'), line('c', 'Ancient', '2026-01-01T00:00:00Z'), 'junk'].join('\n'), now)
  expect(found.map(c => c.name)).toEqual(['Beta', 'Alpha'])
  expect(found[0]!.idleSec).toBe(86400)
})

test('CLAUDE_PID is not trusted from inside tmux', async () => {
  expect(claudePids(['500 node jest CLAUDE_PID=99 TMUX=/private/tmp/tmux-501/default,1,0', '501 node jest CLAUDE_PID=99 HOME=/Users/me'].join('\n'))).toEqual({ 501: 99 })

  const owners = (cwds: string[], ps: string[]) =>
    buildSnapshot({
      at: 20_000,
      ps: ['99 1 0:10.00 1000 S claude', ...ps].join('\n'),
      loadavg: '{ 1 1 1 }\n10',
      gpu: '',
      memory: '',
      prevCpuSec: { 500: 10 },
      prevAt: 10_000,
      sessions: [{ pid: 99, name: 'Orchestrator', cwd: '/x/app', procStart: 'x' }, ...cwds.map((cwd, i) => ({ pid: 100 + i, name: `Gate ${i}`, cwd, procStart: 'x' }))],
      argsByPid: {},
      cwdByPid: { 500: '/x/app-gate' },
      ageByPid: {},
      claudePidByPid: { 500: 99 },
      docker: null,
      history: [],
    }).snapshot.sections.map(s => [s.key, s.groups[0]?.title])
  const underTmux = ['300 1 0:00.00 1000 S /opt/homebrew/bin/tmux', '500 300 0:20.00 1000 R node']

  expect(owners([], underTmux)).toEqual([['detached', 'app-gate']])
  expect(owners(['/x/app-gate'], underTmux)).toEqual([['sessions', 'Gate 0']])
  expect(owners(['/x/app-gate', '/x/app-gate'], underTmux)).toEqual([['detached', 'app-gate']])
  expect(owners([], ['99 1 0:10.00 1000 S claude', '500 99 0:20.00 1000 R node'])).toEqual([['sessions', 'Orchestrator']])
})
