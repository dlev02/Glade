import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'
import tailwindcss from '@tailwindcss/vite'

export default defineConfig({
  base: './',
  plugins: [react(), tailwindcss()],
  build: {
    outDir: '../Packages/GladeKit/Sources/GladeUI/Resources/WebUI',
    emptyOutDir: true,
    sourcemap: false,
  },
})
