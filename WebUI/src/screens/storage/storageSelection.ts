import { useSyncExternalStore } from 'react'
import { glade, useGlade } from '../../bridge/client'
import type { FindingDTO } from '../../bridge/types'

let highlighted: ReadonlySet<string> = new Set()
const listeners = new Set<() => void>()

function subscribe(listener: () => void) {
  listeners.add(listener)
  return () => { listeners.delete(listener) }
}

export function highlight(ids: Iterable<string>) {
  highlighted = new Set(ids)
  listeners.forEach(listener => listener())
}

export function useHighlights() {
  return useSyncExternalStore(subscribe, () => highlighted)
}

export function selectable(item: FindingDTO) {
  return !item.isBlocked && !item.hasOwnUninstaller && !item.isAppOpen
}

export function combinedBytes(items: FindingDTO[]) {
  const ids = new Set(items.map(item => item.id))
  return items.reduce((sum, item) => {
    if (item.within && ids.has(item.within)) return sum
    return sum + item.bytes
  }, 0)
}

export function setChecked(items: FindingDTO[], selected: boolean) {
  const ids = items.filter(selectable).map(item => item.id)
  if (ids.length) return glade.call('storage.setSelected', { ids, selected })
}

export function useStorageActions() {
  const { state, open, notify, modal } = useGlade()
  const busy = !!modal || state.scanState.status === 'scanning' || state.cleanState.status === 'cleaning'

  async function review(items: FindingDTO[]) {
    const ids = items.filter(selectable).map(item => item.id)
    if (busy || !ids.length) return
    await glade.call('storage.focusClean', { ids })
    open('clean', { ids })
  }

  function pathActions(paths: string[], allowProtection = true) {
    const path = paths[0]
    return {
      'Show in Finder': path && (() => glade.call('system.showInFinder', { paths })),
      'Copy Path': path && (() => glade.call('system.copyText', { text: paths.join('\n') })),
      'Protect This Folder': path && allowProtection && (async () => {
        await glade.call('storage.protectPath', { path })
        notify('Glade will leave this folder alone from the next scan.')
      }),
    }
  }

  return { busy, review, pathActions }
}
