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
  Shield,
  Sparkles,
  SquarePen,
  Wifi,
} from 'lucide-react'
import { useMemo, useState } from 'react'
import { glade, useGlade, useGladeSelector } from '../bridge/client'
import type { SectionId } from '../bridge/types'
import { useMenu } from '../components/UI'
import { bytes } from '../utils/format'
import StorageBar, { colour, opensUsage } from '../components/StorageBar'
export const sections = {
  overview: Gauge,
  storage: HardDrive,
  performance: Activity,
  battery: Battery,
  network: Wifi,
  security: Shield,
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
  const { state, navigate, open } = useGlade(['section', 'batteryTitle', 'permissions', 'storageSegments'])
  const { section } = state
  const conversations = useGladeSelector(s => s.assistant.savedConversations)
  const canSwitch = useGladeSelector(s => s.assistant.canSwitchConversation)
  const [expanded, set] = useState(true)
  const menu = useMenu()
  const d = useGladeSelector(s => s.snapshot?.disk, (a, b) =>
    a?.availableBytes === b?.availableBytes && a?.totalBytes === b?.totalBytes && a?.freeFraction === b?.freeFraction)
  const title = d ? bytes(d.availableBytes) + ' free of ' + bytes(d.totalBytes) : 'Storage'
  const chats = useMemo(() => [...conversations].sort(
    (a, b) => Number(b.pinned) - Number(a.pinned) || b.updated.localeCompare(a.updated),
  ), [conversations])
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
              disabled={!canSwitch}
              onClick={() => {
                navigate('assistant')
                void newChat()
              }}
            >
              <SquarePen />
            </button>
          </div>
          {expanded &&
            chats.slice(0, 7).map((c, index) => {
              const id = c.id
              function actions() {
                const below = chats.slice(index + 1).filter((x) => !x.pinned)
                const others = chats.filter((x) => !x.pinned && x.id !== id)
                const sparesPinned = chats.some((x) => x.pinned && x.id !== id)
                return {
                  'Rename…': () => open('rename', c),
                  [c.pinned ? 'Unpin' : 'Pin']: () =>
                    glade.call('assistant.setPinned', { id, pinned: !c.pinned }),
                  [c.unread ? 'Mark as Read' : 'Mark as Unread']: () =>
                    glade.call('assistant.setUnread', { id, unread: !c.unread }),
                  '---': () => {},
                  'Delete…': () =>
                    open('delete', {
                      ids: [id],
                      title: 'Delete “' + c.title + '”?',
                      message: 'This conversation will be removed.',
                      buttonTitle: 'Delete',
                    }),
                  'Delete Chats Below…':
                    below.length > 0 &&
                    (() =>
                      open('delete', {
                        ids: below.map((x) => x.id),
                        title:
                          below.length === 1
                            ? 'Delete 1 conversation below this?'
                            : 'Delete ' + below.length + ' conversations below this?',
                        message: 'This can’t be undone.',
                        buttonTitle:
                          below.length === 1
                            ? 'Delete 1 Conversation'
                            : 'Delete ' + below.length + ' Conversations',
                      })),
                  'Delete Other Chats…':
                    others.length > 0 &&
                    (() =>
                      open('delete', {
                        ids: others.map((x) => x.id),
                        title:
                          others.length === 1
                            ? 'Delete 1 other conversation?'
                            : 'Delete ' + others.length + ' other conversations?',
                        message:
                          (sparesPinned ? 'Pinned conversations will be kept. ' : '') +
                          'This can’t be undone.',
                        buttonTitle:
                          others.length === 1
                            ? 'Delete 1 Conversation'
                            : 'Delete ' + others.length + ' Conversations',
                      })),
                }
              }
              return (
                <div key={id} className="chat row" onContextMenu={(e) => menu.show(e, actions())}>
                  <button
                    className="min-w-0 grow"
                    disabled={!canSwitch}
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
                    onClick={(e) => menu.show(e, actions())}
                  >
                    <Ellipsis />
                  </button>
                </div>
              )
            })}
          {expanded && chats.length > 7 && (
            <button className="sub" onClick={() => open('quickOpen', 'chats')}>
              Show all {chats.length}…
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
                onClick={() => (opensUsage(s.id) ? open('usage') : navigate('storage'))}
              >
                <i className="dot" style={{ color: colour(s.id) }} />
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
