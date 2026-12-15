import {
  Activity,
  Battery,
  ChevronDown,
  Ellipsis,
  Gauge,
  HardDrive,
  History,
  MessageCircle,
  Pin,
  Search,
  Settings,
  Sparkles,
  SquarePen,
  Wifi,
} from 'lucide-react'
import { useState } from 'react'
import { glade, useGlade } from '../bridge/client'
import type { SectionId } from '../bridge/types'
import { useMenu } from '../components/UI'
import { bytes } from '../utils/format'
import StorageBar from '../components/StorageBar'
export const sections = {
  overview: Gauge,
  storage: HardDrive,
  performance: Activity,
  battery: Battery,
  network: Wifi,
  assistant: Sparkles,
  history: History,
}
export const ids = Object.keys(sections) as SectionId[]
export const label = (id: SectionId, battery: string) =>
  id === 'battery' ? battery : id[0].toUpperCase() + id.slice(1)
export function newChat() {
  return glade.call('assistant.clearConversation')
}
export default function Sidebar({ rail }: { rail: boolean }) {
  const { state, navigate, open } = useGlade()
  const { assistant: a, snapshot, section } = state
  const [expanded, set] = useState(true)
  const menu = useMenu()
  const d = snapshot?.disk
  const title = d ? bytes(d.availableBytes) + ' free of ' + bytes(d.totalBytes) : 'Storage'
  const chats = [...a.savedConversations].sort(
    (a, b) => Number(b.pinned) - Number(a.pinned) || b.updated.localeCompare(a.updated),
  )
  return (
    <nav className={rail ? 'rail' : ''}>
      <button className="search" title="Quick Open (⌘K)" onClick={() => open('quickOpen')}>
        <Search />
        <span className="grow">Quick Open</span>
        <kbd>⌘K</kbd>
      </button>
      {ids.map((id) => {
        const Icon = sections[id],
          name = label(id, state.batteryTitle)
        return (
          <button
            key={id}
            title={name}
            aria-current={section === id ? 'page' : undefined}
            onClick={() => navigate(id)}
          >
            <Icon />
            <span>{name}</span>
          </button>
        )
      })}
      {!rail && (
        <div className="chats">
          <div className="row">
            <button className="grow sub" onClick={() => set(!expanded)}>
              Conversations <ChevronDown className={expanded ? '' : '-rotate-90'} />
            </button>
            <button
              title="New conversation"
              className="icon"
              disabled={!a.canSwitchConversation}
              onClick={() => {
                navigate('assistant')
                void newChat()
              }}
            >
              <SquarePen />
            </button>
          </div>
          {expanded &&
            chats.slice(0, 7).map((c) => {
              const id = c.id,
                actions = {
                  Rename: () => open('rename', c),
                  [c.pinned ? 'Unpin' : 'Pin']: () =>
                    glade.call('assistant.setPinned', { id, pinned: !c.pinned }),
                  [c.unread ? 'Mark Read' : 'Mark Unread']: () =>
                    glade.call('assistant.setUnread', { id, unread: !c.unread }),
                  Delete: () => open('delete', c),
                }
              return (
                <div key={id} className="chat row" onContextMenu={(e) => menu.show(e, actions)}>
                  <button
                    className="min-w-0 grow"
                    disabled={!a.canSwitchConversation}
                    onClick={() => {
                      navigate('assistant')
                      void glade.call('assistant.openConversation', { id })
                    }}
                  >
                    {c.pinned ? <Pin /> : <MessageCircle />}
                    <span className="truncate">{c.title}</span>
                    {c.unread && <i className="dot good" />}
                  </button>
                  <button
                    className="icon"
                    title="Conversation actions"
                    onClick={(e) => menu.show(e, actions)}
                  >
                    <Ellipsis />
                  </button>
                </div>
              )
            })}
          {expanded && chats.length > 0 && (
            <button className="sub" onClick={() => open('quickOpen', 'chats')}>
              Show all…
            </button>
          )}
        </div>
      )}
      <div className="mt-auto relative meter">
        <button title={title} onClick={() => navigate('storage')}>
          {rail ? (
            <svg width="26" height="26" viewBox="0 0 26 26">
              <circle cx="13" cy="13" r="10" stroke="var(--border-strong)" fill="none" strokeWidth="3" />
              <circle
                cx="13"
                cy="13"
                r="10"
                transform="rotate(-90 13 13)"
                stroke="var(--blue)"
                fill="none"
                strokeWidth="3"
                strokeDasharray={62.83 * (1 - (d?.freeFraction ?? 1)) + ' 63'}
              />
            </svg>
          ) : (
            <div className="w-full">
              <b>{bytes(d?.availableBytes)} free</b> <small>of {bytes(d?.totalBytes)}</small>
              <StorageBar mini />
            </div>
          )}
        </button>
        {d && (
          <div className="popover">
            <h3>{title}</h3>
            <StorageBar mini />
            {state.storageSegments.map((s) => (
              <button
                key={s.id}
                onClick={() => (s.id === 'other' ? open('usage') : navigate('storage'))}
              >
                <span className="grow">{s.title}</span>
                {bytes(s.bytes)}
              </button>
            ))}
          </div>
        )}
      </div>
      <button title="Settings (⌘,)" onClick={() => open('settings')}>
        <Settings />
        <span className="grow">Settings</span>
        {!state.permissions.hasFullDiskAccess && <i className="dot warn" />}
        <kbd>⌘,</kbd>
      </button>
      {menu.popup}
    </nav>
  )
}
