import { useState } from 'react'
import { glade, useGlade } from '../../bridge/client'
import { Modal, AppIcon, ProgressBar } from '../../components/UI'
import { bytes } from '../../utils/format'
export default function ReliefModal() {
  const {
    state: { relief: r },
    close,
  } = useGlade()
  const [showAllLeftAlone, setShowAllLeftAlone] = useState(false)
  if (!r) return null
  const { plan, chosenIDs, step } = r,
    result = step.result
  const leftAlone = showAllLeftAlone || plan.leftAlone.length <= 4 ? plan.leftAlone : plan.leftAlone.slice(0, 3)
  function dismiss() {
    if (step.status !== 'running') {
      void glade.call('relief.dismiss')
      close()
    }
  }
  return (
    <Modal
      title="Free Up Memory"
      close={dismiss}
      width={590}
      footer={
        step.status === 'confirm' ? (
          <footer>
            <button onClick={dismiss}>Cancel</button>
            <button
              className="primary"
              disabled={!chosenIDs.length}
              onClick={() => glade.call('relief.perform')}
            >
              Free Up Memory
            </button>
          </footer>
        ) : result ? (
          <footer>
            <button onClick={dismiss}>Done</button>
          </footer>
        ) : undefined
      }
    >
      {step.status === 'confirm' ? (
        <>
          {plan.actions.map((a) => (
            <label key={a.id} className="row divided cursor-pointer py-3">
              <input
                type="checkbox"
                checked={chosenIDs.includes(a.id)}
                onChange={(e) => glade.call('relief.setChosen', { id: a.id, chosen: e.target.checked })}
              />
              <AppIcon path={a.bundlePath} />
              <div className="grow min-w-0">
                <b>
                  {a.kind === 'shutDown' ? 'Shut down' : a.kind === 'quit' ? 'Quit' : 'Relaunch'}{' '}
                  {a.name}
                </b>
                <div className="sub">
                  {[a.why || a.facts, a.caveat].filter(Boolean).join(' ')}
                </div>
              </div>
              <span className="shrink-0 whitespace-nowrap font-medium">{bytes(a.memoryBytes)}</span>
            </label>
          ))}
          {plan.leftAlone.length > 0 && (
            <div className="divided">
              <div className="between mb-1.5">
                <span className="sub font-medium">Left alone · {plan.leftAlone.length}</span>
                {plan.leftAlone.length > 4 && (
                  <button
                    type="button"
                    className="plain sub !px-1 !min-h-0"
                    onClick={() => setShowAllLeftAlone((v) => !v)}
                  >
                    {showAllLeftAlone ? 'Show fewer' : 'Show ' + (plan.leftAlone.length - 3) + ' more'}
                  </button>
                )}
              </div>
              <div className="space-y-1">
                {leftAlone.map((a, i) => (
                  <div className="between sub py-0.5 !gap-3" key={i}>
                    <span className="truncate">{a.name}</span>
                    <span className="muted shrink-0">
                      {a.reason ? a.reason.charAt(0).toUpperCase() + a.reason.slice(1) : ''}
                    </span>
                  </div>
                ))}
              </div>
            </div>
          )}
        </>
      ) : result ? (
        <>
          <div className="metric">{bytes(result.measuredFreedBytes)} freed</div>
          <p className="sub mb-4">
            Before {bytes(result.memoryBefore)} · After {bytes(result.memoryAfter)}
          </p>
          {result.entries.map((a) => (
            <div className="between divided" key={a.id}>
              {a.name}
              <small>{a.detail || a.outcome}</small>
            </div>
          ))}
        </>
      ) : (
        <>
          <p className="mb-3">{step.name || 'Measuring memory…'}</p>
          <ProgressBar label="Freeing up memory" max={step.total || 1} value={step.done} />
        </>
      )}
    </Modal>
  )
}
