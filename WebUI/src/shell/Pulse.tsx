import { useMetrics } from '../screens/overview/OverviewScreen'
import { useGlade, glade } from '../bridge/client'
import { bytes } from '../utils/format'
import { Chart } from '../components/Chart'
export default function Pulse() {
  const { state, open } = useGlade(['snapshot', 'alerts'])
  const metrics = useMetrics()
  return (
    <div className="stack">
      <h2>System Pulse</h2>
      {metrics.map((m) => (
        <div key={m.name} className="row">
          <m.Icon style={{ color: m.colour }} />
          <span className="grow truncate">{m.name}</span>
          <div className="w-20 shrink-0">
            <Chart values={m.values} colour={m.colour} height={24} />
          </div>
          <b className="w-16 text-right shrink-0">{m.value}</b>
        </div>
      ))}
      <div className="between">
        Disk available<b>{bytes(state.snapshot?.disk.availableBytes)}</b>
      </div>
      <h3 className="divided">Recent alerts</h3>
      {state.alerts.slice(0, 5).map((a) => (
        <div key={a.id}>
          <b>{a.title}</b>
          <div className="sub">{a.body}</div>
        </div>
      ))}
      {!state.alerts.length && <small>No recent alerts</small>}
      <button onClick={() => glade.call('relief.open')}>Free Up Memory…</button>
      <button onClick={() => open('usage')}>Disk Usage</button>
    </div>
  )
}
