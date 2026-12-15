import { useEffect, useMemo, useRef } from 'react'
import { Bookmark, CheckCircle2, Folder, TriangleAlert } from 'lucide-react'
import { glade, useGlade } from '../../bridge/client'
import type { AssistantMessageDTO, StorageAdviceDTO } from '../../bridge/types'
import { AppIcon } from '../../components/UI'
import { bytes } from '../../utils/format'
import { actionLabels } from '../../modals/settings/AssistantTab'

type MessageProps = { message: AssistantMessageDTO }
const adviceLabels = {
  select: 'Added',
  deselect: 'Left alone',
  review: 'To review',
  rejected: 'Refused',
}

function useFindingsById() {
  const { state: { scan } } = useGlade(['scan'])
  return useMemo(() => new Map(scan?.findings.map(item => [item.id, item])), [scan])
}

export function AdviceCard({ advice, text }: { advice: StorageAdviceDTO; text: string }) {
  const { state, navigate } = useGlade(['assistant'])
  const findingsById = useFindingsById()
  function reveal(id: string) {
    navigate('storage')
    window.__gladeDispatch?.({ type: 'command', name: 'revealFinding', payload: { id } })
  }
  return (
    <section className="card stack">
      {advice.summary && advice.summary !== text && <p className="select-text">{advice.summary}</p>}
      {(['select', 'deselect', 'review', 'rejected'] as const).map((kind) => {
        const notes = advice[kind]
        if (!notes.length) return null
        return (
          <div key={kind}>
            <div className="row mb-2">
              <h3>{adviceLabels[kind]}</h3>
              <span className="pill">{notes.length}</span>
            </div>
            {notes.map(({ id, why }, index) => {
              const finding = findingsById.get(id)
              return (
                <div key={index} className="row my-1">
                  <button className="max-w-[48%]" disabled={!finding} onClick={() => reveal(id)}>
                    <span className="truncate">{finding?.title ?? id}</span>
                  </button>
                  <small className="select-text">{why}</small>
                </div>
              )
            })}
          </div>
        )
      })}
      <div className="between">
        <small>
          {advice.runID === state.assistant.advice?.runID
            ? 'Current selection'
            : 'Earlier selection'}
        </small>
        <button onClick={() => navigate('storage')}>Review in Storage</button>
      </div>
    </section>
  )
}

