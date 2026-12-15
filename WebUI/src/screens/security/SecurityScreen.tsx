import { useMemo, useState } from 'react'
import { LoaderCircle } from 'lucide-react'
import { glade, useGlade } from '../../bridge/client'
import type {
  PermissionGroupDTO,
  SecurityCheckDTO,
  SecurityFindingDTO,
  SecurityRisk,
  SecuritySectionDTO,
  StartupItemDTO,
} from '../../bridge/types'
import { AppIcon, Segmented, Select } from '../../components/UI'
import { number, shortDate, time } from '../../utils/format'

const tabs = ['Protections', 'Malware & Startup', 'App Permissions'] as const
type Tab = (typeof tabs)[number]
const tabNames: Record<string, Tab> = { malware: 'Malware & Startup', permissions: 'App Permissions' }

const settings = (url: string) => glade.call('security.openSettingsPane', { url })
const reveal = (path: string) => glade.call('security.revealPath', { path })
const when = (date?: string) => {
  if (!date) return '—'
  const value = new Date(date)
  return new Date().toDateString() === value.toDateString() ? 'Today ' + time(date) : shortDate.format(value)
}
const plural = (count: number, one: string, many = one + 's') => number(count, 0) + ' ' + (count === 1 ? one : many)
const tone = { enabled: 'good', warning: 'warn', disabled: 'muted', unknown: 'muted' } as const
const riskTone: Record<SecurityRisk, string> = { clean: 'good', review: 'warn', suspicious: 'danger' }
const riskLabel: Record<SecurityRisk, string> = { clean: '', review: 'Worth a look', suspicious: 'Looks suspicious' }

function Check({ check }: { check: SecurityCheckDTO }) {
  return (
    <div className="between divided flex-nowrap!">
      <div className="min-w-0">
        <b className="row">
          <i className={'dot ' + tone[check.status]} />
          {check.title}
        </b>
        <p className="sub mt-1">{check.detail}</p>
      </div>
      <div className="row flex-none">
        <span className={check.status === 'warning' ? 'warn' : 'sub'}>{check.summary}</span>
        {check.settingsURL && <button onClick={() => settings(check.settingsURL!)}>Settings</button>}
      </div>
    </div>
  )
}

function Protections({ s }: { s: SecuritySectionDTO }) {
  const { navigate } = useGlade([])
  const x = s.xprotect
  const facts: [string, string][] = x
    ? [
        ['Definitions', x.version ?? '—'],
        ['Updated', when(x.installed)],
        ['Checks apps as they open', x.launchScans == null ? '—' : x.launchScans ? 'On' : 'Off'],
        ['Background scans', x.backgroundScans == null ? '—' : x.backgroundScans ? 'On' : 'Off'],
      ]
    : []
  if (x?.log) {
    facts.push(['Last background scan', when(x.log.lastBackgroundScan)])
    facts.push(['Last update check', when(x.log.lastUpdateCheck)])
  }
  return (
    <>
      <section className="card">
        <h2>macOS Protections</h2>
        {s.checks.map((check) => (
          <Check key={check.id} check={check} />
        ))}
        {!s.loaded && (
          <p className="row sub divided">
            <LoaderCircle className="animate-spin text-(--accent)" />
            Checking…
          </p>
        )}
      </section>
      <div className="pair">
        <section className="card">
          <h2>XProtect</h2>
          {facts.map(([name, value]) => (
            <div key={name} className="between divided">
              <span className="sub">{name}</span>
              <b>{value}</b>
            </div>
          ))}
        </section>
        <section className="card">
          <div className="between">
            <h2>Outgoing Connections</h2>
            <button onClick={() => navigate('network')}>Open Network</button>
          </div>
          <div className="between divided mt-3">
            <span className="sub">Little Snitch</span>
            <b>{s.littleSnitchInstalled ? 'Installed' : 'Not installed'}</b>
          </div>
          <p className="sub divided">Little Snitch rules are reviewed in Network.</p>
        </section>
      </div>
    </>
  )
}

