import { useEffect, useMemo, useState } from 'react'
import { Ellipsis, Lock, Puzzle, RefreshCw } from 'lucide-react'
import { glade, useGlade } from '../../bridge/client'
import type { AppUpdateDTO, AppUpdatesDTO, ExtensionDTO, FindingDTO } from '../../bridge/types'
import { AppIcon, ProgressBar, Segmented, Select, useMenu } from '../../components/UI'
import { bytes, number } from '../../utils/format'
import { FindingIcon, Recovery } from './StorageInspector'
import { ago, useCleanClosed } from './storageExtras'
import { combinedBytes, selectable, setChecked, useChecked, useStorageActions } from './storageSelection'

const kinds = ['Apps', 'Updates', 'Leftovers', 'Extensions'] as const
type Kind = typeof kinds[number]
const kindNames: Record<string, Kind> = { apps: 'Apps', updates: 'Updates', leftovers: 'Leftovers', extensions: 'Extensions' }
const orders = ['Largest', 'Least Used'] as const

function showInCleanup(id: string) {
  window.__gladeDispatch?.({ type: 'command', name: 'revealFinding', payload: { id } })
}

const panel = 'overflow-hidden rounded-xl border border-(--border-subtle) bg-(--bg-surface)'
const heading = 'between bg-(--bg-hover) px-4 py-2'
const line = 'row border-t border-(--border-subtle) px-4 py-2'

function Apps() {
  const { state, open, notify } = useGlade(['scan', 'scanState'])
  const { busy, review, pathActions } = useStorageActions()
  const [query, setQuery] = useState('')
  const [order, setOrder] = useState<typeof orders[number]>('Largest')
  const menu = useMenu()
  const apps = useMemo(() => {
    const needle = query.trim().toLocaleLowerCase()
    const list = (state.scan?.findings ?? []).filter(item => item.isApp && !item.windowOnly &&
      (!needle || item.title.toLocaleLowerCase().includes(needle)))
    const opened = (item: FindingDTO) => (item.lastUsed ? Date.parse(item.lastUsed) : 0)
    return list.sort((a, b) => (order === 'Largest' ? b.bytes - a.bytes : opened(a) - opened(b)) || a.title.localeCompare(b.title))
  }, [state.scan, query, order])

  async function reset(item: FindingDTO) {
    const result = await glade.call('apps.reset', { id: item.id })
    if (result.refusal) notify(result.refusal)
    else open('clean', { sinceISO: new Date().toISOString(), returnTo: 'storage' })
  }

  if (!state.scan) return <Unscanned />
  return (
    <>
      <div className="between">
        <span className="sub shrink-0">Sort by</span>
        <Select label="Sort apps by" options={orders.map(value => ({ value, label: value }))} value={order} onChange={setOrder} />
        <input type="search" className="min-w-0 grow" aria-label="Search apps" placeholder="Search apps"
          value={query} onChange={event => setQuery(event.target.value)} />
      </div>
      <section className={panel}>
        <div className={heading}>
          <strong>{number(apps.length, 0)} {apps.length === 1 ? 'app' : 'apps'}</strong>
          <strong>{bytes(combinedBytes(apps))}</strong>
        </div>
        {apps.map(item => {
          const data = item.app?.dataBytes ?? 0
          const canReset = !!item.app?.parts.length && data > 0
          const blocked = item.isBlocked && !item.hasOwnUninstaller && !item.isAppOpen
          const actions = () => ({
            'Uninstall…': selectable(item) && !busy && (() => review([item])),
            'Reset App…': canReset && !item.isAppOpen && !busy && (() => reset(item)),
            'Open Uninstaller': item.hasOwnUninstaller && !!item.app?.uninstaller &&
              (() => glade.call('storage.openUninstaller', { id: item.id })),
            'Show in Cleanup': () => showInCleanup(item.id),
            ...pathActions(item.paths.slice(0, 1), false),
          })
          return (
            <div key={item.id} className={line + ' hoverable'} title={item.paths[0]} onContextMenu={event => menu.show(event, actions())}>
              <AppIcon path={item.app?.bundlePath ?? item.paths[0]} bundleId={item.app?.bundleID} size={32} />
              <div className="min-w-0 grow">
                <p className="truncate font-medium">{item.title}</p>
                <p className="sub truncate">
                  {[item.isAppOpen ? 'Open now' : item.lastUsedText, item.app?.version && 'Version ' + item.app.version].filter(Boolean).join(' · ')}
                </p>
              </div>
              {item.app?.sourceTitle && <span className="pill shrink-0">{item.app.sourceTitle}</span>}
              <div className="w-[88px] shrink-0 text-right">
                <p>{bytes(item.bytes)}</p>
                {data > 0 && <p className="sub">{bytes(data)} data</p>}
              </div>
              <div className="row w-[236px] shrink-0 justify-end">
                {blocked ? (
                  <span className="row sub" title={item.blockers[0]?.detail}><Lock />Can’t be removed</span>
                ) : (
                  <>
                    <button disabled={!canReset || item.isAppOpen || busy} title={item.isAppOpen ? 'Quit it first' : undefined}
                      onClick={() => reset(item)}>Reset App…</button>
                    {item.hasOwnUninstaller ? (
                      <button disabled={!item.app?.uninstaller}
                        onClick={() => glade.call('storage.openUninstaller', { id: item.id })}>Open Uninstaller</button>
                    ) : (
                      <button disabled={!selectable(item) || busy} title={item.isAppOpen ? 'Quit it first' : undefined}
                        onClick={() => review([item])}>Uninstall…</button>
                    )}
                  </>
                )}
              </div>
            </div>
          )
        })}
        {!apps.length && <p className="empty">{query.trim() ? 'No matching apps' : 'No apps found'}</p>}
      </section>
      {menu.popup}
    </>
  )
}

