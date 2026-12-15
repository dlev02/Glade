import { useEffect, useState } from 'react'
import { Bell, Lock, Search, Settings, Sparkles, Wifi, Wrench } from 'lucide-react'
import { useGlade } from '../bridge/client'
import { Modal } from '../components/UI'
import GeneralTab from './settings/GeneralTab'
import ProtectionTab from './settings/ProtectionTab'
import AssistantTab from './settings/AssistantTab'
import AlertsTab from './settings/AlertsTab'
import NetworkTab from './settings/NetworkTab'
import SearchTab from './settings/SearchTab'
import AdvancedTab from './settings/AdvancedTab'

const tabs = [
  ['General', Settings, GeneralTab],
  ['Protection', Lock, ProtectionTab],
  ['Assistant', Sparkles, AssistantTab],
  ['Alerts', Bell, AlertsTab],
  ['Network', Wifi, NetworkTab],
  ['Search', Search, SearchTab],
  ['Advanced', Wrench, AdvancedTab],
] as const

const settingsIndex: { title: string; tab: string; keywords: string }[] = [
  { title: 'Appearance & theme', tab: 'General', keywords: 'light dark system mode theme' },
  { title: 'Accent colour', tab: 'General', keywords: 'color custom hex tint' },
  { title: 'Open at login & menu bar', tab: 'General', keywords: 'launch free space startup' },
  { title: 'Battery detail level', tab: 'General', keywords: 'simple technical energy' },
  { title: 'Clean level & Trash', tab: 'General', keywords: 'careful balanced aggressive delete' },
  { title: 'Keyboard shortcuts', tab: 'General', keywords: 'hotkey keys quick open scan global anywhere menu bar' },
  { title: 'Protected areas & folders', tab: 'Protection', keywords: 'zones lock keep safe unlock' },
  { title: 'Always clear rules', tab: 'Protection', keywords: 'auto select app cache rules' },
  { title: 'AI providers & models', tab: 'Assistant', keywords: 'claude codex apple opencode effort' },
  { title: 'Second opinion & actions', tab: 'Assistant', keywords: 'auto full ask review approval' },
  { title: 'Daily limit & proactive AI', tab: 'Assistant', keywords: 'runs alerts limit' },
  { title: 'Assistant notes', tab: 'Assistant', keywords: 'memory instructions notes' },
  { title: 'Notifications & alerts', tab: 'Alerts', keywords: 'storage memory cpu gpu battery threshold' },
  { title: 'Automatic low-storage clean', tab: 'Alerts', keywords: 'auto clean space careful' },
  { title: 'Scheduled scan', tab: 'Alerts', keywords: 'weekly monthly reminder schedule clutter' },
  { title: 'Network & router status', tab: 'Network', keywords: 'wifi speed test latency host hotspot' },
  { title: 'Search file contents', tab: 'Search', keywords: 'index folders text images ocr' },
  { title: 'Full Disk Access', tab: 'Advanced', keywords: 'permissions privacy trash' },
  { title: 'Command line tool', tab: 'Advanced', keywords: 'cli glade terminal path' },
  { title: 'Connect to coding agents', tab: 'Advanced', keywords: 'mcp claude codex server' },
  { title: 'Logs & problem report', tab: 'Advanced', keywords: 'diagnostics finder troubleshooting' },
  { title: 'Software updates & version', tab: 'Advanced', keywords: 'sparkle check automatically' },
]

export default function SettingsModal() {
  const { payload, close } = useGlade([])
  const initial = (payload as { tab?: string })?.tab ?? 'general'
  const [tab, setTab] = useState(initial)
  const [query, setQuery] = useState('')
  useEffect(() => {
    setTab(initial)
    setQuery('')
  }, [initial])
  const [title, , Pane] = tabs.find(([label]) => label.toLowerCase() === tab) ?? tabs[0]
  const needle = query.trim().toLowerCase()
  const matches = needle
    ? settingsIndex.filter((item) =>
        (item.title + ' ' + item.tab + ' ' + item.keywords).toLowerCase().includes(needle),
      )
    : []
  return (
    <Modal
      title="Settings"
      close={close}
      width={780}
      flush
      headerExtra={
        <input
          type="search"
          aria-label="Search settings"
          placeholder="Search settings…"
          className="ml-auto mr-2 w-56 min-h-[26px]! py-1!"
          value={query}
          onChange={(e) => setQuery(e.target.value)}
        />
      }
    >
      <div className="flex h-[min(578px,calc(88vh-56px))]">
        <nav aria-label="Settings" className="w-44 shrink-0 overflow-auto">
          {tabs.map(([label, Icon]) => (
            <button
              type="button"
              key={label}
              aria-current={!needle && label === title ? 'page' : undefined}
              onClick={() => {
                setQuery('')
                setTab(label.toLowerCase())
              }}
            >
              <Icon />
              {label}
            </button>
          ))}
        </nav>
        <section
          key={needle ? 'search' : title}
          aria-label={needle ? 'Search results' : title}
          className="flex-1 min-w-0 overflow-auto p-6 bg-(--bg-canvas)"
        >
          {needle ? (
            <>
              <h2 className="mb-4">Search results</h2>
              {matches.length ? (
                <div className="rounded-xl border border-(--border-subtle) bg-(--bg-surface) divide-y divide-(--border-subtle) overflow-hidden">
                  {matches.map((item) => (
                    <button
                      type="button"
                      key={item.title}
                      className="plain w-full !justify-between !px-4 !py-3 !rounded-none"
                      onClick={() => {
                        setTab(item.tab.toLowerCase())
                        setQuery('')
                      }}
                    >
                      <span>{item.title}</span>
                      <span className="pill">{item.tab}</span>
                    </button>
                  ))}
                </div>
              ) : (
                <p className="empty">No matching settings</p>
              )}
            </>
          ) : (
            <>
              <h2 className="mb-4">{title}</h2>
              <Pane />
            </>
          )}
        </section>
      </div>
    </Modal>
  )
}