function FindingRow({ finding, scan }: { finding: SecurityFindingDTO; scan: NonNullable<SecuritySectionDTO['scan']> }) {
  const links = { loginItems: ['Login Items', scan.loginItemsURL], profiles: ['Profiles', scan.profilesURL], softwareUpdate: ['Software Update', scan.softwareUpdateURL] } as const
  return (
    <div className="between divided flex-nowrap! items-start!">
      <div className="min-w-0">
        <b className="row">
          <i className={'dot ' + riskTone[finding.risk]} />
          <span className="truncate">{finding.title}</span>
          <span className="pill">{riskLabel[finding.risk]}</span>
        </b>
        <p className="sub mt-1">{finding.detail}</p>
        {finding.path && <p className="sub muted truncate">{finding.path}</p>}
      </div>
      <div className="row flex-none">
        {finding.actions.map((action) =>
          action === 'reveal' ? (
            finding.path && (
              <button key={action} onClick={() => reveal(finding.path!)}>
                Show in Finder
              </button>
            )
          ) : (
            <button key={action} onClick={() => settings(links[action][1])}>
              {links[action][0]}
            </button>
          ),
        )}
      </div>
    </div>
  )
}

function MalwareCheck({ s }: { s: SecuritySectionDTO }) {
  const scan = s.scan,
    log = s.xprotect?.log,
    installed = s.scanners.filter((scanner) => scanner.installed),
    deeper = installed.some((scanner) => scanner.readsAppleRules)
  const days = log?.from && log.to ? Math.max(1, Math.round((+new Date(log.to) - +new Date(log.from)) / 864e5)) : 0
  return (
    <section className="card">
      <div className="between">
        <div>
          <h2>Malware Check</h2>
          <p className="sub mt-1">
            {s.scanning ? 'Checking apps, Downloads and startup items…' : scan ? scan.summary : 'Not checked yet'}
          </p>
        </div>
        <div className="row">
          {s.scanning && <LoaderCircle className="animate-spin text-(--accent)" />}
          {deeper && (
            <button disabled={s.scanning} onClick={() => glade.call('security.scan', { deep: true })}>
              Deeper Check
            </button>
          )}
          <button className="primary" disabled={s.scanning} onClick={() => glade.call('security.scan', {})}>
            {scan ? 'Check Again' : 'Check Now'}
          </button>
        </div>
      </div>
      {scan && (
        <div className="mt-4">
          {scan.findings.map((finding) => (
            <FindingRow key={finding.id} finding={finding} scan={scan} />
          ))}
          <div className="between divided">
            <span className="sub">Checked {when(scan.finished)}</span>
            <span className="sub">
              {plural(scan.checked.apps, 'app')} · {plural(scan.checked.downloads, 'download')} ·{' '}
              {plural(scan.checked.startupItems, 'startup item')}
            </span>
          </div>
          {log && (
            <div className="between divided">
              <span className="sub">XProtect, last {plural(days, 'day')}</span>
              <span className="sub">
                {plural(log.filesChecked, 'file')} checked · {plural(log.backgroundScans, 'background scan')} ·{' '}
                {log.detections.length ? plural(log.detections.length, 'detection') : 'nothing detected'}
              </span>
            </div>
          )}
          {scan.deep && (
            <div className="between divided">
              <span className="sub">Deeper check</span>
              <span className="sub">
                {scan.deep.problem ??
                  `${scan.deep.scanner} · ${plural(scan.deep.filesScanned, 'file')} · ${plural(scan.deep.matches, 'match', 'matches')}`}
              </span>
            </div>
          )}
          {scan.unsignedApps.length > 0 && (
            <div className="between divided flex-nowrap! items-start!">
              <span className="sub flex-none">Made on this Mac, not signed</span>
              <span className="sub text-right">{scan.unsignedApps.join(', ')}</span>
            </div>
          )}
        </div>
      )}
      <div className="between divided mt-4">
        <span className="sub">Extra scanners</span>
        <span className="sub">
          {installed.length ? installed.map((scanner) => scanner.title).join(', ') + ' installed' : 'None installed, none needed'}
        </span>
      </div>
      <p className="sub divided">{s.limits}</p>
    </section>
  )
}

