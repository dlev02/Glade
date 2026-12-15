import { useMemo, useState } from 'react'
import {
  Globe,
  Laptop,
  Network,
  Router,
  Wifi,
  ArrowDown,
  ArrowUp,
  Signal,
  Gauge,
  LoaderCircle,
} from 'lucide-react'
import { glade, useGlade } from '../../bridge/client'
import { AppIcon, Modal, Segmented } from '../../components/UI'
import { Chart } from '../../components/Chart'
import { bytes, rate, number, time } from '../../utils/format'

const networkTabs = ['Overview', 'Devices', 'Data Used', 'Little Snitch'] as const
type NetworkTab = (typeof networkTabs)[number]

export function SpeedModal() {
  const {
    state: { network: n },
    close,
  } = useGlade(['network'])
  return (
    <Modal title="Test Speed?" close={close}>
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
  } = useGlade(['network'])
  const [error, fail] = useState('')
  const host = n.status?.routerHost,
    saved = n.status?.router?.accessSaved
  return (
    <Modal title="Router Access" close={close}>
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
  } = useGlade(['network'])
  const [by, choose] = useState<'Apps' | 'Networks'>('Apps')
  const days = useMemo(() => h.byDay.slice(-7), [h.byDay])
  const totals = useMemo(() => days.map(day => day.total), [days])
  return (
    <section className="card">
      <div className="between">
        <h2>Data Used</h2>
        <div className="row sub">
          <span>Today {bytes(h.todayTotal)}</span>
          <span>·</span>
          <span>30 days {bytes(h.monthTotal)}</span>
        </div>
      </div>
      <div className="metric">{bytes(h.weekTotal)}</div>
      <p className="sub mt-1">Last 7 days</p>
      <Chart
        values={totals}
        colour="var(--blue)"
        height={130}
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
            <span>{a.name}</span>
            <b>{bytes(a.total)}</b>
          </div>
        ))}
      </div>
    </section>
  )
}
function DevicesTab() {
  const {
    state: { network: n },
    open,
  } = useGlade(['network'])
  const [filter, setFilter] = useState<'Online' | 'All'>('Online')
  const [query, setQuery] = useState('')
  const status = n.status
  const r = status?.router
  const devices = r?.devices ?? []
  const needle = query.trim().toLowerCase()
  const filtered = useMemo(() => devices.filter(
    (d) =>
      (filter === 'All' || d.online) &&
      (!needle ||
        (d.name ?? '').toLowerCase().includes(needle) ||
        d.connection.toLowerCase().includes(needle)),
  ), [devices, filter, needle])
  return (
    <div className="stack">
      <section className="card">
        <div className="between">
          <div>
            <h2>{r?.title || status?.routerHost || 'Router unavailable'}</h2>
            {(r?.model || r?.firmware || status?.routerHost) && (
              <p className="sub mt-1">
                {[r?.model, r?.firmware, status?.routerHost].filter(Boolean).join(' · ')}
              </p>
            )}
          </div>
          {status?.routerHost && r?.kind === 'AT&T gateway' && (
            <button onClick={() => open('router')}>
              {r.accessSaved ? 'Manage Access' : 'Router Access…'}
            </button>
          )}
        </div>
        {r?.line && (
          <div className="row flex-wrap !gap-4 divided mt-3">
            {r.line.portMbps != null && (
              <span className="sub">
                Link <b>{number(r.line.portMbps)} Mbps</b>
              </span>
            )}
            {r.line.drops != null && (
              <span className="sub">
                Drops <b>{number(r.line.drops)}</b>
              </span>
            )}
            {r.line.errors != null && (
              <span className="sub">
                Errors <b>{number(r.line.errors)}</b>
              </span>
            )}
          </div>
        )}
      </section>
      <section className="card">
        <div className="between mb-3">
          <h2>Devices · {r?.onlineCount ?? 0} online</h2>
          <div className="row flex-wrap">
            <Segmented options={['Online', 'All'] as const} value={filter} onChange={setFilter} />
            <input
              type="search"
              placeholder="Search devices"
              aria-label="Search devices"
              value={query}
              onChange={(e) => setQuery(e.target.value)}
            />
          </div>
        </div>
        {n.loadingRouter && !devices.length ? (
          <div className="row sub py-6 justify-center">
            <LoaderCircle className="animate-spin text-(--accent)" />
            Checking router for connected devices…
          </div>
        ) : filtered.length ? (
          filtered.map((d) => (
            <div className="row divided" key={d.id}>
              <div className="grow min-w-0">
                <b className="truncate block">{d.name || d.connection}</b>
                <p className="sub">
                  {d.online ? d.connection : 'Offline'}
                  {d.throughMesh && ' · Mesh'}
                </p>
              </div>
              {d.signalBars != null && (
                <span className="row sub shrink-0">
                  <Signal />
                  {d.signalBars}
                </span>
              )}
            </div>
          ))
        ) : (
          <div className="empty">
            {devices.length ? 'No matching devices' : 'No device list reported by this router.'}
          </div>
        )}
      </section>
    </div>
  )
}
function LittleSnitchCard() {
  const {
    state: { network: n },
    notify,
  } = useGlade(['network'])
  const ls = n.littleSnitch
  return (
    <section className="card">
      <div className="between">
        <div>
          <h2>Little Snitch</h2>
          <p className="sub mt-1">
            {ls
              ? `${number(ls.rulesCount)} rules · ${number(ls.allowCount)} allowed · ${number(ls.denyCount)} denied`
              : n.littleSnitchInstalled
                ? 'Import a backup to review inactive or overly broad rules.'
                : 'Import a Little Snitch rules export to review with the Assistant.'}
          </p>
        </div>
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
            <button className="primary" onClick={() => glade.call('network.reviewLittleSnitch')}>
              Review Rules
            </button>
          )}
        </div>
      </div>
      {ls && ls.findings.length > 0 && (
        <div className="mt-4">
          {ls.findings.map((f) => (
            <div key={f.id} className="row divided">
              <span className="pill capitalize">{f.kind}</span>
              <span className="grow">{f.sentence}</span>
            </div>
          ))}
        </div>
      )}
    </section>
  )
}
export default function NetworkScreen() {
  const {
    state: { network: n },
    open,
    notify,
  } = useGlade(['network'])
  const [tab, setTab] = useState<NetworkTab>('Overview')
  const status = n.status,
    w = status?.wifi,
    r = status?.router,
    t = n.tests[0],
    last = n.live.at(-1),
    ls = n.littleSnitch
  const latency = useMemo(() => ({
    values: n.live.map(l => l.internetMs ?? NaN),
    lines: [
      { values: n.live.map(l => l.providerMs ?? NaN), colour: 'var(--violet)' },
      { values: n.live.map(l => l.routerMs ?? NaN), colour: 'var(--teal)' },
    ],
  }), [n.live])
  const signal = useMemo(() => n.signal.map(p =>
    p.value < 0 ? p.value : Math.round((p.value / 100) * 60 - 90)), [n.signal])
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
      <div className="between">
        <Segmented options={networkTabs} value={tab} onChange={setTab} />
        <div className="row sub">
          <span>
            {status?.mediumTitle ?? 'Network'} · {number(r?.onlineCount ?? 0)} devices online
          </span>
        </div>
      </div>
      {!n.setupAsked && n.locationStatus !== 'authorized' && (
        <div className="between card">
          Allow Location to see your Wi-Fi network’s name.
          <div className="row">
            <button onClick={() => glade.call('network.dismissSetup')}>Not Now</button>
            <button onClick={() => glade.call('network.requestLocation')}>Allow Location</button>
          </div>
        </div>
      )}
      {tab === 'Devices' ? (
        <DevicesTab />
      ) : tab === 'Data Used' ? (
        <DataUsed />
      ) : tab === 'Little Snitch' ? (
        <LittleSnitchCard />
      ) : (
        <>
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
              <div className="between min-h-[30px]">
                <h2>Latency</h2>
              </div>
              <div className="metric">{number(last?.internetMs)} ms</div>
              <Chart
                height={84}
                colour="var(--blue)"
                values={latency.values}
                lines={latency.lines}
                tip={(i) => time(n.live[i].date) + ' · ' + number(n.live[i].internetMs) + ' ms'}
              />
              {hops.slice(1).map((h, i) => (
                <div key={h.name} className="row sub">
                  <i
                    className="dot"
                    style={{ color: ['var(--teal)', 'var(--violet)', 'var(--blue)'][i] }}
                  />
                  <span className="grow">{h.name}</span>
                  {number(h.ms)} ms
                </div>
              ))}
            </section>
            <section className="card">
              <div className="between min-h-[30px]">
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
                    values={signal}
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
              <div className="between min-h-[30px]">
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
                      <b className={(a.rating === 'good' ? 'good' : 'warn') + ' capitalize'}>
                        {a.rating}
                      </b>
                    </div>
                  ))}
                </>
              )}
              {n.testProblem && <p className="danger">{n.testProblem}</p>}
            </section>
          </div>
          <div className="pair">
            <section className="card flex flex-col">
              <div className="between min-h-[30px]">
                <h2>Using the Network</h2>
                <small>{number(n.traffic.length)} active</small>
              </div>
              <div className="h-[260px] overflow-auto">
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
                            <span className="truncate">{a.name}</span>
                          </div>
                        </td>
                        <td>{rate(a.received)}</td>
                        <td>{rate(a.sent)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
                {!n.traffic.length && <div className="empty">No recent traffic</div>}
              </div>
            </section>
            <div className="stack">
              <section className="card">
                <div className="between min-h-[30px]">
                  <h2>Your Network</h2>
                  <div className="row">
                    {status?.routerHost && r?.kind === 'AT&T gateway' && (
                      <button onClick={() => open('router')}>
                        {r.accessSaved ? 'Manage Access' : 'Router Access…'}
                      </button>
                    )}
                    <button onClick={() => setTab('Devices')}>View Devices</button>
                  </div>
                </div>
                <b>{r?.title || status?.routerHost || 'Router unavailable'}</b>
                <p className="sub mb-2">
                  {[r?.model, r?.firmware].filter(Boolean).join(' ')}
                </p>
                {n.loadingRouter && !r?.devices ? (
                  <p className="row sub">
                    <LoaderCircle className="animate-spin text-(--accent)" />
                    Checking router…
                  </p>
                ) : (
                  <p className="sub">Devices · {r?.onlineCount ?? 0} online</p>
                )}
              </section>
              <section className="card">
                <div className="between">
                  <h2>Data Used & Rules</h2>
                  <div className="row">
                    <button onClick={() => setTab('Data Used')}>Data Chart</button>
                    <button onClick={() => setTab('Little Snitch')}>Little Snitch</button>
                  </div>
                </div>
                <div className="between divided">
                  <span className="sub">Last 7 days</span>
                  <b>{bytes(n.historySummary.weekTotal)}</b>
                </div>
                <div className="between divided">
                  <span className="sub">
                    {ls ? `${number(ls.rulesCount)} Little Snitch rules` : 'Little Snitch backup'}
                  </span>
                  <div className="row">
                    <button
                      onClick={async () => {
                        const result = await glade.call('network.importLittleSnitch')
                        if (result.error) notify(result.error)
                      }}
                    >
                      Import…
                    </button>
                    {ls && (
                      <button onClick={() => glade.call('network.reviewLittleSnitch')}>
                        Review Rules
                      </button>
                    )}
                  </div>
                </div>
              </section>
            </div>
          </div>
        </>
      )}
    </div>
  )
}
