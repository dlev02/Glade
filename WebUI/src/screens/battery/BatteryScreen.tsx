import { useEffect, useMemo, useState } from 'react'
import {
  Bluetooth,
  Ellipsis,
  Headphones,
  HeartPulse,
  Keyboard,
  Mouse,
  Thermometer,
  Touchpad,
  Zap,
  type LucideIcon,
} from 'lucide-react'
import { useGlade, glade } from '../../bridge/client'
import { Chart } from '../../components/Chart'
import { AppIcon, Segmented, useMenu } from '../../components/UI'
import Suggestions from '../../components/Suggestions'
import { number, percent, time } from '../../utils/format'
import type { AccessoryBatteryDTO, EnergyReportDTO } from '../../bridge/types'

const deviceIcons: Record<AccessoryBatteryDTO['kind'], LucideIcon> = {
  airpods: Headphones,
  headphones: Headphones,
  mouse: Mouse,
  trackpad: Touchpad,
  keyboard: Keyboard,
  other: Bluetooth,
}

const dayLabel = new Intl.DateTimeFormat('en-GB', { day: 'numeric', month: 'short' })
const batteryTabs = ['Overview', 'Power', 'Awake & Sleep'] as const
type BatteryTab = (typeof batteryTabs)[number]

const periods = {
  Now: 'now',
  'Last Hour': 'hour',
  '12 Hours': '12h',
  'Since Unplugged': 'unplugged',
} as const
function Energy({ limit, onShowAll }: { limit?: number; onShowAll?: () => void }) {
  const {
    state: { battery: b },
    open,
    notify,
  } = useGlade(['battery'])
  const menu = useMenu()
  const [period, choose] = useState<keyof typeof periods>(
    b.initialEnergy.period === 'hour' ? 'Last Hour' : 'Now',
  )
  const [report, set] = useState<EnergyReportDTO>()
  useEffect(() => {
    let current = true
    set(undefined)
    if (periods[period] === b.initialEnergy.period) return
    const read = () =>
      glade.call('battery.energyReport', { period: periods[period] }).then((r) => {
        if (current) set(r)
      })
    void read()
    const timer = period === 'Now' ? setInterval(read, 3000) : undefined
    return () => {
      current = false
      clearInterval(timer)
    }
  }, [period, b.initialEnergy.period])
  const energy = periods[period] === b.initialEnergy.period ? b.initialEnergy : report
  const apps = energy?.apps ?? []
  const shown = limit ? apps.slice(0, limit) : apps
  return (
    <section className="card">
      <div className="between">
        <h2>Using the most power</h2>
        <div className="row flex-wrap">
          <Segmented
            options={(Object.keys(periods) as (keyof typeof periods)[]).filter(
              (p) => b.hasBattery || p !== 'Since Unplugged',
            )}
            value={period}
            onChange={choose}
          />
          {onShowAll && apps.length > (limit ?? 0) && (
            <button onClick={onShowAll}>Show all {number(apps.length)}</button>
          )}
        </div>
      </div>
      {shown.map((a) => (
        <div className="divided row" key={a.id}>
          <AppIcon path={a.bundlePath} />
          <div className="grow min-w-0">
            <b className="truncate block">{a.name}</b>
            <div className="sub">{a.notes.join(' · ')}</div>
          </div>
          <div className="w-1/4 bg-[var(--bg-active)] rounded">
            <div className="bg-[var(--good)] h-1.5 rounded" style={{ width: percent(a.share * 100) }} />
          </div>
          <small className="w-12 text-right">{percent(a.share * 100)}</small>
          <b className="w-16 text-right">{number(a.watts)} W</b>
          <button
            className="icon"
            title="Actions"
            disabled={!a.isRunning || a.isGlade || a.isSystem}
            onClick={(e) =>
              menu.show(e, {
                Quit: async () =>
                  notify((await glade.call('battery.quitEnergyApp', { id: a.id })).message),
                'Force Quit…': () => open('force', { id: a.id, title: a.name, energy: true }),
              })
            }
          >
            <Ellipsis />
          </button>
        </div>
      ))}
      <div className="sub mt-3">
        {energy?.note || (energy ? (b.detailMode === 'technical' ? energy.measures : '') : 'Measuring…')}
      </div>
      {menu.popup}
    </section>
  )
}
function AwakeCard({ limit, onViewAll }: { limit?: number; onViewAll?: () => void }) {
  const {
    state: { battery: b },
    notify,
  } = useGlade(['battery'])
  const tech = b.detailMode === 'technical'
  const holders = b.awake?.holders ?? []
  const shown = limit ? holders.slice(0, limit) : holders
  return (
    <section className="card">
      <div className="between">
        <h2>Keeping your Mac awake</h2>
        {onViewAll && holders.length > (limit ?? 0) && <button onClick={onViewAll}>View all</button>}
      </div>
      <p className="sub mb-3">{b.awake?.summary}</p>
      {shown.map((a) => (
        <div key={a.id} className="row divided">
          <div className="grow">
            <b>{a.name}</b>
            <p className="sub">
              {a.sentence} {tech && a.rawTypes.join(', ')}
            </p>
          </div>
          {a.actionTitle && (
            <button
              onClick={async () =>
                notify((await glade.call('battery.performAwakeHolder', { id: a.id })).message)
              }
            >
              {a.actionTitle}
            </button>
          )}
        </div>
      ))}
    </section>
  )
}
function SleepCard({ limit, onViewAll }: { limit?: number; onViewAll?: () => void }) {
  const {
    state: { battery: b },
  } = useGlade(['battery'])
  const tech = b.detailMode === 'technical'
  const shown = limit ? b.sleeps.slice(0, limit) : b.sleeps
  return (
    <section className="card">
      <div className="between">
        <h2>While it slept</h2>
        {onViewAll && b.sleeps.length > (limit ?? 0) && <button onClick={onViewAll}>View all</button>}
      </div>
      {!b.sleeps.length && <small>{b.sleepsLoaded ? 'No recent sleep recorded' : 'Loading…'}</small>}
      {shown.map((s) => (
        <details key={s.id} className="divided">
          <summary>
            {time(s.start)} – {time(s.end)} · {s.wakeSummary}
          </summary>
          <p className="sub">
            {tech ? s.rawReason : s.reason} {s.drain != null && ' · ' + percent(s.drain) + ' used'}
          </p>
          {s.wakeCounts.map((w) => (
            <div className="between sub" key={w.reason}>
              {w.reason}
              <b>{w.count}</b>
            </div>
          ))}
        </details>
      ))}
    </section>
  )
}
/// The charge of mice, keyboards and earbuds connected to this Mac. Hidden when
/// there are none.
function Devices() {
  const {
    state: { upkeep },
  } = useGlade(['upkeep'])
  const devices = upkeep.accessories
  if (!devices.length) return null
  return (
    <section className="card">
      <div className="between">
        <h2>Connected Devices</h2>
        <small>{devices.length === 1 ? '1 device' : number(devices.length) + ' devices'}</small>
      </div>
      <div className="device-grid">
        {devices.map((d) => {
          const Icon = deviceIcons[d.kind] ?? Bluetooth
          const parts = [
            d.leftPercent != null && 'Left ' + percent(d.leftPercent),
            d.rightPercent != null && 'Right ' + percent(d.rightPercent),
            d.casePercent != null && 'Case ' + percent(d.casePercent),
          ].filter(Boolean)
          const colour = d.isLow ? 'var(--warning)' : 'var(--good)'
          return (
            <div className="device" key={d.id}>
              <div className="row">
                <Icon className="muted" />
                <b className="grow truncate" title={d.name}>
                  {d.name}
                </b>
                {d.isCharging && <Zap className="good size-3.5!" aria-label="Charging" />}
                <b className={d.isLow ? 'warn' : undefined}>{percent(d.percent)}</b>
              </div>
              <div className="level" style={{ color: colour }}>
                <i style={{ width: Math.max(3, Math.min(100, d.percent)) + '%' }} />
              </div>
              <small className="block truncate">
                {parts.length ? parts.join(' · ') : d.isCharging ? 'Charging' : d.isLow ? 'Low' : 'Connected'}
              </small>
            </div>
          )
        })}
      </div>
    </section>
  )
}
export default function BatteryScreen() {
  const {
    state: { battery: b },
  } = useGlade(['battery'])
  const [tab, setTab] = useState<BatteryTab>('Overview')
  const [range, choose] = useState<'24h' | '7d' | '30d'>('24h')
  const r = b.status?.reading,
    tech = b.detailMode === 'technical',
    samples = b.history.samples
  const points = useMemo(() => {
    const end = Date.parse(samples.at(-1)?.date ?? '')
    const recent = samples.filter(
      (p) => end - Date.parse(p.date) <= { '24h': 1, '7d': 7, '30d': 30 }[range] * 86400000,
    )
    return recent.filter(
      (_, i) => i % Math.ceil(recent.length / 600) === 0 || i === recent.length - 1,
    )
  }, [samples, range])
  const charge = useMemo(() => points.map(p => p.percent), [points])
  const bands = useMemo(() => points.map((p, i) =>
    b.sleeps.some((s) => s.start <= (points[i + 1]?.date ?? p.date) && s.end >= p.date)
      ? 'var(--violet)'
      : p.state === 'onBattery'
        ? ''
        : 'var(--good)',
  ), [points, b.sleeps])
  const kpis = useMemo(() => [
    {
      title: 'Health',
      Icon: HeartPulse,
      colour: 'var(--good)',
      value: percent(r?.healthPercent),
      values: b.history.health.map((h) => h.percent),
      note: (r?.healthTitle ?? '') + ' · ' + number(r?.cycleCount) + ' cycles',
      unit: '%',
    },
    {
      title: 'Power right now',
      Icon: Zap,
      colour: 'var(--warning)',
      value: number(r?.systemWatts) + ' W',
      values: points.flatMap((p) => p.systemWatts ?? []),
      note: r?.lowPowerMode ? 'Low Power Mode' : (r?.adapter?.name ?? 'System draw'),
      unit: ' W',
    },
    {
      title: 'Temperature',
      Icon: Thermometer,
      colour: 'var(--blue)',
      value: number(r?.temperatureCelsius) + ' °C',
      values: points.flatMap((p) => p.temperature ?? []),
      note: r?.condition ?? 'Battery',
      unit: ' °C',
    },
  ], [b.history.health, r, points])
  return (
    <div className="stack">
      <div className="between">
        <h2>{b.status?.sentence || b.title}</h2>
        <div className="row flex-wrap">
          <Segmented options={batteryTabs} value={tab} onChange={setTab} />
          <Segmented
            options={['simple', 'technical'] as const}
            value={b.detailMode}
            onChange={(detail) => glade.call('settings.updateConfig', { patch: { battery: { detail } } })}
          />
        </div>
      </div>
      {tab === 'Power' ? (
        <Energy />
      ) : tab === 'Awake & Sleep' ? (
        <>
          <AwakeCard />
          <SleepCard />
        </>
      ) : (
        <>
          {b.hasBattery && (
            <>
              <section className="card">
                <div className="between">
                  <div className="hero">{percent(r?.percent)}</div>
                  <Segmented options={['24h', '7d', '30d'] as const} value={range} onChange={choose} />
                </div>
                <Chart
                  height={170}
                  values={charge}
                  domain={[0, 100]}
                  colour="var(--good)"
                  limit={b.status?.limitPercent}
                  bands={bands}
                  tip={(i) => {
                    const p = points[i]
                    return (
                      <>
                        {new Date(p.date).toLocaleString()}
                        <br />
                        {percent(p.percent)} · {number(p.systemWatts)} W · {number(p.temperature)} °C
                      </>
                    )
                  }}
                />
                <div className="between sub">
                  {[0, 0.25, 0.5, 0.75, 1].map((f) => {
                    const p = points[Math.round(f * (points.length - 1))]
                    if (!p) return null
                    const first = points[0],
                      last = points[points.length - 1]
                    const prefix =
                      range === '24h' &&
                      f === 0 &&
                      first &&
                      last &&
                      new Date(first.date).toDateString() !== new Date(last.date).toDateString()
                        ? 'Yesterday '
                        : ''
                    return (
                      <span key={f}>
                        {range === '24h'
                          ? prefix + time(p.date)
                          : dayLabel.format(new Date(p.date))}
                      </span>
                    )
                  })}
                </div>
                <div className="row sub mt-4">
                  <i className="dot good" />
                  On charger
                  <i className="dot text-[var(--violet)]" />
                  Asleep
                  <div className="grow" />
                  {b.status?.limitPercent && <span>Limit {percent(b.status.limitPercent)}</span>}
                  {b.status?.canChangeLimit && (
                    <button onClick={() => glade.call('system.openChargeLimitSettings')}>Change…</button>
                  )}
                </div>
                {tech && (
                  <p className="sub divided mt-3">
                    {number(r?.voltage)} V · {number(r?.amperage)} mA · {number(r?.currentCapacitymAh)} of{' '}
                    {number(r?.capacitymAh)} mAh · {number(r?.designCapacitymAh)} mAh when new
                  </p>
                )}
              </section>
              <div className="trio">
                {kpis.map((k) => (
                  <div className="card" key={k.title}>
                    <h3 className="row mb-3">
                      <k.Icon style={{ color: k.colour }} />
                      {k.title}
                    </h3>
                    <div className="metric">{k.value}</div>
                    <Chart values={k.values} colour={k.colour} unit={k.unit} />
                    <small>{k.note}</small>
                  </div>
                ))}
              </div>
            </>
          )}
          <Devices />
          <Suggestions battery />
          <Energy limit={5} onShowAll={() => setTab('Power')} />
          <div className="pair">
            <AwakeCard limit={3} onViewAll={() => setTab('Awake & Sleep')} />
            <SleepCard limit={3} onViewAll={() => setTab('Awake & Sleep')} />
          </div>
        </>
      )}
    </div>
  )
}