const kinds = [
  { value: 'all', label: 'All Kinds' },
  { value: 'loginItem', label: 'Login Items' },
  { value: 'launchAgent', label: 'Launch Agents' },
  { value: 'launchDaemon', label: 'Launch Daemons' },
  { value: 'privilegedHelper', label: 'Helper Tools' },
  { value: 'systemExtension', label: 'System Extensions' },
  { value: 'profile', label: 'Profiles' },
] as const
type Kind = (typeof kinds)[number]['value']

function StartupRow({ item }: { item: StartupItemDTO }) {
  const signer = item.developer ?? item.signing?.title
  return (
    <div className="between divided flex-nowrap! items-start!">
      <div className="min-w-0">
        <b className="row">
          <i className={'dot ' + riskTone[item.risk]} />
          <span className="truncate">{item.name}</span>
          <span className="pill">{item.sourceTitle}</span>
          {item.enabled === false && <span className="pill">Off</span>}
        </b>
        <p className="sub mt-1">{item.reasons.length ? item.reasons.join(' ') : signer}</p>
        {item.reasons.length > 0 && (item.executable ?? item.path) && (
          <p className="sub muted truncate">{item.executable ?? item.path}</p>
        )}
      </div>
      <div className="row flex-none">
        {item.path && <button onClick={() => reveal(item.path!)}>Show in Finder</button>}
        <button onClick={() => settings(item.settingsURL)}>Settings</button>
      </div>
    </div>
  )
}

function Startup({ s }: { s: SecuritySectionDTO }) {
  const startup = s.startup
  const [filter, setFilter] = useState<'Flagged' | 'All'>('Flagged')
  const [kind, setKind] = useState<Kind>('all')
  const [query, setQuery] = useState('')
  const flagged = useMemo(() => startup?.items.filter((item) => item.risk !== 'clean').length ?? 0, [startup])
  // With nothing flagged, the full list is the only thing worth showing.
  const showAll = filter === 'All' || flagged === 0
  const rows = useMemo(() => {
    const q = query.trim().toLocaleLowerCase()
    return (startup?.items ?? []).filter(
      (item) =>
        (showAll || item.risk !== 'clean') &&
        (kind === 'all' || item.source === kind) &&
        (!q || [item.name, item.developer, item.executable, item.path].some((text) => text?.toLocaleLowerCase().includes(q))),
    )
  }, [startup, showAll, kind, query])
  if (!startup) return null
  return (
    <section className="card">
      <div className="between">
        <div>
          <h2>Starts by Itself</h2>
          <p className="sub mt-1">{startup.summary}</p>
        </div>
        <div className="row flex-wrap">
          {flagged > 0 && <Segmented options={['Flagged', 'All'] as const} value={filter} onChange={setFilter} />}
          <Select label="Kind" value={kind} options={kinds} onChange={setKind} align="right" />
          <input
            type="search"
            placeholder="Search startup items"
            aria-label="Search startup items"
            value={query}
            onChange={(e) => setQuery(e.target.value)}
          />
        </div>
      </div>
      <div className="mt-4">
        {rows.map((item) => (
          <StartupRow key={item.id} item={item} />
        ))}
        {!rows.length && <p className="empty divided">Nothing matches.</p>}
        {!startup.loginItemsRead && (
          <div className="between divided">
            <div>
              <b>Your Login Items</b>
              <p className="sub mt-1">macOS asks for your password before it lists them.</p>
            </div>
            <button disabled={s.scanning} onClick={() => glade.call('security.scan', { loginItems: true })}>
              Include Login Items…
            </button>
          </div>
        )}
      </div>
    </section>
  )
}

