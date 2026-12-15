import { useEffect, useLayoutEffect, useMemo, useRef, useState, type MouseEvent } from 'react'
import { AppWindow, ChevronRight, Ellipsis, Folder, HardDrive } from 'lucide-react'
import { glade, useGlade } from '../../bridge/client'
import type { UsageBriefDTO, UsageNodeDTO, UsageSnapshotDTO } from '../../bridge/types'
import { ProgressBar, Segmented, useMenu } from '../../components/UI'
import { bytes, number } from '../../utils/format'
import { ago, day, grew, month, useCleanClosed, useFolderActions } from './storageExtras'

const filters = ['All Folders', 'What Grew', 'Unused 1 yr+'] as const
type Filter = typeof filters[number]
const filterNames: Record<string, Filter> = { grew: 'What Grew', unused: 'Unused 1 yr+' }

/** One colour for each top-level place, kept as you look inside it. */
const palette = ['blue', 'teal', 'violet', 'installedApps', 'models', 'files', 'apps', 'macos']
const minimumGrowth = 25e6

type Box = { x: number; y: number; w: number; h: number }
type Piece = { id: string; title: string; bytes: number; node?: UsageNodeDTO; quiet?: boolean }
type Tile = Piece & { box: Box; colour: string; depth: 0 | 1; rank: number; parent?: UsageNodeDTO; group?: boolean }

/** Lays values out as rectangles that stay as close to square as they can. Biggest first. */
function squarify<T>(items: T[], value: (item: T) => number, box: Box) {
  const total = items.reduce((sum, item) => sum + Math.max(0, value(item)), 0)
  const placed: { item: T; box: Box }[] = []
  if (total <= 0 || box.w <= 0 || box.h <= 0) return placed
  const scale = (box.w * box.h) / total
  let rest = { ...box }
  let row: { item: T; area: number }[] = []
  let sum = 0
  function worst(areas: number[], total: number, side: number) {
    const most = Math.max(...areas), least = Math.min(...areas)
    return Math.max((side * side * most) / (total * total), (total * total) / (side * side * least))
  }
  function flush() {
    const wide = rest.w >= rest.h
    const side = wide ? rest.h : rest.w
    const thickness = side > 0 ? sum / side : 0
    let offset = 0
    for (const entry of row) {
      const length = thickness > 0 ? entry.area / thickness : 0
      placed.push({
        item: entry.item,
        box: wide
          ? { x: rest.x, y: rest.y + offset, w: thickness, h: length }
          : { x: rest.x + offset, y: rest.y, w: length, h: thickness },
      })
      offset += length
    }
    rest = wide
      ? { x: rest.x + thickness, y: rest.y, w: rest.w - thickness, h: rest.h }
      : { x: rest.x, y: rest.y + thickness, w: rest.w, h: rest.h - thickness }
    row = []
    sum = 0
  }
  for (const item of items) {
    const area = Math.max(0, value(item)) * scale
    if (area <= 0) continue
    const side = Math.min(rest.w, rest.h)
    const areas = row.map(entry => entry.area)
    if (row.length && worst([...areas, area], sum + area, side) > worst(areas, sum, side)) flush()
    row.push({ item, area })
    sum += area
  }
  if (row.length) flush()
  return placed
}

/** A folder’s contents as pieces: its biggest folders, and one piece for everything too small to draw. */
function pieces(node: UsageNodeDTO): Piece[] {
  const children = [...node.children].sort((a, b) => b.bytes - a.bytes)
  const floor = node.bytes * 0.004
  const shown = children.filter(child => child.bytes >= floor)
  const small = node.unlistedBytes + children.filter(child => child.bytes < floor).reduce((sum, child) => sum + child.bytes, 0)
  const list: Piece[] = shown.map(child => ({ id: child.id, title: child.title, bytes: child.bytes, node: child }))
  if (small > floor) list.push({ id: node.id + ':small', title: 'Smaller items', bytes: small, quiet: true })
  return list.sort((a, b) => b.bytes - a.bytes)
}

