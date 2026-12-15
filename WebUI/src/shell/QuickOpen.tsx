import { useEffect, useLayoutEffect, useMemo, useRef, useState, type ReactNode } from 'react'
import {
  AppWindow,
  Bluetooth,
  Bot,
  Box,
  ChartPie,
  Code2,
  Eraser,
  Folder,
  FolderSearch,
  Gauge,
  Globe,
  HardDrive,
  HeartPulse,
  History,
  Layers,
  LifeBuoy,
  MessageCircle,
  MessageCircleQuestion,
  Pin,
  RotateCw,
  ScanLine,
  ScanSearch,
  Search,
  SearchX,
  Settings,
  Shield,
  Images,
  LayoutGrid,
  Smartphone,
  SquarePen,
  Stethoscope,
  Trash2,
  Wind,
  Wrench,
  type LucideIcon,
} from 'lucide-react'
import { useGlade, glade } from '../bridge/client'
import type { MaintenanceKind } from '../bridge/types'
import { AppIcon } from '../components/UI'
import { bytes, number, shortDate } from '../utils/format'
import { ids, label, newChat, sections } from './Sidebar'
import { showStorageTab } from '../screens/storage/storageExtras'

const scopes = ['All', 'Actions', 'Storage', 'Apps', 'Chats', 'History'] as const
type Scope = (typeof scopes)[number]
const groups = [
  'Sections',
  'Quick Actions',
  'Maintenance',
  'Running Apps',
  'Storage Findings',
  'Conversations',
  'History',
] as const
type Group = (typeof groups)[number]
/// Which groups each filter shows.
const shown: Record<Scope, readonly Group[]> = {
  All: groups,
  Actions: ['Quick Actions', 'Maintenance'],
  Storage: ['Storage Findings'],
  Apps: ['Running Apps'],
  Chats: ['Conversations'],
  History: ['History'],
}
/// The filter that shows all of a group, for "Show all".
const scopeOf: Partial<Record<Group, Scope>> = {
  'Running Apps': 'Apps',
  'Storage Findings': 'Storage',
  Conversations: 'Chats',
  History: 'History',
}
const families: Record<string, LucideIcon> = {
  apps: AppWindow,
  agents: Bot,
  developer: Code2,
  files: Folder,
  models: Box,
  simulators: Smartphone,
  system: HardDrive,
}
const upkeepIcons: Record<MaintenanceKind, LucideIcon> = {
  diagnose: Stethoscope,
  helpers: RotateCw,
  dns: Globe,
  spotlight: FolderSearch,
  snapshots: Layers,
  trash: Trash2,
}

interface Entry {
  id: string
  group: Group
  title: string
  /// Said after the title, quieter.
  sub?: string
  /// Figures on the right: a size, an amount of memory, a date.
  meta?: string
  keys?: string
  /// Other words a person might type for it.
  words?: string
  icon: ReactNode
  run: () => void
}

function Badge({ Icon, tint }: { Icon: LucideIcon; tint: string }) {
  return (
    <span className="qo-badge" style={{ '--tint': tint } as React.CSSProperties}>
      <Icon />
    </span>
  )
}