function PermissionGroup({ group, query }: { group: PermissionGroupDTO; query: string }) {
  const grants = query
    ? group.grants.filter((grant) => [grant.name, grant.bundleID].some((text) => text?.toLocaleLowerCase().includes(query)))
    : group.grants
  if (query && !grants.length) return null
  return (
    <section className="card">
      <div className="between flex-nowrap!">
        <div className="min-w-0">
          <h2 className="row">
            {group.title}
            {!group.keptPerUser && <span className="pill">{number(group.grants.length, 0)}</span>}
          </h2>
          <p className="sub mt-1">{group.detail}</p>
        </div>
        <button className="flex-none" onClick={() => settings(group.settingsURL)}>
          Manage in System Settings
        </button>
      </div>
      {grants.length > 0 && (
        <div className="mt-4">
          {grants.map((grant) => (
            <div key={grant.id} className="row divided">
              <AppIcon path={grant.path?.endsWith('.app') ? grant.path : undefined} bundleId={grant.bundleID} />
              <div className="grow min-w-0">
                <b className="truncate">{grant.name}</b>
                {grant.detail && <p className="sub">{grant.detail}</p>}
              </div>
              {grant.access === 'limited' && <span className="pill">Limited</span>}
              <span className="sub">{grant.modified ? shortDate.format(new Date(grant.modified)) : ''}</span>
            </div>
          ))}
        </div>
      )}
      {!grants.length && !group.keptPerUser && <p className="sub divided mt-4">No apps</p>}
    </section>
  )
}

function Permissions({ s }: { s: SecuritySectionDTO }) {
  const [query, setQuery] = useState('')
  const permissions = s.permissions
  if (!permissions) return null
  if (permissions.needsFullDiskAccess)
    return (
      <div className="between card">
        Allow Full Disk Access to see which apps have permissions.
        <button onClick={() => glade.call('system.openFullDiskAccess')}>Open Full Disk Access</button>
      </div>
    )
  const q = query.trim().toLocaleLowerCase()
  const shared = permissions.groups.filter((group) => !group.keptPerUser),
    own = permissions.groups.filter((group) => group.keptPerUser)
  return (
    <>
      <input
        type="search"
        placeholder="Search apps"
        aria-label="Search apps"
        value={query}
        onChange={(e) => setQuery(e.target.value)}
      />
      {shared.map((group) => (
        <PermissionGroup key={group.id} group={group} query={q} />
      ))}
      {!q && (
        <div className="pair">
          {own.map((group) => (
            <PermissionGroup key={group.id} group={group} query={q} />
          ))}
        </div>
      )}
    </>
  )
}

export default function SecurityScreen() {
  const {
    state: { security: s, demo },
  } = useGlade(['security', 'demo'])
  const [tab, setTab] = useState<Tab>(tabNames[demo.securityTab ?? ''] ?? 'Protections')
  const count = s.permissions?.groups.reduce((sum, group) => sum + group.grants.length, 0)
  return (
    <div className="stack">
      <div className="between">
        <Segmented options={tabs} value={tab} onChange={setTab} />
        <div className="row sub">
          <span>
            {tab === 'Protections'
              ? s.summary
              : tab === 'App Permissions'
                ? count != null && !s.permissions?.needsFullDiskAccess && plural(count, 'permission') + ' granted'
                : s.startup && plural(s.startup.items.length, 'startup item')}
          </span>
          <button disabled={s.refreshing} onClick={() => glade.call('security.refresh')}>
            {s.refreshing ? 'Checking…' : 'Refresh'}
          </button>
        </div>
      </div>
      {tab === 'Protections' ? (
        <Protections s={s} />
      ) : tab === 'App Permissions' ? (
        <Permissions s={s} />
      ) : (
        <>
          <MalwareCheck s={s} />
          <Startup s={s} />
        </>
      )}
    </div>
  )
}
