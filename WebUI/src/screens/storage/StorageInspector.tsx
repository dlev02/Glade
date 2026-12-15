import { useMemo } from 'react'
import { AppWindow, Bot, Box, Code2, Ellipsis, Folder, HardDrive, Lock, PanelRight, Smartphone } from 'lucide-react'
import { glade, useGlade } from '../../bridge/client'
import type { FindingDTO } from '../../bridge/types'
import { AppIcon, useMenu } from '../../components/UI'
import { bytes, number } from '../../utils/format'
import { combinedBytes, selectable, setChecked, useChecked, useHighlights, useStorageActions } from './storageSelection'

const symbols = {
  apps: AppWindow,
  agents: Bot,
  developer: Code2,
  files: Folder,
  models: Box,
  simulators: Smartphone,
  system: HardDrive,
}

export function FindingIcon({ item, size = 28 }: { item: FindingDTO; size?: number }) {
  if (item.isApp) {
    return <AppIcon path={item.app?.bundlePath ?? item.paths[0]} bundleId={item.app?.bundleID} size={size} />
  }
  const Icon = symbols[item.family]
  const colour = 'var(--' + item.family + ')'
  return (
    <span className="fallback" style={{
      width: size,
      height: size,
      color: colour,
      background: 'color-mix(in srgb, ' + colour + ' 12%, transparent)',
    }}>
      <Icon />
    </span>
  )
}

const recovery = {
  automatic: ['Rebuilds itself', 'good'],
  redownload: ['Downloads again', 'blue'],
  reinstall: ['Reinstall to restore', 'warning'],
  permanent: ['Permanent', 'danger'],
}

export function Recovery({ item }: { item: FindingDTO }) {
  const [title, token] = recovery[item.recovery]
  const colour = 'var(--' + token + ')'
  return (
    <span className="pill" title={item.recoveryExplanation} style={{
      color: colour,
      background: 'color-mix(in srgb, ' + colour + ' 10%, transparent)',
    }}>{title}</span>
  )
}

export function Uninstaller({ item }: { item: FindingDTO }) {
  return (
    <button
      disabled={!item.app?.uninstaller}
      onClick={event => {
        event.stopPropagation()
        void glade.call('storage.openUninstaller', { id: item.id })
      }}
    >Open Uninstaller</button>
  )
}

function Inclusion({ item, checked }: { item: FindingDTO; checked: boolean }) {
  if (item.hasOwnUninstaller) {
    return (
      <div>
        <p className="sub mb-2">{item.blockers.find(blocker => blocker.kind === 'ownUninstaller')?.detail
          ?? 'This app has its own uninstaller.'}</p>
        <Uninstaller item={item} />
      </div>
    )
  }
  if (!selectable(item)) {
    return (
      <div className="sub">
        {item.blockers.map(blocker => (
          <p key={blocker.detail} className="flex gap-2"><Lock />{blocker.detail}</p>
        ))}
        {!item.blockers.length && (item.isAppOpen ? 'Quit the app first.' : 'Can’t be removed now.')}
      </div>
    )
  }
  return (
    <div>
      <label className="row w-full cursor-pointer justify-between py-1 -my-1">
        <span className="font-medium">Include in clean</span>
        <input type="checkbox" checked={checked} onChange={event => setChecked([item], event.target.checked)} />
      </label>
      {item.needsPassword && <p className="sub mt-2">Finder asks for your password to move this app.</p>}
    </div>
  )
}

function Details({ item }: { item: FindingDTO }) {
  const facts = [...item.evidence]
  if (item.keeps) facts.push('Keeps the copy at ' + item.keeps)
  if (item.project) facts.push('Part of ' + item.project)
  if (item.isApp && !facts.some(line => line.startsWith('Last '))) {
    if (item.app?.lastOpened) {
      facts.push('Last opened ' + new Date(item.app.lastOpened).toLocaleDateString('en-GB'))
    } else if (item.lastUsedText) facts.push(item.lastUsedText)
  }
  if (!item.isApp && item.fileCount) facts.push(number(item.fileCount) + (item.fileCount === 1 ? ' file' : ' files'))
  if (!facts.length) return null
  return (
    <section>
      <h3 className="mb-2">{item.isApp ? 'Details' : 'Evidence'}</h3>
      <ul className="sub list-disc space-y-1 pl-4">
        {Array.from(new Set(facts), fact => <li key={fact}>{fact}</li>)}
      </ul>
    </section>
  )
}

function Locations({ item }: { item: FindingDTO }) {
  const { pathActions } = useStorageActions()
  const menu = useMenu()
  const app = item.isApp ? item.app : undefined
  const parts = app ? [{ path: app.bundlePath, label: 'The app', bytes: app.bundleBytes }, ...app.parts] : []
  if (!app && !item.paths.length) return null
  return (
    <>
      <section>
        <h3 className="mb-2">{app ? selectable(item) ? 'Goes to the Trash' : 'Takes up' : 'Paths'}</h3>
        {parts.map(part => (
          <div key={part.path} className="row divided" onContextMenu={event => menu.show(event, pathActions([part.path], false))}>
            <span className="grow">{part.label}</span>
            <span className="sub shrink-0">{bytes(part.bytes)}</span>
            <button
              className="icon"
              title={'Show in Finder — ' + part.path}
              aria-label={'Show ' + part.label + ' in Finder'}
              onClick={() => glade.call('system.showInFinder', { paths: [part.path] })}
            ><Folder /></button>
          </div>
        ))}
        {!app && item.paths.map(path => (
          <div key={path} className="row divided" onContextMenu={event => menu.show(event, pathActions([path]))}>
            <span className="sub grow select-text">{path}</span>
            <button className="icon" aria-label={'Actions for ' + path} onClick={event => menu.show(event, pathActions([path]))}>
              <Ellipsis />
            </button>
          </div>
        ))}
      </section>
      {app && app.kept.length > 0 && (
        <section>
          <h3 className="mb-2">Stays</h3>
          {app.kept.map(part => (
            <div className="divided" key={part.path}>
              <p>{part.label}</p>
              <p className="sub">{part.reason}</p>
            </div>
          ))}
        </section>
      )}
      {menu.popup}
    </>
  )
}

