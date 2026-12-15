import { useEffect, useState } from 'react'
import { Bell, Search, Settings, ShieldCheck, Sparkles, Wifi, Wrench } from 'lucide-react'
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
  ['Protection', ShieldCheck, ProtectionTab],
  ['Assistant', Sparkles, AssistantTab],
  ['Alerts', Bell, AlertsTab],
  ['Network', Wifi, NetworkTab],
  ['Search', Search, SearchTab],
  ['Advanced', Wrench, AdvancedTab],
] as const

export default function SettingsModal() {
  const { payload, close } = useGlade()
  const initial = (payload as { tab?: string })?.tab ?? 'general'
  const [tab, setTab] = useState(initial)
  useEffect(() => setTab(initial), [initial])
  const [title, , Pane] = tabs.find(([label]) => label.toLowerCase() === tab) ?? tabs[0]
  return (
    <Modal title="Settings" close={close} width={780}>
      <div className="flex -mx-5 -mb-5 h-[min(578px,calc(88vh-90px))] border-t border-(--border-subtle)">
        <nav aria-label="Settings" className="w-44 shrink-0 overflow-auto">
          {tabs.map(([label, Icon]) => (
            <button
              key={label}
              aria-current={label === title ? 'page' : undefined}
              onClick={() => setTab(label.toLowerCase())}
            >
              <Icon />
              {label}
            </button>
          ))}
        </nav>
        <section
          key={title}
          aria-label={title}
          className="flex-1 min-w-0 overflow-auto p-6 bg-(--bg-canvas)"
        >
          <h2 className="mb-4">{title}</h2>
          <Pane />
        </section>
      </div>
    </Modal>
  )
}
