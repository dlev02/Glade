import { useEffect, useMemo, useState } from 'react'
import { Search } from 'lucide-react'
import { useGlade, glade } from '../bridge/client'
import { Modal } from '../components/UI'
import { bytes } from '../utils/format'
import { ids, label, newChat } from './Sidebar'
export default function QuickOpen() {
  const { state: s, payload, open, close, navigate } = useGlade(['batteryTitle', 'assistant', 'apps', 'scan', 'receipts'])
  const [q, set] = useState(''),
    [i, index] = useState(0)
  const rows = useMemo(() => {
    const rows: { title: string; hint: string; run: () => void }[] = []
    function add(title: string, hint: string, run: () => void) {
      rows.push({ title, hint, run })
    }
    if (payload !== 'chats') {
      ids.forEach((id) => add(label(id, s.batteryTitle), 'Section', () => navigate(id)))
      add('Scan Storage', 'Action', () => glade.call('storage.scan'))
      add('Deep Scan', 'Action', () => glade.call('storage.scan', { deep: true }))
      add('Free Up Memory…', 'Performance', () => glade.call('relief.open'))
      add('Disk Usage', 'Storage', () => open('usage'))
      add('Diagnose This Mac', 'Assistant', () => {
        navigate('assistant')
        void glade.call('assistant.ask', { question: 'How is my Mac running? What needs my attention?' })
      })
      add('New Conversation', 'Assistant', () => {
        navigate('assistant')
        void newChat()
      })
      add('Test Speed…', 'Network', () => open('speed'))
      add('Settings', '⌘,', () => open('settings'))
    }
    s.assistant.savedConversations.forEach((c) =>
      add(c.title, 'Conversation', () => {
        navigate('assistant')
        void glade.call('assistant.openConversation', { id: c.id })
      }),
    )
    if (payload !== 'chats') {
      s.apps.forEach((a) =>
        add(a.name, 'Running · ' + bytes(a.memoryBytes), () => {
          navigate('performance')
          window.__gladeDispatch?.({ type: 'command', name: 'find', payload: a.name })
        }),
      )
      s.scan?.findings.forEach((f) =>
        add(f.title, f.categoryTitle + ' · ' + bytes(f.bytes), () => {
          navigate('storage')
          window.__gladeDispatch?.({ type: 'command', name: 'revealFinding', payload: { id: f.id } })
        }),
      )
      s.receipts.forEach((r) =>
        add('Clean · ' + new Date(r.date).toLocaleDateString(), bytes(r.removedBytes), () => {
          sessionStorage.setItem('glade:receipt', r.id)
          navigate('history')
          window.dispatchEvent(new CustomEvent('glade:receipt', { detail: r.id }))
        }),
      )
    }
    return rows
  }, [payload, s.batteryTitle, s.assistant.savedConversations, s.apps, s.scan, s.receipts, navigate, open])
  const matched = useMemo(() => {
    const needle = q.toLowerCase()
    return rows.filter(r => (r.title + ' ' + r.hint).toLowerCase().includes(needle)).slice(0, 200)
  }, [rows, q])
  const run = (n: number) => {
    if (matched[n]) {
      close()
      matched[n].run()
    }
  }
  useEffect(() => document.getElementById('match-' + i)?.scrollIntoView({ block: 'nearest' }), [i])
  return (
    <Modal title={payload === 'chats' ? 'Conversations' : 'Quick Open'} close={close} width={580}>
      <div className="row mb-3">
        <Search />
        <input
          className="grow"
          data-focus
          placeholder="Search Glade…"
          value={q}
          onChange={(e) => {
            set(e.target.value)
            index(0)
          }}
          onKeyDown={(e) => {
            if (e.key === 'Enter' && !e.nativeEvent.isComposing) {
              e.preventDefault()
              run(i)
            }
            if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
              e.preventDefault()
              index((i + (e.key === 'ArrowDown' ? 1 : -1) + matched.length) % (matched.length || 1))
            }
          }}
        />
      </div>
      <div className="max-h-[50vh] overflow-auto">
        {matched.map((r, n) => (
          <button
            id={'match-' + n}
            key={n}
            className="plain w-full !justify-between !py-2"
            style={{ background: i === n ? 'var(--bg-active)' : undefined }}
            onClick={() => run(n)}
          >
            <span className="truncate">{r.title}</span>
            <small>{r.hint}</small>
          </button>
        ))}
        {!matched.length && <div className="empty">No matches</div>}
      </div>
    </Modal>
  )
}