/// How well a row matches every word typed; 0 when one of them is missing.
function score(entry: Entry, words: string[]) {
  const title = entry.title.toLowerCase()
  // Other words count from their start only, so "ma" doesn't find "smart".
  const rest = (' ' + (entry.sub ?? '') + ' ' + (entry.words ?? '') + ' ' + entry.group).toLowerCase()
  let total = 0
  for (const word of words) {
    const at = title.indexOf(word)
    if (at === 0) total += 4
    else if (at > 0 && /[\s\-·(/.&]/.test(title[at - 1])) total += 3
    else if (at > 0) total += 2
    else if (rest.includes(' ' + word)) total += 1
    else return 0
  }
  return total
}

/// The title with the typed words picked out.
function Marked({ text, words }: { text: string; words: string[] }) {
  if (!words.length) return <>{text}</>
  const lower = text.toLowerCase()
  const ranges: [number, number][] = []
  for (const word of words) {
    for (let at = lower.indexOf(word); at >= 0; at = lower.indexOf(word, at + word.length)) {
      ranges.push([at, at + word.length])
    }
  }
  if (!ranges.length) return <>{text}</>
  ranges.sort((a, b) => a[0] - b[0])
  const parts: ReactNode[] = []
  let end = 0
  for (const [from, to] of ranges) {
    if (to <= end) continue
    const start = Math.max(from, end)
    if (start > end) parts.push(text.slice(end, start))
    parts.push(<mark key={start}>{text.slice(start, to)}</mark>)
    end = to
  }
  parts.push(text.slice(end))
  return <>{parts}</>
}

export default function QuickOpen() {
  const { state: s, payload, open, close, navigate, notify } = useGlade([
    'batteryTitle',
    'assistant',
    'apps',
    'scan',
    'receipts',
    'upkeep',
    'config',
    'demo',
  ])
  const chatsOnly = payload === 'chats'
  const [q, set] = useState(() => (chatsOnly ? '' : (s.demo.quickOpenQuery ?? '')))
  const [scope, choose] = useState<Scope>(chatsOnly ? 'Chats' : 'All')
  const [active, activate] = useState(0)
  const dialog = useRef<HTMLDialogElement>(null)
  const input = useRef<HTMLInputElement>(null)
  const list = useRef<HTMLDivElement>(null)
  /// The pointer only takes the highlight when it actually moves, so a list that
  /// scrolls under a resting pointer doesn't steal it from the arrow keys.
  const pointer = useRef(false)

  useLayoutEffect(() => {
    const el = dialog.current!
    el.showModal()
    input.current?.focus()
    return () => el.close()
  }, [])

  const entries = useMemo(() => {
    const rows: Entry[] = []
    const keys = s.config.shortcutKeys
    function upkeep(confirm?: MaintenanceKind) {
      navigate('performance')
      window.__gladeDispatch?.({ type: 'command', name: 'maintenance', payload: { confirm } })
    }
    function action(
      group: Group,
      title: string,
      Icon: LucideIcon,
      tint: string,
      run: () => void,
      more: Partial<Entry> = {},
    ) {
      rows.push({ id: group + ':' + title, group, title, icon: <Badge Icon={Icon} tint={tint} />, run, ...more })
    }

    ids.forEach((id, n) =>
      action('Sections', label(id, s.batteryTitle), sections[id], 'var(--accent)', () => navigate(id), {
        keys: '⌘' + (n + 1),
        words:
          id === 'battery'
            ? 'battery energy power devices'
            : id === 'performance'
              ? 'memory processor apps maintenance'
              : id === 'security'
                ? 'malware xprotect filevault gatekeeper sip firewall startup permissions tcc'
                : '',
      }),
    )

    const blue = 'var(--blue)'
    action('Quick Actions', 'Scan Storage', ScanLine, blue, () => void glade.call('storage.scan'), {
      keys: keys.scan,
      words: 'clean space find',
    })
    action(
      'Quick Actions',
      'Scan Including Duplicates',
      ScanSearch,
      blue,
      () => void glade.call('storage.scan', { deep: true }),
      { keys: keys.deepScan, words: 'deep scan copies' },
    )
    action('Quick Actions', 'Free Up Memory…', Wind, blue, () => void glade.call('relief.open'), {
      words: 'ram quit close apps',
    })
    action('Quick Actions', 'Disk Usage', ChartPie, blue, () => open('usage'), { words: 'folders space whole disk' })
    action(
      'Quick Actions',
      'Storage Map',
      LayoutGrid,
      blue,
      () => {
        showStorageTab('Storage Map')
        navigate('storage')
      },
      { words: 'treemap folders grew unused system data snapshots' },
    )
    action(
      'Quick Actions',
      'Duplicates & Photos',
      Images,
      blue,
      () => {
        showStorageTab('Duplicates & Photos')
        navigate('storage')
      },
      { words: 'similar photos bursts screenshots copies duplicates' },
    )
    action(
      'Quick Actions',
      'Apps & Extensions',
      AppWindow,
      blue,
      () => {
        showStorageTab('Apps & Extensions')
        navigate('storage')
      },
      { words: 'uninstall updates leftovers extensions plugins reset' },
    )
    action(
      'Quick Actions',
      'Run Security Check',
      Shield,
      'var(--accent)',
      () => {
        navigate('security')
        void glade.call('security.scan', { deep: false })
      },
      { words: 'malware xprotect startup signing threats' },
    )
    const health = s.upkeep.diskHealth
    action(
      'Quick Actions',
      'Check Disk Health',
      HeartPulse,
      blue,
      () => {
        upkeep()
        notify(
          health
            ? [health.summary, health.model, health.temperatureC != null && health.temperatureC + ' °C']
                .filter(Boolean)
                .join(' · ')
            : 'Disk health hasn’t been read yet.',
        )
      },
      { meta: health?.label, words: 'smart ssd drive wear' },
    )
    if (s.upkeep.accessories.length) {
      action('Quick Actions', 'Connected Devices', Bluetooth, blue, () => navigate('battery'), {
        meta: number(s.upkeep.accessories.length) + (s.upkeep.accessories.length === 1 ? ' device' : ' devices'),
        words: 'airpods mouse keyboard trackpad bluetooth battery',
      })
    }
    action('Quick Actions', 'Test Speed…', Gauge, blue, () => open('speed'), { words: 'network internet wifi' })
    action(
      'Quick Actions',
      'New Conversation',
      SquarePen,
      blue,
      () => {
        navigate('assistant')
        void newChat()
      },
      { keys: '⌘N', words: 'assistant chat ask ai' },
    )
    action(
      'Quick Actions',
      'Ask How This Mac Is Running',
      MessageCircleQuestion,
      blue,
      () => {
        navigate('assistant')
        void glade.call('assistant.ask', { question: 'How is my Mac running? What needs my attention?' })
      },
      { words: 'assistant ai slow' },
    )
    action('Quick Actions', 'Report a Problem…', LifeBuoy, blue, () => open('report'), { words: 'bug logs help' })
    action('Quick Actions', 'Settings', Settings, blue, () => open('settings'), { keys: '⌘,', words: 'preferences' })

    const teal = 'var(--teal)'
    const task = (id: MaintenanceKind) => s.upkeep.tasks.find((t) => t.id === id)
    action('Maintenance', 'Open Maintenance', Wrench, teal, () => upkeep(), { words: 'upkeep tools tune' })
    action(
      'Maintenance',
      'Diagnose This Mac',
      upkeepIcons.diagnose,
      teal,
      () => {
        upkeep()
        void glade.call('maintenance.run', { task: 'diagnose' })
      },
      { meta: task('diagnose')?.badge, words: 'slow hot loud check health' },
    )
    action(
      'Maintenance',
      'Flush DNS Cache',
      upkeepIcons.dns,
      teal,
      async () => notify((await glade.call('maintenance.run', { task: 'dns' })).message),
      { words: 'website won’t load network addresses' },
    )
    action('Maintenance', 'Restart Leaking macOS Helpers', upkeepIcons.helpers, teal, () => upkeep(), {
      meta: task('helpers')?.measure ?? task('helpers')?.badge,
      words: 'memory leak',
    })
    action('Maintenance', 'Spotlight Indexing Hotspots', upkeepIcons.spotlight, teal, () => upkeep(), {
      meta: task('spotlight')?.measure ?? task('spotlight')?.badge,
      words: 'search mds indexing',
    })
    action('Maintenance', 'Thin Local Snapshots…', upkeepIcons.snapshots, teal, () => upkeep('snapshots'), {
      meta: task('snapshots')?.measure,
      words: 'time machine purgeable space',
    })
    action('Maintenance', 'Empty Trash…', Eraser, teal, () => upkeep('trash'), {
      meta: s.upkeep.trashBytes > 0 ? bytes(s.upkeep.trashBytes) : 'Empty',
      words: 'bin delete rubbish',
    })

    ;[...s.apps]
      .sort((a, b) => b.memoryBytes - a.memoryBytes)
      .forEach((a) =>
        rows.push({
          id: 'app:' + a.id,
          group: 'Running Apps',
          title: a.name,
          sub: a.isFrontmost ? 'In front' : a.kind === 'process' ? 'Process' : undefined,
          meta: bytes(a.memoryBytes),
          icon: (
            <span className="qo-app">
              <AppIcon path={a.bundlePath} bundleId={a.bundleIdentifier} size={24} />
            </span>
          ),
          run: () => {
            navigate('performance')
            window.__gladeDispatch?.({ type: 'command', name: 'find', payload: a.name })
          },
        }),
      )

    ;[...(s.scan?.findings ?? [])]
      .sort((a, b) => b.bytes - a.bytes)
      .forEach((f) =>
        rows.push({
          id: 'finding:' + f.id,
          group: 'Storage Findings',
          title: f.title,
          sub: f.categoryTitle,
          meta: bytes(f.bytes),
          words: f.project,
          icon: <Badge Icon={families[f.family] ?? Folder} tint={'var(--' + f.family + ')'} />,
          run: () => {
            navigate('storage')
            window.__gladeDispatch?.({ type: 'command', name: 'revealFinding', payload: { id: f.id } })
          },
        }),
      )

    ;[...s.assistant.savedConversations]
      .sort((a, b) => Number(b.pinned) - Number(a.pinned) || b.updated.localeCompare(a.updated))
      .forEach((c) =>
        rows.push({
          id: 'chat:' + c.id,
          group: 'Conversations',
          title: c.title,
          sub: c.unread ? 'Unread' : undefined,
          meta: shortDate.format(new Date(c.updated)),
          icon: <Badge Icon={c.pinned ? Pin : MessageCircle} tint="var(--violet)" />,
          run: () => {
            navigate('assistant')
            void glade.call('assistant.openConversation', { id: c.id })
          },
        }),
      )

    s.receipts.forEach((r) =>
      rows.push({
        id: 'receipt:' + r.id,
        group: 'History',
        title: 'Clean · ' + shortDate.format(new Date(r.date)),
        sub: r.initiatorTitle,
        meta: bytes(r.removedBytes),
        words: r.entries
          .slice(0, 12)
          .map((e) => e.title)
          .join(' '),
        icon: <Badge Icon={History} tint="var(--text-secondary)" />,
        run: () => {
          sessionStorage.setItem('glade:receipt', r.id)
          navigate('history')
          window.dispatchEvent(new CustomEvent('glade:receipt', { detail: r.id }))
        },
      }),
    )
    return rows
  }, [
    s.batteryTitle,
    s.assistant.savedConversations,
    s.apps,
    s.scan,
    s.receipts,
    s.upkeep,
    s.config.shortcutKeys,
    navigate,
    open,
    notify,
  ])

  const words = useMemo(() => q.toLowerCase().split(/\s+/).filter(Boolean), [q])
  const { sections: lists, flat, counts } = useMemo(() => {
    const matched = new Map<Group, Entry[]>()
    for (const group of groups) matched.set(group, [])
    if (words.length) {
      const scored = entries
        .map((entry, order) => ({ entry, order, points: score(entry, words) }))
        .filter((x) => x.points > 0)
        .sort((a, b) => b.points - a.points || a.order - b.order)
      for (const { entry } of scored) matched.get(entry.group)!.push(entry)
    } else {
      for (const entry of entries) matched.get(entry.group)!.push(entry)
    }
    const counts = Object.fromEntries(
      scopes.map((name) => [name, shown[name].reduce((n, group) => n + matched.get(group)!.length, 0)]),
    ) as Record<Scope, number>
    const cap = words.length ? 6 : 4
    const sections = shown[scope]
      .map((group) => {
        const all = matched.get(group)!
        const capped = scope === 'All' && scopeOf[group] && all.length > cap
        return { group, rows: capped ? all.slice(0, cap) : all.slice(0, 200), total: all.length }
      })
      .filter((section) => section.rows.length)
    return { sections, flat: sections.flatMap((section) => section.rows), counts }
  }, [entries, words, scope])

  const current = Math.min(active, Math.max(0, flat.length - 1))
  useEffect(() => {
    if (pointer.current) return
    const row = list.current?.querySelector('[aria-selected="true"]')
    if (current === 0) list.current?.scrollTo(0, 0)
    else row?.scrollIntoView({ block: 'nearest' })
  }, [current, flat])

  function run(entry?: Entry) {
    if (!entry) return
    close()
    entry.run()
  }
  function move(delta: number) {
    pointer.current = false
    if (flat.length) activate((current + delta + flat.length) % flat.length)
  }
  function filter(next: Scope) {
    pointer.current = false
    choose(next)
    activate(0)
  }

  let index = -1
  return (
    <dialog
      ref={dialog}
      // A snapshot is taken before an entrance animation would finish.
      className={'quick-open' + (s.demo.openQuickOpen ? ' still' : '')}
      aria-label={chatsOnly ? 'Conversations' : 'Quick Open'}
      onCancel={(e) => {
        e.preventDefault()
        close()
      }}
      onMouseDown={(e) => {
        if (e.target === e.currentTarget) close()
      }}
    >
      <div>
        <div className="qo-search">
          <Search />
          <input
            ref={input}
            className="qo-input"
            role="combobox"
            aria-expanded={true}
            aria-controls="quick-open-results"
            aria-activedescendant={flat[current] ? 'match-' + current : undefined}
            aria-label="Search Glade"
            placeholder={scope === 'Chats' ? 'Search conversations…' : 'Search Glade…'}
            autoComplete="off"
            spellCheck={false}
            value={q}
            onChange={(e) => {
              pointer.current = false
              set(e.target.value)
              activate(0)
            }}
            onKeyDown={(e) => {
              if (e.nativeEvent.isComposing) return
              if (e.key === 'Enter') {
                e.preventDefault()
                run(flat[current])
              } else if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
                e.preventDefault()
                move(e.key === 'ArrowDown' ? 1 : -1)
              } else if (e.key === 'Tab') {
                e.preventDefault()
                const at = scopes.indexOf(scope) + (e.shiftKey ? -1 : 1)
                filter(scopes[(at + scopes.length) % scopes.length])
              } else if (e.metaKey && e.key.toLowerCase() === 'k') {
                e.preventDefault()
                close()
              }
            }}
          />
          {words.length > 0 && (
            <span className="qo-count" aria-live="polite">
              {counts[scope] === 1 ? '1 result' : number(counts[scope]) + ' results'}
            </span>
          )}
          <kbd className="keycap">esc</kbd>
        </div>
        <div className="qo-scopes" role="tablist" aria-label="Filter">
          {scopes.map((name) => (
            <button
              type="button"
              key={name}
              role="tab"
              tabIndex={-1}
              aria-selected={name === scope}
              onMouseDown={(e) => e.preventDefault()}
              onClick={() => filter(name)}
            >
              {name}
              {words.length > 0 && name !== 'All' && <span>{number(counts[name])}</span>}
            </button>
          ))}
        </div>
        <div
          id="quick-open-results"
          className="qo-results"
          role="listbox"
          aria-label="Results"
          ref={list}
          onMouseMove={() => {
            pointer.current = true
          }}
        >
          {lists.map(({ group, rows, total }) => (
            <section key={group} aria-label={group}>
              <div className="qo-heading">
                <span>{group}</span>
                {total > rows.length && scopeOf[group] && (
                  <button
                    type="button"
                    tabIndex={-1}
                    onMouseDown={(e) => e.preventDefault()}
                    onClick={() => filter(scopeOf[group]!)}
                  >
                    Show all {number(total)}
                  </button>
                )}
              </div>
              {rows.map((entry) => {
                const n = ++index
                return (
                  <button
                    type="button"
                    id={'match-' + n}
                    key={entry.id}
                    role="option"
                    tabIndex={-1}
                    aria-selected={n === current}
                    className="qo-row"
                    onMouseDown={(e) => e.preventDefault()}
                    onMouseMove={() => {
                      if (n !== current) activate(n)
                    }}
                    onClick={() => run(entry)}
                  >
                    {entry.icon}
                    <span className="qo-title">
                      <Marked text={entry.title} words={words} />
                    </span>
                    {entry.sub && <span className="qo-sub">{entry.sub}</span>}
                    <span className="grow" />
                    {entry.meta && <span className="qo-meta">{entry.meta}</span>}
                    {entry.keys && <kbd className="keycap">{entry.keys}</kbd>}
                  </button>
                )
              })}
            </section>
          ))}
          {!flat.length && (
            <div className="qo-empty">
              <SearchX />
              <b>No matches{q.trim() ? ' for “' + q.trim() + '”' : ''}</b>
              {scope !== 'All' && counts.All > 0 && (
                <button type="button" onMouseDown={(e) => e.preventDefault()} onClick={() => filter('All')}>
                  Search everything ({number(counts.All)})
                </button>
              )}
            </div>
          )}
        </div>
        <div className="qo-hints" aria-hidden>
          <span>
            <kbd className="keycap">↑</kbd>
            <kbd className="keycap">↓</kbd>Navigate
          </span>
          <span>
            <kbd className="keycap">↵</kbd>Open
          </span>
          <span>
            <kbd className="keycap">tab</kbd>Filter
          </span>
          <span className="grow" />
          <span>
            <kbd className="keycap">esc</kbd>Close
          </span>
        </div>
      </div>
    </dialog>
  )
}