export function RemovalProposalCard({ message }: MessageProps) {
  const { state, open, notify, modal } = useGlade(['assistant', 'cleanState'])
  const findingsById = useFindingsById()
  const reviewing = useRef(false)
  useEffect(() => {
    if (reviewing.current && modal !== 'clean') {
      reviewing.current = false
      void glade.call('assistant.endRemovalReview')
    }
  }, [modal])
  const proposal = message.proposal
  if (!proposal) return null
  const { items, ticks, outcome, reviewer, heldBack, ranByThemselves } = proposal
  const messageId = message.id
  const ticked = items.filter(
    (item) =>
      item.canTick &&
      ticks.includes(item.id) &&
      outcome?.removed[item.id] == null &&
      outcome?.stayed[item.id] == null,
  )
  const busy = state.cleanState.status === 'cleaning' || proposal.awaitingClean
  const reviewerName =
    state.assistant.providers.find((provider) => provider.id === reviewer)?.name ?? reviewer
  async function review() {
    const { opened } = await glade.call('assistant.reviewRemoval', { messageId })
    if (opened) {
      reviewing.current = true
      // The focused scan can arrive after the RPC. Never display an unrelated selection.
      open('clean', { ids: ticked.map((item) => item.id) })
    } else notify('These items are no longer available.')
  }
  return (
    <section className="card">
      {outcome && (
        <div className="between">
          <strong>
            {!Object.keys(outcome.removed).length
              ? 'Nothing removed'
              : outcome.putBack
                ? 'Put back'
                : Object.values(outcome.removed).every(Boolean)
                  ? 'Moved to the Trash'
                  : 'Removed'}{' '}
            · {bytes(outcome.bytes)}
          </strong>
          {!outcome.putBack && Object.values(outcome.removed).includes(true) && (
            <button
              disabled={busy}
              onClick={() => glade.call('assistant.putBackRemoval', { messageId })}
            >
              Put Back
            </button>
          )}
        </div>
      )}
      {(!outcome || ticked.length > 0) && (
        <div className="between mb-3">
          <strong>
            {ticked.length
              ? bytes(ticked.reduce((total, item) => total + item.bytes, 0)) + ' to remove'
              : 'Nothing ticked'}
          </strong>
          <button className="primary" disabled={busy || !ticked.length} onClick={review}>
            Review and Remove…
          </button>
        </div>
      )}
      {items.map((item) => {
        const finding = findingsById.get(item.id)
        const removed = outcome?.removed[item.id]
        const stayed = outcome?.stayed[item.id]
        const uninstaller = item.currentAction === 'openUninstaller'
        const blocked =
          item.currentAction === 'quitFirst'
            ? 'Open now. Quit it first.'
            : item.blocked || finding?.blockers[0]?.detail || 'No longer available'
        const caution = item.review?.verdict === 'caution'
        return (
          <div key={item.id} className="divided">
            <div className="row">
              {removed != null ? (
                <CheckCircle2 className="good" />
              ) : item.canTick && !stayed ? (
                <input
                  type="checkbox"
                  aria-label={item.title}
                  disabled={busy}
                  checked={ticks.includes(item.id)}
                  onChange={(event) =>
                    glade.call('assistant.setProposalTicked', {
                      messageId,
                      itemId: item.id,
                      ticked: event.target.checked,
                    })
                  }
                />
              ) : (
                <span className="w-4" />
              )}
              {item.appPath ? <AppIcon path={item.appPath} /> : <Folder className="muted" />}
              <div className="grow min-w-0">
                <h3>{item.title}</h3>
                <small>{finding?.categoryTitle ?? item.category}</small>
              </div>
              <span>{bytes(item.bytes)}</span>
            </div>
            <div className="ml-6 mt-1 space-y-1 select-text">
              {removed != null ? (
                <p className="good">
                  {removed ? (outcome?.putBack ? 'Put back' : 'Moved to the Trash') : 'Removed'}
                </p>
              ) : stayed ? (
                <p className="warn">{stayed}</p>
              ) : (
                <>
                  <p className="sub">{item.why}</p>
                  {uninstaller ? (
                    <button onClick={() => glade.call('storage.openUninstaller', { id: item.id })}>
                      Open Uninstaller
                    </button>
                  ) : (
                    !item.canTick && <p className="warn">{blocked}</p>
                  )}
                  {(item.review?.note || caution) && (
                    <div
                      className={
                        caution
                          ? 'row warn rounded-lg p-2 bg-[color-mix(in_srgb,var(--warning)_9%,transparent)]'
                          : 'row sub'
                      }
                    >
                      {caution ? <TriangleAlert /> : <CheckCircle2 className="good" />}
                      {item.review?.note || 'Caution'}
                    </div>
                  )}
                </>
              )}
            </div>
          </div>
        )
      })}
      <div className="divided sub space-y-2">
        <p>
          {reviewer
            ? 'Second opinion from ' +
              [reviewerName, proposal.reviewerModel].filter(Boolean).join(' · ')
            : 'No second opinion was available'}
        </p>
        {ranByThemselves && <p>Removed without asking ({actionLabels[ranByThemselves]})</p>}
        {heldBack && <p className="warn">{heldBack}</p>}
        {!!proposal.rejected.length && (
          <details>
            <summary>Refused suggestions ({proposal.rejected.length})</summary>
            {proposal.rejected.map((note, index) => (
              <p key={index}>
                {note.id} · {note.why}
              </p>
            ))}
          </details>
        )}
      </div>
    </section>
  )
}

