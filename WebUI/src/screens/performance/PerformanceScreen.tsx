import { useEffect, useMemo, useRef, useState } from 'react'
import { ArrowDown, Ellipsis, Wind } from 'lucide-react'
import { glade, useGlade, useGladeSelector } from '../../bridge/client'
import { bytes, number, percent, rate, time } from '../../utils/format'
import { AppIcon, Segmented, useMenu, type Actions } from '../../components/UI'
import Suggestions from '../../components/Suggestions'
import { useMetrics } from '../overview/OverviewScreen'
import { Chart } from '../../components/Chart'
import MaintenanceTab from './MaintenanceTab'
import type { MaintenanceKind } from '../../bridge/types'

const tabs = ['Live', 'Maintenance'] as const
/// Commands already acted on, so coming back to this section doesn't repeat one.
const handled = new WeakSet<object>()

function LivePanels() {
  const {
    state: { snapshot: x },
  } = useGlade(['snapshot'])
  const metrics = useMetrics()
  if (!x) return null
  const { memory: m, cpu: c, gpu: g } = x
  const categories = [
    ['Apps', m.appBytes, 'var(--blue)'],
    ['Wired', m.wiredBytes, 'var(--violet)'],
    ['Compressed', m.compressedBytes, 'var(--teal)'],
    ['Cached', m.cachedFilesBytes, 'var(--warning)'],
  ] as const
  return (
    <div className="trio">
      {metrics.slice(0, 3).map(({ name, value, Icon, colour, values }, i) => (
        <section key={name} className="card">
          <div className="between">
            <h3 className="row">
              <Icon style={{ color: colour }} />
              {name}
            </h3>
            <small>{i === 0 ? m.pressureTitle : i === 1 ? c.logicalCores + ' cores' : g?.name}</small>
          </div>
          <div className="metric">{value}</div>
          <Chart values={values} colour={colour} unit="%" height={78} />
          {i === 0 ? (
            <>
              <div className="flex h-2 overflow-hidden rounded-sm gap-px mb-2">
                {categories.map(([key, n, bg]) => (
                  <i key={key} style={{ flex: n, background: bg }} />
                ))}
              </div>
              {categories.map(([key, n, bg]) => (
                <div key={key} className="row sub">
                  <i className="dot" style={{ background: bg }} />
                  <span className="grow">{key}</span>
                  {bytes(n)}
                </div>
              ))}
              <div className="row sub">
                <span className="w-[7px] shrink-0" />
                <span className="grow">Swap</span>
                <b>{bytes(m.swapUsedBytes)}</b>
              </div>
            </>
          ) : i === 1 ? (
            <>
              <div className="flex items-end gap-1 h-11 mb-3">
                {c.perCorePercent.map((v, k) => (
                  <div
                    title={'Core ' + (k + 1) + ' · ' + percent(v)}
                    className="rounded-sm h-full grow bg-[var(--bg-active)] flex items-end"
                    key={k}
                  >
                    <div className="rounded-sm w-full" style={{ height: v + '%', background: colour }} />
                  </div>
                ))}
              </div>
              <div className="between sub">
                Apps {percent(c.userPercent)}
                <span>macOS {percent(c.systemPercent)}</span>
              </div>
              {c.performanceCores != null && (
                <small>
                  {c.performanceCores} performance · {c.efficiencyCores} efficiency
                </small>
              )}
            </>
          ) : (
            <div className="space-y-2 sub">
              <div className="between">
                Graphics cores<b>{number(g?.coreCount)}</b>
              </div>
              <div className="between">
                Memory in use<b>{bytes(g?.inUseMemoryBytes)}</b>
              </div>
              <div className="between">
                Allocated<b>{bytes(g?.allocatedMemoryBytes)}</b>
              </div>
            </div>
          )}
        </section>
      ))}
    </div>
  )
}
export default function PerformanceScreen() {
  const { state: s, open, command, notify } = useGlade(['apps', 'simulators', 'snapshot', 'demo'])
  const [tab, setTab] = useState<(typeof tabs)[number]>(
    s.demo.performanceTab === 'Maintenance' || (command?.name === 'maintenance' && !handled.has(command))
      ? 'Maintenance'
      : 'Live',
  )
  const [ask, setAsk] = useState<MaintenanceKind>()
  const [filter, choose] = useState<'Apps' | 'Processes' | 'All'>('Apps'),
    [query, search] = useState('')
  const input = useRef<HTMLInputElement>(null)
  const [sort, order] = useState({ key: 'Memory', dir: -1 })
  const menu = useMenu()
  useEffect(() => {
    if (command?.name === 'maintenance' && !handled.has(command)) {
      handled.add(command)
      setTab('Maintenance')
      setAsk((command.payload as { confirm?: MaintenanceKind } | undefined)?.confirm)
    }
    if (command?.name === 'find') {
      setTab('Live')
      const focus = () => {
        input.current?.focus()
        input.current?.scrollIntoView({ behavior: 'smooth', block: 'center' })
      }
      // The search field isn't there yet when this arrives on the Maintenance tab.
      if (input.current) focus()
      else requestAnimationFrame(focus)
      if (typeof command.payload === 'string') {
        choose('All')
        search(command.payload)
      }
    }
  }, [command])
  const activity = useGladeSelector(s => s.network.traffic)
  const traffic = useMemo(() => new Map(activity.map(t => [t.id, t.total])), [activity])
  const rows = useMemo(() => {
    const needle = query.toLowerCase()
    const rows = [...s.apps, ...s.simulators]
      .filter(
        (a) =>
          a.name.toLowerCase().includes(needle) &&
          (filter === 'All' ||
            (filter === 'Apps'
              ? !('kind' in a) || a.kind === 'app'
              : 'kind' in a && a.kind === 'process')),
      )
      .map((a) => {
        const app = 'id' in a ? a : null,
          sim = 'udid' in a ? a : null
        const id = app?.id ?? sim!.udid
        const last = app?.lastActive ?? sim?.lastActivity
        const status = app
          ? [
              app.isFrontmost && 'In front',
              app.isPlayingAudio && 'Audio',
              app.isCapturingAudio && 'Mic',
              app.preventingSleep && 'Awake',
              app.keepRunning && 'Keep running',
              app.isHidden && 'Idle',
            ].filter(Boolean)
          : [sim?.isIdle ? 'Idle' : sim?.state]
        const can = app && !app.isGlade && !app.isSystem
        const actions = (): Actions => sim
          ? {
              'Shut Down': async () =>
                notify((await glade.call('perf.shutDownSimulator', { udid: id })).message),
            }
          : {
              Quit: can && (async () => notify((await glade.call('perf.quitApp', { id })).message)),
              'Force Quit…': can && (() => open('force', { id, title: a.name })),
              Relaunch:
                can &&
                app.bundlePath &&
                (async () => notify((await glade.call('perf.relaunchApp', { id })).message)),
              [app?.keepRunning ? 'Allow Quitting' : 'Keep Running']:
                app?.bundleIdentifier &&
                (() => glade.call('perf.setKeepRunning', { id, keep: !app.keepRunning })),
              'Show in Finder':
                app?.bundlePath && (() => glade.call('system.showInFinder', { paths: [app.bundlePath!] })),
            }
        const fields: Record<string, string | number> = {
          Name: a.name,
          Memory: a.memoryBytes,
          CPU: a.cpuPercent,
          GPU: a.gpuPercent ?? 0,
          Network: traffic.get(id) ?? 0,
          'Last Used': last ?? '',
        }
        return { id, app, sim, status, actions, fields, a, last }
      })
    return rows.sort((a, b) => {
      const x = a.fields[sort.key],
        y = b.fields[sort.key]
      return sort.dir * (typeof x === 'number' ? x - Number(y) : x.localeCompare(String(y)))
    })
  }, [s.apps, s.simulators, traffic, query, filter, sort, open, notify])
  const gpu = rows.some((r) => r.a.gpuPercent),
    net = rows.some((r) => r.fields.Network)
  const appCount = useMemo(() => s.apps.filter(a => a.kind === 'app').length, [s.apps])
  return (
    <div className="stack">
      <div className="between">
        <div className="row sub">
          <span>
            {number(appCount)} running apps
            {s.simulators.length > 0 && ' · ' + number(s.simulators.length) + ' simulators'}
            {s.snapshot?.memory.pressureTitle &&
              ' · ' +
                (s.snapshot.memory.pressureTitle.toLowerCase().includes('pressure')
                  ? s.snapshot.memory.pressureTitle
                  : s.snapshot.memory.pressureTitle + ' pressure')}
          </span>
        </div>
        <div className="row flex-wrap">
          <Segmented
            options={tabs}
            value={tab}
            onChange={(next) => {
              setAsk(undefined)
              setTab(next)
            }}
          />
          <button className="primary" onClick={() => glade.call('relief.open')}>
            <Wind />
            Free Up Memory…
          </button>
        </div>
      </div>
      {tab === 'Maintenance' ? (
        <MaintenanceTab ask={ask} />
      ) : (
        <>
      <LivePanels />
      <Suggestions />
      <section className="card">
        <div className="between mb-3">
          <h2>{filter === 'Processes' ? 'Processes' : 'Apps & Simulators'}</h2>
          <div className="row flex-wrap">
            <Segmented options={['Apps', 'Processes', 'All'] as const} value={filter} onChange={choose} />
            <input
              ref={input}
              type="search"
              aria-label="Search apps and processes"
              placeholder="Search by name"
              value={query}
              onChange={(e) => search(e.target.value)}
            />
          </div>
        </div>
        <div className="overflow-auto">
          <table>
            <thead>
              <tr>
                {[
                  'Name',
                  'Memory',
                  'CPU',
                  ...(gpu ? ['GPU'] : []),
                  ...(net ? ['Network'] : []),
                  'Last Used',
                ].map((key) => (
                  <th key={key}>
                    <button
                      className="plain !px-0"
                      onClick={() =>
                        order({ key, dir: key === sort.key ? -sort.dir : key === 'Name' ? 1 : -1 })
                      }
                    >
                      {key}
                      {sort.key === key && <ArrowDown className={sort.dir === 1 ? 'rotate-180' : ''} />}
                    </button>
                  </th>
                ))}
                <th />
              </tr>
            </thead>
            <tbody>
              {rows.map(({ id, a, app, actions, status, last }) => (
                <tr key={id} onContextMenu={(e) => menu.show(e, actions())}>
                  <td>
                    <div className="row">
                      <AppIcon path={app?.bundlePath} bundleId={app?.bundleIdentifier} />
                      <b>{a.name}</b>
                      {status.map((v) => (
                        <span className="pill" key={String(v)}>
                          {v}
                        </span>
                      ))}
                    </div>
                  </td>
                  <td>{bytes(a.memoryBytes)}</td>
                  <td>{percent(a.cpuPercent)}</td>
                  {gpu && <td>{percent(a.gpuPercent)}</td>}
                  {net && <td>{rate(traffic.get(id))}</td>}
                  <td>{app?.isFrontmost ? 'Now' : last ? time(last) : '—'}</td>
                  <td>
                    <button title="Actions" className="icon" onClick={(e) => menu.show(e, actions())}>
                      <Ellipsis />
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
          {!rows.length && <div className="empty">No matches</div>}
        </div>
      </section>
        </>
      )}
      {menu.popup}
    </div>
  )
}
