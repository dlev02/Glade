export function number(value?: number | null, digits = 1) {
  return value == null || !Number.isFinite(value)
    ? '—'
    : value.toLocaleString('en-GB', { maximumFractionDigits: digits })
}
export function bytes(value?: number | null) {
  if (value == null || !Number.isFinite(value)) return '—'
  const i = Math.min(5, Math.max(0, Math.floor(Math.log10(Math.abs(value) || 1) / 3)))
  const n = value / 1000 ** i
  return number(n, n >= 100 ? 0 : 1) + ' ' + ['B', 'KB', 'MB', 'GB', 'TB', 'PB'][i]
}
export const percent = (value?: number | null) => (value == null ? '—' : number(value, 0) + '%')
export const rate = (value?: number | null) => (value == null ? '—' : bytes(value) + '/s')
export const time = (date: string | number) =>
  new Date(date).toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' })