function Unscanned() {
  const { state } = useGlade(['scanState'])
  const scanning = state.scanState.status === 'scanning'
  return (
    <section className="card empty">
      {scanning ? <ProgressBar label="Storage scan" /> : (
        <button className="primary" onClick={() => glade.call('storage.scan')}>Scan Storage</button>
      )}
    </section>
  )
}

function UpdateRows({ title, items, action, children }: {
  title: string
  items: AppUpdateDTO[]
  action?: React.ReactNode
  children?: (item: AppUpdateDTO) => React.ReactNode
}) {
  if (!items.length) return null
  return (
    <section className={panel}>
      <div className={heading}><strong>{title}</strong>{action ?? <span className="sub">{number(items.length, 0)}</span>}</div>
      {items.map(item => (
        <div key={item.id} className={line} title={item.bundlePath}>
          <AppIcon path={item.bundlePath} size={28} />
          <p className="min-w-0 grow truncate font-medium">{item.name}</p>
          {item.latest ? (
            <span className="shrink-0"><span className="sub">{item.installed ?? '—'} → </span><strong>{item.latest}</strong></span>
          ) : <span className="sub shrink-0">{item.installed}</span>}
          {children?.(item)}
        </div>
      ))}
    </section>
  )
}

function Updates() {
  const { notify } = useGlade([])
  const [updates, set] = useState<AppUpdatesDTO>()

  useEffect(() => {
    let active = true
    const id = setTimeout(() => {
      void glade.call('updates.state').then(next => { if (active) set(next) })
    }, updates ? 1000 : 0)
    return () => {
      active = false
      clearTimeout(id)
    }
  }, [updates?.checking ? updates : undefined])

  if (!updates?.outdated) return null
  const check = async () => set(await glade.call('updates.check'))
  return (
    <>
      <div className="between">
        <span className="sub">{updates.checking ? 'Asking Homebrew…' : updates.checked ? 'Checked ' + ago(updates.checked).toLowerCase() : ''}</span>
        <button className={updates.hasChecked ? undefined : 'primary'} disabled={updates.checking} onClick={check}>
          <RefreshCw />Check for Updates
        </button>
      </div>
      {updates.checking && <ProgressBar label="Checking for updates" />}
      {updates.problem && <p className="warn">{updates.problem}</p>}
      {updates.hasChecked && !updates.checking && (
        <>
          <UpdateRows title="Updates Available" items={updates.outdated}>
            {item => item.command && (
              <button className="shrink-0" title={item.command} onClick={async () => {
                await glade.call('system.copyText', { text: item.command ?? '' })
                notify('Copied. Paste it into Terminal to update ' + item.name + '.')
              }}>Copy Update Command</button>
            )}
          </UpdateRows>
          {!updates.outdated.length && !updates.problem && (
            <section className="card empty">
              {updates.hasHomebrew ? 'Apps installed with Homebrew are up to date' : 'Homebrew isn’t installed, so there is nothing for Glade to ask'}
            </section>
          )}
          <UpdateRows title="Updated by the App Store" items={updates.appStore}
            action={<button onClick={() => glade.call('updates.openAppStore')}>Open App Store</button>} />
          <UpdateRows title="Update Themselves" items={updates.selfUpdating} />
        </>
      )}
    </>
  )
}

