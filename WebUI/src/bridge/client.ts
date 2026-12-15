import { createContext, useContext, useMemo, useSyncExternalStore } from 'react'
import type { AppStateSnapshot, CommandName, HistoryPointDTO, RPC, SectionId } from './types'
export type AppStatePatch = Partial<Omit<AppStateSnapshot, 'battery' | 'network'>> & {
  historyAppend?: HistoryPointDTO
  battery?: Partial<AppStateSnapshot['battery']>
  network?: Partial<AppStateSnapshot['network']>
}
type Event =
  | { type: 'state'; payload: AppStateSnapshot }
  | { type: 'patch'; payload: AppStatePatch }
  | { type: 'command'; name: CommandName; payload?: unknown }
type Reply = { ok: true; data?: unknown; raw?: string } | { ok: false; error: string }
declare global {
  interface Window {
    webkit?: {
      messageHandlers?: {
        glade?: {
          postMessage(message: { method: string; params: Record<string, unknown> }): Promise<Reply>
        }
      }
    }
    __gladeDispatch?: (event: Event) => void
    __gladeReady?: boolean
  }
}
export type ModalName =
  | 'settings'
  | 'setup'
  | 'clean'
  | 'report'
  | 'runDetail'
  | 'quickOpen'
  | 'usage'
  | 'relief'
  | 'speed'
  | 'router'
  | 'rename'
  | 'delete'
  | 'force'
export interface GladeContextValue {
  state: AppStateSnapshot
  navigate: (section: SectionId) => void
  open: (modal: ModalName, payload?: unknown) => void
  close: () => void
  notify: (text: string) => void
  modal?: ModalName
  payload?: unknown
  command?: Extract<Event, { type: 'command' }>
}
export const GladeContext = createContext<GladeContextValue | null>(null)
let current: AppStateSnapshot | undefined
const listeners = new Set<() => void>()

function subscribe(listener: () => void) {
  listeners.add(listener)
  return () => { listeners.delete(listener) }
}

export function getGladeState() {
  return current
}

export function setGladeState(state: AppStateSnapshot) {
  current = state
  listeners.forEach(listener => listener())
}

export function applyGladePatch({ historyAppend, battery, network, ...patch }: AppStatePatch) {
  if (!current) return
  const next = { ...current, ...patch }
  if (battery) next.battery = { ...current.battery, ...battery }
  if (network) next.network = { ...current.network, ...network }
  if (historyAppend) next.history = [...current.history, historyAppend].slice(-180)
  setGladeState(next)
}

export const patchLocalState = applyGladePatch

export function useGladeSelector<T>(
  selector: (state: AppStateSnapshot) => T,
  equalityFn: (a: T, b: T) => boolean = Object.is,
) {
  const value = useOptionalGladeSelector(selector, equalityFn)
  if (!current) throw Error('Glade is unavailable')
  return value as T
}

export function useOptionalGladeSelector<T>(
  selector: (state: AppStateSnapshot) => T,
  equalityFn: (a: T, b: T) => boolean = Object.is,
) {
  const getSnapshot = useMemo(() => {
    let previous: AppStateSnapshot | undefined
    let value: T
    return () => {
      if (!current) return undefined
      if (previous !== current) {
        const next = selector(current)
        if (!previous || !equalityFn(value, next)) value = next
        previous = current
      }
      return value
    }
  }, [selector, equalityFn])
  return useSyncExternalStore(subscribe, getSnapshot)
}

type StateKey = keyof AppStateSnapshot
export function useGlade<K extends StateKey = StateKey>(keys?: K[]) {
  const value = useContext(GladeContext)
  if (!value) throw Error('Glade is unavailable')
  const state = useGladeSelector(s => s, (a, b) => keys ? keys.every(k => a[k] === b[k]) : a === b)
  return { ...value, state: state as Pick<AppStateSnapshot, K> }
}

export const glade = {
  async call<K extends keyof RPC>(
    method: K,
    ...args: {} extends RPC[K][0] ? [params?: RPC[K][0]] : [params: RPC[K][0]]
  ): Promise<RPC[K][1]> {
    const params = args[0] ?? {}
    const host = window.webkit?.messageHandlers?.glade
    if (!host) return (await import('./mockData')).mock(method, params) as RPC[K][1]
    const reply = await host.postMessage({ method, params })
    if (!reply.ok) throw new Error(reply.error)
    return (typeof reply.raw === 'string' ? JSON.parse(reply.raw) : reply.data) as RPC[K][1]
  },
}
