import { useState, type ReactNode } from 'react'
import { Folder, LockKeyhole, Minus, Plus, TriangleAlert } from 'lucide-react'
import { glade, useGlade } from '../../bridge/client'
import { Group, Row, Toggle } from './GeneralTab'

export function Confirm({
  children,
  action,
  confirm,
  cancel,
}: {
  children: ReactNode
  action: string
  confirm: () => void
  cancel: () => void
}) {
  return (
    <div role="alert" className="py-3">
      <div className="row warn">
        <TriangleAlert />
        {children}
      </div>
      <div className="flex justify-end gap-2 mt-3">
        <button onClick={cancel}>Cancel</button>
        <button className="danger" onClick={confirm}>
          {action}
        </button>
      </div>
    </div>
  )
}

export function Folders({ protect = false }: { protect?: boolean }) {
  const {
    state: { config },
  } = useGlade()
  const [pending, setPending] = useState<string>()
  const paths = protect ? config.protectedPaths : config.index.folders
  function save(folders: string[]) {
    setPending(undefined)
    return glade.call('settings.updateConfig', {
      patch: protect ? { protectedPaths: folders } : { index: { folders } },
    })
  }
  async function add() {
    const { path } = await glade.call('system.pickFolder', { prompt: protect ? 'Protect' : 'Add' })
    if (path && !paths.includes(path)) await save([...paths, path])
  }
  return (
    <Group title={protect ? 'Your protected folders' : 'Folders'}>
      {paths.map((path) => {
        const remove = () => save(paths.filter((other) => other !== path))
        return (
          <div key={path}>
            <Row
              label={
                <span className="row">
                  <Folder />
                  <span className="select-text">{path}</span>
                </span>
              }
            >
              <button
                className="icon"
                aria-label={'Remove ' + path}
                onClick={() => (protect ? setPending(path) : remove())}
              >
                <Minus />
              </button>
            </Row>
            {pending === path && (
              <Confirm
                action="Stop Protecting"
                confirm={remove}
                cancel={() => setPending(undefined)}
              >
                Glade will be able to scan and list what’s inside this folder.
              </Confirm>
            )}
          </div>
        )
      })}
      <div className="py-2">
        <button onClick={add} className="plain">
          <Plus />
          Add Folder…
        </button>
      </div>
    </Group>
  )
}

export default function ProtectionTab() {
  const {
    state: { config },
  } = useGlade()
  const { protectedZones, unlockedZones, alwaysClear, alwaysClearMatches } = config
  const locked = protectedZones.filter((zone) => zone.locked)
  const [pending, setPending] = useState<string>()
  const [draft, setDraft] = useState('')
  const rule = draft.trim()
  // Match AlwaysClear.normalised so short names can't select unrelated apps.
  const letters = rule
    .toLowerCase()
    .replace(/[’']s/g, '')
    .match(/[\p{L}\p{N}]/gu)
  const validRule =
    (letters?.length ?? 0) >= 3 &&
    !alwaysClear.some((name) => name.toLowerCase() === rule.toLowerCase())
  function protect(zones: string[]) {
    setPending(undefined)
    return glade.call('settings.updateConfig', { patch: { unlockedZones: zones } })
  }
  function rules(next: string[]) {
    return glade.call('settings.updateConfig', { patch: { alwaysClear: next } })
  }
  return (
    <>
      <Group
        title="Protected unless you turn it off"
        detail="Protected areas are never scanned, listed or shown to an AI."
      >
        {protectedZones
          .filter((zone) => !zone.locked)
          .map((zone) => (
            <div key={zone.id}>
              <Toggle
                label={zone.title}
                detail={zone.reason}
                value={!zone.unlocked}
                onChange={(enabled) =>
                  enabled
                    ? protect(unlockedZones.filter((id) => id !== zone.id))
                    : setPending(zone.id)
                }
              />
              {pending === zone.id && (
                <Confirm
                  action="Stop Protecting"
                  confirm={() => protect([...unlockedZones, zone.id])}
                  cancel={() => setPending(undefined)}
                >
                  Glade will be able to scan, list and remove what’s in {zone.title}.
                </Confirm>
              )}
            </div>
          ))}
      </Group>
      <Folders protect />
      <Group
        title="Always clear"
        detail="Glade ticks these apps’ caches and leftovers when you clean. Personal files, installed apps and anything that can’t come back stay unticked."
      >
        {alwaysClear.map((name) => (
          <Row key={name} label={name}>
            {alwaysClearMatches[name] != null && (
              <small>
                {alwaysClearMatches[name]} {alwaysClearMatches[name] === 1 ? 'item' : 'items'} now
              </small>
            )}
            <button
              className="icon"
              aria-label={'Remove ' + name}
              onClick={() => rules(alwaysClear.filter((other) => other !== name))}
            >
              <Minus />
            </button>
          </Row>
        ))}
        <form
          className="row py-3"
          onSubmit={async (event) => {
            event.preventDefault()
            if (!validRule) return
            await rules([...alwaysClear, rule])
            setDraft('')
          }}
        >
          <input
            className="grow"
            aria-label="App or tool"
            placeholder="App name"
            value={draft}
            onChange={(event) => setDraft(event.target.value)}
          />
          <button disabled={!validRule}>Add</button>
        </form>
      </Group>
      <details>
        <summary className="font-medium">
          Always protected <span className="pill ml-1">{locked.length}</span>
        </summary>
        <div className="mt-2 divide-y divide-(--border-subtle)">
          {locked.map((zone) => (
            <Row key={zone.id} label={zone.title} detail={zone.reason}>
              <LockKeyhole className="muted" />
            </Row>
          ))}
        </div>
      </details>
    </>
  )
}
