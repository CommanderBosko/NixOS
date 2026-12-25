import { expect, test } from 'claude-code/testing'

const PANE = {
  plugin: 'rollout-hud',
  component: 'Pane',
  requestId: 'rollout-hud',
  surface: 'terminal',
  props: {
    title: 'Rollout',
    isFocused: false,
    bodyColumns: 44,
    placement: 'dock',
    scroll: { offset: 0, bodyRows: 30 },
    view: {},
  },
} as const

const wait = { status: 'wait' }
const cells = { build: { status: 'done' }, deploy: { status: 'run', since: 940 }, reboot: wait, sweep: wait, cleanup: { status: 'skip' } }
const hud = {
  title: 'fleet-rollout · boot',
  started: 400,
  updated: 990,
  ended: null,
  say: 'run nh os boot',
  steps: [{ id: 'flake-check', label: 'flake check', status: 'done', took: 86 }],
  hosts: [{ name: 'laptop', cells }],
}

test('the pane shows steps, hosts, the running phase and totals', async ($, on) => {
  on('state.get', () => ({
    value: { value: { shape: 'view-1', value: { hud, now: 1000 } }, version: 1 },
  }))

  const ui = await $.ui.mount(PANE)
  const all = (await ui.findAll({ type: 'Text' })).map(t => t.text).join('\n')

  for (const words of ['fleet-rollout', '✔ flake check', '1m26s', 'bld dpl', 'laptop', '⏵ laptop deploy', '1m00s', 'run nh os boot', '⏵ 1', '✔ 2', '⏸ 2', '10m00s']) {
    expect(all).toContain(words)
  }
  await ui.unmount()
})

test('with no state file it says so', async $ => {
  const ui = await $.ui.mount(PANE)

  expect((await ui.find({ type: 'Text' }))?.text).toBe('No rollout in progress.')
  await ui.unmount()
})
