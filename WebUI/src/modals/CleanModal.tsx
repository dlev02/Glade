import { useMemo, useState } from 'react'
import { Lock, Trash2, TriangleAlert, Zap } from 'lucide-react'
import { glade, useGlade } from '../bridge/client'
import type { FindingDTO, ReceiptDTO } from '../bridge/types'
import { Modal, ProgressBar } from '../components/UI'
import { Outcome, PutBack } from '../screens/history/HistoryInspector'
import { FindingIcon } from '../screens/storage/StorageInspector'
import { bytes, number } from '../utils/format'

function Review({ items }: { items: FindingDTO[] }) {
  const { state } = useGlade(['cleanSelection'])
  const { immediateBytes, trashBytes } = state.cleanSelection
  const permanent = items.filter(item => item.recovery === 'permanent')
  return (
    <div className="stack">
      {immediateBytes > 0 && (
        <div className="row">
          <Zap className="good" />
          <div>
            <strong>{bytes(immediateBytes)} removed straight away</strong>
            <p className="sub">These items won’t go to the Trash.</p>
          </div>
        </div>
      )}
      {trashBytes > 0 && (
        <div className="row">
          <Trash2 />
          <div>
            <strong>{bytes(trashBytes)} moved to the Trash</strong>
            <p className="sub">You can put items back until you empty the Trash and free the space.</p>
          </div>
        </div>
      )}
      {items.some(item => item.needsPassword) && (
        <div className="row"><Lock />Finder will ask for your password to move system-owned apps.</div>
      )}
      <section>
        <div className="between mb-2">
          <strong>{number(items.length)} {items.length === 1 ? 'item' : 'items'}</strong>
          {permanent.length > 0 && (
            <span className="row danger">
              <TriangleAlert />{number(permanent.length)} {permanent.length === 1 ? 'item' : 'items'} can’t be recreated
            </span>
          )}
        </div>
        <div className="max-h-[min(320px,38vh)] overflow-auto rounded-xl border border-(--border-subtle)">
          {items.map(item => (
            <div key={item.id} className="row border-b border-(--border-subtle) px-3 py-2 last:border-0">
              <FindingIcon item={item} size={24} />
              <div className="min-w-0 grow">
                <p className="truncate" title={item.title}>{item.title}</p>
                <p className="sub">{item.removalText}</p>
              </div>
              {item.recovery === 'permanent' && <span className="danger">Permanent</span>}
              <span className="shrink-0">{bytes(item.bytes)}</span>
            </div>
          ))}
        </div>
      </section>
    </div>
  )
}

function Summary({ receipt }: { receipt: ReceiptDTO }) {
  const { freedBytes, trashedBytes, entries } = receipt
  return (
    <div className="stack">
      <div>
        {freedBytes > 0 && <p className="metric">{bytes(freedBytes)} freed</p>}
        {trashedBytes > 0 && (
          <p className={freedBytes ? 'sub mt-1' : 'metric'}>{bytes(trashedBytes)} moved to the Trash</p>
        )}
        {!freedBytes && !trashedBytes && <h3>Nothing was removed</h3>}
      </div>
      <div className="max-h-[40vh] overflow-auto">
        {entries.map(entry => (
          <div className="divided" key={entry.id}>
            <div className="row">
              <span className="grow truncate" title={entry.title}>{entry.title}</span>
              <Outcome entry={entry} />
              <span className="w-[72px] shrink-0 text-right">{bytes(entry.bytes)}</span>
            </div>
            {entry.outcomeDetail && <p className="sub mt-1">{entry.outcomeDetail}</p>}
          </div>
        ))}
      </div>
      <PutBack receipt={receipt} />
    </div>
  )
}

