import { memo, useEffect, useLayoutEffect, useMemo, useRef, useState, type KeyboardEvent, type MouseEvent, type RefObject } from 'react'
import { ChevronRight, HardDrive, Lock, ScanSearch, Sparkles } from 'lucide-react'
import { glade, useGlade } from '../../bridge/client'
import type { FindingDTO } from '../../bridge/types'
import { ProgressBar, Segmented, Select, useMenu } from '../../components/UI'
import { bytes, number, percent } from '../../utils/format'
import { FindingIcon, Recovery, Uninstaller } from './StorageInspector'
import { combinedBytes, highlight, selectable, setChecked, useChecked, useHighlights, useStorageActions } from './storageSelection'
import AppsExtensionsTab from './AppsExtensionsTab'
import DuplicatesPhotosTab from './DuplicatesPhotosTab'
import StorageMapTab from './StorageMapTab'
import { showStorageTab, storageTabs, useStorageTab } from './storageExtras'

/** The last command Cleanup acted on, so coming back to the tab doesn’t act on it again. */
let handledCommand: unknown

const scopes = ['ready', 'everything', 'review'] as const
type Scope = typeof scopes[number]

function includes(scope: Scope, item: FindingDTO) {
  if (scope === 'ready') return !item.isBlocked && item.risk !== 'personal'
  if (scope === 'review') {
    return item.category === 'installedApps' || (!item.isBlocked && (item.risk === 'personal' || !item.autoLevel))
  }
  return true
}

function ordered(items: FindingDTO[]) {
  const now = Date.now()
  function priority(item: FindingDTO) {
    if (!item.isApp || !item.lastUsed) return item.bytes
    const days = Math.floor((now - Date.parse(item.lastUsed)) / 86400000)
    return item.bytes * Math.min(12, Math.max(0.25, days / 30))
  }
  const scores = new Map(items.map(item => [item, priority(item)]))
  items.sort((first, second) => scores.get(second)! - scores.get(first)! || first.title.localeCompare(second.title))
  const ids = new Set(items.map(item => item.id))
  const children = new Map<string, FindingDTO[]>()
  const roots: FindingDTO[] = []
  for (const item of items) {
    if (!item.within || !ids.has(item.within)) roots.push(item)
    else {
      if (!children.has(item.within)) children.set(item.within, [])
      children.get(item.within)?.push(item)
    }
  }
  const rows: { item: FindingDTO; depth: number }[] = []
  const seen = new Set<string>()
  function place(item: FindingDTO, depth = 0) {
    if (seen.has(item.id)) return
    seen.add(item.id)
    rows.push({ item, depth: Math.min(depth, 2) })
    children.get(item.id)?.forEach(child => place(child, depth + 1))
  }
  roots.forEach(item => place(item))
  items.forEach(item => place(item))
  return rows
}

function grouped(items: FindingDTO[], scope: Scope, query: string) {
  const categories = new Map<string, FindingDTO[]>()
  const needle = query.trim().toLocaleLowerCase()
  for (const item of items) {
    if (item.windowOnly || !includes(scope, item)) continue
    if (needle && ![item.title, item.project, item.locationText, ...item.paths]
      .some(value => value?.toLocaleLowerCase().includes(needle))) continue
    if (!categories.has(item.category)) categories.set(item.category, [])
    categories.get(item.category)?.push(item)
  }
  return Array.from(categories.values(), findings => ({
    first: findings[0],
    rows: ordered(findings),
    choices: findings.filter(selectable),
    total: combinedBytes(findings),
    findings,
  })).sort((first, second) => second.total - first.total || first.first.categoryTitle.localeCompare(second.first.categoryTitle))
}

function GroupCheck({ items, title, checked }: { items: FindingDTO[]; title: string; checked: Set<string> }) {
  const count = items.filter(item => checked.has(item.id)).length
  return (
    <label className="check-hit" onClick={event => event.stopPropagation()}>
      <input
        type="checkbox"
        aria-label={'Select all ' + title}
        disabled={!items.length}
        ref={input => {
          if (input) input.indeterminate = count > 0 && count < items.length
        }}
        checked={count > 0 && count === items.length}
        onChange={event => setChecked(items, event.target.checked)}
      />
    </label>
  )
}