function Leftovers() {
  const { state } = useGlade(['scan', 'scanState'])
  const { checked } = useChecked()
  const { busy, review, pathActions } = useStorageActions()
  const menu = useMenu()
  const items = useMemo(() => (state.scan?.findings ?? [])
    .filter(item => !item.windowOnly && (item.category === 'appLeftovers' || item.category === 'appCopies'))
    .sort((a, b) => b.bytes - a.bytes), [state.scan])
  const ticked = items.filter(item => checked.has(item.id) && selectable(item))
  if (!state.scan) return <Unscanned />
  if (!items.length) return <section className="card empty">Nothing left behind by apps you removed</section>
  return (
    <section className={panel}>
      <div className={heading}>
        <strong>{number(items.length, 0)} {items.length === 1 ? 'item' : 'items'} from apps that are gone</strong>
        <strong>{bytes(combinedBytes(items))}</strong>
      </div>
      {items.map(item => (
        <div key={item.id} className={line + ' hoverable selectable-row'} title={item.paths.join('\n')}
          onContextMenu={event => menu.show(event, {
            'Show in Cleanup': () => showInCleanup(item.id),
            ...pathActions(item.paths, item.paths.length === 1),
          })}>
          {selectable(item) ? (
            <label className="check-hit">
              <input type="checkbox" checked={checked.has(item.id)} aria-label={'Include ' + item.title}
                onChange={event => setChecked([item], event.target.checked)} />
            </label>
          ) : <span className="muted -ml-2 flex w-[34px] shrink-0 justify-center" title={item.blockers[0]?.detail}><Lock style={{ width: 13 }} /></span>}
          <FindingIcon item={item} />
          <div className="min-w-0 grow">
            <p className="truncate font-medium">{item.title}</p>
            <p className="sub truncate">{[item.lastUsedText, item.locationText].filter(Boolean).join(' · ')}</p>
          </div>
          <Recovery item={item} />
          <span className="w-[72px] shrink-0 text-right">{bytes(item.bytes)}</span>
        </div>
      ))}
      <div className="between border-t border-(--border-subtle) px-4 py-2.5">
        <span className="sub">{ticked.length ? number(ticked.length, 0) + ' selected · ' + bytes(combinedBytes(ticked)) : 'Nothing selected'}</span>
        <button className="primary" disabled={!ticked.length || busy} onClick={() => review(ticked)}>Review…</button>
      </div>
      {menu.popup}
    </section>
  )
}

