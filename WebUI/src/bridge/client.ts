import { createContext, useContext } from 'react'
import type { AppStateSnapshot, CommandName, RPC, SectionId } from './types'
export type AppStatePatch = Partial<Omit<AppStateSnapshot, 'battery' | 'network'>> & {
  battery?: Partial<AppStateSnapshot['battery']>
  network?: Partial<AppStateSnapshot['network']>
}
type Event =
  | { type: 'state'; payload: AppStateSnapshot }
  | { type: 'patch'; payload: AppStatePatch }
  | { type: 'command'; name: CommandName; payload?: unknown }
type Reply = { ok: true; data?: unknown } | { ok: false; error: string }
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
export function useGlade() {
  const value = useContext(GladeContext)
  if (!value) throw Error('Glade is unavailable')
  return value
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
    return reply.data as RPC[K][1]
  },
}