function ScanCard() {
  const { state } = useGlade(['scanState', 'snapshot'])
  const { status, done, total, activityTitle, activityBytes } = state.scanState
  const deepScan = () => glade.call('storage.scan', { deep: true })
  if (status === 'scanning') {
    return (
      <section className="card stack tabular-nums">
        <div className="between">
          <h2>Scanning storage</h2>
          <span className="sub">{number(done)} / {number(total)}</span>
        </div>
        <ProgressBar label="Storage scan" max={total || 1} value={total ? done : undefined} />
        <div className="row">
          <div className="min-w-0 grow">
            <p className="truncate">{activityTitle || 'Starting…'}</p>
            <p className="sub">{bytes(activityBytes ?? 0)} found</p>
          </div>
          <button onClick={() => glade.call('storage.cancelScan')}>Stop</button>
        </div>
      </section>
    )
  }
  return (
    <section className="card text-center">
      <div className="py-10">
        <HardDrive className="mx-auto mb-3 text-(--accent)" style={{ width: 32, height: 32 }} />
        <h2>{state.snapshot?.disk.name || 'Storage'}</h2>
        {state.snapshot && <p className="sub mt-1 tabular-nums">{bytes(state.snapshot.disk.availableBytes)} available</p>}
        <div className="row mt-5 flex-wrap justify-center">
          <button className="primary" onClick={() => glade.call('storage.scan')}>Scan Storage</button>
          <button onClick={deepScan}>Deep Scan</button>
        </div>
      </div>
    </section>
  )
}

function CleanBar() {
  const { state, open } = useGlade(['cleanSelection', 'cleanState'])
  const { count, immediateBytes, trashBytes } = state.cleanSelection
  const title = immediateBytes ? 'Free Up ' + bytes(immediateBytes)
    : trashBytes ? 'Move ' + number(count) + (count === 1 ? ' Item' : ' Items') + ' to Trash…' : 'Free Up'
  return (
    <div className="sticky bottom-0 z-10 mt-auto bg-(--bg-canvas) py-3 tabular-nums">
      <div className="between rounded-xl border border-(--border-strong) bg-(--bg-elevated) p-3">
        <div>
          <strong>{count ? number(count) + (count === 1 ? ' item' : ' items') : 'Nothing selected'}</strong>
          <p className="sub">
            {[
              immediateBytes > 0 && bytes(immediateBytes) + ' ready to free',
              trashBytes > 0 && bytes(trashBytes) + ' to the Trash',
            ].filter(Boolean).join(' · ')}
          </p>
        </div>
        <button className="primary" disabled={!count || state.cleanState.status === 'cleaning'} onClick={() => open('clean')}>
          {title}
        </button>
      </div>
    </div>
  )
}

export default function StorageScreen() {
  const { command } = useGlade([])
  const { tab, part } = useStorageTab()
  // Show in Storage and Find always mean the Cleanup list. A Find from before Storage
  // was opened is old news; a Show in Storage that brought you here is not.
  const arrivedWith = useRef(command)
  useEffect(() => {
    if (command === handledCommand) return
    if (command?.name === 'revealFinding' || (command?.name === 'find' && command !== arrivedWith.current)) showStorageTab('Cleanup')
  }, [command])
  return (
    <div className="stack">
      <div className="storage-tabs" role="group" aria-label="Storage">
        {storageTabs.map(name => (
          <button className="plain" key={name} aria-pressed={name === tab} onClick={() => showStorageTab(name)}>
            {name}
          </button>
        ))}
      </div>
      {tab === 'Cleanup' && <Cleanup />}
      {tab === 'Storage Map' && <StorageMapTab initial={part} />}
      {tab === 'Duplicates & Photos' && <DuplicatesPhotosTab initial={part} />}
      {tab === 'Apps & Extensions' && <AppsExtensionsTab initial={part} />}
    </div>
  )
}

