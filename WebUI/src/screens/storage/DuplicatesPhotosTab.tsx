import { useEffect, useMemo, useState } from 'react'
import { Archive, Check, File, Film, Heart, Image, Images, Lock, ScanSearch } from 'lucide-react'
import { glade, useGlade } from '../../bridge/client'
import type { CopyDTO, FindingDTO, PhotoGroupDTO, PhotoLibraryDTO } from '../../bridge/types'
import { ProgressBar, Segmented, useMenu } from '../../components/UI'
import { bytes, number } from '../../utils/format'
import { day, thumbnail } from './storageExtras'
import { selectable, setChecked, useChecked, useStorageActions } from './storageSelection'

const kinds = ['Exact Duplicates', 'Similar Photos', 'Bursts', 'Old Screenshots'] as const
type Kind = typeof kinds[number]
const kindNames: Record<string, Kind> = {
  duplicates: 'Exact Duplicates', similar: 'Similar Photos', bursts: 'Bursts', screenshots: 'Old Screenshots', library: 'Similar Photos',
}
const libraryKinds: Partial<Record<Kind, PhotoGroupDTO['kind']>> = {
  'Similar Photos': 'similar', Bursts: 'burst', 'Old Screenshots': 'screenshots',
}
const pictures = new Set(['jpg', 'jpeg', 'png', 'heic', 'heif', 'webp', 'tiff', 'tif', 'gif'])
const films = new Set(['mov', 'mp4', 'm4v', 'mkv', 'avi'])
const archives = new Set(['zip', 'dmg', 'pkg', 'gz', 'tar', '7z', 'rar'])

function belongs(kind: Kind, item: FindingDTO) {
  if (item.windowOnly) return false
  if (kind === 'Exact Duplicates') return item.category === 'duplicates'
  if (kind === 'Similar Photos') return item.ruleID === 'photos.similar'
  if (kind === 'Bursts') return item.ruleID === 'photos.burst'
  return item.ruleID === 'photos.screenshots'
}

const isSet = (item: FindingDTO) => kinds.some(kind => belongs(kind, item))
const extension = (name: string) => name.slice(name.lastIndexOf('.') + 1).toLowerCase()

/** The files of a set. Scans saved before copies were recorded only know the paths. */
function copiesOf(item: FindingDTO): CopyDTO[] {
  if (item.copies?.length) return item.copies
  const paths = [...(item.keeps ? [item.keeps] : []), ...item.paths]
  return paths.map(path => {
    const cut = path.lastIndexOf('/')
    return {
      path, name: path.slice(cut + 1), folder: path.slice(0, cut), bytes: item.bytes / Math.max(1, item.paths.length),
      modified: item.lastUsed ?? '', created: item.lastUsed ?? '', isDefaultKeeper: path === item.keeps,
    }
  })
}

// The selected bytes change with each click. Keep groups in their original
// size order so the next picture stays under the pointer.
function extraBytes(item: FindingDTO) {
  return item.copies?.length
    ? item.copies.reduce((sum, copy) => sum + (copy.managedBy || copy.isDefaultKeeper ? 0 : copy.bytes), 0)
    : item.bytes
}

function Picture({ source, name, wide }: { source?: string; name: string; wide?: boolean }) {
  const [failed, fail] = useState(false)
  const kind = extension(name)
  const Icon = pictures.has(kind) ? Image : films.has(kind) ? Film : archives.has(kind) ? Archive : File
  return (
    <div className={'thumb' + (wide ? ' wide' : '')}>
      {source && !failed
        ? <img alt="" loading="lazy" decoding="async" src={source} onError={() => fail(true)} />
        : <Icon className="muted" style={{ width: 22, height: 22 }} />}
    </div>
  )
}

function facts(copy: CopyDTO) {
  return [
    copy.pixelWidth && copy.pixelHeight ? number(copy.pixelWidth, 0) + ' × ' + number(copy.pixelHeight, 0) : '',
    bytes(copy.bytes),
  ].filter(Boolean).join(' · ')
}

