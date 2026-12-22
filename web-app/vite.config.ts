import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';
import tailwindcss from '@tailwindcss/vite';
import { musicApi } from './server/music.mjs';

export default defineConfig({
  plugins: [react(), tailwindcss(), {
    name: 'revolvix-music',
    configureServer(server) { server.middlewares.use('/api/music', musicApi); },
    configurePreviewServer(server) { server.middlewares.use('/api/music', musicApi); },
  }],
  server: {
    port: 5173,
    open: false,
  },
});