function Cleanup() {
  const { state, command, notify } = useGlade(['scan', 'assistant', 'scanState', 'demo', 'config'])
  const { scan, assistant } = state
  const { advice } = assistant
  const provider = assistant.providers.find(provider => provider.id === assistant.activeProviderID)
  const thinking = assistant.state.status === 'thinking'
  const [scope, setScope] = useState<Scope>('ready')
  const [query, setQuery] = useState('')
  const [collapsed, setCollapsed] = useState(new Set<string>())
  const [target, setTarget] = useState<{ id: string }>()
  const search = useRef<HTMLInputElement>(null)
  const anchor = useRef('')
  const selected = useHighlights()
  const { checked, overrides } = useChecked()
  const menu = useMenu()
  const { busy, review, pathActions } = useStorageActions()
  const groups = useMemo(() => grouped(scan?.findings ?? [], scope, query), [scan, scope, query])
  const totals = useMemo(() => groups.map(group =>
    combinedBytes(group.findings.filter(item => checked.has(item.id)))), [groups, checked])
  const visible = useMemo(() => groups.flatMap(group => collapsed.has(group.first.category) ? [] : group.rows.map(row => row.item)), [groups, collapsed])
  const chosen = useMemo(() => visible.filter(item => selected.has(item.id)), [visible, selected])
  const byId = useMemo(() => new Map(scan?.findings.map(item => [item.id, item])), [scan])
  const scanning = state.scanState.status === 'scanning'

  function reveal(id: string) {
    const item = byId.get(id)
    if (!item) {
      notify('This item isn’t in the current scan.')
      return
    }
    if (!includes(scope, item)) setScope(includes('review', item) ? 'review' : 'everything')
    setQuery('')
    setCollapsed(previous => {
      const next = new Set(previous)
      next.delete(item.category)
      return next
    })
    anchor.current = id
    highlight([id])
    setTarget({ id })
  }

  useEffect(() => {
    if (chosen.length !== selected.size) highlight(chosen.map(item => item.id))
  }, [groups, collapsed])

  useLayoutEffect(() => {
    if (!target || scanning) return
    const row = document.getElementById('finding-' + target.id)
    row?.focus({ preventScroll: true })
    row?.scrollIntoView({ block: 'center' })
    setTarget(undefined)
  }, [target, scanning])

  useEffect(() => {
    if (scanning || !scan) return
    const title = state.demo.highlightTitle?.trim().toLocaleLowerCase()
    if (!title) return
    const words = title.split(/\s+/)
    const item = scan.findings.find(item => words.every(word => item.title.toLocaleLowerCase().includes(word)))
    if (item) reveal(item.id)
  }, [state.demo.highlightTitle, scan?.id, scanning])

  useEffect(() => {
    if (command === handledCommand) return
    if (command?.name === 'find') {
      handledCommand = command
      search.current?.focus()
    }
    if (command?.name === 'revealFinding' && scan && !scanning) {
      handledCommand = command
      const payload = command.payload
      if (payload && typeof payload === 'object' && 'id' in payload && typeof payload.id === 'string') {
        reveal(payload.id)
      }
    }
  }, [command, !!scan, scanning])

  const handlers = useRef({ choose, context, keyDown })
  useLayoutEffect(() => { handlers.current = { choose, context, keyDown } })

  if (!scan || scanning) return <ScanCard />

  function choose(event: MouseEvent, item: FindingDTO) {
    if (event.currentTarget instanceof HTMLElement) event.currentTarget.focus({ preventScroll: true })
    const start = visible.findIndex(row => row.id === anchor.current)
    if (event.shiftKey && start !== -1) {
      const end = visible.indexOf(item)
      highlight(visible.slice(Math.min(start, end), Math.max(start, end) + 1).map(row => row.id))
      return
    }
    anchor.current = item.id
    const next = new Set(event.metaKey ? selected : [])
    if (next.has(item.id)) next.delete(item.id)
    else next.add(item.id)
    highlight(next)
  }

  function context(event: MouseEvent, item: FindingDTO) {
    const items = selected.has(item.id) ? chosen : [item]
    if (!selected.has(item.id)) {
      anchor.current = item.id
      highlight([item.id])
    }
    const choices = items.filter(selectable)
    const verb = choices.every(item => item.isApp) ? 'Uninstall…'
      : choices.every(item => item.goesToTrash) ? 'Move to Trash…' : 'Free Up…'
    menu.show(event, {
      Select: choices.some(item => !checked.has(item.id)) && (() => setChecked(choices, true)),
      Deselect: choices.some(item => checked.has(item.id)) && (() => setChecked(choices, false)),
      [verb]: !busy && choices.length > 0 && (() => review(choices)),
      'Open Uninstaller': items.length === 1 && item.hasOwnUninstaller && !!item.app?.uninstaller &&
        (() => glade.call('storage.openUninstaller', { id: item.id })),
      ...pathActions(items.flatMap(item => item.paths), items.length === 1),
    })
  }

  function keyDown(event: KeyboardEvent, item: FindingDTO) {
    if (event.target !== event.currentTarget || busy || menu.popup) return
    const items = selected.has(item.id) ? chosen : [item]
    if (event.key === 'Enter') {
      highlight([item.id])
      inspect()
    } else if (event.key === ' ') {
      event.preventDefault()
      setChecked(items, items.some(item => selectable(item) && !checked.has(item.id)))
    } else if (event.key === 'Delete' || event.key === 'Backspace') {
      event.preventDefault()
      if (!event.repeat) void review(items)
    }
  }

  return (
    <div className="stack tabular-nums" style={{ minHeight: 'calc(100dvh - var(--chrome-h) - clamp(32px, 5cqw, 72px) - 46px)' }}>
      <div className="between">
        <Segmented options={scopes} value={scope} onChange={setScope} />
        <input ref={search} type="search" className="min-w-0 grow" aria-label="Search storage"
          placeholder="Search names or paths" value={query} onChange={event => setQuery(event.target.value)} />
      </div>
      <div className="between">
        <div className="row flex-wrap">
          <span className="sub">Cleanup level</span>
          <Select label="Cleanup level"
            options={[
              { value: 'careful', label: 'Careful' },
              { value: 'balanced', label: 'Balanced' },
              { value: 'aggressive', label: 'Aggressive' },
            ] as const}
            value={state.config.level}
            onChange={level => glade.call('storage.setLevel', { level })}
          />
          {overrides.size > 0 && (
            <button className="plain" onClick={() => glade.call('storage.resetSelection')}>Reset choices</button>
          )}
        </div>
        <div className="row shrink-0">
          <button disabled={thinking || !provider} onClick={() => glade.call('storage.advise')}>
            <Sparkles className="text-(--accent)" />{thinking ? 'Thinking…' : 'Ask ' + (provider?.name ?? 'Assistant')}
          </button>
          <button onClick={() => glade.call('storage.scan', { deep: true })}><ScanSearch />Deep Scan</button>
        </div>
      </div>
      {assistant.state.status === 'failed' && <p className="warn">{assistant.state.message}</p>}
      {advice && (
        <section className="card">
          <div className="row mb-2">
            <Sparkles className="text-(--accent)" />
            <strong>{assistant.providers.find(provider => provider.id === advice.provider)?.name ?? advice.provider}</strong>
            <span className="sub">{advice.model}</span>
          </div>
          <p className="max-w-[68ch] whitespace-pre-wrap">{advice.summary}</p>
          <div className="mt-3 flex flex-wrap gap-2">
            {(['select', 'deselect', 'review', 'rejected'] as const).map(kind =>
              advice[kind].map(note => (
                <button key={kind + note.id} title={note.why} className="max-w-full" onClick={() => reveal(note.id)}>
                  <span className={kind === 'rejected' ? 'warn' : 'sub'}>
                    {{ select: 'Selected', deselect: 'Deselected', review: 'Review', rejected: 'Refused' }[kind]}
                  </span>
                  <span className="truncate">{byId.get(note.id)?.title ?? note.id}</span>
                </button>
              )),
            )}
          </div>
        </section>
      )}
      {!groups.length && <p className="empty">{query.trim() ? 'No matching items' : scope === 'ready'
        ? 'Nothing to free right now' : scope === 'review' ? 'Nothing to review' : 'Nothing found'}</p>}
      {groups.map(({ first, rows, choices, total }, index) => {
        const included = totals[index]
        const folded = collapsed.has(first.category)
        return (
          <section key={first.category} className="overflow-hidden rounded-xl border border-(--border-subtle) bg-(--bg-surface)">
            <div className="row bg-(--bg-hover) px-4 py-2">
              <GroupCheck items={choices} checked={checked} title={first.categoryTitle} />
              <button className="plain min-w-0 grow !px-2 !py-1" aria-expanded={!folded}
                style={{ justifyContent: 'start', fontSize: 13 }}
                onClick={() => {
                  const next = new Set(collapsed)
                  if (folded) next.delete(first.category)
                  else next.add(first.category)
                  setCollapsed(next)
                }}>
                <ChevronRight className={folded ? 'muted' : 'muted rotate-90'} />
                <i className="dot" style={{ color: 'var(--' + first.family + ')' }} />
                <strong className="truncate">{first.categoryTitle}</strong>
              </button>
              <span className="sub shrink-0" title={percent(total ? 100 * included / total : 0) + ' selected'}>
                {bytes(included)} selected
              </span>
              <strong className="w-[72px] shrink-0 text-right">{bytes(total)}</strong>
            </div>
            {!folded && (
              <div className="finding-list">
                {rows.map(({ item, depth }) => (
                  <FindingRow key={item.id} item={item} depth={depth} handlers={handlers}
                    checked={checked.has(item.id)} isHighlighted={selected.has(item.id)} />
                ))}
              </div>
            )}
          </section>
        )
      })}
      <CleanBar />
      {menu.popup}
    </div>
  )
}