function CopySet({ item, ticked, act }: {
  item: FindingDTO
  ticked: boolean
  act: {
    toggle: (item: FindingDTO, path: string, on: boolean) => void
    keep: (item: FindingDTO, path: string) => void
    all: (item: FindingDTO, on: boolean) => void
    menu: (event: React.MouseEvent, item: FindingDTO, copy: CopyDTO) => void
  }
}) {
  const copies = copiesOf(item)
  const going = new Set(ticked ? item.paths : [])
  const keepsOne = !!item.keeps
  const own = copies.filter(copy => !copy.managedBy && copy.path !== item.keeps)
  const open = selectable(item)
  const asPictures = copies.some(copy => pictures.has(extension(copy.name)))
  const everything = own.length > 0 && own.every(copy => going.has(copy.path))
  return (
    <section className="copy-set">
      <div className="between px-4 py-2.5">
        <div className="min-w-0">
          <p className="truncate font-semibold">{item.title}</p>
          <p className="sub">
            {going.size
              ? number(going.size, 0) + (going.size === 1 ? ' file' : ' files') + ' to the Trash · ' + bytes(item.bytes)
              : keepsOne ? 'One stays · ' + number(own.length, 0) + (own.length === 1 ? ' extra' : ' extras') : number(own.length, 0) + ' files'}
          </p>
        </div>
        {open ? (
          <button className="plain shrink-0" onClick={() => act.all(item, !everything)}>
            {everything ? 'Deselect' : keepsOne ? 'Select Extras' : 'Select All'}
          </button>
        ) : (
          <span className="row sub shrink-0" title={item.blockers[0]?.detail}><Lock />{item.blockers[0]?.detail ?? 'Can’t be removed'}</span>
        )}
      </div>
      <div className={asPictures ? 'copy-grid' : 'copy-rows'}>
        {copies.map(copy => {
          const kept = copy.path === item.keeps
          const fixed = !!copy.managedBy
          const on = going.has(copy.path)
          const label = (
            <>
              {kept && <span className="badge keep"><Check />Keep</span>}
              {fixed && <span className="badge" title={'This copy belongs to ' + copy.managedBy}><Lock />{copy.managedBy}</span>}
            </>
          )
          const tick = open && !kept && !fixed && (
            <label className="check-hit !m-0" title="Move to Trash">
              <input type="checkbox" checked={on} aria-label={'Move ' + copy.name + ' to the Trash'}
                onChange={event => act.toggle(item, copy.path, event.target.checked)} />
            </label>
          )
          const swap = open && keepsOne && !kept && !fixed && (
            <button className={asPictures ? 'badge swap' : 'plain !min-h-6 !px-1.5 !py-0'} onClick={() => act.keep(item, copy.path)}>Keep This</button>
          )
          return asPictures ? (
            <figure key={copy.path} className="copy" data-keep={kept || undefined} data-going={on || undefined}
              title={copy.path} onContextMenu={event => act.menu(event, item, copy)}>
              <div>
                <Picture source={pictures.has(extension(copy.name)) ? thumbnail('path', copy.path) : undefined} name={copy.name} />
                <div className="absolute left-1.5 top-1.5 flex gap-1">{label}{swap}</div>
                {tick && <div className="copy-check">{tick}</div>}
              </div>
              <figcaption>
                <p className="truncate font-medium">{copy.name}</p>
                <p className="sub truncate">{facts(copy)}</p>
                <p className="sub truncate">{[day(copy.modified, true), copy.folder].filter(Boolean).join(' · ')}</p>
              </figcaption>
            </figure>
          ) : (
            <div key={copy.path} className="row selectable-row border-t border-(--border-subtle) px-4 py-2" data-going={on || undefined}
              title={copy.path} onContextMenu={event => act.menu(event, item, copy)}>
              <span className="flex w-[34px] shrink-0 justify-center">{tick || (kept ? <Check className="good" /> : <Lock className="muted" />)}</span>
              <Picture name={copy.name} wide />
              <div className="min-w-0 grow">
                <p className="truncate font-medium">{copy.name}</p>
                <p className="sub truncate">{copy.folder}</p>
              </div>
              {label}
              {swap}
              <span className="sub w-[92px] shrink-0 text-right">{day(copy.modified, true)}</span>
              <span className="w-[72px] shrink-0 text-right">{bytes(copy.bytes)}</span>
            </div>
          )
        })}
      </div>
    </section>
  )
}

const access = {
  notAsked: ['Not asked yet', 'muted'],
  allowed: ['Allowed', 'good'],
  limited: ['Some photos only', 'warn'],
  denied: ['Not allowed', 'danger'],
  unavailable: ['Unavailable', 'muted'],
} as const