export function ActionPolicyCard({ message }: MessageProps) {
  const {
    state: { assistant },
  } = useGlade(['assistant'])
  const card = message.actions
  if (!card) return null
  const messageId = message.id
  const waiting = card.actions.filter(
    (action) => (card.status[action.id]?.state ?? 'waiting') === 'waiting',
  )
  const reviewer =
    assistant.providers.find((provider) => provider.id === card.reviewer)?.name ?? card.reviewer
  return (
    <section className="card">
      <div className="between">
        <span>
          {actionLabels[card.mode]}
          {reviewer && <small> · Checked by {reviewer}</small>}
        </span>
        {waiting.length > 1 && (
          <button
            disabled={card.isBusy}
            onClick={() => glade.call('assistant.approveAllActions', { messageId })}
          >
            Approve All
          </button>
        )}
      </div>
      {card.actions.map((action) => {
        const params = { messageId, actionId: action.id }
        const status = card.status[action.id]
        const phase = status?.state ?? 'waiting'
        const restored = card.putBack.includes(action.id)
        const reason =
          status?.message ||
          (phase === 'waiting' && (card.reviews[action.id]?.reason || action.heldBecause))
        return (
          <div className="divided" key={action.id}>
            <div className="between">
              <h3>{action.title}</h3>
              <span className="pill capitalize">
                <i
                  className={
                    'dot mr-1 ' +
                    (phase === 'failed' ? 'danger' : phase === 'done' ? 'good' : 'muted')
                  }
                />
                {restored ? 'Put back' : phase}
              </span>
            </div>
            <p className="sub mt-1">{action.detail}</p>
            {!restored && (
              <p className={phase === 'failed' ? 'danger' : 'sub'}>
                {card.ranByThemselves.includes(action.id) && 'Ran without asking. '}
                {reason}
              </p>
            )}
            {phase === 'waiting' && (
              <div className="flex justify-end gap-2 mt-3">
                <button
                  disabled={card.isBusy}
                  onClick={() => glade.call('assistant.declineAction', params)}
                >
                  Not Now
                </button>
                <button
                  className="primary"
                  disabled={card.isBusy}
                  onClick={() => glade.call('assistant.approveAction', params)}
                >
                  Approve
                </button>
              </div>
            )}
            {card.receipts[action.id] && !restored && (
              <button
                className="mt-2"
                disabled={card.isBusy}
                onClick={() => glade.call('assistant.putBackAction', params)}
              >
                Put Back
              </button>
            )}
          </div>
        )
      })}
    </section>
  )
}

export function SuggestedNoteBanner({ message }: MessageProps) {
  const { notify } = useGlade([])
  async function resolve(keep: boolean) {
    const { error } = await glade.call('assistant.resolveSuggestedNote', {
      messageId: message.id,
      keep,
    })
    if (error) notify(error)
  }
  if (!message.suggestedNote) return null
  return (
    <div className="card between">
      <div className="grow basis-48">
        <h3 className="row">
          <Bookmark />
          Remember this?
        </h3>
        <p className="sub select-text mt-1">{message.suggestedNote}</p>
      </div>
      <button className="plain" onClick={() => resolve(false)}>
        Dismiss
      </button>
      <button onClick={() => resolve(true)}>Remember</button>
    </div>
  )
}

export function LittleSnitchFileActions({ message }: MessageProps) {
  const { notify } = useGlade([])
  if (!message.hasRulesFile && !message.offersCleanedBackup) return null
  return (
    <div className="row flex-wrap">
      {message.hasRulesFile && (
        <button onClick={() => glade.call('assistant.saveRulesFile', { messageId: message.id })}>
          Save Rules File…
        </button>
      )}
      {message.offersCleanedBackup && (
        <button
          onClick={async () => {
            const result = await glade.call('assistant.saveCleanedBackup')
            if (result.error) notify(result.error)
          }}
        >
          Save Cleaned Backup…
        </button>
      )}
    </div>
  )
}
