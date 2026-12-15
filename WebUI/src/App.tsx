import { useEffect, useLayoutEffect, useRef, useState } from 'react'
import { ChevronLeft, ChevronRight, PanelLeft, PanelRight, ScanLine } from 'lucide-react'
import { GladeContext, glade, type GladeContextValue, type ModalName } from './bridge/client'
import type { SectionId, AppStateSnapshot } from './bridge/types'
import Sidebar, { label, newChat } from './shell/Sidebar'
import QuickOpen from './shell/QuickOpen'
import Pulse from './shell/Pulse'
import { Modal } from './components/UI'
import Overview from './screens/overview/OverviewScreen'
import Performance from './screens/performance/PerformanceScreen'
import Battery from './screens/battery/BatteryScreen'
import Network, { RouterAccessModal, SpeedModal } from './screens/network/NetworkScreen'
import Storage from './screens/storage/StorageScreen'
import StorageInspector from './screens/storage/StorageInspector'
import Assistant from './screens/assistant/AssistantScreen'
import AssistantInspector from './screens/assistant/AssistantInspector'
import History from './screens/history/HistoryScreen'
import HistoryInspector from './screens/history/HistoryInspector'
import Settings from './modals/SettingsModal'
import Setup from './modals/SetupModal'
import Report from './modals/ReportModal'
import Clean from './modals/CleanModal'
import Run from './modals/RunDetailModal'
import Usage from './screens/overview/DiskUsageModal'
import Relief from './screens/performance/ReliefModal'