function inspect() {
  if (!document.querySelector('.shell.inspect')) {
    window.__gladeDispatch?.({ type: 'command', name: 'toggleInspector' })
  }
}

type RowHandlers = {
  choose: (event: MouseEvent, item: FindingDTO) => void
  context: (event: MouseEvent, item: FindingDTO) => void
  keyDown: (event: KeyboardEvent, item: FindingDTO) => void
}

const FindingRow = memo(function FindingRow({ item, depth, checked, isHighlighted, handlers }: {
  item: FindingDTO
  depth: number
  checked: boolean
  isHighlighted: boolean
  handlers: RefObject<RowHandlers>
}) {
  const subtitle = [item.isAppOpen ? 'Open now' : item.lastUsedText, item.locationText].filter(Boolean).join(' · ')
  return (
    <div
      id={'finding-' + item.id}
      role="group"
      aria-label={item.title}
      tabIndex={0}
      title={item.paths.join('\n')}
      className="row hoverable scroll-mb-24 border-t border-(--border-subtle) px-4 py-2"
      style={{ background: isHighlighted ? 'var(--accent-soft)' : undefined }}
      onClick={event => handlers.current.choose(event, item)}
      onContextMenu={event => handlers.current.context(event, item)}
      onDoubleClick={inspect}
      onKeyDown={event => handlers.current.keyDown(event, item)}
    >
      {selectable(item) ? (
        <label className="check-hit" onClick={event => event.stopPropagation()}>
          <input type="checkbox" checked={checked} aria-label={'Include ' + item.title}
            onChange={event => setChecked([item], event.target.checked)} />
        </label>
      ) : (
        <span className="muted w-[34px] -ml-2 flex items-center justify-center shrink-0" title={item.blockers[0]?.detail}><Lock style={{ width: 13 }} /></span>
      )}
      <div className="row grow">
        <div className="row grow" style={{ paddingLeft: depth * 16 }}>
          <FindingIcon item={item} />
          <div className="min-w-0 grow flex flex-col @min-[520px]:flex-row @min-[520px]:items-center gap-1">
            <div className="min-w-0 grow">
              <p className="truncate font-medium">{item.title}</p>
              {subtitle && <p className="sub truncate">{subtitle}</p>}
            </div>
            {!item.hasOwnUninstaller && <div className="shrink-0"><Recovery item={item} /></div>}
          </div>
        </div>
        {item.hasOwnUninstaller && <Uninstaller item={item} />}
      </div>
      <span className="w-[72px] shrink-0 text-right">{bytes(item.bytes)}</span>
    </div>
  )
})
