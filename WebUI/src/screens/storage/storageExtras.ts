import { useEffect, useRef, useSyncExternalStore } from 'react'
import { glade, useGlade } from '../../bridge/client'
import type { UsageRowActionDTO } from '../../bridge/types'
import type { Actions } from '../../components/UI'
import { bytes } from '../../utils/format'

const closedListeners = new Set<() => void>()

/** Called once the clean sheet a Storage tab opened has closed and the engine has settled. */
export function cleanClosed() {
  closedListeners.forEach(listener => listener())
}

export function useCleanClosed(listener: () => void) {
  const latest = useRef(listener)
  latest.current = listener
  useEffect(() => {
    const call = () => latest.current()
    closedListeners.add(call)
    return () => { closedListeners.delete(call) }
  }, [])
}

export const storageTabs = ['Cleanup', 'Storage Map', 'Duplicates & Photos', 'Apps & Extensions'] as const
export type StorageTab = typeof storageTabs[number]
const tabNames: Record<string, StorageTab> = { map: 'Storage Map', photos: 'Duplicates & Photos', apps: 'Apps & Extensions' }
/** The tab Storage is on, kept while you visit other sections, and the part of it to open on. */
let shownTab: { tab: StorageTab; part?: string } = { tab: 'Cleanup' }
const tabListeners = new Set<() => void>()

export function showStorageTab(tab: StorageTab, part?: string) {
  if (shownTab.tab === tab && shownTab.part === part) return
  shownTab = { tab, part }
  tabListeners.forEach(listener => listener())
}

/** Opens a tab by its short name, such as `map:grew` or `apps:extensions`. */
export function showStorageSpec(spec: string) {
  const [name, part] = spec.split(':')
  if (tabNames[name]) showStorageTab(tabNames[name], part)
}

export function useStorageTab() {
  return useSyncExternalStore(listener => {
    tabListeners.add(listener)
    return () => { tabListeners.delete(listener) }
  }, () => shownTab)
}

export const hosted = () => !!window.webkit?.messageHandlers?.glade

/** A small copy of a picture, drawn by the app; the page never opens the file itself. */
export function thumbnail(kind: 'path' | 'asset', value: string, size = 240) {
  return hosted() ? 'glade-app://thumb?' + kind + '=' + encodeURIComponent(value) + '&size=' + size : undefined
}

const monthYear = new Intl.DateTimeFormat('en-GB', { month: 'short', year: 'numeric' })
const dayMonth = new Intl.DateTimeFormat('en-GB', { day: 'numeric', month: 'short' })
const fullDate = new Intl.DateTimeFormat('en-GB', { day: 'numeric', month: 'short', year: 'numeric' })

export function month(value?: string | null) {
  const date = value ? new Date(value) : undefined
  return date && Number.isFinite(+date) ? monthYear.format(date) : ''
}

export function day(value?: string | null, withYear = false) {
  const date = value ? new Date(value) : undefined
  return date && Number.isFinite(+date) ? (withYear ? fullDate : dayMonth).format(date) : ''
}

export function ago(value?: string | null) {
  if (!value) return ''
  const days = (Date.now() - Date.parse(value)) / 864e5
  if (!Number.isFinite(days)) return ''
  if (days < 1) return 'Today'
  if (days < 2) return 'Yesterday'
  if (days < 60) return Math.floor(days) + ' days ago'
  if (days < 730) return Math.floor(days / 30.4) + ' months ago'
  return Math.floor(days / 365) + ' years ago'
}

export const grew = (value?: number | null) => (value && value > 0 ? '+' + bytes(value) : '')

type FolderRow = { id: string; title: string; path?: string | null; bytes: number }

/** What a folder’s row or tile can do, the same in the Storage Map and the whole-disk sheet. */
export function useFolderActions(from: 'map' | 'sheet', say: (message: string, problem?: boolean) => void) {
  const { open, close, navigate } = useGlade([])
  return function actions(node: FolderRow, a?: UsageRowActionDTO) {
    const path = node.path || undefined
    const review = () => open('clean', from === 'map'
      ? { sinceISO: new Date().toISOString(), returnTo: 'map' }
      : { sinceISO: new Date().toISOString() })
    const app = a?.appFindingId
    const trash = path && !app && a?.removalAllowed
      ? async () => {
          const result = await glade.call('usage.pickForRemoval', { path, bytes: node.bytes })
          if (result.refusal) say(result.refusal, true)
          else review()
        }
      : undefined
    const uninstall = app && !a?.appBlockerDetail && !a?.appHasOwnUninstaller
      ? async () => {
          await glade.call('storage.focusClean', { ids: [app] })
          review()
        }
      : undefined
    const finding = a?.listedFindingId || app
    const items: Actions = {
      'Move to Trash…': trash,
      'Uninstall…': uninstall,
      'Open Uninstaller': app && a?.appCanOpenUninstaller && (() => glade.call('storage.openUninstaller', { id: app })),
      'Show in Storage': finding && (() => {
        if (from === 'sheet') {
          close()
          navigate('storage')
        }
        window.__gladeDispatch?.({ type: 'command', name: 'revealFinding', payload: { id: finding } })
      }),
      'Show in Finder': path && (() => glade.call('system.showInFinder', { paths: [path] })),
      'Copy Path': path && (() => glade.call('system.copyText', { text: path })),
      '---protect': path && (() => {}),
      'Protect This Folder': path && (async () => {
        await glade.call('storage.protectPath', { path })
        say('Glade will leave ' + node.title + ' alone from the next scan.')
      }),
    }
    return { items, remove: app ? uninstall : trash, finding }
  }
}