const screens = {
  overview: Overview,
  performance: Performance,
  battery: Battery,
  network: Network,
  storage: Storage,
  assistant: Assistant,
  history: History,
}
const inspectors = {
  overview: Pulse,
  performance: Pulse,
  battery: Pulse,
  network: Pulse,
  storage: StorageInspector,
  assistant: AssistantInspector,
  history: HistoryInspector,
}
const sheets = {
  settings: Settings,
  setup: Setup,
  report: Report,
  clean: Clean,
  runDetail: Run,
  usage: Usage,
  relief: Relief,
  quickOpen: QuickOpen,
  speed: SpeedModal,
  router: RouterAccessModal,
}
const accents = {
  blue: '#3786ed',
  indigo: '#7172e5',
  purple: '#ab68ed',
  pink: '#ec5688',
  orange: '#f58b29',
  graphite: '#888890',
}
function appearance({ resolvedDark, accent, customAccent }: AppStateSnapshot['appearance']) {
  const root = document.documentElement
  root.dataset.theme = resolvedDark ? 'dark' : 'light'
  const hex = accent === 'glade' ? '' : accent === 'custom' ? customAccent : accents[accent]
  root.style.removeProperty('--accent')
  root.style.removeProperty('--accent-contrast')
  if (/^#[a-f0-9]{6}$/i.test(hex)) {
    root.style.setProperty('--accent', hex)
    const [r, g, b] = [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16))
    root.style.setProperty(
      '--accent-contrast',
      r * 0.299 + g * 0.587 + b * 0.114 > 148 ? '#101012' : 'white',
    )
  }
}
export default function App() {
  const [state, set] = useState<AppStateSnapshot>()
  const [command, dispatch] = useState<GladeContextValue['command']>()
  const [rail, collapse] = useState(
    () =>
      localStorage.getItem('rail') === 'true' ||
      (localStorage.getItem('rail') === null && innerWidth < 820),
  )
  const [inspect, show] = useState<Partial<Record<SectionId, boolean>>>({})
  const [sheet, setSheet] = useState<{ modal: ModalName; payload?: unknown }>()
  const [toast, notify] = useState('')
  const history = useRef<{ rows: SectionId[]; i: number }>({ rows: [], i: -1 })
  const main = useRef<HTMLElement>(null)
  const section = state?.section ?? 'overview'
  const pending = useRef<SectionId | undefined>(undefined)
  const visible =
    inspect[section] ?? (innerWidth >= 1100 && ['assistant', 'history', 'storage'].includes(section))
  function toggle() {
    show({ ...inspect, [section]: !visible })
  }
  function toggleRail() {
    localStorage.setItem('rail', String(!rail))
    collapse(!rail)
  }
  function open(modal: ModalName, payload?: unknown) {
    setSheet({ modal, payload })
  }
  function close() {
    const sinceISO = (sheet?.payload as { sinceISO?: string } | undefined)?.sinceISO
    if (sheet?.modal === 'clean' && sinceISO) {
      void glade.call('usage.cleanClosed', { sinceISO }).then(() => open('usage'))
    } else setSheet(undefined)
  }
  function navigate(id: SectionId) {
    if (section !== id && pending.current !== id) {
      pending.current = id
      void glade.call('nav.setSection', { section: id }).finally(() => {
        if (pending.current === id) pending.current = undefined
      })
    }
  }
  function move(delta: number) {
    const h = history.current
    if (h.rows[h.i + delta]) navigate(h.rows[(h.i += delta)])
  }
  useEffect(() => {
    const error = (e: PromiseRejectionEvent) => notify(e.reason?.message || 'The request failed.')
    window.addEventListener('unhandledrejection', error)
    let pushed = false
    window.__gladeDispatch = (e) => {
      if (e.type === 'state') {
        pushed = true
        set(e.payload)
      } else if (e.type === 'patch') {
        pushed = true
        set((prev) => {
          if (!prev) return prev
          return {
            ...prev,
            ...e.payload,
            battery: e.payload.battery ? { ...prev.battery, ...e.payload.battery } : prev.battery,
            network: e.payload.network ? { ...prev.network, ...e.payload.network } : prev.network,
          }
        })
      } else dispatch(e)
    }
    void glade.call('app.ready').then((s) => {
      if (!pushed) set(s)
      if (s.demo.openInspector) show({ [s.section]: true })
      if (s.demo.settingsTab) open('settings', { tab: s.demo.settingsTab })
      if (s.demo.openUsage) open('usage')
      if (s.demo.openClean) open('clean')
    })
    return () => {
      delete window.__gladeDispatch
      window.removeEventListener('unhandledrejection', error)
    }
  }, [])
  useLayoutEffect(() => {
    if (!state) return
    appearance(state.appearance)
    if (!window.__gladeReady)
      requestAnimationFrame(() => requestAnimationFrame(() => (window.__gladeReady = true)))
  }, [state])
  useLayoutEffect(() => {
    if (!state) return
    const h = history.current
    if (h.rows[h.i] !== section) {
      h.rows.splice(++h.i, Infinity, section)
    }
    main.current?.scrollTo(0, 0)
  }, [section, !!state])
  useEffect(() => {
    if (!toast || !state) return
    const id = setTimeout(() => notify(''), 4000)
    return () => clearTimeout(id)
  }, [toast, !!state])
  useEffect(() => {
    switch (command?.name) {
      case 'quickOpen':
        open('quickOpen')
        break
      case 'find':
        if (section !== 'performance' && section !== 'storage' && !command.payload) open('quickOpen')
        break
      case 'toggleInspector':
        toggle()
        break
      case 'toggleSidebar':
        toggleRail()
        break
      case 'navigateBack':
        move(-1)
        break
      case 'navigateForward':
        move(1)
        break
      case 'openSettings':
        open('settings', command.payload)
        break
      case 'openReport':
        open('report')
        break
      case 'newConversation':
        void newChat()
        navigate('assistant')
        break
      case 'focusComposer':
        navigate('assistant')
        break
      case 'revealFinding':
        navigate('storage')
        break
    }
  }, [command])
  useEffect(() => {
    function key(e: KeyboardEvent) {
      if (!e.metaKey || document.querySelector('dialog[open]')) return
      const action: Record<string, () => void> = {
        KeyK: () => open('quickOpen'),
        Comma: () => open('settings'),
        KeyI: toggle,
        BracketLeft: () => move(-1),
        BracketRight: () => move(1),
      }
      if (action[e.code] && (e.code !== 'KeyI' || e.altKey)) {
        e.preventDefault()
        action[e.code]()
      }
    }
    window.addEventListener('keydown', key)
    return () => window.removeEventListener('keydown', key)
  })
  if (!state) return <div className="empty">{toast || 'Loading Glade…'}</div>
  const Screen = screens[section],
    Inspector = inspectors[section]
  const modal = state.showsRelief ? 'relief' : (sheet?.modal ?? (state.showsSetup ? 'setup' : undefined))
  const Sheet = modal && modal in sheets ? sheets[modal as keyof typeof sheets] : undefined
  const item = sheet?.payload as
    | { id?: string; ids?: string[]; title: string; message?: string; buttonTitle?: string; energy?: boolean }
    | undefined
  const scan = state.scanState.status === 'scanning'
  return (
    <GladeContext.Provider
      value={{ state, open, close, navigate, notify, modal, payload: sheet?.payload, command }}
    >
      <div className={'shell ' + (rail ? 'collapsed ' : '') + (visible ? 'inspect' : '')}>
        <header
          className="chrome"
          data-drag-region
          onMouseDown={(e) => {
            if (e.button === 0 && !(e.target as Element).closest('button'))
              void glade.call(e.detail === 2 ? 'window.toggleZoom' : 'window.startDrag')
          }}
        >
          <div className="left">
            <button className="icon" title="Toggle Sidebar" onClick={toggleRail}>
              <PanelLeft />
            </button>
            <button className="icon" title="Back" onClick={() => move(-1)}>
              <ChevronLeft />
            </button>
            <button className="icon" title="Forward" onClick={() => move(1)}>
              <ChevronRight />
            </button>
          </div>
          <h1>{label(section, state.batteryTitle)}</h1>
          <span className="row sub truncate">
            <i className="dot good" />
            {state.snapshot?.statusLine || 'Live'}
          </span>
          <div className="grow" />
          {['overview', 'storage'].includes(section) && (
            <button
              className="chrome-action"
              onClick={() => (scan ? glade.call('storage.cancelScan') : glade.call('storage.scan'))}
            >
              <ScanLine />
              {scan ? 'Stop' : 'Scan Storage'}
            </button>
          )}
          <button
            className="icon"
            title="Toggle Inspector (⌥⌘I)"
            aria-pressed={visible}
            onClick={toggle}
          >
            <PanelRight />
          </button>
        </header>
        <Sidebar rail={rail} />
        <main ref={main}>
          <div className="page">
            <Screen />
          </div>
        </main>
        <aside>
          {visible && (
            <div>
              <Inspector />
            </div>
          )}
        </aside>
        {Sheet && <Sheet />}
        {item && (modal === 'delete' || modal === 'rename' || modal === 'force') && (
          <Modal
            title={
              modal === 'rename'
                ? 'Rename conversation'
                : modal === 'force'
                  ? 'Force quit ' + item.title + '?'
                  : item.title
            }
            close={close}
          >
            <form
              onSubmit={async (e) => {
                e.preventDefault()
                if (modal === 'rename' && item.id)
                  await glade.call('assistant.renameConversation', {
                    id: item.id,
                    name: String(new FormData(e.currentTarget).get('name')),
                  })
                else if (modal === 'delete') {
                  const ids = item.ids ?? (item.id ? [item.id] : [])
                  if (ids.length > 1) await glade.call('assistant.deleteConversations', { ids })
                  else if (ids.length === 1) await glade.call('assistant.deleteConversation', { id: ids[0] })
                } else if (item.id)
                  notify(
                    (
                      await glade.call(item.energy ? 'battery.quitEnergyApp' : 'perf.quitApp', {
                        id: item.id,
                        force: true,
                      })
                    ).message,
                  )
                close()
              }}
            >
              {modal === 'rename' ? (
                <input required data-focus className="w-full" name="name" defaultValue={item.title} />
              ) : modal === 'force' ? (
                'Unsaved changes may be lost.'
              ) : (
                item.message ?? 'This conversation will be removed.'
              )}
              <footer>
                <button type="button" onClick={close}>
                  Cancel
                </button>
                <button data-focus={modal !== 'rename' ? true : undefined} className={modal === 'rename' ? 'primary' : 'danger'}>
                  {modal === 'rename' ? 'Save' : modal === 'force' ? 'Force Quit' : (item.buttonTitle ?? 'Delete')}
                </button>
              </footer>
            </form>
          </Modal>
        )}
        {toast && (
          <button role="status" className="toast" onClick={() => notify('')}>
            {toast}
          </button>
        )}
      </div>
    </GladeContext.Provider>
  )
}