export default function CleanModal() {
  const { state, close, payload } = useGlade(['scan', 'scanState', 'cleanSelection', 'cleanState', 'receipts'])
  const { cleanState, cleanSelection, scan } = state
  const { status, done, total, receiptID } = cleanState
  const { cleanItemIDs, immediateBytes, hasFocus } = cleanSelection
  const [pending, setPending] = useState(false)
  const [error, setError] = useState('')
  const busy = pending || status === 'cleaning'
  const receipt = state.receipts.find(receipt => receipt.id === receiptID && !receipt.dryRun)
  const byId = useMemo(() => new Map(scan?.findings.map(item => [item.id, item])), [scan])
  const items = cleanItemIDs.map(id => byId.get(id)).filter(item => item !== undefined)

  // The RPC can finish before the focused selection reaches the web view.
  const focus = payload as { ids?: string[]; sinceISO?: string } | undefined
  const expected = focus?.ids && new Set(focus.ids)
  const waiting = (!!focus?.sinceISO && !hasFocus) ||
    (expected && (!cleanItemIDs.every(id => expected.has(id)) || (!hasFocus && !!window.webkit?.messageHandlers?.glade)))
  const ready = !waiting && items.length > 0 && items.length === cleanItemIDs.length &&
    state.scanState.status !== 'scanning' && !items.some(item => item.isBlocked)

  async function submit(dismiss: boolean) {
    if (busy) return
    setPending(true)
    setError('')
    try {
      if (dismiss) {
        await glade.call('storage.endCleanFocus')
        await glade.call('storage.dismissCleanResult')
        close()
      } else if (ready && status === 'idle') {
        await glade.call('storage.clean')
      }
    } catch (problem) {
      setError(problem instanceof Error ? problem.message : 'The request failed.')
    } finally {
      setPending(false)
    }
  }

  function dismiss() {
    void submit(true)
  }

  const action = immediateBytes ? 'Free Up ' + bytes(immediateBytes) : 'Move to Trash'
  // Resetting an app moves its data, never the app, so it isn’t an uninstall.
  const reset = ready && items.length === 1 && items[0].ruleID === 'apps.reset'
  const titles = {
    idle: reset ? items[0].title + '?' : ready && items.every(item => item.isApp)
      ? items.length === 1 ? 'Uninstall ' + items[0].title + '?' : 'Uninstall ' + number(items.length) + ' apps?'
      : 'Review Clean',
    cleaning: 'Freeing up space…',
    finished: 'Clean finished',
    failed: 'Couldn’t finish cleaning',
  }

  return (
    <Modal
      title={titles[status]}
      width={560}
      close={dismiss}
      footer={
        status === 'idle' ? (
          <footer>
            <button data-focus disabled={busy} onClick={dismiss}>Cancel</button>
            <button className="primary" disabled={busy || !ready} onClick={() => submit(false)}>
              {ready ? action : 'Free Up'}
            </button>
          </footer>
        ) : (status === 'failed' || status === 'finished') ? (
          <footer><button className="primary" disabled={busy} onClick={dismiss}>Done</button></footer>
        ) : undefined
      }
    >
      <div className="tabular-nums [overflow-wrap:anywhere]">
        {status === 'idle' && (
          ready ? <Review items={items} /> : (
            <p className="sub">{waiting ? 'Preparing selection…' : 'No items available to clean.'}</p>
          )
        )}
        {status === 'cleaning' && (
          <div role="status">
            <ProgressBar label="Cleaning" value={total ? done ?? 0 : undefined} max={total || 1} />
            <div className="row mt-2">
              <span className="grow truncate">{cleanState.title || 'Starting…'}</span>
              <span className="sub shrink-0">{number(done ?? 0)} / {number(total ?? 0)}</span>
            </div>
          </div>
        )}
        {status === 'failed' && <p role="alert" className="danger">{cleanState.error || 'The clean failed.'}</p>}
        {status === 'finished' && (receipt ? <Summary receipt={receipt} /> : <p>Receipt unavailable.</p>)}
        {error && <p role="alert" className="danger mt-2">{error}</p>}
      </div>
    </Modal>
  )
}
