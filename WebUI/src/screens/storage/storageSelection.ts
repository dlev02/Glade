import { useMemo, useSyncExternalStore } from 'react'
import { getGladeState, patchLocalState, glade, useGlade } from '../../bridge/client'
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

export function useChecked() {
  const { state: { cleanSelection, scan } } = useGlade(['cleanSelection', 'scan'])
  const checked = useMemo(() => new Set(cleanSelection.selectedIDs ??
    scan?.findings.filter(item => item.selected).map(item => item.id)), [cleanSelection.selectedIDs, scan])
  const overrides = useMemo(() => new Set(cleanSelection.overrideIDs), [cleanSelection.overrideIDs])
  return { checked, overrides }
}

export async function setChecked(items: FindingDTO[], selected: boolean) {
  const ids = items.filter(selectable).map(item => item.id)
  const state = getGladeState()
  if (!ids.length || !state?.scan) return
  const previous = state.cleanSelection
  const findings = state.scan.findings
  const checked = new Set(previous.selectedIDs ?? findings.filter(f => f.selected).map(f => f.id))
  const overrides = new Set(previous.overrideIDs)
  for (const id of ids) {
    if (selected) checked.add(id)
    else checked.delete(id)
    overrides.add(id)
  }
  const chosen = findings.filter(f => checked.has(f.id))
  const roots = chosen.filter(f => !f.within || !checked.has(f.within)).sort((a, b) => b.bytes - a.bytes)
  const selectedBytes = roots.reduce((sum, f) => sum + f.bytes, 0)
  const trashBytes = roots.reduce((sum, f) => sum + (f.goesToTrash ? f.bytes : 0), 0)
  const cleanSelection = {
    ...previous,
    selectedIDs: chosen.map(f => f.id),
    overrideIDs: [...overrides],
    hasManualChoices: true,
    cleanItemIDs: roots.map(f => f.id),
    count: roots.length,
    selectedBytes,
    trashBytes,
    immediateBytes: selectedBytes - trashBytes,
  }
  patchLocalState({ cleanSelection })
  try {
    await glade.call('storage.setSelected', { ids, selected })
  } catch (error) {
    if (getGladeState()?.cleanSelection === cleanSelection) patchLocalState({ cleanSelection: previous })
    throw error
  }
}

export function useStorageActions() {
  const { state, open, notify, modal } = useGlade(['scanState', 'cleanState'])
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
