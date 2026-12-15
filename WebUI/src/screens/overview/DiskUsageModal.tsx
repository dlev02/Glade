import { useEffect, useState } from 'react'
import { ChevronRight, Ellipsis, Folder } from 'lucide-react'
import { Modal, ProgressBar, useMenu } from '../../components/UI'
import { glade, useGlade } from '../../bridge/client'
import type { UsageNodeDTO, UsageSnapshotDTO } from '../../bridge/types'
import { bytes } from '../../utils/format'
export default function DiskUsageModal() {
  const { close, open, navigate } = useGlade([])
  const [data, set] = useState<UsageSnapshotDTO>()
  const [error, fail] = useState('')
  const [expanded, toggle] = useState(() => new Set<string>())
  const menu = useMenu()
  const measuring = data?.state.status === 'measuring'
  useEffect(() => {
    let active = true
    const id = setTimeout(
      () =>
        glade
          .call('usage.open')
          .then((d) => {
            if (active) set(d)
          })
          .catch((e) => fail(e.message)),
      data ? 800 : 0,
    )
    return () => {
      active = false
      clearTimeout(id)
    }
  }, [measuring ? data : undefined])
  function row(n: UsageNodeDTO, depth = 0, total = data?.volume?.usedBytes || 1): React.ReactNode {
    const a = data?.actionsByNodeId[n.id],
      expandedNow = expanded.has(n.id),
      path = n.path
    const trash =
      path && a?.removalAllowed
        ? async () => {
            const result = await glade.call('usage.pickForRemoval', { path, bytes: n.bytes })
            if (result.refusal) fail(result.refusal)
            else open('clean', { sinceISO: new Date().toISOString() })
          }
        : undefined
    const app = a?.appFindingId
    const uninstall =
      app && !a?.appBlockerDetail && !a?.appHasOwnUninstaller
        ? async () => {
            await glade.call('storage.focusClean', { ids: [app] })
            open('clean', { sinceISO: new Date().toISOString() })
          }
        : undefined
    const finding = a?.listedFindingId || app
    const actions = () => ({
      'Move to Trash…': !app && trash,
      'Uninstall…': uninstall,
      'Open Uninstaller':
        app && a?.appCanOpenUninstaller && (() => glade.call('storage.openUninstaller', { id: app })),
      'Show in Storage':
        finding &&
        (() => {
          close()
          navigate('storage')
          window.__gladeDispatch?.({ type: 'command', name: 'revealFinding', payload: { id: finding } })
        }),
      'Show in Finder': path && (() => glade.call('system.showInFinder', { paths: [path] })),
      'Copy Path': path && (() => glade.call('system.copyText', { text: path })),
    })
    return (
      <div key={n.id}>
        <div
          tabIndex={0}
          title={a?.removalRefusal ?? a?.appBlockerDetail}
          onKeyDown={(e) => {
            if (['Backspace', 'Delete'].includes(e.key)) (app ? uninstall : trash)?.()
          }}
          className="row hoverable border-b border-[var(--border-subtle)] py-2"
          style={{ paddingLeft: depth * 15 }}
          onContextMenu={(e) => menu.show(e, actions())}
        >
          <button
            className="plain min-w-0 grow !justify-start"
            onClick={() =>
              toggle(previous => {
                const next = new Set(previous)
                if (next.has(n.id)) next.delete(n.id)
                else next.add(n.id)
                return next
              })
            }
          >
            <ChevronRight
              className={!n.children.length ? 'invisible' : expandedNow ? 'rotate-90' : ''}
            />
            <Folder className="text-[var(--blue)]" />
            <div className="truncate text-left">
              {n.title}
              <div className="sub">{a?.owner || a?.appOpenedText}</div>
            </div>
          </button>
          {finding && <small className="good">In Storage</small>}
          <div className="w-24 bg-[var(--bg-active)] rounded">
            <div
              className="rounded bg-[var(--blue)] h-1.5"
              style={{ width: Math.min(100, (100 * n.bytes) / total) + '%' }}
            />
          </div>
          <b className="w-20 text-right">{bytes(n.bytes)}</b>
          <button title="Actions" className="icon" onClick={(e) => menu.show(e, actions())}>
            <Ellipsis />
          </button>
        </div>
        {expandedNow && (
          <>
            {n.children.map((c) => row(c, depth + 1, n.bytes))}
            {n.unlistedBytes > 0 && (
              <div className="sub text-right">Smaller items · {bytes(n.unlistedBytes)}</div>
            )}
          </>
        )}
      </div>
    )
  }
  return (
    <Modal
      title={'What’s on ' + (data?.volume?.name ?? 'this disk')}
      width={800}
      close={close}
      footer={
        <footer>
          <button
            onClick={async () => {
              if (measuring) {
                await glade.call('usage.cancel')
                set({ ...data, state: { ...data.state, status: 'idle' } })
              } else set(await glade.call('usage.measure'))
            }}
          >
            {measuring ? 'Stop' : 'Measure Again'}
          </button>
          <button className="primary" onClick={close}>
            Done
          </button>
        </footer>
      }
    >
      {error && <p className="danger mb-2">{error}</p>}
      {measuring && (
        <ProgressBar
          className="mb-3"
          value={data.state.total ? data.state.done : undefined}
          max={data.state.total || 1}
          label="Measuring disk usage"
        />
      )}
      {data?.areas.map((n) => row(n))}
      {!!data?.unmeasuredBytes && (
        <p className="sub mt-3">Not measured · {bytes(data.unmeasuredBytes)}</p>
      )}
      {menu.popup}
    </Modal>
  )
}
