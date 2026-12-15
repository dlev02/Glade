import { useId, useState } from 'react'
import { ChevronDown, ChevronUp, Minus, RefreshCw } from 'lucide-react'
import { glade, useGlade } from '../../bridge/client'
import type { AssistantSectionDTO, ConfigSectionDTO } from '../../bridge/types'
import { Select } from '../../components/UI'
import { Group, Row, Toggle } from './GeneralTab'

type Provider = AssistantSectionDTO['providers'][number]
type Preferences = ConfigSectionDTO['assistant']
export const actionLabels = { ask: 'Ask Every Time', auto: 'Auto', full: 'Full Access' }
const consequences = {
  ask: 'You approve each change.',
  auto: 'Eligible changes run only when a second AI approves.',
  full: 'Eligible changes run straight away, without asking.',
}

export function updateAssistant(
  assistant: Partial<Omit<Preferences, 'deepProvider' | 'runsPerDay'>> & {
    deepProvider?: string | null
    runsPerDay?: number | null
  },
) {
  return glade.call('settings.updateConfig', { patch: { assistant } })
}

export function RefreshProviders({ label = 'Refresh' }: { label?: string }) {
  const [checking, setChecking] = useState(false)
  return (
    <button
      className="plain"
      disabled={checking}
      onClick={async () => {
        setChecking(true)
        try {
          await glade.call('assistant.refreshProviders')
        } finally {
          setChecking(false)
        }
      }}
    >
      <RefreshCw className={checking ? 'animate-spin' : ''} />
      {checking ? 'Checking…' : label}
    </button>
  )
}

export function SignIn({ provider, named = false }: { provider: Provider; named?: boolean }) {
  const [failed, setFailed] = useState(false)
  return (
    <>
      {failed && <small className="warn">Couldn’t open sign-in.</small>}
      <button
        title={provider.signInCommand}
        onClick={async () => {
          const { opened } = await glade.call('system.signInProvider', { providerId: provider.id })
          setFailed(!opened)
        }}
      >
        {named ? 'Sign In to ' + provider.name + '…' : 'Sign In…'}
      </button>
    </>
  )
}

const effortOptions = ['Default', 'Low', 'Medium', 'High', 'Max'].map((title) => ({
  value: title === 'Default' ? 'automatic' : title.toLowerCase(),
  label: title + ' effort',
}))

export function EffortSelect({
  provider,
  deep = false,
  compact = false,
}: {
  provider: Provider
  deep?: boolean
  compact?: boolean
}) {
  const {
    state: {
      config: { assistant },
    },
  } = useGlade(['config', 'assistant'])
  const key = deep ? 'deepEfforts' : 'efforts'
  const value = assistant[key][provider.id] ?? assistant.efforts[provider.id] ?? assistant.effort
  return (
    <Select
      compact={compact}
      direction={compact ? 'up' : 'auto'}
      align={compact ? 'left' : 'right'}
      label={'Effort for ' + (deep ? 'second opinions' : provider.name)}
      value={value}
      options={effortOptions}
      onChange={(next) => updateAssistant({ [key]: { ...assistant[key], [provider.id]: next } })}
    />
  )
}

function ModelFields({ provider, deep = false }: { provider: Provider; deep?: boolean }) {
  const {
    state: {
      config: { assistant },
    },
  } = useGlade(['config', 'assistant'])
  const list = useId()
  const key = deep ? 'deepModels' : 'models'
  const saved = assistant[key][provider.id] ?? ''
  function save(text: string) {
    const models = { ...assistant[key] }
    if (text) models[provider.id] = text
    else delete models[provider.id]
    return updateAssistant({ [key]: models })
  }
  if (!provider.takesModel && !provider.supportsEffort) return null
  return (
    <div className="row pb-3">
      {provider.takesModel && (
        <>
          <input
            className="grow min-w-0"
            aria-label={'Model for ' + (deep ? 'second opinions' : provider.name)}
            placeholder={deep && !assistant.deepProvider ? 'None' : 'Default model'}
            list={list}
            key={provider.id + saved}
            defaultValue={saved}
            onBlur={(event) => {
              const text = event.target.value.trim()
              if (text !== saved) void save(text)
            }}
            onKeyDown={(event) => {
              if (event.key === 'Escape') {
                event.preventDefault()
                event.currentTarget.value = saved
              }
              if (event.key === 'Enter' || event.key === 'Escape') event.currentTarget.blur()
            }}
          />
          <datalist id={list}>
            {provider.models.map((name) => (
              <option key={name} value={name} />
            ))}
          </datalist>
        </>
      )}
      {provider.supportsEffort && <EffortSelect provider={provider} deep={deep} />}
    </div>
  )
}

