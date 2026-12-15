import { useState } from 'react'
import { Globe, Laptop, Network, Router, Wifi, ArrowDown, ArrowUp, Signal, Gauge } from 'lucide-react'
import { glade, useGlade } from '../../bridge/client'
import { AppIcon, Modal, Segmented } from '../../components/UI'
import { Chart } from '../../components/Chart'
import { bytes, rate, number, time } from '../../utils/format'
export function SpeedModal() {
  const {
    state: { network: n },
    close,
  } = useGlade()
  return (
    <Modal title="Test speed?" close={close}>
      <p>
        {n.status?.isLimited && 'This connection is limited. '}The test downloads and uploads{' '}
        {n.speedTestEstimate ? 'about ' + bytes(n.speedTestEstimate) : 'data'} and can slow other
        devices.
      </p>
      <footer>
        <button onClick={close}>Cancel</button>
        <button
          className="primary"
          disabled={n.testing || !n.enabled}
          onClick={() => {
            close()
            void glade.call('network.runSpeedTest')
          }}
        >
          Test Speed
        </button>
      </footer>
    </Modal>
  )
}
export function RouterAccessModal() {
  const {
    state: { network: n },
    close,
  } = useGlade()
  const [error, fail] = useState('')
  const host = n.status?.routerHost,
    saved = n.status?.router?.accessSaved
  return (
    <Modal title="Router access" close={close}>
      <form
        onSubmit={async (e) => {
          e.preventDefault()
          if (!host) return
          try {
            if (saved) await glade.call('network.forgetRouterAccess', { host })
            else
              await glade.call('network.saveRouterAccess', {
                host,
                code: String(new FormData(e.currentTarget).get('code')),
              })
            close()
          } catch {
            fail('Couldn’t update router access. Check the code and try again.')
          }
        }}
      >
        <p>
          {n.status?.router?.title} · {host}
        </p>
        {!saved && (
          <label className="stack mt-4">
            Device access code
            <input data-focus type="password" name="code" required autoComplete="off" />
            <small>Saved in Keychain on this Mac.</small>
          </label>
        )}
        {error && <p className="danger">{error}</p>}
        <footer>
          <button type="button" onClick={close}>
            Cancel
          </button>
          <button className="primary" disabled={!host}>
            {saved ? 'Forget Code' : 'Save Code'}
          </button>
        </footer>
      </form>
    </Modal>
  )
}
function DataUsed() {
  const {
    state: {
      network: { historySummary: h },
    },
  } = useGlade()
  const [by, choose] = useState<'Apps' | 'Networks'>('Apps')
  const days = h.byDay.slice(-7)
  return (
    <section className="card">
      <div className="between">
        <h2>Data Used</h2>
        <small>Last 7 days</small>
      </div>
      <div className="metric">{bytes(h.weekTotal)}</div>
      <Chart
        values={days.map((d) => d.total)}
        colour="var(--blue)"
        height={115}
        bars
        tip={(i) => days[i].label + ' · ' + bytes(days[i].total)}
      />
      <div className="flex justify-around sub mb-4">
        {days.map((d) => (
          <span key={d.day}>{d.label}</span>
        ))}
      </div>
      <Segmented options={['Apps', 'Networks'] as const} value={by} onChange={choose} />
      <div className="mt-3">
        {(by === 'Apps' ? h.byApp7Days : h.byNetwork7Days).map((a) => (
          <div key={a.name} className="between divided">
            {a.name}
            <b>{bytes(a.total)}</b>
          </div>
        ))}
      </div>
    </section>
  )
}
export default function NetworkScreen() {
  const {
    state: { network: n },
    open,
    notify,
  } = useGlade()
  const status = n.status,
    w = status?.wifi,
    r = status?.router,
    t = n.tests[0],
    last = n.live.at(-1),
    ls = n.littleSnitch
  const hops = [
    { name: 'This Mac', Icon: Laptop, ms: undefined },
    { name: 'Router', Icon: Router, ms: last?.routerMs },
    { name: 'Provider', Icon: Network, ms: last?.providerMs },
    { name: 'Internet', Icon: Globe, ms: last?.internetMs },
  ]
  if (!n.enabled)
    return (
      <div className="empty">
        Network monitoring is off.{' '}
        <button onClick={() => open('settings', { tab: 'network' })}>Open Settings</button>
      </div>
    )
  return (
    <div className="stack">
      {!n.setupAsked && n.locationStatus !== 'authorized' && (
        <div className="between card">
          Allow Location to see your Wi-Fi network’s name.
          <button onClick={() => glade.call('network.dismissSetup')}>Not Now</button>
          <button onClick={() => glade.call('network.requestLocation')}>Allow Location</button>
        </div>
      )}
      <section className="card">
        {n.verdicts.map((v) => (
          <div key={v.id} className="mb-3">
            <h2 className="row">
              <i className={'dot ' + (v.severity === 'good' ? 'good' : 'warn')} />
              {v.title}
            </h2>
            <p className="sub mt-1">
              {v.detail} {v.nextStep}
            </p>
          </div>
        ))}
        <div className="row py-3">
          {hops.map(({ Icon, name, ms }, i) => (
            <div className={'row ' + (i ? 'grow' : '')} key={name}>
              {!!i && <div className="grow border-b border-dashed border-[var(--border-strong)]" />}
              <div className="text-center">
                <Icon className="mx-auto mb-2 !size-5" />
                <b>{name}</b>
                <div className="sub">
                  <i
                    className={'dot mr-1 ' + ((i ? ms != null : status?.connected) ? 'good' : 'muted')}
                  />
                  {i ? number(ms) + ' ms' : status?.mediumTitle}
                </div>
              </div>
            </div>
          ))}
        </div>
      </section>
      <div className="trio">
        <section className="card">
          <h2>Latency</h2>
          <div className="metric">{number(last?.internetMs)} ms</div>
          <Chart
            height={84}
            colour="var(--blue)"
            values={n.live.map((l) => l.internetMs ?? NaN)}
            lines={[
              { values: n.live.map((l) => l.providerMs ?? NaN), colour: 'var(--violet)' },
              { values: n.live.map((l) => l.routerMs ?? NaN), colour: 'var(--teal)' },
            ]}
            tip={(i) => time(n.live[i].date) + ' · ' + number(n.live[i].internetMs) + ' ms'}
          />
          {hops.slice(1).map((h, i) => (
            <div key={h.name} className="row sub">
              <i className="dot" style={{ color: ['var(--teal)', 'var(--violet)', 'var(--blue)'][i] }} />
              <span className="grow">{h.name}</span>
              {number(h.ms)} ms
            </div>
          ))}
        </section>
        <section className="card">
          <div className="between">
            <h2 className="row">
              <Wifi />
              {w?.networkName || status?.mediumTitle || 'Wi-Fi'}
            </h2>
            <small>{w?.qualityTitle}</small>
          </div>
          {w ? (
            <>
              <div className="metric">{number(w.rssi)} dBm</div>
              <Chart
                height={84}
                domain={[-95, -25]}
                values={n.signal.map((p) => (p.value < 0 ? p.value : Math.round((p.value / 100) * 60 - 90)))}
                colour="var(--teal)"
                unit=" dBm"
              />
              <div className="between sub">
                {w.band}
                <span>Channel {w.channel}</span>
              </div>
              <div className="between sub">
                Link rate<b>{number(w.linkRateMbps)} Mbps</b>
              </div>
              <div className="between sub">
                Signal to noise<b>{number(w.signalToNoise)} dB</b>
              </div>
            </>
          ) : (
            <small>{status?.interface || 'No wireless signal'}</small>
          )}
        </section>
        <section className="card">
          <div className="between">
            <h2 className="row">
              <Gauge />
              Speed
            </h2>
            <button disabled={n.testing} onClick={() => open('speed')}>
              {n.testing ? 'Testing…' : 'Test Speed'}
            </button>
          </div>
          {t && (
            <>
              <div className="row metric">
                <ArrowDown className="good" />
                {number(t.downloadMbps)} <small>Mbps</small>
              </div>
              <div className="row my-2">
                <ArrowUp />
                {number(t.uploadMbps)} Mbps
              </div>
              <p className="sub mb-2">
                {number(t.responsiveness)} RPM · {t.busySentence}
              </p>
              {t.activities.map((a) => (
                <div className="between sub" title={a.sentence} key={a.name}>
                  {a.name}
                  <b className={a.rating === 'good' ? 'good' : 'warn'}>{a.rating}</b>
                </div>
              ))}
            </>
          )}
          {n.testProblem && <p className="danger">{n.testProblem}</p>}
        </section>
      </div>
      <section className="card">
        <h2>Using the Network</h2>
        <table>
          <thead>
            <tr>
              <th>App</th>
              <th>Receiving</th>
              <th>Sending</th>
            </tr>
          </thead>
          <tbody>
            {n.traffic.map((a) => (
              <tr key={a.id}>
                <td>
                  <div className="row">
                    <AppIcon path={a.bundlePath} />
                    {a.name}
                  </div>
                </td>
                <td>{rate(a.received)}</td>
                <td>{rate(a.sent)}</td>
              </tr>
            ))}
          </tbody>
        </table>
        {!n.traffic.length && <div className="empty">No recent traffic</div>}
      </section>
      <div className="pair">
        <div className="stack">
          <section className="card">
            <div className="between">
              <h2>Your Network</h2>
              {status?.routerHost && r?.kind === 'AT&T gateway' && (
                <button onClick={() => open('router')}>
                  {r.accessSaved ? 'Manage Access' : 'Router Access…'}
                </button>
              )}
            </div>
            <b>{r?.title || status?.routerHost || 'Router unavailable'}</b>
            <p className="sub mb-3">
              {r?.model} {r?.firmware}
            </p>
            <details>
              <summary>Devices · {r?.onlineCount ?? 0} online</summary>
              {r?.devices?.map((d) => (
                <div className="row divided" key={d.id}>
                  <span className="grow">{d.name ?? d.connection}</span>
                  <small>{d.online ? d.connection : 'Offline'}</small>
                  {d.signalBars != null && (
                    <span className="row">
                      <Signal />
                      {d.signalBars}
                    </span>
                  )}
                </div>
              ))}
            </details>
          </section>
          <section className="card">
            <h2>Little Snitch</h2>
            {ls && (
              <p className="sub mb-3">
                {ls.rulesCount} rules · {ls.allowCount} allowed · {ls.denyCount} denied
              </p>
            )}
            <div className="row">
              <button
                onClick={async () => {
                  const result = await glade.call('network.importLittleSnitch')
                  if (result.error) notify(result.error)
                }}
              >
                Import Backup…
              </button>
              {ls && (
                <button onClick={() => glade.call('network.reviewLittleSnitch')}>Review Rules</button>
              )}
            </div>
          </section>
        </div>
        <DataUsed />
      </div>
    </div>
  )
}