function inset(box: Box, by: number): Box {
  return { x: box.x + by, y: box.y + by, w: Math.max(0, box.w - by * 2), h: Math.max(0, box.h - by * 2) }
}

function layout(node: UsageNodeDTO, size: { w: number; h: number }, colourOf: (piece: Piece, index: number) => string) {
  const tiles: Tile[] = []
  squarify(pieces(node), piece => piece.bytes, { x: 0, y: 0, w: size.w, h: size.h }).forEach(({ item, box }, index) => {
    const colour = item.quiet ? '' : colourOf(item, index)
    const outer = inset(box, 0.5)
    const inner = item.node && item.node.children.length > 0 && outer.w >= 132 && outer.h >= 86
    tiles.push({ ...item, box: outer, colour, depth: 0, rank: index, group: inner || undefined })
    if (!inner || !item.node) return
    const area = { x: outer.x + 3, y: outer.y + 21, w: outer.w - 6, h: outer.h - 24 }
    squarify(pieces(item.node), piece => piece.bytes, area).forEach((child, rank) => {
      tiles.push({ ...child.item, box: inset(child.box, 0.5), colour, depth: 1, rank, parent: item.node })
    })
  })
  return tiles
}

function find(nodes: UsageNodeDTO[], id: string, trail: UsageNodeDTO[] = []): UsageNodeDTO[] | undefined {
  for (const node of nodes) {
    if (node.id === id) return [...trail, node]
    const deeper = find(node.children, id, [...trail, node])
    if (deeper) return deeper
  }
  return undefined
}

function Stat({ title, value, detail, hint }: { title: string; value: string; detail?: string; hint?: string }) {
  return (
    <div className="min-w-0 px-4 py-3" title={hint}>
      <p className="sub">{title}</p>
      <p className="mt-0.5 text-[15px] font-semibold tracking-[-0.2px]">{value}</p>
      {detail && <p className="sub truncate">{detail}</p>}
    </div>
  )
}