function Extensions() {
  const { open, notify } = useGlade([])
  const [items, set] = useState<ExtensionDTO[]>()
  const menu = useMenu()
  const load = () => glade.call('extensions.list').then(result => set(result.items ?? []))

  useEffect(() => {
    void load()
  }, [])
  useCleanClosed(() => {
    void load()
  })

  const groups = useMemo(() => {
    const byKind = new Map<string, ExtensionDTO[]>()
    for (const item of items ?? []) {
      if (!byKind.has(item.kindTitle)) byKind.set(item.kindTitle, [])
      byKind.get(item.kindTitle)?.push(item)
    }
    return [...byKind.entries()]
  }, [items])

  async function trash(item: ExtensionDTO) {
    if (!item.path) return
    const result = await glade.call('extensions.remove', { path: item.path })
    if (result.refusal) notify(result.refusal)
    else open('clean', { sinceISO: new Date().toISOString(), returnTo: 'storage' })
  }

  if (!items) return <section className="card"><ProgressBar label="Listing extensions" /></section>
  return (
    <>
      <div className="between">
        <span className="sub">{number(items.length, 0)} {items.length === 1 ? 'add-on' : 'add-ons'}</span>
        <button onClick={() => glade.call('extensions.openSettings')}>Open Extension Settings</button>
      </div>
      {groups.map(([title, rows]) => (
        <section key={title} className={panel}>
          <div className={heading}><strong>{title}</strong><span className="sub">{number(rows.length, 0)}</span></div>
          {rows.map(item => {
            const path = item.path
            const finding = item.findingId
            const actions = () => ({
              'Move to Trash…': item.removable && (() => trash(item)),
              'Show in Cleanup': finding && (() => showInCleanup(finding)),
              'Show in Finder': path && (() => glade.call('system.showInFinder', { paths: [path] })),
              'Copy Path': path && (() => glade.call('system.copyText', { text: path })),
              'Open Extension Settings': item.scope === 'insideApp' && (() => glade.call('extensions.openSettings')),
            })
            return (
              <div key={item.id} className={line + ' hoverable'} title={path ?? item.id} onContextMenu={event => menu.show(event, actions())}>
                <span className="fallback" style={{ width: 28, height: 28 }}><Puzzle /></span>
                <div className="min-w-0 grow">
                  <p className="truncate font-medium">{item.name}</p>
                  <p className="sub truncate">{item.detail}</p>
                </div>
                {item.isOldVersion && <span className="pill warn shrink-0">Old version</span>}
                <span className="w-[72px] shrink-0 text-right">{item.bytes != null ? bytes(item.bytes) : ''}</span>
                <div className="row w-[176px] shrink-0 justify-end">
                  {item.enabled != null && <span className={'pill' + (item.enabled ? ' good' : '')}>{item.enabled ? 'On' : 'Off'}</span>}
                  {item.removable && <button onClick={() => trash(item)}>Move to Trash…</button>}
                  {!item.removable && finding && <button onClick={() => showInCleanup(finding)}>Show in Cleanup</button>}
                  <button title="Actions" aria-label={'Actions for ' + item.name} className="icon"
                    onClick={event => menu.show(event, actions(), { anchor: event.currentTarget })}><Ellipsis /></button>
                </div>
              </div>
            )
          })}
        </section>
      ))}
      {!items.length && <p className="empty">No add-ons found</p>}
      {menu.popup}
    </>
  )
}

export default function AppsExtensionsTab({ initial }: { initial?: string }) {
  const [kind, setKind] = useState<Kind>(kindNames[initial ?? ''] ?? 'Apps')
  return (
    <div className="stack tabular-nums">
      <div className="row"><Segmented exact options={kinds} value={kind} onChange={setKind} /></div>
      {kind === 'Apps' && <Apps />}
      {kind === 'Updates' && <Updates />}
      {kind === 'Leftovers' && <Leftovers />}
      {kind === 'Extensions' && <Extensions />}
    </div>
  )
}