function Library({ kind }: { kind: PhotoGroupDTO['kind'] }) {
  const [library, set] = useState<PhotoLibraryDTO>()
  const [chosen, choose] = useState(() => new Set<string>())
  const [keepers, setKeepers] = useState<Record<string, string>>({})
  const [busy, setBusy] = useState(false)

  useEffect(() => {
    let active = true
    const id = setTimeout(() => {
      void glade.call('photos.state').then(next => { if (active) set(next) })
    }, library ? 1000 : 0)
    return () => {
      active = false
      clearTimeout(id)
    }
  }, [library?.scanning ? library : undefined])

  if (!library?.groups) return null
  const [status, tone] = access[library.access] ?? access.unavailable
  const groups = library.groups.filter(group => group.kind === kind)
  const usable = library.canAsk && library.access !== 'unavailable'
  const picked = groups.flatMap(group => group.items.filter(item => chosen.has(item.id)).map(item => item.id))
  const keeperOf = (group: PhotoGroupDTO) => (group.keepsOne ? keepers[group.id] ?? group.items[0]?.id : undefined)

  function tick(id: string, on: boolean) {
    const next = new Set(chosen)
    if (on) next.add(id)
    else next.delete(id)
    choose(next)
  }

  async function remove() {
    setBusy(true)
    try {
      const next = await glade.call('photos.remove', { ids: picked })
      set(next)
      if (next.outcome === 'removed') choose(new Set())
    } finally {
      setBusy(false)
    }
  }

  return (
    <section className="copy-set">
      <div className="between px-4 py-3">
        <div className="row min-w-0">
          <span className="fallback" style={{ width: 28, height: 28 }}><Images /></span>
          <div className="min-w-0">
            <p className="font-semibold">Photos Library</p>
            <p className="sub"><span className={tone}>{status}</span>
              {library.hasScanned && !library.scanning && ' · ' + number(groups.length, 0) + (groups.length === 1 ? ' set' : ' sets') + ' here'}</p>
          </div>
        </div>
        <div className="row shrink-0">
          {library.access === 'denied' && <button onClick={() => glade.call('photos.openSettings')}>Open Privacy Settings</button>}
          {usable && library.access !== 'denied' && (library.scanning
            ? <button onClick={async () => set(await glade.call('photos.cancel'))}>Stop</button>
            : <button className={library.hasScanned ? undefined : 'primary'} onClick={async () => set(await glade.call('photos.scan'))}>
                {library.hasScanned ? 'Scan Again' : 'Scan Photos Library'}
              </button>)}
        </div>
      </div>
      {library.scanning && <div className="px-4 pb-3"><ProgressBar label="Looking through the Photos library" /></div>}
      {library.note && <p className="sub px-4 pb-3">{library.note}</p>}
      {groups.map(group => {
        const keeper = keeperOf(group)
        return (
          <div key={group.id} className="border-t border-(--border-subtle)">
            <p className="px-4 pt-2.5 font-medium">{group.title}</p>
            <div className="copy-grid">
              {group.items.map(item => {
                const kept = item.id === keeper
                const on = chosen.has(item.id)
                return (
                  <figure key={item.id} className="copy" data-keep={kept || undefined} data-going={on || undefined}>
                    <div>
                      <Picture source={thumbnail('asset', item.id)} name="photo.jpg" />
                      <div className="absolute left-1.5 top-1.5 flex gap-1">
                        {kept && <span className="badge keep"><Check />Keep</span>}
                        {group.keepsOne && !kept && (
                          <button className="badge swap" onClick={() => {
                            setKeepers({ ...keepers, [group.id]: item.id })
                            tick(item.id, false)
                          }}>Keep This</button>
                        )}
                        {item.isFavourite && <span className="badge" title="A favourite"><Heart /></span>}
                      </div>
                      {!kept && (
                        <div className="copy-check">
                          <label className="check-hit !m-0" title="Delete in Photos">
                            <input type="checkbox" checked={on} aria-label="Delete this photo"
                              onChange={event => tick(item.id, event.target.checked)} />
                          </label>
                        </div>
                      )}
                    </div>
                    <figcaption>
                      <p className="truncate">{number(item.pixelWidth, 0) + ' × ' + number(item.pixelHeight, 0)}</p>
                      <p className="sub truncate">{day(item.taken, true)}</p>
                    </figcaption>
                  </figure>
                )
              })}
            </div>
          </div>
        )
      })}
      {picked.length > 0 && (
        <div className="between border-t border-(--border-subtle) px-4 py-2.5">
          <span>{number(picked.length, 0)} {picked.length === 1 ? 'photo' : 'photos'} chosen</span>
          <button className="primary" disabled={busy} onClick={remove}>Delete in Photos…</button>
        </div>
      )}
    </section>
  )
}

