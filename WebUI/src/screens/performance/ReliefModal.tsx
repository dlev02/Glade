import { glade, useGlade } from '../../bridge/client'
import { Modal, AppIcon } from '../../components/UI'
import { bytes } from '../../utils/format'
export default function ReliefModal() {
  const {
    state: { relief: r },
    close,
  } = useGlade()
  if (!r) return null
  const { plan, chosenIDs, step } = r,
    result = step.result
  function dismiss() {
    if (step.status !== 'running') {
      void glade.call('relief.dismiss')
      close()
    }
  }
  return (
    <Modal title="Free Up Memory" close={dismiss} width={590}>
      {step.status === 'confirm' ? (
        <>
          {plan.actions.map((a) => (
            <label key={a.id} className="row divided">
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
                  {a.why} {a.facts} {a.caveat}
                </div>
              </div>
              <span className="shrink-0 whitespace-nowrap font-medium">{bytes(a.memoryBytes)}</span>
            </label>
          ))}
          <details className="divided">
            <summary>Left alone · {plan.leftAlone.length}</summary>
            {plan.leftAlone.map((a, i) => (
              <p className="sub" key={i}>
                {a.name} · {a.reason}
              </p>
            ))}
          </details>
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
          <footer>
            <button onClick={dismiss}>Done</button>
          </footer>
        </>
      ) : (
        <>
          <p>{step.name || 'Measuring memory…'}</p>
          <progress max={step.total || 1} value={step.done} />
        </>
      )}
    </Modal>
  )
}