export default function AssistantTab() {
  const {
    state: {
      config,
      assistant: { providers, activeProviderID },
    },
  } = useGlade(['config', 'assistant'])
  const preferences = config.assistant
  const [draft, setDraft] = useState('')
  const [problem, setProblem] = useState<string | null>()
  const ordered = [...providers].sort((first, second) => rank(first) - rank(second))
  function rank(provider: Provider) {
    const index = preferences.order.indexOf(provider.id)
    return index < 0 ? Infinity : index
  }
  const ready = ordered.filter((provider) => provider.state === 'ready')
  const unavailable = ordered.filter((provider) => provider.state !== 'ready')
  const deep =
    providers.find((provider) => provider.id === (preferences.deepProvider ?? activeProviderID)) ??
    ready[0]
  function move(index: number, offset: number) {
    const order = ordered
      .filter((provider) => provider.state === 'ready')
      .map((provider) => provider.id)
    const [id] = order.splice(index, 1)
    order.splice(index + offset, 0, id)
    return updateAssistant({ order: [...order, ...unavailable.map((provider) => provider.id)] })
  }
  return (
    <>
      <Group
        title={
          <span className="between">
            Available <RefreshProviders />
          </span>
        }
        detail="Cloud AIs see names, sizes and dates only."
      >
        {!ready.length && <div className="empty">None yet</div>}
        {ready.map((provider, index) => (
          <div key={provider.id}>
            <Row
              label={
                <span className="row">
                  <i className="dot good" />
                  {provider.name}
                  {provider.isLocal && <span className="pill">On this Mac</span>}
                </span>
              }
            >
              <button
                className="icon"
                disabled={index === 0}
                title="Move Up"
                onClick={() => move(index, -1)}
              >
                <ChevronUp />
              </button>
              <button
                className="icon"
                disabled={index === ready.length - 1}
                title="Move Down"
                onClick={() => move(index, 1)}
              >
                <ChevronDown />
              </button>
            </Row>
            <ModelFields provider={provider} />
          </div>
        ))}
      </Group>
      {!!unavailable.length && (
        <Group title="Unavailable">
          {unavailable.map((provider) => (
            <Row
              key={provider.id}
              label={provider.name}
              detail={
                provider.stateDetail ||
                (provider.state === 'notInstalled' ? 'Not installed' : 'Unavailable')
              }
            >
              {provider.state === 'needsSignIn' && <SignIn provider={provider} />}
            </Row>
          ))}
        </Group>
      )}
      <Group>
        <div>
          <Row label="Second opinion">
            <Select
              label="Second opinion"
              align="right"
              value={preferences.deepProvider ?? ''}
              options={[
                { value: '', label: 'Same AI' },
                ...ordered
                  .filter(
                    (provider) =>
                      provider.state === 'ready' || provider.id === preferences.deepProvider,
                  )
                  .map((provider) => ({ value: provider.id, label: provider.name })),
              ]}
              onChange={(next) => updateAssistant({ deepProvider: next || null })}
            />
          </Row>
          {deep && <ModelFields provider={deep} deep />}
        </div>
        <Row label="Actions" detail={consequences[preferences.actionMode]}>
          <Select
            label="Actions"
            align="right"
            value={preferences.actionMode}
            options={Object.entries(actionLabels).map(([mode, label]) => ({
              value: mode as Preferences['actionMode'],
              label,
            }))}
            onChange={(next) => updateAssistant({ actionMode: next })}
          />
        </Row>
        <p className="sub py-3">Personal files, anything permanent and metered data always ask.</p>
      </Group>
      <Group>
        <Toggle
          label="Ask AI at alert thresholds"
          value={preferences.proactive}
          onChange={(proactive) => updateAssistant({ proactive })}
        />
        <Row label="Daily limit">
          <Select
            label="Daily limit"
            align="right"
            disabled={!preferences.proactive}
            value={preferences.runsPerDay != null ? String(preferences.runsPerDay) : ''}
            options={[
              ...[1, 3, 6, 12, 24].map((limit) => ({
                value: String(limit),
                label: String(limit),
              })),
              { value: '', label: 'No Limit' },
            ]}
            onChange={(next) => updateAssistant({ runsPerDay: next ? Number(next) : null })}
          />
        </Row>
      </Group>
      <Group
        title="Notes"
        detail="When enabled, notes go with every question to whichever AI answers."
      >
        <Toggle
          label="Use notes"
          value={preferences.useNotes}
          onChange={(useNotes) => updateAssistant({ useNotes })}
        />
        {preferences.useNotes && (
          <>
            {config.notes.map((note) => (
              <Row key={note.id} label={note.text}>
                <button
                  className="icon"
                  title="Remove note"
                  onClick={() => glade.call('settings.removeNote', { id: note.id })}
                >
                  <Minus />
                </button>
              </Row>
            ))}
            <form
              className="row py-3"
              onSubmit={async (event) => {
                event.preventDefault()
                const { error } = await glade.call('settings.addNote', { text: draft.trim() })
                setProblem(error)
                if (!error) setDraft('')
              }}
            >
              <input
                className="grow"
                placeholder="Add a note"
                aria-label="Add a note"
                value={draft}
                onChange={(event) => setDraft(event.target.value)}
              />
              <button disabled={!draft.trim()}>Add</button>
            </form>
            {problem && <p className="danger py-2">{problem}</p>}
          </>
        )}
      </Group>
    </>
  )
}
