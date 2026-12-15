import { useMemo, useSyncExternalStore } from 'react'
import { useGlade } from '../../bridge/client'

const receiptKey = 'glade:receipt'

export function selectReceipt(id: string) {
  sessionStorage.setItem(receiptKey, id)
  window.dispatchEvent(new CustomEvent(receiptKey, { detail: id }))
}

function subscribe(listener: () => void) {
  function update(event: Event) {
    if (event instanceof CustomEvent && typeof event.detail === 'string') {
      sessionStorage.setItem(receiptKey, event.detail)
    }
    listener()
  }
  window.addEventListener(receiptKey, update)
  return () => window.removeEventListener(receiptKey, update)
}

export function useHistorySelection() {
  const { state } = useGlade()
  const id = useSyncExternalStore(subscribe, () => sessionStorage.getItem(receiptKey))
  const receipts = useMemo(() => state.receipts
    .filter(receipt => !receipt.dryRun)
    .sort((first, second) => Date.parse(second.date) - Date.parse(first.date)), [state.receipts])
  const selected = receipts.find(receipt => receipt.id === id) ?? receipts[0]
  return { receipts, selected }
}
