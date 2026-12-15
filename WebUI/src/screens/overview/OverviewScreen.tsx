import { memo, useMemo } from 'react'
import { Battery, Cpu, Box, MemoryStick, HardDrive, ShieldAlert, ArrowUpRight, Wind } from 'lucide-react'
import { glade, useGlade, useGladeSelector } from '../../bridge/client'
import { bytes, number, percent } from '../../utils/format'
import { Segmented, ProgressBar } from '../../components/UI'
import { Chart } from '../../components/Chart'
import StorageBar from '../../components/StorageBar'
import Suggestions from '../../components/Suggestions'
export function useMetrics() {
  const { state: s } = useGlade(['apps', 'history', 'snapshot', 'battery', 'batteryTitle']),
    x = s.snapshot
  return useMemo(() => {
    const top = (key: 'memoryBytes' | 'cpuPercent' | 'gpuPercent') => {
      const a = s.apps.reduce<(typeof s.apps)[number] | undefined>(
        (a, b) => ((a?.[key] ?? 0) < (b[key] ?? 0) ? b : a),
        undefined,
      )
      return a
        ? a.name + ' · ' + (key === 'memoryBytes' ? bytes(a[key]) : percent(a[key]))
        : 'No active apps'
    }
    const r = s.battery.status?.reading
    return [
      {
        name: 'Memory',
        Icon: MemoryStick,
        colour: 'var(--blue)',
        value: bytes(x?.memory.usedBytes),
        caption:
          'of ' +
          bytes(x?.memory.totalBytes) +
          ' · ' +
          (x?.memory.pressure === 'warning' ? 'Pressure' : (x?.memory.pressureTitle ?? '—')),
        values: s.history.map((p) => p.memoryPercent),
        foot: top('memoryBytes'),
      },
      {
        name: 'Processor',
        Icon: Cpu,
        colour: 'var(--warning)',
        value: percent(x?.cpu.totalPercent),
        caption: (x?.cpu.logicalCores ?? '—') + ' cores',
        values: s.history.map((p) => p.cpuPercent),
        foot: top('cpuPercent'),
      },
      {
        name: 'Graphics',
        Icon: Box,
        colour: 'var(--violet)',
        value: percent(x?.gpu?.utilizationPercent),
        caption: x?.gpu?.name ?? 'Graphics processor',
        values: s.history.map((p) => p.gpuPercent),
        foot: top('gpuPercent'),
      },
      {
        name: s.batteryTitle,
        Icon: Battery,
        colour: 'var(--good)',
        value: s.battery.hasBattery
          ? percent(r?.percent ?? x?.power.batteryPercent)
          : number(r?.systemWatts) + ' W',
        caption:
          r?.state === 'charging' || x?.power.isCharging
            ? 'Charging'
            : r?.state === 'onBattery' || x?.power.onBattery
              ? 'On battery'
              : 'Power adapter',
        values: s.battery.history.samples
          .slice(-60)
          .map((p) => (s.battery.hasBattery ? p.percent : (p.systemWatts ?? 0))),
        foot: s.battery.status?.sentence ?? 'Power usage',
      },
    ]
  }, [x, s.apps, s.history, s.battery, s.batteryTitle])
}
export default function OverviewScreen() {
  const { state: s, navigate, open } = useGlade(['permissions', 'scanState', 'scan', 'cleanSelection', 'config', 'upkeep'])
  const health = s.upkeep.diskHealth
  const reported = health && (health.status === 'verified' || health.status === 'failing')
  const d = useGladeSelector(s => s.snapshot?.disk, (a, b) =>
    a?.name === b?.name && a?.totalBytes === b?.totalBytes &&
    a?.availableBytes === b?.availableBytes && a?.usedBytes === b?.usedBytes)
  const scan = s.scanState
  return (
    <div className="stack">
      {!s.permissions.hasFullDiskAccess && (
        <div className="row card">
          <ShieldAlert className="warn" />
          <b className="grow">Allow Full Disk Access to scan all folders</b>
          <button onClick={() => glade.call('system.openFullDiskAccess')}>Open Settings</button>
        </div>
      )}
      <section className="card">
        <div className="between">
          <h2 className="row">
            <HardDrive />
            {d?.name ?? 'This Mac'}
            {reported && (
              <span
                className={'status ' + (health.status === 'failing' ? 'danger' : health.isWorn ? 'warn' : 'good')}
                title={[health.summary, health.model].filter(Boolean).join(' · ')}
              >
                <i className="dot" />
                {health.label}
              </span>
            )}
          </h2>
          <button className="plain" onClick={() => open('usage')}>
            Disk Usage <ArrowUpRight />
          </button>
        </div>
        <div className="between !items-baseline">
          <div>
            <span className="hero">{bytes(d?.availableBytes)}</span>{' '}
            <span className="sub ml-1">available</span>
          </div>
          <small>
            {bytes(d?.usedBytes)} used of {bytes(d?.totalBytes)}
          </small>
        </div>
        <StorageBar />
        {health?.status === 'failing' && (
          <p className="row danger mb-3">
            <ShieldAlert />
            {health.summary}
          </p>
        )}
        <div className="between divided">
          {scan.status === 'scanning' ? (
            <>
              <b>{scan.activityTitle || 'Scanning storage…'}</b>
              <ProgressBar
                className="!w-1/3"
                value={scan.total ? scan.done : undefined}
                max={scan.total || 1}
                label="Storage scan"
              />
              <button onClick={() => glade.call('storage.cancelScan')}>Stop</button>
            </>
          ) : s.scan ? (
            <>
              <div className="row grow">
                <Wind className="good" />
                <div>
                  <b>{bytes(s.cleanSelection.selectedBytes)} selected</b>
                  <div className="sub">
                    {bytes(s.cleanSelection.immediateBytes)} now
                    {s.cleanSelection.trashBytes > 0 &&
                      ' · ' + bytes(s.cleanSelection.trashBytes) + ' to Trash'}
                  </div>
                </div>
              </div>
              <Segmented
                options={['careful', 'balanced', 'aggressive'] as const}
                value={s.config.level}
                onChange={(level) => glade.call('storage.setLevel', { level })}
              />
              <button className="primary" onClick={() => navigate('storage')}>
                Review
              </button>
            </>
          ) : (
            <button className="primary" onClick={() => glade.call('storage.scan')}>
              Scan Storage
            </button>
          )}
        </div>
      </section>
      <MetricTiles />
      <Suggestions />
    </div>
  )
}

const MetricTiles = memo(function MetricTiles() {
  const { navigate } = useGlade([])
  const hasBattery = useGladeSelector(s => s.battery.hasBattery)
  const metrics = useMetrics()
  return (
    <div className="tiles">
      {metrics.map(({ name, Icon, value, caption, foot, colour, values }, i) => (
        <button
          className="tile card"
          key={name}
          onClick={() => navigate(i === 3 ? 'battery' : 'performance')}
        >
          <h3 className="row">
            <Icon style={{ color: colour }} />
            {name}
          </h3>
          <div className="metric">{value}</div>
          <div className="sub">{caption}</div>
          <Chart
            values={values}
            colour={colour}
            unit={i === 3 && !hasBattery ? ' W' : '%'}
          />
          <div className="sub" title={foot}>
            {foot}
          </div>
        </button>
      ))}
    </div>
  )
})
