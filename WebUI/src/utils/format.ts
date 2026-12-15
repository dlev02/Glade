const numbers = new Map<number, Intl.NumberFormat>()
const clock = new Intl.DateTimeFormat('en-GB', { hour: '2-digit', minute: '2-digit' })
export const shortDate = new Intl.DateTimeFormat('en-GB', { day: 'numeric', month: 'short', year: 'numeric' })

export function number(value?: number | null, digits = 1) {
  if (value == null || !Number.isFinite(value)) return '—'
  let formatter = numbers.get(digits)
  if (!formatter) {
    formatter = new Intl.NumberFormat('en-GB', { maximumFractionDigits: digits })
    numbers.set(digits, formatter)
  }
  return formatter.format(value)
}
export function bytes(value?: number | null) {
  if (value == null || !Number.isFinite(value)) return '—'
  const i = Math.min(5, Math.max(0, Math.floor(Math.log10(Math.abs(value) || 1) / 3)))
  const n = value / 1000 ** i
  return number(n, n >= 100 ? 0 : 1) + ' ' + ['B', 'KB', 'MB', 'GB', 'TB', 'PB'][i]
}
export const percent = (value?: number | null) => (value == null ? '—' : number(value, 0) + '%')
export const rate = (value?: number | null) => (value == null ? '—' : bytes(value) + '/s')
export function time(date: string | number) {
  const value = new Date(date)
  return Number.isFinite(+value) ? clock.format(value) : 'Invalid Date'
}