export default function DuplicatesPhotosTab({ initial }: { initial?: string }) {
  const { state, notify } = useGlade(['scan', 'scanState', 'cleanState'])
  const { scan, scanState } = state
  const [kind, setKind] = useState<Kind>(kindNames[initial ?? ''] ?? 'Exact Duplicates')
  const [limit, setLimit] = useState(40)
  const { checked } = useChecked()
  const { busy, review, pathActions } = useStorageActions()
  const menu = useMenu()
  const sets = useMemo(() => (scan?.findings ?? []).filter(isSet), [scan])
  const shown = useMemo(() => sets.filter(item => belongs(kind, item)).sort((a, b) =>
    kind === 'Old Screenshots' ? Date.parse(b.lastUsed ?? '') - Date.parse(a.lastUsed ?? '') : extraBytes(b) - extraBytes(a)), [sets, kind])
  const ticked = sets.filter(item => checked.has(item.id) && selectable(item))
  const files = ticked.reduce((sum, item) => sum + item.paths.length, 0)
  const total = ticked.reduce((sum, item) => sum + item.bytes, 0)
  const scanning = scanState.status === 'scanning'
  const libraryKind = libraryKinds[kind]

  async function tell(result: { refusal: string | null }) {
    if (result.refusal) notify(result.refusal)
    return !result.refusal
  }

  const act = {
    async toggle(item: FindingDTO, path: string, on: boolean) {
      const going = new Set(checked.has(item.id) ? item.paths : [])
      if (on) going.add(path)
      else going.delete(path)
      if (!going.size) return void setChecked([item], false)
      if (!(await tell(await glade.call('copies.choose', { id: item.id, remove: [...going] })))) return
      if (!checked.has(item.id)) await setChecked([item], true)
    },
    async keep(item: FindingDTO, path: string) {
      // The copy that was kept joins the ones going only if the others were already ticked.
      const going = checked.has(item.id) && item.keeps
        ? [...new Set([...item.paths, item.keeps])].filter(other => other !== path) : undefined
      await tell(await glade.call('copies.choose', { id: item.id, keep: path, ...(going?.length ? { remove: going } : {}) }))
    },
    async all(item: FindingDTO, on: boolean) {
      if (!on) return void setChecked([item], false)
      if (!(await tell(await glade.call('copies.choose', { id: item.id })))) return
      await setChecked([item], true)
    },
    menu(event: React.MouseEvent, item: FindingDTO, copy: CopyDTO) {
      menu.show(event, {
        'Keep This': selectable(item) && !!item.keeps && copy.path !== item.keeps && !copy.managedBy && (() => act.keep(item, copy.path)),
        ...pathActions([copy.path], false),
      })
    },
  }

  return (
    <div className="stack tabular-nums" style={{ minHeight: 'calc(100dvh - var(--chrome-h) - clamp(32px, 5cqw, 72px) - 46px)' }}>
      <div className="between">
        <Segmented exact options={kinds} value={kind} onChange={next => { setKind(next); setLimit(40) }} />
        <div className="row shrink-0">
          {shown.length > 0 && (
            <span className="sub">{number(shown.length, 0)} {shown.length === 1 ? 'set' : 'sets'} · {bytes(shown.reduce((sum, item) => sum + extraBytes(item), 0))}</span>
          )}
          <button disabled={scanning} onClick={() => glade.call('storage.scan', { deep: true })}><ScanSearch />Deep Scan</button>
        </div>
      </div>
      {scanning && (
        <section className="card">
          <div className="between"><strong>Scanning</strong><span className="sub">{scanState.activityTitle}</span></div>
          <ProgressBar label="Storage scan" max={scanState.total || 1} value={scanState.total ? scanState.done : undefined} />
        </section>
      )}
      {libraryKind && <Library kind={libraryKind} />}
      {shown.slice(0, limit).map(item => <CopySet key={item.id} item={item} ticked={checked.has(item.id)} act={act} />)}
      {shown.length > limit && <button className="self-center" onClick={() => setLimit(limit + 40)}>Show More</button>}
      {!shown.length && !scanning && (
        <section className="card empty">
          <p className="font-medium text-(--text-primary)">
            {kind === 'Exact Duplicates' ? 'No identical files found' : kind === 'Similar Photos' ? 'No look-alike photos found'
              : kind === 'Bursts' ? 'No bursts found' : 'No old screenshots found'}
          </p>
          <p className="sub mt-1">A Deep Scan compares the files in your folders.</p>
        </section>
      )}
      <div className="sticky bottom-0 z-10 mt-auto bg-(--bg-canvas) py-3">
        <div className="between rounded-xl border border-(--border-strong) bg-(--bg-elevated) p-3">
          <div>
            <strong>{files ? number(files, 0) + (files === 1 ? ' file' : ' files') : 'Nothing selected'}</strong>
            {files > 0 && <p className="sub">{bytes(total)} to the Trash{ticked.some(item => item.keeps) && ' · one of each set stays'}</p>}
          </div>
          <button className="primary" disabled={!files || busy} onClick={() => review(ticked)}>
            {files ? 'Move ' + number(files, 0) + (files === 1 ? ' File' : ' Files') + ' to Trash…' : 'Move to Trash…'}
          </button>
        </div>
      </div>
      {menu.popup}
    </div>
  )
}