export default function StorageMapTab({ initial }: { initial?: string }) {
  const { notify } = useGlade([])
  const [data, set] = useState<UsageSnapshotDTO>()
  const [error, fail] = useState('')
  const [filter, setFilter] = useState<Filter>(filterNames[initial ?? ''] ?? 'All Folders')
  const [trail, setTrail] = useState<string[]>([])
  const [hover, setHover] = useState<string>()
  const [tip, setTip] = useState<{ x: number; y: number; tile: Tile }>()
  const [size, setSize] = useState({ w: 0, h: 0 })
  const frame = useRef<HTMLDivElement>(null)
  const menu = useMenu()
  const folder = useFolderActions('map', (message, problem) => (problem ? fail(message) : notify(message)))
  const measuring = data?.state.status === 'measuring'

  useEffect(() => {
    let active = true
    const id = setTimeout(() => {
      glade.call('usage.open').then(next => { if (active) set(next) }).catch(problem => { if (active) fail(problem.message) })
    }, data ? 800 : 0)
    return () => {
      active = false
      clearTimeout(id)
    }
  }, [measuring ? data : undefined])

  useCleanClosed(() => {
    void glade.call('usage.open').then(set)
  })

  useLayoutEffect(() => {
    const element = frame.current
    if (!element) return
    const observer = new ResizeObserver(() => setSize({ w: element.clientWidth, h: element.clientHeight }))
    observer.observe(element)
    setSize({ w: element.clientWidth, h: element.clientHeight })
    return () => observer.disconnect()
  }, [!!data])

  const root = useMemo<UsageNodeDTO | undefined>(() => data && {
    id: 'disk', title: data.volume?.name ?? 'This Mac', bytes: data.areas.reduce((sum, area) => sum + area.bytes, 0),
    unlistedBytes: 0, children: data.areas,
  }, [data])
  // The folders you are inside, outermost first. A folder that has gone drops out with everything inside it.
  const path = useMemo(() => {
    const nodes: UsageNodeDTO[] = []
    let level = root?.children ?? []
    for (const id of trail) {
      const next = level.find(node => node.id === id)
      if (!next) break
      nodes.push(next)
      level = next.children
    }
    return nodes
  }, [root, trail])
  const current = path[path.length - 1] ?? root
  const atTop = path.length === 0
  const topColour = (id: string) => 'var(--' + palette[Math.max(0, data?.areas.findIndex(area => area.id === id) ?? 0) % palette.length] + ')'
  const tiles = useMemo(() => {
    if (!current || !size.w || !size.h) return []
    const fixed = path[0] ? topColour(path[0].id) : undefined
    return layout(current, size, piece => fixed ?? topColour(piece.id))
  }, [current, size.w, size.h, data])
  const most = useMemo(() => Math.max(1, ...tiles.map(tile => tile.node?.deltaBytes ?? 0)), [tiles])

  if (!data || !root || !current) {
    return error ? <p className="danger">{error}</p> : <section className="card"><ProgressBar label="Opening the map" /></section>
  }

  const within = (item: UsageBriefDTO) => atTop || (!!item.path && !!current.path && item.path.startsWith(current.path + '/'))
  const rows: (UsageNodeDTO | UsageBriefDTO)[] = filter === 'All Folders'
    ? [...current.children].sort((a, b) => b.bytes - a.bytes)
    : filter === 'What Grew' ? (data.growing ?? []).filter(within) : (data.unusedFolders ?? []).filter(within)
  const scale = Math.max(1, ...rows.map(row => (filter === 'What Grew' ? row.deltaBytes ?? 0 : row.bytes)))

  function zoom(id: string) {
    const found = find(root!.children, id)
    if (!found) return
    const target = found[found.length - 1].children.length ? found : found.slice(0, -1)
    setTrail(target.map(node => node.id))
    setTip(undefined)
  }

  function look(tile: Tile): { mix: number; colour: string } {
    if (tile.quiet) return { mix: 0, colour: 'var(--text-tertiary)' }
    const node = tile.node
    if (filter === 'What Grew') {
      const delta = node?.deltaBytes ?? 0
      return delta >= minimumGrowth
        ? { mix: 20 + 50 * Math.sqrt(delta / most), colour: 'var(--warning)' }
        : { mix: 5, colour: 'var(--text-tertiary)' }
    }
    if (filter === 'Unused 1 yr+') {
      return node?.unused ? { mix: 46, colour: 'var(--violet)' } : { mix: 5, colour: 'var(--text-tertiary)' }
    }
    return { mix: tile.group ? 9 : Math.max(13, (tile.depth ? 30 : 34) - tile.rank * 3), colour: tile.colour }
  }

  function context(event: MouseEvent, node: { id: string; title: string; path?: string | null; bytes: number }) {
    menu.show(event, folder(node, data?.actionsByNodeId[node.id]).items)
  }

  const snapshots = data.snapshots ?? []
  const kinds = [...new Set(snapshots.map(snapshot => snapshot.kind))].join(', ')
  const compared = data.comparedWith ? day(data.comparedWith) : ''

  return (
    <div className="stack tabular-nums">
      <div className="between">
        <Segmented exact options={filters} value={filter} onChange={setFilter} />
        <div className="row shrink-0">
          {data.measured && !measuring && <span className="sub">Measured {ago(data.measured).toLowerCase()}</span>}
          <button onClick={async () => {
            if (measuring) {
              await glade.call('usage.cancel')
              set({ ...data, state: { ...data.state, status: 'idle' } })
            } else set(await glade.call('usage.measure'))
          }}>{measuring ? 'Stop' : 'Measure Again'}</button>
        </div>
      </div>
      {error && <p role="alert" className="danger">{error}</p>}
      {measuring && <ProgressBar value={data.state.total ? data.state.done : undefined} max={data.state.total || 1} label="Measuring disk usage" />}

      <section className="overflow-hidden rounded-xl border border-(--border-subtle) bg-(--bg-surface)">
        <div className="between border-b border-(--border-subtle) px-3 py-2">
          <div role="navigation" aria-label="Folder" className="crumbs">
            <button className="plain" disabled={atTop} onClick={() => setTrail([])}><HardDrive />{root.title}</button>
            {path.map((node, index) => (
              <span key={node.id} className="row !gap-0.5">
                <ChevronRight className="muted" />
                <button className="plain" disabled={index === path.length - 1}
                  onClick={() => setTrail(trail.slice(0, index + 1))}>{node.title}</button>
              </span>
            ))}
          </div>
          <span className="sub shrink-0">
            {filter === 'What Grew' && compared ? 'Bigger since ' + compared + ' · ' : ''}
            {filter === 'Unused 1 yr+' ? 'Nothing changed for a year · ' : ''}
            <strong className="text-(--text-primary)">{bytes(current.bytes)}</strong>
          </span>
        </div>
        <div ref={frame} className="treemap" onMouseLeave={() => { setHover(undefined); setTip(undefined) }}>
          {tiles.map(tile => {
            const { mix, colour } = look(tile)
            const zoomable = !!tile.node?.children.length
            const delta = filter === 'What Grew' ? grew(tile.node?.deltaBytes) : ''
            const roomy = tile.box.w >= 58 && tile.box.h >= 22
            return (
              <div
                key={tile.depth + tile.id}
                className={'treemap-tile' + (tile.quiet ? ' quiet' : '') + (tile.group ? ' group' : '')}
                data-hover={hover === tile.id || undefined}
                data-zoom={zoomable || undefined}
                style={{
                  left: tile.box.x, top: tile.box.y, width: tile.box.w, height: tile.box.h,
                  ['--tile' as string]: colour, ['--mix' as string]: mix + '%',
                }}
                onMouseEnter={() => setHover(tile.id)}
                onMouseMove={event => setTip({ x: event.clientX, y: event.clientY, tile })}
                onClick={() => tile.node && zoom(tile.node.id)}
                onContextMenu={event => tile.node && context(event, tile.node)}
              >
                {roomy && (tile.group ? (
                  <p className="truncate"><span className="font-medium">{tile.title}</span>
                    <span className="opacity-70"> · {bytes(tile.bytes)}{delta && ' · ' + delta}</span></p>
                ) : (
                  <>
                    <p className="truncate font-medium">{tile.title}</p>
                    {tile.box.h >= 38 && <p className="truncate opacity-70">{bytes(tile.bytes)}{delta && ' · ' + delta}</p>}
                  </>
                ))}
              </div>
            )
          })}
          {!tiles.length && <p className="empty">{measuring ? 'Measuring…' : 'Nothing to show here'}</p>}
        </div>
      </section>

      <section className="overflow-hidden rounded-xl border border-(--border-subtle) bg-(--bg-surface)">
        <div className="map-row head">
          <span>{filter === 'All Folders' ? 'Folder' : filter === 'What Grew' ? 'Grew the most' : 'Untouched the longest'}</span>
          <span className="text-right">Change</span>
          <span>Last changed</span>
          <span />
          <span className="text-right">Size</span>
          <span />
        </div>
        {rows.map(row => {
          const a = data.actionsByNodeId[row.id]
          const node = 'children' in row ? row : undefined
          const { items, remove } = folder(row, a)
          const delta = grew(row.deltaBytes)
          const idle = 'unused' in row ? row.unused : filter === 'Unused 1 yr+'
          const location = 'location' in row ? (row.location === '~' ? 'Home Folder' : row.location) : undefined
          const Icon = a?.appFindingId || a?.unscannedApp ? AppWindow : Folder
          return (
            <div
              key={row.id}
              role="group"
              aria-label={row.title}
              tabIndex={0}
              title={a?.removalRefusal ?? a?.appBlockerDetail ?? row.path ?? undefined}
              className="map-row hoverable"
              data-hover={hover === row.id || undefined}
              onMouseEnter={() => setHover(row.id)}
              onMouseLeave={() => setHover(undefined)}
              onClick={() => (node ? node.children.length > 0 && zoom(row.id) : zoom(row.id))}
              onContextMenu={event => menu.show(event, items)}
              onKeyDown={event => {
                if (event.target !== event.currentTarget) return
                if (event.key === 'Enter') zoom(row.id)
                if (event.key === 'Delete' || event.key === 'Backspace') void remove?.()
              }}
            >
              <div className="row min-w-0">
                <Icon className="text-(--blue)" />
                <div className="min-w-0">
                  <p className="truncate font-medium">{row.title}</p>
                  {(location || a?.owner || a?.appOpenedText) && (
                    <p className="sub truncate">{location || a?.owner || a?.appOpenedText}</p>
                  )}
                </div>
                {a?.listedFindingId && <span className="pill good shrink-0">In Cleanup</span>}
              </div>
              <span className={'text-right ' + (delta ? 'warn' : 'muted')}>{delta || '—'}</span>
              <span className={idle ? '' : 'sub'}>
                {idle ? <span className="pill unused">Unused since {month(row.lastUsed)}</span> : ago(row.lastUsed) || '—'}
              </span>
              <div className="bar"><i style={{
                width: Math.min(100, (100 * (filter === 'What Grew' ? row.deltaBytes ?? 0 : row.bytes)) / scale) + '%',
                background: filter === 'What Grew' ? 'var(--warning)' : filter === 'Unused 1 yr+' ? 'var(--violet)' : 'var(--blue)',
              }} /></div>
              <strong className="text-right">{bytes(row.bytes)}</strong>
              <button title="Actions" aria-label={'Actions for ' + row.title} className="icon"
                onClick={event => menu.show(event, items, { anchor: event.currentTarget })}><Ellipsis /></button>
            </div>
          )
        })}
        {filter === 'All Folders' && current.unlistedBytes > 0 && (
          <div className="map-row"><span className="sub">Smaller items</span><span /><span /><span />
            <span className="sub text-right">{bytes(current.unlistedBytes)}</span><span /></div>
        )}
        {!rows.length && (
          <p className="empty">
            {filter === 'What Grew'
              ? data.comparedWith ? 'Nothing here has grown since ' + compared : 'Growth shows after the next measurement'
              : filter === 'Unused 1 yr+' ? 'Nothing here has sat untouched for a year' : 'No folders to list'}
          </p>
        )}
      </section>

      <section className="stat-strip">
        <Stat title="Purgeable Space" value={bytes(data.purgeableBytes)} detail="macOS clears it when space is needed" />
        <Stat
          title="Local Snapshots"
          value={number(snapshots.length, 0)}
          detail={kinds || 'None kept'}
          hint={snapshots.map(snapshot => snapshot.name).join('\n') || undefined}
        />
        <Stat title="Not Measured" value={bytes(data.unmeasuredBytes)} detail="Protected folders and system files" />
      </section>

      {tip && (
        <div className="tip map-tip" style={{
          left: Math.min(tip.x + 14, innerWidth - 250), top: Math.min(tip.y + 16, innerHeight - 96),
        }}>
          <p className="font-medium">{tip.tile.parent ? tip.tile.parent.title + ' › ' : ''}{tip.tile.title}</p>
          <p className="sub">
            {bytes(tip.tile.bytes)}
            {grew(tip.tile.node?.deltaBytes) && <span className="warn"> · {grew(tip.tile.node?.deltaBytes)}{compared && ' since ' + compared}</span>}
          </p>
          {tip.tile.node?.unused && <p className="sub">Nothing changed since {month(tip.tile.node.lastUsed)}</p>}
        </div>
      )}
      {menu.popup}
    </div>
  )
}
