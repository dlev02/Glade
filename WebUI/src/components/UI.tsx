import { useEffect, useLayoutEffect, useRef, useState, type ReactNode, type MouseEvent } from 'react'
import { createPortal } from 'react-dom'
import { AppWindow, X } from 'lucide-react'

export function Segmented<T extends string>({
  options,
  value,
  onChange,
}: {
  options: readonly T[]
  value: T
  onChange: (v: T) => void
}) {
  return (
    <div className="segmented">
      {options.map((v) => (
        <button key={v} aria-pressed={v === value} onClick={() => onChange(v)}>
          {v}
        </button>
      ))}
    </div>
  )
}
export function Modal({
  title,
  close,
  children,
  width = 510,
}: {
  title: string
  close: () => void
  children: ReactNode
  width?: number
}) {
  const ref = useRef<HTMLDialogElement>(null)
  useLayoutEffect(() => {
    const el = ref.current!
    el.showModal()
    el.querySelector<HTMLElement>('[data-focus]')?.focus()
    return () => el.close()
  }, [])
  return (
    <dialog
      ref={ref}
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
      <div>
        <header className="row">
          <h2 className="grow">{title}</h2>
          <button className="icon" aria-label="Close" onClick={close}>
            <X />
          </button>
        </header>
        {children}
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
  const [menu, set] = useState<{ x: number; y: number; items: Actions }>()
  const ref = useRef<HTMLDivElement>(null)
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
    document.addEventListener('keydown', key, true)
    return () => {
      document.removeEventListener('pointerdown', dismiss, true)
      document.removeEventListener('keydown', key, true)
    }
  }, [menu])
  const show = (e: MouseEvent, items: Actions) => {
    e.stopPropagation()
    e.preventDefault()
    set({ x: e.clientX, y: e.clientY, items })
  }
  const popup =
    menu &&
    createPortal(
      <div
        className="menu"
        ref={ref}
        style={{
          left: Math.min(menu.x, innerWidth - 208),
          top: Math.min(
            menu.y,
            innerHeight - Object.values(menu.items).filter(Boolean).length * 32 - 20,
          ),
        }}
      >
        {Object.entries(menu.items).map(
          ([name, fn]) =>
            fn && (
              <button
                key={name}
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
