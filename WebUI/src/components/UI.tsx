import { useEffect, useLayoutEffect, useRef, useState, type ReactNode, type MouseEvent } from 'react'
import { createPortal } from 'react-dom'
import { AppWindow, Check, ChevronDown, X } from 'lucide-react'

export function Segmented<T extends string>({
  options,
  value,
  onChange,
  exact = false,
}: {
  options: readonly T[]
  value: T
  onChange: (v: T) => void
  /** Show the options as written, without capitalising each word. */
  exact?: boolean
}) {
  return (
    <div className={exact ? 'segmented exact' : 'segmented'}>
      {options.map((v) => (
        <button type="button" key={v} aria-pressed={v === value} onClick={() => onChange(v)}>
          {v}
        </button>
      ))}
    </div>
  )
}
export function ProgressBar({
  value,
  max = 1,
  label,
  className = '',
}: {
  value?: number
  max?: number
  label?: string
  className?: string
}) {
  const determinate = value != null && max > 0
  const percent = determinate ? Math.max(0, Math.min(100, (value / max) * 100)) : undefined
  return (
    <div
      role="progressbar"
      aria-label={label}
      aria-valuemin={0}
      aria-valuemax={max}
      aria-valuenow={determinate ? value : undefined}
      className={'progress-track ' + className}
    >
      <div
        className={'progress-fill' + (determinate ? '' : ' indeterminate')}
        style={determinate ? { width: percent + '%' } : undefined}
      />
    </div>
  )
}
export interface SelectOption<T extends string> {
  value: T
  label: string
}
export function Select<T extends string>({
  value,
  options,
  onChange,
  label,
  disabled = false,
  compact = false,
  align = 'left',
  direction = 'auto',
  icon,
}: {
  value: T
  options: readonly SelectOption<T>[]
  onChange: (value: T) => void
  label: string
  disabled?: boolean
  compact?: boolean
  align?: 'left' | 'right'
  direction?: 'auto' | 'up' | 'down'
  icon?: ReactNode
}) {
  const [open, setOpen] = useState(false)
  const [highlight, setHighlight] = useState(0)
  const [pos, setPos] = useState<{ left: number; top: number; minWidth: number }>({
    left: 0,
    top: 0,
    minWidth: 150,
  })
  const triggerRef = useRef<HTMLButtonElement>(null)
  const listRef = useRef<HTMLDivElement>(null)
  const active = options.find((o) => o.value === value) ?? options[0]

  useLayoutEffect(() => {
    if (!open || !triggerRef.current || !listRef.current) return
    const rect = triggerRef.current.getBoundingClientRect()
    const box = listRef.current.getBoundingClientRect()
    const w = Math.max(box.width, rect.width, 150)
    const spaceBelow = innerHeight - rect.bottom - 8
    const spaceAbove = rect.top - 8
    const openUp = direction === 'up' || (direction === 'auto' && spaceBelow < box.height && spaceAbove > spaceBelow)
    const top = openUp
      ? Math.max(8, rect.top - box.height - 4)
      : Math.min(innerHeight - box.height - 8, rect.bottom + 4)
    const rawLeft = align === 'right' ? rect.right - w : rect.left
    const left = Math.max(8, Math.min(innerWidth - w - 8, rawLeft))
    setPos({ left, top, minWidth: Math.max(rect.width, 150) })
  }, [open, align, direction, options.length])

  const stateRef = useRef({ highlight, options, value, onChange })
  stateRef.current = { highlight, options, value, onChange }

  useEffect(() => {
    if (!open) return
    function dismiss(e: Event) {
      const target = e.target as Node
      if (listRef.current?.contains(target) || triggerRef.current?.contains(target)) return
      setOpen(false)
    }
    function onScroll(e: Event) {
      if (e.target instanceof Node && listRef.current?.contains(e.target)) return
      setOpen(false)
    }
    function onKey(e: KeyboardEvent) {
      const { highlight: idx, options: opts, value: current, onChange: commit } = stateRef.current
      if (e.key === 'Escape') {
        e.preventDefault()
        e.stopPropagation()
        setOpen(false)
        triggerRef.current?.focus()
      } else if (e.key === 'ArrowDown') {
        e.preventDefault()
        setHighlight((i) => (i + 1) % Math.max(1, opts.length))
      } else if (e.key === 'ArrowUp') {
        e.preventDefault()
        setHighlight((i) => (i - 1 + opts.length) % Math.max(1, opts.length))
      } else if (e.key === 'Enter' || e.key === ' ') {
        e.preventDefault()
        const picked = opts[idx]
        setOpen(false)
        if (picked && picked.value !== current) commit(picked.value)
        triggerRef.current?.focus()
      }
    }
    document.addEventListener('pointerdown', dismiss, true)
    document.addEventListener('scroll', onScroll, true)
    window.addEventListener('resize', dismiss)
    document.addEventListener('keydown', onKey, true)
    return () => {
      document.removeEventListener('pointerdown', dismiss, true)
      document.removeEventListener('scroll', onScroll, true)
      window.removeEventListener('resize', dismiss)
      document.removeEventListener('keydown', onKey, true)
    }
  }, [open])

  return (
    <>
      <button
        ref={triggerRef}
        type="button"
        disabled={disabled}
        aria-label={label}
        aria-haspopup="listbox"
        aria-expanded={open}
        className={compact ? 'plain px-2!' : 'select-trigger'}
        onClick={() => {
          const index = Math.max(0, options.findIndex((o) => o.value === value))
          setHighlight(index)
          setOpen((v) => !v)
        }}
      >
        {icon}
        <span>{active?.label ?? value}</span>
        <ChevronDown className="size-3.5! opacity-70" />
      </button>
      {open &&
        createPortal(
          <div
            ref={listRef}
            role="listbox"
            aria-label={label}
            className="select-menu"
            style={{ left: pos.left, top: pos.top, minWidth: pos.minWidth }}
          >
            {options.map((opt, idx) => {
              const selected = opt.value === value
              return (
                <button
                  type="button"
                  key={opt.value}
                  role="option"
                  aria-selected={selected}
                  className={'select-option' + (idx === highlight ? ' highlighted' : '')}
                  onMouseEnter={() => setHighlight(idx)}
                  onClick={() => {
                    setOpen(false)
                    if (!selected) onChange(opt.value)
                  }}
                >
                  <span className="select-check">{selected && <Check className="size-3.5! text-(--accent)" />}</span>
                  <span className="truncate">{opt.label}</span>
                </button>
              )
            })}
          </div>,
          document.querySelector('dialog[open]') ?? document.body,
        )}
    </>
  )
}
export function Modal({
  title,
  close,
  children,
  footer,
  width = 510,
  headerExtra,
  flush = false,
}: {
  title: string
  close: () => void
  children: ReactNode
  footer?: ReactNode
  width?: number
  headerExtra?: ReactNode
  flush?: boolean
}) {
  const ref = useRef<HTMLDialogElement>(null)
  useLayoutEffect(() => {
    const el = ref.current!
    el.showModal()
    const target = el.querySelector<HTMLElement>('[data-focus]')
    if (target) target.focus()
    else el.focus()
    return () => el.close()
  }, [])
  return (
    <dialog
      ref={ref}
      tabIndex={-1}
      aria-label={title}
      style={{ width }}
      onCancel={(e) => {
        e.preventDefault()
        close()
      }}
      onMouseDown={(e) => {
        if (e.target === e.currentTarget) close()
      }}
    >
      <div className={flush ? 'p-0!' : undefined}>
        <header className={flush ? 'row px-4 py-2.5 mb-0! border-b border-(--border-subtle)' : 'row'}>
          <h2 className={headerExtra ? 'shrink-0' : 'grow'}>{title}</h2>
          {headerExtra}
          <button type="button" className="icon" aria-label="Close" onClick={close}>
            <X />
          </button>
        </header>
        {flush ? (
          children
        ) : (
          <>
            <div className="modal-body">{children}</div>
            {footer}
          </>
        )}
      </div>
    </dialog>
  )
}
export function AppIcon({
  path,
  bundleId,
  size = 28,
}: {
  path?: string | null
  bundleId?: string | null
  size?: number
}) {
  const [failed, fail] = useState(false)
  const query = path
    ? 'path=' + encodeURIComponent(path)
    : bundleId
      ? 'bundleId=' + encodeURIComponent(bundleId)
      : ''
  return query && window.webkit?.messageHandlers?.glade && !failed ? (
    <img
      alt=""
      width={size}
      height={size}
      src={'glade-app://icon?' + query + '&size=64'}
      onError={() => fail(true)}
    />
  ) : (
    <span className="fallback" style={{ width: size, height: size }}>
      <AppWindow />
    </span>
  )
}
export type Actions = Record<string, (() => void) | false | undefined | null | ''>
export function useMenu() {
  const [menu, set] = useState<{
    x: number
    y: number
    anchor?: DOMRect
    direction?: 'up' | 'down' | 'auto'
    items: Actions
  }>()
  const [pos, setPos] = useState<{ left: number; top: number }>()
  const ref = useRef<HTMLDivElement>(null)

  useLayoutEffect(() => {
    if (!menu || !ref.current) return
    const box = ref.current.getBoundingClientRect()
    if (menu.anchor) {
      const a = menu.anchor
      const openUp =
        menu.direction === 'up' ||
        (menu.direction !== 'down' && innerHeight - a.bottom < box.height + 12 && a.top > box.height + 12)
      const top = openUp
        ? Math.max(8, a.top - box.height - 4)
        : Math.min(innerHeight - box.height - 8, a.bottom + 4)
      const left = Math.max(8, Math.min(innerWidth - box.width - 8, a.left))
      setPos({ left, top })
    } else {
      setPos({
        left: Math.max(8, Math.min(menu.x, innerWidth - box.width - 8)),
        top: Math.max(8, Math.min(menu.y, innerHeight - box.height - 8)),
      })
    }
  }, [menu])

  useEffect(() => {
    if (!menu) return
    function dismiss(e: Event) {
      if (!ref.current?.contains(e.target as Node)) set(undefined)
    }
    function key(e: KeyboardEvent) {
      if (e.key === 'Escape') {
        e.preventDefault()
        set(undefined)
      }
    }
    document.addEventListener('pointerdown', dismiss, true)
    document.addEventListener('scroll', dismiss, true)
    document.addEventListener('keydown', key, true)
    return () => {
      document.removeEventListener('pointerdown', dismiss, true)
      document.removeEventListener('scroll', dismiss, true)
      document.removeEventListener('keydown', key, true)
    }
  }, [menu])
  const show = (
    e: MouseEvent,
    items: Actions,
    options?: { anchor?: HTMLElement; direction?: 'up' | 'down' | 'auto' },
  ) => {
    e.stopPropagation()
    e.preventDefault()
    setPos(undefined)
    set({
      x: e.clientX,
      y: e.clientY,
      anchor: options?.anchor?.getBoundingClientRect(),
      direction: options?.direction,
      items,
    })
  }
  const popup =
    menu &&
    createPortal(
      <div
        className="menu"
        ref={ref}
        style={{
          left: pos?.left ?? menu.x,
          top: pos?.top ?? menu.y,
          visibility: pos ? 'visible' : 'hidden',
        }}
      >
        {Object.entries(menu.items).map(([name, fn]) =>
          !fn ? null : name.startsWith('---') ? (
            <hr key={name} className="my-1 border-(--border-subtle)" />
          ) : (
            <button
              type="button"
              key={name}
              className={/^(Delete|Force Quit)/.test(name) ? 'danger' : undefined}
              onClick={() => {
                set(undefined)
                fn()
              }}
            >
              {name}
            </button>
          ),
        )}
      </div>,
      document.querySelector('dialog[open]') ?? document.body,
    )
  return { show, popup }
}
