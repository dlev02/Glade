import { createRoot } from 'react-dom/client'
import './styles/global.css'
import App from './App'

document.addEventListener('contextmenu', (event) => {
  const target = event.target instanceof Element ? event.target : null
  if (target?.closest('input, textarea, [contenteditable], .select-text')) return
  if (window.getSelection()?.toString().trim()) return
  event.preventDefault()
})

createRoot(document.getElementById('root')!).render(<App />)
