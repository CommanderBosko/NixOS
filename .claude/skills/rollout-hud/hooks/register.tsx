import { atom, read, update } from 'claude-code'
import type { Register } from 'claude-code'

import type { Cell, Hud, Status, View } from '../types'

const PANE = 'rollout-hud'
const TITLE = 'Rollout'
const STALE_SECONDS = 6 * 3600
const PHASES = [
  ['build', 'bld'],
  ['deploy', 'dpl'],
  ['reboot', 'rbt'],
  ['sweep', 'swp'],
  ['cleanup', 'cln'],
] as const

// The symbols and colors nix-output-monitor uses, plus one for "your turn".
const MARK: Record<Status, { icon: string; color?: string; dim?: boolean }> = {
  done: { icon: '✔', color: 'green' },
  run: { icon: '⏵', color: 'yellow' },
  wait: { icon: '⏸', color: 'blue' },
  fail: { icon: '⚠', color: 'red' },
  skip: { icon: '–', dim: true },
  you: { icon: '◆', color: 'magenta' },
}

const view = atom(
  { plugin: 'rollout-hud', key: 'view' } as const,
  { hud: null, now: 0 } as View,
  { shape: 'view-1' },
)

const clockText = (seconds: number) => {
  const s = Math.max(0, Math.floor(seconds))
  if (s < 60) return `${s}s`
  if (s < 3600) return `${Math.floor(s / 60)}m${String(s % 60).padStart(2, '0')}s`

  return `${Math.floor(s / 3600)}h${String(Math.floor((s % 3600) / 60)).padStart(2, '0')}m`
}

const parse = (raw: string): Hud | null => {
  try {
    const hud = JSON.parse(raw) as Hud

    return Array.isArray(hud.steps) && Array.isArray(hud.hosts) ? hud : null
  } catch {
    return null
  }
}

export const register: Register = on => {
  let last = ''
  let openedFor = 0

  on('session.start', async ($, e, next) => {
    await $.command.register({
      name: 'rollout-hud',
      description: 'Show fleet rollout progress in a pane',
    })
    const home = await $.env.get('HOME')
    const path = `${home}/.cache/fleet-rollout/hud.json`

    $.clock.every(1000, async () => {
      const raw = (await $.fs.exists(path)) ? await $.fs.read(path) : ''
      const hud = raw ? parse(raw) : null
      // Redraw on a change, and each second while a rollout is live (timers).
      if (raw === last && (!hud || hud.ended)) return
      last = raw
      const now = Math.floor((await $.clock.now()) / 1000)
      await update($, view, () => ({ hud, now }))
      // A run nobody finished stops popping up in later sessions.
      const isFresh = hud !== null && !hud.ended && now - hud.updated < STALE_SECONDS
      if (isFresh && openedFor !== hud.started) {
        openedFor = hud.started
        void $.ui.open({ id: PANE, title: TITLE })
      }
    })

    return next(e)
  })

  on('command.run', { command: 'rollout-hud' }, async $ => {
    await $.ui.open({ id: PANE, title: TITLE })

    return { text: 'Rollout HUD opened.' }
  })

  on('ui.render', { component: 'Pane', requestId: PANE }, async ($, e) => {
    const { Box, Text } = $.ui.resolve(e)
    const { hud, now } = await read($, view)

    if (!hud) return <Text dimColor>No rollout in progress.</Text>

    const end = hud.ended ?? now
    const cells: Cell[] = [
      ...hud.steps,
      ...hud.hosts.flatMap(host =>
        PHASES.map(([p]) => host.cells[p] ?? ({ status: 'wait' } as Cell)),
      ),
    ]
    const count = (s: Status) => cells.filter(c => c.status === s).length
    const nameWidth = Math.max(4, ...hud.hosts.map(host => host.name.length)) + 1
    const active = [
      ...hud.steps.map(s => ({ name: s.label, cell: s as Cell })),
      ...hud.hosts.flatMap(host =>
        PHASES.map(([p]) => ({
          name: `${host.name} ${p}`,
          cell: host.cells[p] ?? ({ status: 'wait' } as Cell),
        })),
      ),
    ].filter(a => a.cell.status === 'run' || a.cell.status === 'fail')
    const mark = (s: Status, text: string) => (
      <Text color={MARK[s].color} dimColor={MARK[s].dim}>
        {text}
      </Text>
    )

    return (
      <Box flexDirection="column">
        <Text bold>┏━ {hud.title}</Text>
        {hud.steps.map(s => (
          <Box flexDirection="row">
            <Text>┃ </Text>
            {mark(s.status, `${MARK[s.status].icon} ${s.label}`)}
            <Text dimColor>{s.took !== undefined ? ` ${clockText(s.took)}` : ''}</Text>
          </Box>
        ))}
        <Text dimColor>
          ┃ {'host'.padEnd(nameWidth)}
          {PHASES.map(([, short]) => short.padEnd(4)).join('')}
        </Text>
        {hud.hosts.map(host => (
          <Box flexDirection="row">
            <Text>┃ {host.name.padEnd(nameWidth)}</Text>
            {PHASES.map(([p]) => {
              const s = host.cells[p]?.status ?? 'wait'

              return mark(s, ` ${MARK[s].icon}  `)
            })}
          </Box>
        ))}
        {active.map(a => (
          <Box flexDirection="row">
            <Text>┃ </Text>
            {mark(a.cell.status, `${MARK[a.cell.status].icon} ${a.name}`)}
            <Text dimColor>
              {a.cell.status === 'run' && a.cell.since ? ` ⏱ ${clockText(now - a.cell.since)}` : ''}
            </Text>
          </Box>
        ))}
        {hud.say !== '' && <Text color="magenta">┃ ◆ {hud.say}</Text>}
        <Box flexDirection="row">
          <Text bold>┗━ ∑ </Text>
          {mark('run', `⏵ ${count('run')}`)}
          <Text> │ </Text>
          {mark('done', `✔ ${count('done')}`)}
          <Text> │ </Text>
          {mark('fail', `⚠ ${count('fail')}`)}
          <Text> │ </Text>
          {mark('wait', `⏸ ${count('wait')}`)}
          <Text> │ ⏱ {clockText(end - hud.started)}</Text>
        </Box>
      </Box>
    )
  })
}