export default function StorageInspector() {
  const { state, open } = useGlade(['scan', 'cleanSelection'])
  const ids = useHighlights()
  const { checked, overrides } = useChecked()
  const { review, busy } = useStorageActions()
  const items = useMemo(() => state.scan?.findings.filter(item => ids.has(item.id)) ?? [], [state.scan, ids])
  const item = items[0]
  if (!item) {
    const selected = state.scan?.findings.filter(finding => checked.has(finding.id)) ?? []
    const { count, selectedBytes, immediateBytes, trashBytes } = state.cleanSelection
    if (!count || !selected.length) {
      return <div className="empty"><PanelRight className="mx-auto mb-2" />Select an item to inspect</div>
    }
    const groups = new Map<string, { title: string; family: FindingDTO['family']; items: FindingDTO[] }>()
    for (const finding of selected) {
      let group = groups.get(finding.category)
      if (!group) {
        group = { title: finding.categoryTitle, family: finding.family, items: [] }
        groups.set(finding.category, group)
      }
      group.items.push(finding)
    }
    const byCategory = Array.from(groups.values())
      .map(group => ({ ...group, total: combinedBytes(group.items) }))
      .sort((first, second) => second.total - first.total)
    const action = immediateBytes
      ? 'Free Up ' + bytes(immediateBytes)
      : 'Move ' + number(count) + (count === 1 ? ' Item' : ' Items') + ' to Trash…'
    return (
      <div className="stack tabular-nums">
        <div>
          <p className="sub">Ready to clean</p>
          <div className="metric mt-1">{bytes(selectedBytes)}</div>
          <p className="sub mt-1">
            {number(count)} {count === 1 ? 'item' : 'items'}
            {immediateBytes > 0 && ' · ' + bytes(immediateBytes) + ' now'}
            {trashBytes > 0 && ' · ' + bytes(trashBytes) + ' to Trash'}
          </p>
        </div>
        <button className="w-full" disabled={busy} onClick={() => open('clean')}>
          {action}
        </button>
        <section>
          <h3 className="mb-2">By category</h3>
          {byCategory.map(group => (
            <div key={group.title} className="row divided">
              <i className="dot" style={{ color: 'var(--' + group.family + ')' }} />
              <span className="grow truncate">{group.title}</span>
              <span className="sub shrink-0">{bytes(group.total)}</span>
            </div>
          ))}
        </section>
      </div>
    )
  }

  if (items.length > 1) {
    const removable = items.filter(selectable)
    return (
      <div className="stack tabular-nums">
        <h2>{number(items.length)} items</h2>
        <div className="metric">{bytes(combinedBytes(items))}</div>
        <p className="sub">{number(removable.length)} removable · {number(items.length - removable.length)} blocked</p>
        <div className="row">
          <button disabled={removable.every(item => checked.has(item.id))} onClick={() => setChecked(removable, true)}>Select All</button>
          <button disabled={!removable.some(item => checked.has(item.id))} onClick={() => setChecked(removable, false)}>Deselect All</button>
        </div>
        <button className="primary" disabled={!removable.length || busy} onClick={() => review(removable)}>Free Up Selected…</button>
      </div>
    )
  }

  const app = item.isApp && item.app
  return (
    <div className="stack tabular-nums [overflow-wrap:anywhere]" key={item.id}>
      <div>
        {app ? <FindingIcon item={item} size={48} /> : (
          <span className="pill gap-2">
            <i className="dot" style={{ color: 'var(--' + item.family + ')' }} />{item.categoryTitle}
          </span>
        )}
        <h2 className="mt-2">{item.title}</h2>
        {app && <p className="sub">{[app.version && 'Version ' + app.version, app.sourceTitle].filter(Boolean).join(' · ')}</p>}
        <div className="metric mt-3">{bytes(item.bytes)}</div>
        {!app && <p className="sub mt-3">{item.detail}</p>}
      </div>
      <section className="rounded-xl border border-(--border-subtle) bg-(--bg-surface) p-3">
        {app && <h3 className="mb-2">Uninstall</h3>}
        {!app && item.isBlocked && <h3 className="mb-2">Can’t be removed now</h3>}
        <Inclusion item={item} checked={checked.has(item.id)} />
        {!app && (overrides.has(item.id) || item.reason) && (
          <p className="sub mt-2">{overrides.has(item.id) ? 'You chose this.' : item.reason}</p>
        )}
      </section>
      {!app && (
        <section>
          <Recovery item={item} />
          <p className="sub mt-2">{item.recoveryExplanation}</p>
          <h3 className="mt-3">How it’s removed</h3>
          <p className="sub">{item.removalText}</p>
        </section>
      )}
      <Locations item={item} />
      <Details item={item} />
    </div>
  )
}
